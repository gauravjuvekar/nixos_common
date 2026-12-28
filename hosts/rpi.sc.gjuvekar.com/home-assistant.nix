{
  config,
  lib,
  options,
  pkgs,
  ...
}:
let
  defaultComponents = options.services.home-assistant.extraComponents.default;
in
{
  age.secrets.home-assistant-secrets = {
    rekeyFile = ../../keys/secrets/home-assistant-secrets.age;
    owner = "hass";
    group = "hass";
    mode = "0400";
  };

  # Symlink after users creates configDir; age.secrets.*.path can create it as root.
  systemd.tmpfiles.rules = [
    "L+ ${config.services.home-assistant.configDir}/secrets.yaml - - - - ${config.age.secrets.home-assistant-secrets.path}"
  ];

  services.home-assistant = {
    enable = true;
    customComponents = [ pkgs.home-assistant-custom-components.auth_oidc ];
    extraComponents = lib.unique (
      defaultComponents
      ++ [
        "isal"
        "matter"
      ]
    );
    config = {
      default_config = { };
      homeassistant = {
        external_url = "https://sc.hass.gjuvekar.com";
        latitude = "!secret latitude";
        longitude = "!secret longitude";
      };
      auth_oidc = {
        client_id = "homeassistant";
        discovery_url = "https://idm.gjuvekar.com/oauth2/openid/homeassistant/.well-known/openid-configuration";
        id_token_signing_alg = "ES256";
        roles = {
          admin = "homeassistant_admins@idm.gjuvekar.com";
          user = "homeassistant_users@idm.gjuvekar.com";
        };
      };
      http = {
        server_host = [
          "127.0.0.1"
          "::1"
        ];
        server_port = 8123;
        use_x_forwarded_for = true;
        trusted_proxies = [ "127.0.0.1" ];
      };
      # NixOS injects lovelace.resources = [] even when customLovelaceModules is
      # empty, triggering a storage-mode warning (https://github.com/NixOS/nixpkgs/issues/482219).
      lovelace.resources = null;
    };
  };

  services.matterjs-server = {
    enable = true;
    listenAddress = "127.0.0.1";
    openFirewall = false;
    extraArgs = [
      "--primary-interface=${config.rpi.iot.wifiInterface}"
      # lt2 connects its Bluetooth adapter through an SSH tunnel to /ble.
      "--ble-proxy"
    ];
  };

  systemd.services.matterjs-server = {
    after = [ "hostapd.service" ];
    before = [ "home-assistant.service" ];
  };
}
