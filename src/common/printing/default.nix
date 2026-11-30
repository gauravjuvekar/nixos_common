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
  config =
    {
      "home-manager" = lib.mkIf hostinfo.isLocalGraphical {
        home.packages = [
          pkgs.simple-scan
        ];
      };

      "nixos-system" = lib.mkIf hostinfo.isLocalGraphical {
        # SANE now requires backend names that the Brother packages at this pin omit.
        nixpkgs.overlays = [
          (_final: prev: {
            brscan4 = prev.brscan4.overrideAttrs (old: {
              passthru = (old.passthru or { }) // {
                saneBackendNames = [ "brother4" ];
              };
            });
            brscan5 = prev.brscan5.overrideAttrs (old: {
              passthru = (old.passthru or { }) // {
                saneBackendNames = [ "brother5" ];
              };
            });
          })
        ];

        hardware.sane = {
          enable = true;
          brscan4.enable = true;
          brscan5.enable = true;
        };

        programs.system-config-printer.enable = true;

        services.ipp-usb.enable = true;

        services.avahi = {
          enable = true;
          nssmdns4 = true;
          nssmdns6 = true;
          openFirewall = true;
        };

        services.printing = {
          enable = true;
          cups-pdf.enable = true;
          drivers = [
            pkgs.brlaser
            pkgs.cups-browsed
            pkgs.cups-filters
            pkgs.gutenprint
            pkgs.gutenprintBin
          ];
        };

        users.users = lib.mkIf (hostinfo.primaryUsername != null) {
          "${hostinfo.primaryUsername}".extraGroups = [
            "lp"
            "scanner"
          ];
        };
      };
    }
    ."${moduleContext}";
}
