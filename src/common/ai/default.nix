{
  config,
  inputs,
  lib,
  moduleContext,
  osConfig ? null,
  pkgs,
  ...
}:
let
  usageinfo =
    {
      home-manager = osConfig.usageinfo;
      nixos-system = config.usageinfo;
    }
    ."${moduleContext}";

  hostinfo =
    {
      home-manager = osConfig.hostinfo;
      nixos-system = config.hostinfo;
    }
    ."${moduleContext}";

  domain_is_personal = lib.strings.hasSuffix ".gjuvekar.com" hostinfo.domainname;
  aiPackages = inputs.self.lib;
  codex = aiPackages.codex pkgs;
  # jail.nix binds each store output; bubblewrap cannot mount onto a symlink
  # when the regular Codex jail already has /nix mounted.
  agentChromium = pkgs.chromium.overrideAttrs (old: {
    buildCommand = old.buildCommand + ''
      mv "$sandbox" "$TMPDIR/chromium-sandbox-link"
      cp -rL "$TMPDIR/chromium-sandbox-link" "$sandbox"
    '';
  });
  # Keep OAuth tokens in ~/.gemini so host agy and Bubblewrap jails share credentials without exposing D-Bus.
  antigravityCli = pkgs.symlinkJoin {
    name = "antigravity-cli-file-token-storage";
    paths = [ pkgs.antigravity-cli ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram "$out/bin/agy" \
        --set-default AGY_CLI_FORCE_FILE_TOKEN_STORAGE true
    '';
    meta = pkgs.antigravity-cli.meta;
  };
  agentBrowser = pkgs.symlinkJoin {
    name = "agent-browser-with-chromium";
    paths = [ pkgs.agent-browser ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram "$out/bin/agent-browser" \
        --set-default AGENT_BROWSER_EXECUTABLE_PATH ${lib.getExe agentChromium}
    '';
  };
  jailedAgents = inputs.jailed-agents.lib.${pkgs.stdenv.hostPlatform.system};
  jailedAgentOptions = {
    inherit pkgs;
    enableNix = true;
    nixConfigDir = "/etc/nixos";
    baseJailOptions = [
      (jailedAgents.internals.jail.combinators.set-hostname hostinfo.fqdn)
    ]
    ++ jailedAgents.commonJailOptions;
    extraJailOptions = [
      (jailedAgents.internals.jail.combinators.add-runtime ''
        if [[ -n "''${WAYLAND_DISPLAY:-}" ]]; then
          RUNTIME_ARGS+=(
            --setenv WAYLAND_DISPLAY "$WAYLAND_DISPLAY"
            --setenv XDG_RUNTIME_DIR "$XDG_RUNTIME_DIR"
            --setenv XDG_SESSION_TYPE "''${XDG_SESSION_TYPE:-wayland}"
            --ro-bind "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
          )
        fi
      '')
    ];
    enableGitWorktrees = {
      enable = true;
      mountGitConfig = true;
    };
    # Home Manager writes Git's global config here, rather than ~/.gitconfig.
    extraReadonlyDirs = [ "${config.xdg.configHome}/git" ];
    extraReadwriteDirs = [ "${config.home.homeDirectory}/.agents/skills" ];
    extraPkgs = [
      pkgs.wl-clipboard
    ]
    ++ lib.optionals config.programs.delta.enableGitIntegration [ pkgs.delta ];
  };
  makeAgentPackages = agent: package: {
    jailed = agent.makeJailed (
      jailedAgentOptions
      // {
        inherit package;
        extraPkgs = jailedAgentOptions.extraPkgs ++ [ agentBrowser ];
      }
    );
    restricted = agent.makeRestricted (
      jailedAgentOptions
      // {
        inherit package;
      }
    );
  };
  codexJails = makeAgentPackages aiPackages.agents.codex config.programs.codex-jail.package;
  antigravityJails = makeAgentPackages aiPackages.agents.agy config.programs.antigravity-cli.package;
  # t3code only treats basenames agy/antigravity as the CLI (skipping the localharness_external check),
  # runs `agy acp` without `--`, and passes auth env vars that bwrap --clearenv drops.
  makeT3codeAgy =
    name: package:
    pkgs.writeTextFile {
      name = "t3code-${name}";
      destination = "/libexec/${name}/agy";
      executable = true;
      text = ''
        #!${lib.getExe pkgs.bash}
        set -euo pipefail
        bwrap_args=()
        for var in BROWSER ELECTRON_RUN_AS_NODE GEMINI_API_KEY GOOGLE_API_KEY; do
          if [[ -n "''${!var:-}" ]]; then
            bwrap_args+=(--setenv "$var" "''${!var}")
          fi
        done
        exec ${lib.getExe package} "''${bwrap_args[@]}" -- "$@"
      '';
      checkPhase = ''
        ${pkgs.stdenv.shellDryRun} "$target"
        mock=$(mktemp)
        sed "s|${lib.getExe package}|${lib.getExe' pkgs.coreutils "printf"} '%s\\\\n'|" "$target" > "$mock"
        chmod +x "$mock"
        [[ "$(env -i "$mock" acp)" == $'--\nacp' ]]
        [[ "$(env -i BROWSER="node -e x" ELECTRON_RUN_AS_NODE=1 GEMINI_API_KEY= "$mock" acp)" == $'--setenv\nBROWSER\nnode -e x\n--setenv\nELECTRON_RUN_AS_NODE\n1\n--\nacp' ]]
        rm -f "$mock"
      '';
    };
  allowedDomains = lib.unique config.programs.ai-proxy.allowedDomains;
  sharedProxy = import ./proxy/service.nix { inherit pkgs allowedDomains; };
  restrictedNetworkTest = pkgs.callPackage ./tests/network.nix {
    inherit jailedAgents sharedProxy allowedDomains;
    networkOptions = codexJails.restricted.networkOptions;
    hostname = hostinfo.fqdn;
    configDirs =
      jailedAgentOptions.extraReadonlyDirs
      ++ jailedAgentOptions.extraReadwriteDirs
      ++ [ jailedAgentOptions.nixConfigDir ];
  };
  jailedCodexRestricted = codexJails.restricted.overrideAttrs (old: {
    doCheck = true;
    checkPhase = old.checkPhase + ''
      ${lib.getExe restrictedNetworkTest} "$target" ${lib.getExe antigravityJails.restricted}
    '';
  });
