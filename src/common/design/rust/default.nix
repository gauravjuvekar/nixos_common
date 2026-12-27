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
  config =
    {
      "home-manager" = lib.mkIf hostinfo.isLocalInteractive {
        home.packages = lib.lists.optionals (builtins.elem "rust" usageinfo.devLangs) [
          pkgs.cargo
          pkgs.cargo-audit
          pkgs.cargo-binutils
          pkgs.cargo-bump
          pkgs.cargo-depgraph
          pkgs.cargo-edit
          pkgs.cargo-hack
          pkgs.cargo-lock
          pkgs.cargo-outdated
          (pkgs.cargo-play.overrideAttrs (old: {
            # Integration tests locate cargo-play via current_exe() assuming the pre-Cargo-1.100
            # deps/ layout, which broke after https://github.com/NixOS/nixpkgs/pull/586088 (no cargo-play issue yet).
            cargoTestFlags = (old.cargoTestFlags or [ ]) ++ [
              "--bins"
              "--lib"
            ];
          }))
          pkgs.cargo-sort
          pkgs.cargo-vet
          pkgs.cargo-watch
          pkgs.clippy
          pkgs.rust-analyzer
          pkgs.rustc
          pkgs.rustfmt
          pkgs.wasm-bindgen-cli
        ];

        xdg.configFile."rustfmt/rustfmt".text = ''
          max_width: 80
        '';
      };
      "nixos-system" = { };
    }
    ."${moduleContext}";
}
