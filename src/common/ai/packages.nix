{ inputs }:
let
  defaultCodex =
    pkgs:
    let
      masterPkgs = import inputs.nixpkgs-master {
        inherit (pkgs.stdenv.hostPlatform) system;
        inherit (pkgs) config;
      };
    in
    masterPkgs.codex;
in
rec {
  codex = defaultCodex;

  makeJailedAntigravity =
    {
      pkgs,
      antigravity ? pkgs.antigravity-cli,
      name ? "agy-jailed",
      ...
    }@args:
    inputs.jailed-agents.lib.${pkgs.stdenv.hostPlatform.system}.makeJailedAgent (
      {
        inherit name;
        configPaths = [
          "~/.gemini"
          "~/.config/antigravity"
        ];
        pkg = pkgs.writeShellScriptBin "agy" ''
          exec ${pkgs.lib.getExe antigravity} --settings '{"enableTerminalSandbox":false}' "$@"
        '';
      }
      // builtins.removeAttrs args [
        "pkgs"
        "antigravity"
      ]
    );

  makeRestrictedAntigravity =
    {
      pkgs,
      name ? "agy-restricted",
      allowedDomains ? [
        "antigravity.google"
        "accounts.google.com"
        "oauth2.googleapis.com"
        "www.googleapis.com"
        "cloudcode-pa.googleapis.com"
        "daily-cloudcode-pa.googleapis.com"
        "generativelanguage.googleapis.com"
      ],
      ...
    }@args:
    let
      jailedAgents = inputs.jailed-agents.lib.${pkgs.stdenv.hostPlatform.system};
      networkOptions = {
        inherit pkgs jailedAgents;
        baseJailOptions = args.baseJailOptions or jailedAgents.commonJailOptions;
      };
      sharedProxy = import ./vey/service.nix { inherit pkgs allowedDomains; };
    in
    (makeJailedAntigravity (
      builtins.removeAttrs args [ "allowedDomains" ]
      // {
        inherit pkgs name;
        enableNix = false;
        baseJailOptions = import ./restricted-network.nix networkOptions;
      }
    )).overrideAttrs
      (old: {
        passthru = (old.passthru or { }) // {
          inherit allowedDomains networkOptions sharedProxy;
        };
      });

  makeJailedCodex =
    {
      pkgs,
      codex ? defaultCodex pkgs,
      name ? "codex-jailed",
      extraPkgs ? [ ],
      ...
    }@args:
    (inputs.jailed-agents.lib.${pkgs.stdenv.hostPlatform.system}.makeJailedCodex (
      {
        pkg = pkgs.writeShellScriptBin "codex" ''
          exec ${pkgs.lib.getExe codex} -s danger-full-access "$@"
        '';
      }
      // builtins.removeAttrs args [
        "pkgs"
        "codex"
      ]
      // {
        inherit name extraPkgs;
      }
    )).overrideAttrs
      (old: {
        # Herdr reads the launch environment of the host process outside Bubblewrap.
        text =
          assert pkgs.lib.hasInfix "\nexec " old.text;
          pkgs.lib.replaceString "\nexec " "\nHERDR_AGENT=codex exec " old.text;
      });

  makeRestrictedCodex =
    {
      pkgs,
      codex ? defaultCodex pkgs,
      name ? "codex-restricted",
      allowedDomains ? [
        "api.openai.com"
        "chatgpt.com"
        "auth.openai.com"
      ],
      ...
    }@args:
    let
      jailedAgents = inputs.jailed-agents.lib.${pkgs.stdenv.hostPlatform.system};
      networkOptions = {
        inherit pkgs jailedAgents;
        baseJailOptions = args.baseJailOptions or jailedAgents.commonJailOptions;
      };
      sharedProxy = import ./vey/service.nix {
        inherit pkgs allowedDomains;
      };
      pkg = args.pkg or codex;
    in
    (makeJailedCodex (
      builtins.removeAttrs args [ "allowedDomains" ]
      // {
        inherit pkgs name;
        # Hosted web search and apps run beyond the jail's network restrictions.
        pkg = pkgs.writeShellScriptBin "codex" ''
          exec ${pkgs.lib.getExe pkg} -s danger-full-access -c 'web_search="disabled"' -c 'features.apps=false' "$@"
        '';
        # The host daemon can fetch over the network even from an isolated jail.
        enableNix = false;
        baseJailOptions = import ./restricted-network.nix networkOptions;
      }
    )).overrideAttrs
      (old: {
        passthru = (old.passthru or { }) // {
          inherit allowedDomains networkOptions sharedProxy;
        };
      });
}
