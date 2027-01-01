{
  config,
  lib,
  pkgs,
  ...
}:
let
  # NVIDIA AD102 dynamically reassigns HDA pins/PCMs (hdmi-output-0..3) across
  # boots and modesets, while ELD port_id stays fixed to each physical GPU port.
  monitors = [
    {
      name = "left_monitor";
      description = "Left Monitor";
      portId = 2048; # 0x800, DP-2 (LG HDR 4K)
    }
    {
      name = "center_monitor";
      description = "Center Monitor";
      portId = 8192; # 0x2000, DP-3 (Gigabyte M32U)
    }
    {
      name = "right_monitor";
      description = "Right Monitor";
      portId = 512; # 0x200, DP-1 (LG HDR 4K)
    }
  ];

  portIdToStreamJson = builtins.toJSON (
    builtins.listToAttrs (
      map (m: {
        name = toString m.portId;
        value = "${m.name}.playback";
      }) monitors
    )
  );

  routerScript =
    pkgs.writers.writePython3Bin "nvidia-monitor-audio-router"
      {
        flakeIgnore = [ "E501" ];
      }
      ''
        import ctypes
        import glob
        import json
        import os
        import select
        import struct
        import subprocess
        import sys
        import time

        CARD_PCI_PATH = "/sys/bus/pci/devices/0000:01:00.1/sound/card*"
        CARD_NODE_PREFIX = "alsa_output.pci-0000_01_00.1.hdmi-stereo"
        PORT_ID_TO_STREAM = {int(k): v for k, v in json.loads(${builtins.toJSON portIdToStreamJson}).items()}
        PW_DUMP = "${pkgs.pipewire}/bin/pw-dump"
        PW_LINK = "${pkgs.pipewire}/bin/pw-link"
        PW_METADATA = "${pkgs.pipewire}/bin/pw-metadata"
        WPCTL = "${pkgs.wireplumber}/bin/wpctl"

        SND_CTL_NONBLOCK = 1
        SND_CTL_ELEM_IFACE_PCM = 3

        asound = ctypes.CDLL("${pkgs.alsa-lib}/lib/libasound.so.2")
        asound.snd_ctl_elem_id_sizeof.restype = ctypes.c_size_t
        asound.snd_ctl_elem_value_sizeof.restype = ctypes.c_size_t
        asound.snd_ctl_event_sizeof.restype = ctypes.c_size_t
        asound.snd_ctl_elem_value_get_byte.restype = ctypes.c_ubyte


        class PollFd(ctypes.Structure):
            _fields_ = [
                ("fd", ctypes.c_int),
                ("events", ctypes.c_short),
                ("revents", ctypes.c_short),
            ]


        def find_card_number():
            cards = sorted(glob.glob(CARD_PCI_PATH))
            if not cards:
                return None
            return int(os.path.basename(cards[0]).removeprefix("card"))


        def open_ctl(card):
            ctl = ctypes.c_void_p()
            rc = asound.snd_ctl_open(ctypes.byref(ctl), f"hw:{card}".encode(), SND_CTL_NONBLOCK)
            if rc != 0:
                raise OSError(f"snd_ctl_open(hw:{card}) failed: {rc}")
            rc = asound.snd_ctl_subscribe_events(ctl, 1)
            if rc != 0:
                asound.snd_ctl_close(ctl)
                raise OSError(f"snd_ctl_subscribe_events failed: {rc}")
            return ctl


        def read_eld_port_id(ctl, pcm_dev):
            eid = ctypes.create_string_buffer(asound.snd_ctl_elem_id_sizeof())
            ev = ctypes.create_string_buffer(asound.snd_ctl_elem_value_sizeof())
            asound.snd_ctl_elem_id_set_interface(eid, SND_CTL_ELEM_IFACE_PCM)
            asound.snd_ctl_elem_id_set_device(eid, int(pcm_dev))
            asound.snd_ctl_elem_id_set_name(eid, b"ELD")
            asound.snd_ctl_elem_value_set_id(ev, eid)
            if asound.snd_ctl_elem_read(ctl, ev) != 0:
                return None
            raw = bytes(asound.snd_ctl_elem_value_get_byte(ev, i) for i in range(20))
            if raw[0] == 0:
                return None
            return struct.unpack_from("<Q", raw, 8)[0]


        def drain_ctl_events(ctl):
            ev = ctypes.create_string_buffer(asound.snd_ctl_event_sizeof())
            while asound.snd_ctl_read(ctl, ev) > 0:
                pass


        def reconcile(ctl, logged_unmapped):
            raw = subprocess.check_output([PW_DUMP, "-N"])
            objects = json.loads(raw)

            current_targets = {}
            stream_ids = {}
            desired_targets = {}
            links_by_output = {}

            for obj in objects:
                obj_type = obj.get("type")
                if obj_type == "PipeWire:Interface:Metadata":
                    if obj.get("props", {}).get("metadata.name") == "default":
                        for entry in obj.get("metadata", []):
                            if entry.get("key") == "target.object":
                                current_targets[entry["subject"]] = entry.get("value")
                elif obj_type == "PipeWire:Interface:Link":
                    out_node = obj.get("info", {}).get("output-node-id")
                    if out_node is not None:
                        links_by_output.setdefault(out_node, []).append(obj["id"])
                elif obj_type == "PipeWire:Interface:Node":
                    info = obj.get("info", {})
                    props = info.get("props", {})
                    node_name = props.get("node.name", "")
                    if node_name in PORT_ID_TO_STREAM.values():
                        stream_ids[node_name] = obj["id"]
                    elif node_name.startswith(CARD_NODE_PREFIX):
                        alsa_dev = props.get("alsa.device")
                        if alsa_dev is not None:
                            port_id = read_eld_port_id(ctl, alsa_dev)
                            if port_id is not None:
                                stream_name = PORT_ID_TO_STREAM.get(port_id)
                                if stream_name:
                                    desired_targets[stream_name] = node_name
                                elif port_id not in logged_unmapped:
                                    logged_unmapped.add(port_id)
                                    print(
                                        f"unmapped NVIDIA ELD port_id=0x{port_id:x} on {node_name}",
                                        file=sys.stderr,
                                        flush=True,
                                    )
                        for p in info.get("params", {}).get("Props", []):
                            if p.get("mute") is True:
                                subprocess.run([WPCTL, "set-mute", str(obj["id"]), "0"], check=False)
                            vols = p.get("channelVolumes")
                            if vols and any(abs(v - 1.0) > 1e-3 for v in vols):
                                subprocess.run([WPCTL, "set-volume", str(obj["id"]), "1.0"], check=False)

            for stream_name, stream_id in stream_ids.items():
                want = desired_targets.get(stream_name)
                have = current_targets.get(stream_id)
                if want is not None:
                    if have != want:
                        subprocess.run(
                            [PW_METADATA, "-n", "default", str(stream_id), "target.object", want],
                            check=False,
                        )
                else:
                    if have is not None:
                        subprocess.run(
                            [PW_METADATA, "-n", "default", "-d", str(stream_id), "target.object"],
                            check=False,
                        )
                    for link_id in links_by_output.get(stream_id, []):
                        subprocess.run([PW_LINK, "-d", str(link_id)], check=False)


        def main():
            if "--check" in sys.argv:
                card = find_card_number()
                assert card is not None, "NVIDIA HDA sound card not found"
                ctl = open_ctl(card)
                try:
                    found = {}
                    for pcm_dev in (3, 7, 8, 9):
                        pid = read_eld_port_id(ctl, pcm_dev)
                        if pid is not None:
                            found[pcm_dev] = (hex(pid), PORT_ID_TO_STREAM.get(pid))
                    print(json.dumps({"card": card, "eld": found}, sort_keys=True))
                finally:
                    asound.snd_ctl_close(ctl)
                return

            card = find_card_number()
            if card is None:
                print("NVIDIA HDA sound card not found", file=sys.stderr, flush=True)
                sys.exit(1)

            ctl = open_ctl(card)
            pw_mon = subprocess.Popen(
                [PW_DUMP, "-m", "-N"],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
            )
            os.set_blocking(pw_mon.stdout.fileno(), False)

            count = asound.snd_ctl_poll_descriptors_count(ctl)
            pfds = (PollFd * count)()
            asound.snd_ctl_poll_descriptors(ctl, pfds, count)
            ctl_fds = {pfds[i].fd for i in range(count)}

            poller = select.poll()
            pw_fd = pw_mon.stdout.fileno()
            poller.register(pw_fd, select.POLLIN)
            for fd in ctl_fds:
                poller.register(fd, select.POLLIN)

            logged_unmapped = set()
            reconcile(ctl, logged_unmapped)
            dirty_since = None

            try:
                while True:
                    timeout_ms = 150 if dirty_since is not None else -1
                    events = poller.poll(timeout_ms)
                    for fd, mask in events:
                        if fd == pw_fd:
                            while True:
                                try:
                                    chunk = os.read(pw_fd, 65536)
                                except BlockingIOError:
                                    break
                                if not chunk:
                                    return
                            if dirty_since is None:
                                dirty_since = time.monotonic()
                        elif fd in ctl_fds:
                            drain_ctl_events(ctl)
                            if dirty_since is None:
                                dirty_since = time.monotonic()
                    if dirty_since is not None and (not events or time.monotonic() - dirty_since >= 0.15):
                        dirty_since = None
                        reconcile(ctl, logged_unmapped)
            finally:
                pw_mon.terminate()
                asound.snd_ctl_close(ctl)


        if __name__ == "__main__":
            main()
      '';

  makeMonitorLoopback = m: {
    name = "libpipewire-module-loopback";
    args = {
      "capture.props" = {
        "node.name" = m.name;
        "node.description" = m.description;
        "node.nick" = m.description;
        "device.icon-name" = "video-display";
        "media.class" = "Audio/Sink";
        "audio.position" = [
          "FL"
          "FR"
        ];
        "node.virtual" = false;
      };
      "playback.props" = {
        "node.name" = "${m.name}.playback";
        "node.description" = "${m.description} Playback";
        "media.class" = "Stream/Output/Audio/Internal";
        "audio.position" = [
          "FL"
          "FR"
        ];
        "stream.dont-remix" = true;
        "node.passive" = true;
        "node.dont-fallback" = true;
        "node.linger" = true;
        "state.restore-props" = false;
        "target.object" = "unassigned";
      };
    };
  };
