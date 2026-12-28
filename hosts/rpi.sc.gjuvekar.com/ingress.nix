{
  config,
  lib,
  pkgs,
  ...
}:
let
  keyService = config.systemd.services."gcloud-service-account-keys@rpi-sc-ingress-acme";
  hosts = {
    "idm.gjuvekar.com" = "kanidm";
    "sc.idm.gjuvekar.com" = "kanidm";
    "sc.hass.gjuvekar.com" = "homeassistant";
  };
  certName = "idm.gjuvekar.com";
  cert = config.security.acme.certs.${certName};
  certService = "acme-${certName}";
  renewService = "acme-order-renew-${certName}";
  caHost = "acme-v02.api.letsencrypt.org";
in
{
  security.acme = {
    defaults.email = "gauravjuvekar@gmail.com";
    certs.${certName} = {
      server = config.services.caddy.acmeCA;
      extraDomainNames = lib.remove certName (builtins.attrNames hosts);
      group = config.services.caddy.group;
      reloadServices = [ "caddy.service" ];
      # Keep the existing Kanidm backend certificate on its own ACME account.
      keyType = "ec384";
      dnsProvider = "gcloud";
      dnsResolver = "1.1.1.1:53,[2606:4700:4700::1111]:53";
    };
  };

  services.caddy = {
    enable = true;
    httpPort = null;
    openFirewall = true;
    acmeCA = "https://${caHost}/directory";
    logFormat = "level INFO";
    globalConfig = "auto_https off";
    virtualHosts = lib.mapAttrs (_: application: {
      logFormat = "output stdout";
      extraConfig = ''
        tls ${cert.directory}/fullchain.pem ${cert.directory}/key.pem {
          protocols tls1.3 tls1.3
        }
      ''
      + (
        if application == "kanidm" then
          ''
            reverse_proxy https://${config.services.kanidm.server.settings.bindaddress} {
              header_up Host {http.request.host}
              transport http {
                tls_server_name backend.sc.idm.gjuvekar.com
              }
            }
          ''
        else
          ''
            reverse_proxy 127.0.0.1:8123
          ''
      );
    }) hosts;
  };

  systemd.services = {
    caddy = {
      # Wait for the base ACME unit so Caddy still starts with existing or
      # self-signed certs if renewal fails; reloadServices reloads on renewal.
      wants = [ "${certService}.service" ];
      after = [ "${certService}.service" ];
      serviceConfig = {
        StateDirectoryMode = "0700";
        UMask = "0077";
      };
    };

    ${renewService} = {
      requires = [ keyService.name ];
      after = [ keyService.name ];
      environment = {
        GCE_PROJECT = "gjuvekar-com-infra";
        # Omit GCE_ZONE_ID so lego discovers the zone via ManagedZones.List
        # instead of ManagedZones.Get; rpi-sc-ingress-acme lacks dns.managedZones.get.
        GCE_SERVICE_ACCOUNT_FILE = "/run/ingress-acme/gcp-credentials.json";
      };
      preStart = ''
        umask 077
        ${lib.getExe pkgs.jq} -n \
          --rawfile privateKey "$CREDENTIALS_DIRECTORY/private-key.pem" \
          --arg email ${lib.escapeShellArg keyService.environment.KEY_NAME} \
          '{type: "service_account", project_id: "gjuvekar-com-infra",
            client_email: $email, private_key: $privateKey,
            token_uri: "https://oauth2.googleapis.com/token"}' \
          > "$RUNTIME_DIRECTORY/gcp-credentials.json"
      '';
      serviceConfig = {
        LoadCredential = [ "private-key.pem:${keyService.environment.PRIVATE_KEY_PATH}" ];
        RuntimeDirectory = "ingress-acme";
        RuntimeDirectoryMode = "0700";
      };
    };
  };
}
