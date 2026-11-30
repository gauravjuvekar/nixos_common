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
  builderUser = "nix-builder";
  builderKey = "/root/.ssh/${builderUser}";
  principalDomain = lib.concatStringsSep "." (
    lib.takeEnd 2 (lib.splitString "." hostinfo.domainname)
  );
in
{
  config =
    {
      "home-manager" = {
      };
      "nixos-system" = lib.mkMerge [
        {
          environment.systemPackages =
            lib.lists.optional (hostinfo.isServer || hostinfo.isLocalInteractive) pkgs.nh
            ++ lib.lists.optionals hostinfo.isLocalInteractive [
              pkgs.nix-du
              pkgs.nix-output-monitor
              pkgs.nix-tree
            ];

          nix.extraOptions = ''
            extra-experimental-features = flakes
            extra-experimental-features = nix-command
          '';

          systemd = {
            slices."nix-daemon".sliceConfig = {
              ManagedOOMMemoryPressure = "kill";
              ManagedOOMMemoryPressureLimit = "90%";
            };

            services."nix-daemon".serviceConfig = {
              Slice = "nix-daemon.slice";
              OOMScoreAdjust = 1000;
            };
          };

          nix.settings.trusted-public-keys = lib.mkIf (hostinfo.fqdn != "dt.sc.gjuvekar.com") [
            "dt.sc.gjuvekar.com:tXsxZ9VnwJl37+bx/j93c1krr7C7P2MXcidhvi4+V5I="
          ];
        }
        (lib.mkIf hostinfo.isNixRemoteBuilder {
          nix.settings.trusted-users = [ builderUser ];
          users.groups.${builderUser} = { };
          users.users.${builderUser} = {
            isSystemUser = true;
            group = builderUser;
            shell = pkgs.bash;
          };
          environment.etc."ssh/authorized_principals.d/${builderUser}".text = ''
            role:${builderUser}@${principalDomain}
            role:${builderUser}@${hostinfo.fqdn}
          '';

          services.openssh.extraConfig = lib.mkAfter ''
            Match User ${builderUser}
              AuthenticationMethods publickey
              AuthorizedKeysFile /etc/ssh/authorized_keys.d/%u
              ForceCommand ${config.nix.package}/bin/nix-daemon --stdio
              DisableForwarding yes
              PermitTTY no
              PermitUserRC no
          '';

          services.harmonia.cache = {
            enable = true;
            signKeyPaths = [ config.age.secrets.nix-binary-cache-priv-key.path ];
            settings = {
              bind = "0.0.0.0:5000";
              priority = 30;
            };
          };

          age.secrets.nix-binary-cache-priv-key.rekeyFile =
            ../../../keys/secrets + "/nix-binary-cache-priv-key-${hostinfo.fqdn}.age";
        })
        (lib.mkIf hostinfo.useNixRemoteBuilder {
          nix = {
            distributedBuilds = true;
            settings.builders-use-substitutes = true;
            buildMachines = [
              {
                hostName = "dt.local";
                protocol = "ssh-ng";
                sshUser = builderUser;
                sshKey = builderKey;
                systems = [
                  "x86_64-linux"
                  "aarch64-linux"
                ];
                supportedFeatures = [ "big-parallel" ];
              }
            ];
          };

          programs.ssh.extraConfig = ''
            Match originalhost dt.local user ${builderUser}
              HostKeyAlias dt.sc.gjuvekar.com
              HostKeyAlgorithms ssh-ed25519-cert-v01@openssh.com
              StrictHostKeyChecking yes
              ConnectTimeout 5
          '';

          system.activationScripts.nix-builder-key = ''
            if [ ! -e ${builderKey} ]; then
              ${pkgs.coreutils}/bin/install -d -m 0700 /root/.ssh
              ${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N "" -C ${lib.escapeShellArg hostinfo.fqdn} -f ${builderKey}
            fi
          '';
        })
      ];
    }
    ."${moduleContext}";
}