in
{
  # Omit paths-output so libcvc (Cinnamon sound settings) does not list the raw
  # HDMI ports alongside the stable Left/Center/Right virtual sinks.
  environment.etc."alsa-card-profile/profile-sets/multimonitor-stereo.conf".text = ''
    [General]
    auto-profiles = no

    [Mapping hdmi-stereo]
    description = Digital Stereo (HDMI 1)
    device-strings = hdmi:%f
    channel-map = left,right
    priority = 9
    direction = output

    [Mapping hdmi-stereo-extra1]
    description = Digital Stereo (HDMI 2)
    device-strings = hdmi:%f,1
    channel-map = left,right
    priority = 7
    direction = output

    [Mapping hdmi-stereo-extra2]
    description = Digital Stereo (HDMI 3)
    device-strings = hdmi:%f,2
    channel-map = left,right
    priority = 7
    direction = output

    [Mapping hdmi-stereo-extra3]
    description = Digital Stereo (HDMI 4)
    device-strings = hdmi:%f,3
    channel-map = left,right
    priority = 7
    direction = output

    [Profile multimonitor-stereo]
    description = All Monitors (Stereo)
    output-mappings = hdmi-stereo hdmi-stereo-extra1 hdmi-stereo-extra2 hdmi-stereo-extra3
    priority = 6000
  '';

  services.pipewire.extraConfig.pipewire."52-multimonitor-stereo"."context.modules" =
    (map makeMonitorLoopback monitors)
    ++ [
      {
        name = "libpipewire-module-combine-stream";
        args = {
          "combine.mode" = "sink";
          "node.name" = "multimonitor_stereo";
          "node.description" = "Left and Right Monitors";
          "combine.latency-compensate" = true;
          "combine.props" = {
            "audio.position" = [
              "FL"
              "FR"
            ];
            "device.icon-name" = "audio-speakers";
            "node.nick" = "Left and Right Monitors";
            "node.virtual" = false;
          };
          "stream.props" = {
            "media.class" = "Stream/Output/Audio/Internal";
            "stream.dont-remix" = true;
            "state.restore-props" = false;
          };
          "stream.rules" = [
            {
              matches = [
                {
                  "media.class" = "Audio/Sink";
                  "node.name" = "left_monitor";
                }
              ];
              actions.create-stream = {
                "combine.audio.position" = [
                  "FL"
                  "FL"
                ];
                "audio.position" = [
                  "FL"
                  "FR"
                ];
              };
            }
            {
              matches = [
                {
                  "media.class" = "Audio/Sink";
                  "node.name" = "right_monitor";
                }
              ];
              actions.create-stream = {
                "combine.audio.position" = [
                  "FR"
                  "FR"
                ];
                "audio.position" = [
                  "FL"
                  "FR"
                ];
              };
            }
          ];
        };
      }
    ];

  services.pipewire.wireplumber.extraConfig."52-multimonitor-profile"."monitor.alsa.rules" = [
    {
      matches = [ { "device.name" = "alsa_card.pci-0000_01_00.1"; } ];
      actions."update-props" = {
        "device.profile-set" = "multimonitor-stereo.conf";
        "device.profile" = "multimonitor-stereo";
      };
    }
    {
      # Raw HDMI PCMs are routed dynamically by nvidia-monitor-audio-router;
      # hide them from user-facing sink lists.
      matches = [ { "node.name" = "~alsa_output\\.pci-0000_01_00\\.1\\.hdmi-stereo.*"; } ];
      actions."update-props" = {
        "media.class" = "Audio/Sink/Internal";
      };
    }
  ];

  systemd.user.services.pipewire.restartTriggers = [
    config.environment.etc."pipewire".source
  ];

  systemd.user.services.nvidia-monitor-audio-router = {
    description = "Route stable PipeWire monitor sinks by NVIDIA ELD port_id";
    after = [
      "pipewire.service"
      "wireplumber.service"
    ];
    bindsTo = [ "pipewire.service" ];
    wantedBy = [ "pipewire.service" ];
    serviceConfig = {
      ExecStart = lib.getExe routerScript;
      Restart = "on-failure";
      RestartSec = 1;
    };
  };
}
