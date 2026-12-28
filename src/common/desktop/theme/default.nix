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
    lib.mkIf hostinfo.isLocalGraphical
      {
        "home-manager" =
          let
            gtkTheme = "Mint-Y-Dark";
          in
          {
            gtk = {
              enable = true;
              colorScheme = "dark";
              iconTheme = {
                name = "Mint-Y";
                package = pkgs.mint-y-icons;
              };
              theme = {
                name = gtkTheme;
                package = pkgs.mint-themes;
              };
            };
            home.sessionVariables = {
              GTK_THEME = gtkTheme;
            };
            home.packages = [
              pkgs.adwaita-icon-theme
              pkgs.hicolor-icon-theme
              pkgs.mint-x-icons
              pkgs.xapp-symbolic-icons
            ];
          };

        "nixos-system" = {
        };
      }
      ."${moduleContext}";
}
