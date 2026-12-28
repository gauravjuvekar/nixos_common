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
              info=$(btmgmt --index "$hci" info)
              addr=$(
                awk -v hci="$hci" '
                  /^hci[0-9]+:/ { in_hci = ($1 == hci ":" && $2 == "Primary"); next }
                  in_hci && $1 == "addr" { print toupper($2); exit }
                ' <<< "$info"
              )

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

              # Retry briefly in case bluetoothd auto-enabled the controller on hotplug.
              for _ in 1 2 3; do
                if btmgmt --index "$hci" power off && btmgmt --index "$hci" public-addr "$new_addr"; then
                  exit 0
                fi
                sleep 0.5
              done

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
