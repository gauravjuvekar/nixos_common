agent:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.${agent.moduleName};
  jailedName = "${agent.bin}-jailed";
  restrictedName = "${agent.bin}-restricted";
in
{
  imports = [ ./proxy-home-module.nix ];

  options.programs.${agent.moduleName} = {
    enable = lib.mkEnableOption "Bubblewrap-isolated ${agent.displayName} wrappers: ${jailedName} with host networking and ${restrictedName} with proxy-only networking";

    package = lib.mkOption {
      type = lib.types.package;
      default = agent.defaultPackage pkgs;
      description = "The ${agent.displayName} package wrapped by both ${jailedName} and ${restrictedName}. Overriding either wrapper package bypasses this default.";
    };

    allowedDomains = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = agent.allowedDomains;
      description = ''
        Hostnames contributed to the shared AI proxy on HTTPS
        port 443. Plain names match exactly; *.example.com matches subdomains
        at any depth but not example.com itself, which must be listed separately.
        Other wildcard forms are rejected. Other destinations, ports, and destinations resolving
        to private or local IP addresses are blocked. This list does not
        restrict ${jailedName}'s host network access. Other enabled AI jails
        contribute additional destinations to this shared policy.
      '';
    };

    extraPkgs = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = ''
        Additional packages and their runtime dependencies exposed inside both
        Bubblewrap jails, alongside the default tools. Host-installed programs
        are not automatically available inside the jails.
      '';
    };

    jailedPackage = lib.mkOption {
      type = lib.types.package;
      default = agent.makeJailed {
        inherit pkgs;
        package = cfg.package;
        inherit (cfg) extraPkgs;
      };
      description = ''
        The ${jailedName} package to install. By default, Bubblewrap limits host
        filesystem access to the current working directory, writable ${lib.concatStringsSep " and " agent.configPaths},
        packaged tools and their dependencies, and explicitly configured mounts.
        It retains host network access. Additional directories, Git worktrees,
        and Nix daemon access can be exposed through the package constructor.
        ${agent.displayName}'s own sandbox is disabled; these restrictions are
        enforced by Bubblewrap.
      '';
    };

    restrictedPackage = lib.mkOption {
      type = lib.types.package;
      default = agent.makeRestricted {
        inherit pkgs;
        package = cfg.package;
        inherit (cfg) allowedDomains extraPkgs;
      };
      description = ''
        The ${restrictedName} package, including its sharedProxy units. It adds
        an isolated network namespace to the filesystem jail used by
        ${jailedName}: direct host and Internet connections are blocked, and
        outbound access goes through a Unix socket to the shared HTTPS proxy.
        Only allowed hostnames on port 443 with public destination IPs are
        permitted. Nix daemon access is disabled to prevent network access
        through the host daemon.
        ${
          lib.optionalString (agent.restrictedDescriptionNote != "") "${agent.restrictedDescriptionNote}\n"
        }Overriding this package also overrides its contributed domains and
        jail packages.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      cfg.jailedPackage
      cfg.restrictedPackage
    ];
    programs.ai-vey-proxy = {
      enable = true;
      allowedDomains = cfg.restrictedPackage.allowedDomains;
    };
  };
}
