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
  usageinfo =
    {
      home-manager = osConfig.usageinfo;
      nixos-system = config.usageinfo;
    }
    ."${moduleContext}";
in
{
  imports = lib.fileset.toList (
    lib.fileset.fileFilter (f: (lib.strings.hasSuffix ".nix" f.name) && (f.name != "default.nix")) ./.
  );

  config =
    {
      "home-manager" = lib.mkIf hostinfo.isLocalInteractive {
        home.packages = [
          (pkgs.writeShellApplication {
            name = "mv_versioned";
            text = builtins.readFile ./myapps/mv_versioned;
          })
        ]
        ++ lib.lists.optionals (usageinfo.devLangs != [ ]) [
          pkgs.lspmux
        ]
        ++ lib.lists.optionals (builtins.any (x: x == "cxx" || x == "rust") usageinfo.devLangs) [
          pkgs.gdb
        ];

        xdg.configFile."lspmux/config.toml" = lib.mkIf (usageinfo.devLangs != [ ]) {
          text = ''
            log_filters = "warn"
            pass_environment = [
              "PATH",
              "CARGO_HOME",
              "RUSTUP_HOME",
              "RUST_SRC_PATH",
              "PKG_CONFIG_PATH",
            ]
          '';
        };

        systemd.user.services.lspmux = lib.mkIf (usageinfo.devLangs != [ ]) {
          Unit = {
            Description = "Language Server Protocol multiplexer";
          };
          Service = {
            ExecStart = "${pkgs.lspmux}/bin/lspmux server";
            Restart = "on-failure";
            Type = "exec";
          };
          Install = {
            WantedBy = [ "default.target" ];
          };
        };
      };

      "nixos-system" = lib.mkIf (builtins.elem "crosscompile" usageinfo.devTools) {
        boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
      };
    }
    ."${moduleContext}";
}