in
{
  imports = lib.optionals (moduleContext == "home-manager") [
    inputs.self.homeManagerModules.codex-jail
    inputs.self.homeManagerModules.antigravity-jail
  ];

  config =
    {
      "home-manager" = lib.mkMerge [
        (lib.mkIf (hostinfo.isLocalGraphical && domain_is_personal) {
          programs.antigravity-cli = {
            enable = true;
            package = antigravityCli;
            mutableSettings = true;
          };
          programs.antigravity-jail = {
            enable = true;
            package = config.programs.antigravity-cli.package;
            jailedPackage = antigravityJails.jailed;
            restrictedPackage = antigravityJails.restricted;
          };
        })
        (lib.mkIf hostinfo.isLocalGraphical {
          programs.herdr = {
            enable = true;
            settings = {
              onboarding = false;
              session.resume_agents_on_restore = false;
              experimental.pane_history = true;
              update.version_check = false;
              ui = {
                prompt_new_tab_name = false;
                status_indicators = "symbols";
                sound.enabled = false;
                toast.delivery = "off";
              };
            };
            mutableSettings = false;
          };
          programs.codex = lib.mkIf domain_is_personal {
            enable = true;
            package = codex;
            mutableSettings = true;
            settings.tui = {
              copy_on_select = "never";
              terminal_title = [ "project" ];
            };
          };
          programs.mr.settings.".agents/skills" = {
            checkout = "git clone git@github.com:gauravjuvekar/agent-skills.git skills";
          };
          programs.codex-jail = lib.mkIf domain_is_personal {
            enable = true;
            package = codex;
            jailedPackage = codexJails.jailed;
            restrictedPackage = jailedCodexRestricted;
          };
          home.packages = [
            pkgs.skills
          ]
          ++ lib.optionals domain_is_personal [
            agentBrowser
            (makeT3codeAgy "agy-jailed" antigravityJails.jailed)
            (makeT3codeAgy "agy-restricted" antigravityJails.restricted)
            (pkgs.t3code.override { inherit codex; })
          ];
        })
      ];

      "nixos-system" = { };
    }
    ."${moduleContext}";
}
