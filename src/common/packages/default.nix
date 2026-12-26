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
      "home-manager" =
        let
          domain_is_personal = lib.strings.hasSuffix ".gjuvekar.com" hostinfo.domainname;
        in
        {
          home.packages = lib.lists.flatten (
            lib.lists.optionals hostinfo.isLocalGraphical [
              (lib.lists.optional domain_is_personal pkgs.calibre)
              (lib.lists.optional domain_is_personal pkgs.digikam)
              pkgs.atril
              pkgs.blueman
              pkgs.chromium
              pkgs.graphviz
              pkgs.imagemagick
              pkgs.libreoffice
              pkgs.marktext
              pkgs.mpv
              pkgs.obs-studio
              pkgs.pandoc
              pkgs.pdfarranger
              pkgs.pdftk
              pkgs.plantuml
              pkgs.poppler-utils # pdftotext
              pkgs.qalculate-gtk
              pkgs.qpdf
              pkgs.remmina
              pkgs.showmethekey
              pkgs.sioyek
              pkgs.smplayer
              (lib.lists.optional (!config.programs.thunderbird.enable) pkgs.thunderbird)
              pkgs.vlc
            ]
            ++ lib.lists.optionals hostinfo.isLocalInteractive [
              pkgs.age
              pkgs.ansible
              pkgs.ansible-lint
              pkgs.bat
              pkgs.file
              pkgs.glow
              pkgs.inetutils
              pkgs.inotify-tools
              pkgs.jaq
              pkgs.jnv
              pkgs.jq
              pkgs.jqp
              pkgs.jsonschema
              pkgs.libsecret
              pkgs.mdr
              pkgs.moreutils
              pkgs.openssl
              pkgs.rage
              pkgs.rsync
              pkgs.socat
              pkgs.step-cli
              pkgs.watchexec
              pkgs.watchlog
              pkgs.watchman
            ]
          );
        };

      "nixos-system" = {
        # Upstream setup.py names the package "snappergui", mismatching pname "snapper-gui",
        # which broke after https://github.com/NixOS/nixpkgs/pull/586294 (no snapper-gui issue yet).
        nixpkgs.overlays = [
          (_final: prev: {
            snapper-gui = prev.snapper-gui.overrideAttrs {
              dontCheckPythonMetadata = true;
            };
          })
        ];

        environment.systemPackages = [
          pkgs.curl
          pkgs.delve
          pkgs.dig
          pkgs.fd
          pkgs.tree
          pkgs.wget
        ];
      };
    }
    ."${moduleContext}";
}
