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
