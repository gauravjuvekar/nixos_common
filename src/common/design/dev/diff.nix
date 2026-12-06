{
  config,
  lib,
  moduleContext,
  osConfig ? null,
  pkgs,
  ...
}:
let
  myYdiffOverlay = final: prev: {
    ydiff = prev.ydiff.overrideAttrs (old: {
      src = prev.fetchFromGitHub {
        owner = "gauravjuvekar";
        repo = "ydiff";
        rev = "c68e7d7259bb3df332ca0d98c8bec75729a98457";
        hash = "sha256-NKMuuKPY/FEOszeJZ0P0xyO/oTxbVvJD+AFfnit5zLM=";
      };
      doInstallCheck = false;
    });
  };
  myPkgs = pkgs.extend myYdiffOverlay;
  difftastic = pkgs.difftastic.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./difftastic-git-layout.patch ];
  });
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
      "home-manager" = lib.mkIf (hostinfo.isLocalInteractive || hostinfo.isLocalGraphical) {
        home.packages =
          lib.lists.optionals hostinfo.isLocalInteractive [
            pkgs.nix-diff
            pkgs.nvd
            pkgs.patchutils
            myPkgs.ydiff
          ]
          ++ lib.lists.optionals hostinfo.isLocalGraphical [
            pkgs.meld
          ];

        home.shellAliases = {
          "dy" = "ydiff -H change -H whole-line -s -w0 --wrap --";
        };

        programs.delta = {
          enable = true;
          options = {
            navigate = true;
            side-by-side = true;
            file-style = "bold bright-yellow";
            file-decoration-style = "dim normal ol";
            line-numbers-left-format = "│{nm:>1}│";
            line-numbers-right-format = "│{np:>1}│";
            line-numbers-minus-style = "bright-red";
            line-numbers-plus-style = "bright-green";
            line-numbers-zero-style = 246;
            wrap-left-symbol = " ";
            wrap-max-lines = "unlimited";
            # Delta rejects zero but rounds this value down to zero internally.
            wrap-right-percent = "0.01";
          };
        };

        programs.difftastic = {
          enable = true;
          # Home Manager passes these options through its own Git and Jujutsu integrations.
          # Direct calls and our custom Git commands get the display default from the wrapper.
          options = {
            display = "side-by-side-show-both";
          };
          package = pkgs.symlinkJoin {
            inherit (difftastic) pname version meta;
            paths = [ difftastic ];
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postBuild = ''
              wrapProgram "$out/bin/difft" --set-default DFT_DISPLAY ${lib.escapeShellArg config.programs.difftastic.options.display}
            '';
          };
        };
      };
      "nixos-system" = { };
    }
    ."${moduleContext}";
}
