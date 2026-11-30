{
  config,
  lib,
  moduleContext,
  osConfig ? null,
  pkgs,
  ...
}:
let
  hostinfo =
    {
      home-manager = osConfig.hostinfo;
      nixos-system = config.hostinfo;
    }
    ."${moduleContext}";
  personalDomain = "gjuvekar.com";
  personalHost = lib.hasSuffix ".${personalDomain}" hostinfo.fqdn;
  inherit (hostinfo) primaryUsername;
  hostCertificateFile = ../../../keys + "/${hostinfo.fqdn}-cert.pub";
  caKeyFiles = [
    ../../../keys/yk5a-22897261-ssh-signing-key.pub
    ../../../keys/yk5a-33209627-ssh-signing-key.pub
    ../../../keys/yk5c-24251755-ssh-signing-key.pub
  ];
  trustedUserCAKeys = pkgs.concatTextFile {
    name = "sshd-ca-keys";
    files = caKeyFiles;
    destination = "/ssh_trusted_ca_keys";
  };
in
{
  config =
    {
      "home-manager" = {
        home.packages = lib.lists.optionals hostinfo.isLocalInteractive [
          pkgs.sshfs
          pkgs.sshpass
        ];
      };

      "nixos-system" = {
        networking.firewall = {
          allowedTCPPorts = [ 22 ];
          allowedUDPPorts = [ 22 ];
        };

        users.users = lib.optionalAttrs (personalHost && primaryUsername != null) {
          ${primaryUsername}.openssh.authorizedPrincipals = [
            "user:${primaryUsername}@${personalDomain}"
          ];
        };

        programs.ssh.knownHosts = lib.mkIf personalHost (
          lib.listToAttrs (
            map (
              keyFile:
              lib.nameValuePair (builtins.baseNameOf keyFile) {
                certAuthority = true;
                hostNames = [
                  "*.${personalDomain}"
                  "*.local"
                  "localhost"
                ];
                publicKeyFile = keyFile;
              }
            ) caKeyFiles
          )
        );

        services.openssh = {
          enable = true;
          settings = {
            AuthorizedPrincipalsFile = "/etc/ssh/authorized_principals.d/%u";
            HostCertificate = lib.mkIf personalHost "${hostCertificateFile}";
            KbdInteractiveAuthentication = false;
            PasswordAuthentication = false;
            TrustedUserCAKeys = lib.mkIf personalHost "${trustedUserCAKeys}/ssh_trusted_ca_keys";
          };
        };
      };
    }
    ."${moduleContext}";
}
