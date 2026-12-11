{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.ai-vey-proxy;
  sharedProxy = import ./vey/service.nix {
    inherit pkgs;
    allowedDomains = lib.unique cfg.allowedDomains;
  };
in
{
  options.programs.ai-vey-proxy = {
    enable = lib.mkEnableOption "the shared VEY proxy for restricted AI agents";
    allowedDomains = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "HTTPS destinations shared by all restricted AI agents. Each enabled jail contributes its allowed domains.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.user = {
      inherit (sharedProxy) sockets services;
    };
  };
}
