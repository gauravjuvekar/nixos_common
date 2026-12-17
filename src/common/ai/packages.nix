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

  makeJailedAgentVariants =
    {
      bin,
      displayName,
      moduleName,
      defaultPackage,
      configPaths,
      allowedDomains,
      jailedArgs ? [ ],
      restrictedArgs ? [ ],
      hostEnv ? { },
      restrictedDescriptionNote ? "",
    }:
    let
      defaultAllowedDomains = allowedDomains;

      wrapBin =
        pkgs: package: extraArgs:
        pkgs.writeShellScriptBin bin ''
          exec ${pkgs.lib.escapeShellArgs ([ (pkgs.lib.getExe package) ] ++ extraArgs)} "$@"
        '';

      addHostEnv =
        pkgs: drv:
        if hostEnv == { } then
          drv
        else
          let
            envPrefix = pkgs.lib.concatStringsSep " " (
              pkgs.lib.mapAttrsToList (k: v: "${k}=${pkgs.lib.escapeShellArg v}") hostEnv
            );
          in
          drv.overrideAttrs (old: {
            # Herdr reads the launch environment of the host process outside Bubblewrap.
            text =
              assert pkgs.lib.hasInfix "\nexec " old.text;
              pkgs.lib.replaceString "\nexec " "\n${envPrefix} exec " old.text;
          });

      makeJailed =
        {
          pkgs,
          package ? defaultPackage pkgs,
          name ? "${bin}-jailed",
          ...
        }@args:
        let
          jailedAgents = inputs.jailed-agents.lib.${pkgs.stdenv.hostPlatform.system};
          extraBwrapArgs = jailedAgents.internals.jail.combinators.add-runtime ''
            while (($# > 0)); do
              _arg="$1"
              shift
              case "$_arg" in
                --)
                  break
                  ;;
                --jail-rw | --jail-ro)
                  if (($# == 0)) || [[ "$1" == "--" ]]; then
                    echo "Missing path for $_arg" >&2
                    exit 2
                  fi
                  _path="$1"
                  shift
                  ;;
                --jail-rw=* | --jail-ro=*)
                  _path="''${_arg#*=}"
                  _arg="''${_arg%%=*}"
                  ;;
                *)
                  RUNTIME_ARGS+=("$_arg")
                  continue
                  ;;
              esac
              if [[ -z "$_path" ]]; then
                echo "Missing path for $_arg" >&2
                exit 2
              fi
              if [[ "$_path" == \~ || "$_path" == \~/* ]]; then
                _path="$HOME''${_path#\~}"
              fi
              _path="$(realpath -s -- "$_path")"
              if [[ "$_arg" == "--jail-rw" ]]; then
                RUNTIME_ARGS+=(--bind "$_path" "$_path")
              else
                RUNTIME_ARGS+=(--ro-bind "$_path" "$_path")
              fi
            done
          '';
        in
        addHostEnv pkgs (
          jailedAgents.makeJailedAgent (
            {
              inherit name configPaths;
              pkg = wrapBin pkgs package jailedArgs;
            }
            // builtins.removeAttrs args [
              "pkgs"
              "package"
            ]
            // {
              extraJailOptions = (args.extraJailOptions or [ ]) ++ [ extraBwrapArgs ];
            }
          )
        );

      makeRestricted =
        {
          pkgs,
          package ? defaultPackage pkgs,
          name ? "${bin}-restricted",
          allowedDomains ? defaultAllowedDomains,
          ...
        }@args:
        let
          jailedAgents = inputs.jailed-agents.lib.${pkgs.stdenv.hostPlatform.system};
          networkOptions = {
            inherit pkgs jailedAgents;
            baseJailOptions = args.baseJailOptions or jailedAgents.commonJailOptions;
          };
          sharedProxy = import ./proxy/service.nix { inherit pkgs allowedDomains; };
        in
        (makeJailed (
          builtins.removeAttrs args [ "allowedDomains" ]
          // {
            inherit pkgs name;
            pkg = wrapBin pkgs (args.pkg or package) (jailedArgs ++ restrictedArgs);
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
    in
    {
      inherit
        bin
        displayName
        moduleName
        defaultPackage
        configPaths
        restrictedDescriptionNote
        makeJailed
        makeRestricted
        ;
      allowedDomains = defaultAllowedDomains;
    };

  agentSpecs = {
    codex = {
      bin = "codex";
      displayName = "Codex";
      moduleName = "codex-jail";
      defaultPackage = defaultCodex;
      configPaths = [ "~/.codex" ];
      jailedArgs = [
        "-s"
        "danger-full-access"
      ];
      # Hosted web search and apps run beyond the jail's network restrictions.
      restrictedArgs = [
        "-c"
        ''web_search="disabled"''
        "-c"
        "features.apps=false"
      ];
      hostEnv = {
        HERDR_AGENT = "codex";
      };
      allowedDomains = [
        "api.openai.com"
        "chatgpt.com"
        "auth.openai.com"
      ];
      restrictedDescriptionNote = "Hosted web search and apps are also disabled because they run outside the jail's network restrictions.";
    };

    agy = {
      bin = "agy";
      displayName = "Antigravity";
      moduleName = "antigravity-jail";
      defaultPackage = pkgs: pkgs.antigravity-cli;
      configPaths = [
        "~/.gemini"
        "~/.config/antigravity"
      ];
      jailedArgs = [
        "--settings"
        ''{"enableTerminalSandbox":false}''
      ];
      allowedDomains = [
        "antigravity.google"
        "accounts.google.com"
        "oauth2.googleapis.com"
        "www.googleapis.com"
        "cloudcode-pa.googleapis.com"
        "daily-cloudcode-pa.googleapis.com"
        "generativelanguage.googleapis.com"
      ];
    };
  };

  agents = builtins.mapAttrs (_: makeJailedAgentVariants) agentSpecs;
in
{
  codex = defaultCodex;
  inherit
    makeJailedAgentVariants
    agentSpecs
    agents
    ;
  makeJailedCodex = agents.codex.makeJailed;
  makeRestrictedCodex = agents.codex.makeRestricted;
  makeJailedAntigravity = agents.agy.makeJailed;
  makeRestrictedAntigravity = agents.agy.makeRestricted;
}
