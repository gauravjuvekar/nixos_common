{
  config,
  lib,
  moduleContext,
  osConfig ? null,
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
    let
      domain_is_personal = lib.strings.hasSuffix ".gjuvekar.com" hostinfo.domainname;
    in
    {
      "home-manager" = { };
      "nixos-system" = lib.mkMerge [
        (lib.mkIf domain_is_personal {
          services.avahi = {
            enable = true;
            nssmdns4 = true;
            nssmdns6 = true;
            openFirewall = true;
            settings.publish = lib.mkIf (hostinfo.domainname == "sc.gjuvekar.com") {
              disable-publishing = false;
              publish-addresses = true;
            };
          };
        })
        (lib.mkIf config.services.avahi.enable {
          # Prevent systemd-resolved from binding UDP 5353 alongside Avahi.
          services.resolved.settings.Resolve.MulticastDNS = false;
          # Avahi's D-Bus policy references group="netdev", which NixOS omits
          # (https://github.com/NixOS/nixpkgs/issues/5404).
          users.groups.netdev = { };
        })
      ];
    }
    ."${moduleContext}";
}
