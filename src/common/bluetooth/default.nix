{
  config,
  lib,
  moduleContext,
  pkgs,
  ...
}:
{
  config =
    {
      "home-manager" = { };
      "nixos-system" = lib.mkIf (config.hardware.bluetooth.enable && config.hostinfo.isWindowsMultiboot) (
        let
          setPublicAddr = pkgs.writeShellApplication {
            name = "bluetooth-set-public-addr";
            runtimeInputs = [
              config.hardware.bluetooth.package
              pkgs.coreutils
              pkgs.gawk
            ];
            text = ''
              hci=$1

              read_addr() {
                local info
                info=$(btmgmt --index "$hci" info 2>/dev/null) || return 1
                awk -v hci="$hci" '
                  /^hci[0-9]+:/ { in_hci = ($1 == hci ":" && $2 == "Primary"); next }
                  in_hci && $1 == "addr" { print toupper($2); exit }
                ' <<< "$info"
              }

              addr=""
              for ((i = 0; i < 25; i++)); do
                addr=$(read_addr || true)
                if [[ $addr =~ ^([0-9A-F]{2}):([0-9A-F]{2}:[0-9A-F]{2}:[0-9A-F]{2}:[0-9A-F]{2}:[0-9A-F]{2})$ ]]; then
                  break
                fi
                sleep 0.2
              done

              if [[ ! $addr =~ ^([0-9A-F]{2}):([0-9A-F]{2}:[0-9A-F]{2}:[0-9A-F]{2}:[0-9A-F]{2}:[0-9A-F]{2})$ ]]; then
                echo "Could not determine Bluetooth address for $hci (got '$addr')" >&2
                exit 1
              fi

              # Set the IEEE locally administered unicast bit so Linux uses a stable
              # address distinct from the factory address used by Windows.
              first_byte=$(( (16#''${BASH_REMATCH[1]} | 0x02) & 0xfe ))
              new_addr=$(printf '%02X:%s' "$first_byte" "''${BASH_REMATCH[2]}")

              if [[ $addr == "$new_addr" ]]; then
                exit 0
              fi

              # hciconfig down (HCIDEVDOWN) clears HCI_AUTO_OFF and closes hdev; btmgmt
              # power off is a no-op during the post-setup HCI_AUTO_OFF window, leaving
              # HCI_UP set so hci_power_on returns early without clearing HCI_CONFIG or
              # re-adding the index.
              applied=0
              for _ in 1 2 3; do
                if hciconfig "$hci" down && btmgmt --index "$hci" public-addr "$new_addr"; then
                  applied=1
                  break
                fi
                sleep 0.5
              done

              if [[ $applied -ne 1 ]]; then
                exit 1
              fi

              for ((i = 0; i < 25; i++)); do
                if [[ $(read_addr || true) == "$new_addr" ]]; then
                  exit 0
                fi
                sleep 0.2
              done

              echo "Timed out waiting for $hci to reappear with address $new_addr" >&2
              exit 1
            '';
          };
        in
        {
          services.udev.extraRules = ''
            ACTION=="add", SUBSYSTEM=="bluetooth", ENV{DEVTYPE}=="host", KERNEL=="hci[0-9]*", TAG+="systemd", ENV{SYSTEMD_WANTS}+="bluetooth-public-addr@%k.service"
          '';

          systemd.services."bluetooth-public-addr@" = {
            description = "Set Linux-only public Bluetooth address for %i";
            before = [ "bluetooth.service" ];
            after = [ "sys-subsystem-bluetooth-devices-%i.device" ];
            requires = [ "sys-subsystem-bluetooth-devices-%i.device" ];
            restartIfChanged = false;
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "${lib.getExe setPublicAddr} %i";
            };
          };
        }
      );
    }
    ."${moduleContext}";
}
