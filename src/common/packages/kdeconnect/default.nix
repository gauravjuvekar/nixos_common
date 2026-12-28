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

  domain_is_personal = lib.strings.hasSuffix ".gjuvekar.com" hostinfo.domainname;
in
{
  config =
    lib.mkIf (domain_is_personal && hostinfo.isLocalGraphical)
      {
        "home-manager" = {
          services.kdeconnect = {
            enable = true;
          };
        };
        "nixos-system" = {
          programs.kdeconnect.openFirewall = true;

          # Needed by KDE Connect's digitizer plugin when installed via Home Manager.
          hardware.uinput.enable = true;
          users.users = lib.mkIf (hostinfo.primaryUsername != null) {
            "${hostinfo.primaryUsername}".extraGroups = [ "uinput" ];
          };
        };
      }
      ."${moduleContext}";
}
