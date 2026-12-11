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
            --setenv XDG_SESSION_TYPE "$XDG_SESSION_TYPE"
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
    extraPkgs = lib.optionals config.programs.delta.enableGitIntegration [ pkgs.delta ];
  };
  restrictedCodex = aiPackages.makeRestrictedCodex (
    jailedAgentOptions
    // {
      codex = config.programs.codex-jail.package;
    }
  );
  restrictedAntigravity = aiPackages.makeRestrictedAntigravity (
    jailedAgentOptions
    // {
      antigravity = config.programs.antigravity-cli.package;
    }
  );
  allowedDomains = lib.unique config.programs.ai-vey-proxy.allowedDomains;
  sharedProxy = import ./vey/service.nix { inherit pkgs allowedDomains; };
  restrictedNetworkTest = pkgs.callPackage ./tests/network.nix {
    inherit jailedAgents sharedProxy allowedDomains;
    networkOptions = restrictedCodex.networkOptions;
    hostname = hostinfo.fqdn;
    configDirs =
      jailedAgentOptions.extraReadonlyDirs
      ++ jailedAgentOptions.extraReadwriteDirs
      ++ [ jailedAgentOptions.nixConfigDir ];
  };
  jailedCodexRestricted = restrictedCodex.overrideAttrs (old: {
    doCheck = true;
    checkPhase = old.checkPhase + ''
      ${lib.getExe restrictedNetworkTest} "$target" ${lib.getExe restrictedAntigravity}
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
            jailedPackage = aiPackages.makeJailedAntigravity (
              jailedAgentOptions
              // {
                antigravity = config.programs.antigravity-cli.package;
                extraPkgs = jailedAgentOptions.extraPkgs ++ [ agentBrowser ];
              }
            );
            restrictedPackage = restrictedAntigravity;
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
            jailedPackage = aiPackages.makeJailedCodex (
              jailedAgentOptions
              // {
                codex = config.programs.codex-jail.package;
                extraPkgs = jailedAgentOptions.extraPkgs ++ [ agentBrowser ];
              }
            );
            restrictedPackage = jailedCodexRestricted;
          };
          home.packages = [
            pkgs.skills
          ]
          ++ lib.optionals domain_is_personal [
            agentBrowser
            (pkgs.t3code.override { inherit codex; })
          ];
        })
      ];

      "nixos-system" = { };
    }
    ."${moduleContext}";
}
