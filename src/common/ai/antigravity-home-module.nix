{ aiPackages }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.antigravity-jail;
in
{
  imports = [ ./proxy-home-module.nix ];

  options.programs.antigravity-jail = {
    enable = lib.mkEnableOption "Bubblewrap-isolated agy-jailed and proxy-only agy-restricted wrappers";
    package = lib.mkPackageOption pkgs "antigravity-cli" { };
    allowedDomains = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = (aiPackages.makeRestrictedAntigravity { inherit pkgs; }).allowedDomains;
      description = "HTTPS hostnames contributed to the shared AI proxy; other destinations, ports, and private IPs are blocked. Leading *. matches subdomains only.";
    };
    extraPkgs = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "Additional packages exposed inside both Antigravity jails.";
    };
    jailedPackage = lib.mkOption {
      type = lib.types.package;
      default = aiPackages.makeJailedAntigravity {
        inherit pkgs;
        antigravity = cfg.package;
        inherit (cfg) extraPkgs;
      };
      description = "The agy-jailed package, with access to the working directory, writable ~/.gemini and ~/.config/antigravity, packaged tools, and host networking.";
    };
    restrictedPackage = lib.mkOption {
      type = lib.types.package;
      default = aiPackages.makeRestrictedAntigravity {
        inherit pkgs;
        antigravity = cfg.package;
        inherit (cfg) allowedDomains extraPkgs;
      };
      description = "The agy-restricted package, with an isolated network namespace and shared HTTPS proxy. Nix daemon access is disabled.";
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
