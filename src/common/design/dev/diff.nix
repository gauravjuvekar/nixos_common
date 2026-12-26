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
        rev = "57a0aac0244298180a9c9d55d555404b513a125b";
        hash = "sha256-UDCOutmOqEQAsbsnj/JTlDRS90ILXDskA5iv/SseNOk=";
      };
      # Upstream master switched _VCS_INFO commands from lists to strings.
      patchPhase = ''
        substituteInPlace ydiff.py \
          --replace-fail "'git " "'${lib.getExe prev.gitMinimal} " \
          --replace-fail "'hg " "'${lib.getExe prev.mercurial} " \
          --replace-fail "'svn " "'${lib.getExe prev.subversion} " \
          --replace-fail "'p4 " "'${lib.getExe prev.p4} " \
          --replace-fail "['less'" "['${lib.getExe prev.less}'"
        substituteInPlace tests/test_ydiff.py \
          --replace-fail /bin/rm rm \
          --replace-fail /bin/sh sh
        patchShebangs setup.py
        patchShebangs tests/*.sh
      '';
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
          "dy" = "ydiff -H whole-line";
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
