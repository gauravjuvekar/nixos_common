{
  config,
  lib,
  moduleContext,
  osConfig ? null,
  pkgs,
  ...
}:
let
  hostinfo =
    {
      home-manager = osConfig.hostinfo;
      nixos-system = config.hostinfo;
    }
    ."${moduleContext}";
in
{
  options =
    {
      "home-manager" = { };
      "nixos-system" = {
        networking.networkmanager.allowDhcpDnsConnections = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "NetworkManager connection IDs allowed to disable strict DNSOverTLS and use DHCP-supplied DNS via systemd-resolved.";
        };
      };
    }
    ."${moduleContext}";

  config =
    lib.mkIf hostinfo.isLocalInteractive
      {
        "home-manager" = { };
        "nixos-system" =
          let
            strictDoT =
              config.services.resolved.enable
              && lib.elem config.services.resolved.settings.Resolve.DNSOverTLS [
                true
                "true"
                "yes"
              ];
            allowDhcpDnsConnections = config.networking.networkmanager.allowDhcpDnsConnections;
            allowDhcpDnsDispatcher = pkgs.writeShellScript "nm-allow-dhcp-dns" ''
              set -euo pipefail

              iface="''${1:-}"
              action="''${2:-}"
              conn_id="''${CONNECTION_ID:-}"
              resolvectl="${config.systemd.package}/bin/resolvectl"

              if [ -z "$iface" ]; then
                exit 0
              fi

              allowlisted=0
              for allowed in ${lib.escapeShellArgs allowDhcpDnsConnections}; do
                if [ "$conn_id" = "$allowed" ]; then
                  allowlisted=1
                  break
                fi
              done

              case "$action" in
                down)
                  if [ "$allowlisted" -eq 1 ]; then
                    "$resolvectl" revert "$iface" || true
                    "$resolvectl" flush-caches || true
                  fi
                  ;;
                up | dhcp4-change | dhcp6-change | reapply)
                  if [ "$allowlisted" -ne 1 ]; then
                    if [ "$action" = "up" ] || [ "$action" = "reapply" ]; then
                      "$resolvectl" revert "$iface" || true
                    fi
                    exit 0
                  fi

                  dns_servers=()
                  declare -A seen_dns=()
                  for list in "''${IP4_NAMESERVERS:-}" "''${IP6_NAMESERVERS:-}"; do
                    if [ -n "$list" ]; then
                      read -r -a entries <<< "$list"
                      for entry in "''${entries[@]}"; do
                        if [ -n "$entry" ] && [ -z "''${seen_dns[$entry]:-}" ]; then
                          seen_dns["$entry"]=1
                          dns_servers+=("$entry")
                        fi
                      done
                    fi
                  done

                  if [ "''${#dns_servers[@]}" -eq 0 ]; then
                    "$resolvectl" revert "$iface" || true
                    exit 0
                  fi

                  domains=("~.")
                  declare -A seen_domain=(["~."]=1)
                  for list in "''${IP4_DOMAINS:-}" "''${IP6_DOMAINS:-}"; do
                    if [ -n "$list" ]; then
                      read -r -a entries <<< "$list"
                      for entry in "''${entries[@]}"; do
                        if [ -n "$entry" ] && [ -z "''${seen_domain[$entry]:-}" ]; then
                          seen_domain["$entry"]=1
                          domains+=("$entry")
                        fi
                      done
                    fi
                  done

                  "$resolvectl" dnsovertls "$iface" no
                  "$resolvectl" dns "$iface" "''${dns_servers[@]}"
                  "$resolvectl" domain "$iface" "''${domains[@]}"
                  "$resolvectl" default-route "$iface" yes
                  "$resolvectl" flush-caches || true
                  ;;
              esac
            '';
          in
          {
            networking.networkmanager.enable = true;
            networking.useDHCP = lib.mkDefault true;

            # Strict DNSOverTLS fails against DHCP/RA router DNS servers that
            # refuse port 853, stalling nss-mdns's local. SOA check past nscd's
            # 5 s client timeout. Both dns=none and systemd-resolved=false are
            # needed because NM still pushes DNS to systemd-resolved over D-Bus
            # by default when dns=none; this keeps IP4.DNS for captive-browser.
            networking.networkmanager.dns = lib.mkIf strictDoT (lib.mkForce "none");
            networking.networkmanager.settings.main.systemd-resolved = lib.mkIf strictDoT false;
            networking.networkmanager.dispatcherScripts =
              lib.mkIf (strictDoT && allowDhcpDnsConnections != [ ])
                [
                  {
                    source = allowDhcpDnsDispatcher;
                  }
                ];

            programs.nm-applet.enable = lib.mkIf hostinfo.isLocalGraphical true;
            # programs.nm-applet starts nm-applet via systemd; suppress the package's duplicate XDG autostart.
            environment.etc."xdg/autostart/nm-applet.desktop" = lib.mkIf hostinfo.isLocalGraphical {
              text = ''
                [Desktop Entry]
                Type=Application
                Name=NetworkManager Applet
                Hidden=true
              '';
            };

            users.users = lib.mkIf (hostinfo.primaryUsername != null) {
              "${hostinfo.primaryUsername}".extraGroups = [ "networkmanager" ];
            };
          };
      }
      ."${moduleContext}";
}
