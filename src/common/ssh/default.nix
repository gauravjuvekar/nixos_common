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
  hostKeyAliases = {
    localhost.HostKeyAlias = hostinfo.fqdn;
  }
  // lib.listToAttrs (
    map (
      host: lib.nameValuePair "${host.hostname}.local" { HostKeyAlias = host.fqdn; }
    ) inputs.self.nixosHostInfo
  );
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
        programs.ssh.settings = hostKeyAliases;
      };

      "nixos-system" =
        let
          hasPrivilegedPrincipal = lib.any (
            user:
            (
              user.name == "root"
              || user.group == "wheel"
              || lib.elem "wheel" user.extraGroups
              || lib.elem user.name (config.users.groups.wheel.members or [ ])
            )
            && user.openssh.authorizedPrincipals != [ ]
          ) (lib.attrValues config.users.users);
          rootPrincipals = config.users.users.root.openssh.authorizedPrincipals;
        in
        {
          networking.firewall = {
            allowedTCPPorts = [ 22 ];
            allowedUDPPorts = [ 22 ];
          };

          # NixOS's lockout assertion in users-groups.nix only checks passwords and
          # openssh.authorizedKeys, not openssh.authorizedPrincipals (added in
          # https://github.com/NixOS/nixpkgs/pull/259425; no dedicated issue exists).
          users.allowNoPasswordLogin = lib.mkIf (personalHost && hasPrivilegedPrincipal) (lib.mkDefault true);

          users.users = lib.optionalAttrs (personalHost && primaryUsername != null) {
            ${primaryUsername}.openssh.authorizedPrincipals = [
              "user:${primaryUsername}@${personalDomain}"
            ];
          };

          # initrd-ssh does not inherit TrustedUserCAKeys or AuthorizedPrincipalsFile
          # from services.openssh, so authorize root's principals via cert-authority
          # entries in initrd's authorized_keys.
          boot.initrd.network.ssh.authorizedKeys = lib.mkIf (personalHost && rootPrincipals != [ ]) (
            config.users.users.root.openssh.authorizedKeys.keys
            ++ map (
              keyFile:
              ''cert-authority,principals="${lib.concatStringsSep "," rootPrincipals}" ${lib.strings.trim (builtins.readFile keyFile)}''
            ) caKeyFiles
          );

          programs.ssh.hosts = lib.listToAttrs (
            lib.imap0 (order: name: lib.nameValuePair name (hostKeyAliases.${name} // { inherit order; })) (
              builtins.attrNames hostKeyAliases
            )
          );

          programs.ssh.knownHosts = lib.mkMerge [
            (lib.mapAttrs'
              (
                algorithm: publicKey:
                lib.nameValuePair "github.com/${algorithm}" {
                  hostNames = [ "github.com" ];
                  inherit publicKey;
                }
              )
              {
                # Add github.com public keys to avoid TOFU on new installs https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints
                ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
                ecdsa = "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBEmKSENjQEezOmxkZMy7opKgwFB9nkt5YRrYMjNuG5N87uRgg6CLrbo5wAdT/y6v0mKV0U2w0WZ2YB/++Tpockg=";
                rsa = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk=";
              }
            )
            (lib.mkIf personalHost (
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
                    publicKey = lib.strings.trim (builtins.readFile keyFile);
                  }
                ) caKeyFiles
              )
            ))
          ];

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
