{
  config,
  lib,
  moduleContext,
  osConfig ? null,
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
  config =
    lib.mkIf hostinfo.isLocalInteractive
      {
        "home-manager" = { };
        "nixos-system" = {
          networking.networkmanager.enable = true;
          networking.useDHCP = lib.mkDefault true;

          # Strict DNSOverTLS fails against DHCP/RA router DNS servers that
          # refuse port 853, stalling nss-mdns's local. SOA check past nscd's
          # 5 s client timeout. Disabling NM's DNS plugin keeps
          # systemd-resolved on the configured DoT nameservers while preserving
          # IP4.DNS for captive-browser.
          networking.networkmanager.dns = lib.mkIf (
            config.services.resolved.enable
            && lib.elem config.services.resolved.settings.Resolve.DNSOverTLS [
              true
              "true"
              "yes"
            ]
          ) (lib.mkForce "none");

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
