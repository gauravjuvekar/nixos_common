{
  description = "Common flakes for all my systems";

  inputs = {
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agenix-rekey = {
      url = "github:oddlama/agenix-rekey";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    droid-sans-mono-dotted = {
      url = "github:gauravjuvekar/droid-sans-mono-dotted";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };
    firefox-addons = {
      url = "gitlab:rycee/nur-expressions?dir=pkgs/firefox-addons";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    fsaction = {
      url = "github:gauravjuvekar/fsaction";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };
    flake-utils = {
      url = "github:numtide/flake-utils";
      inputs.systems.follows = "systems";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    jailed-agents = {
      url = "github:andersonjoseph/jailed-agents";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };
    nixpkgs = {
      url = "github:NixOS/nixpkgs/nixos-unstable";
    };
    nixpkgs-master = {
      url = "github:NixOS/nixpkgs/master";
    };
    nixpkgs-patcher = {
      url = "github:gepbird/nixpkgs-patcher";
    };
    # poetry: relax findpython dependency (https://github.com/NixOS/nixpkgs/pull/607300)
    nixpkgs-patch-pr-607300 = {
      url = "https://github.com/NixOS/nixpkgs/pull/607300.diff";
      flake = false;
    };
    # nix-du: 1.2.4 -> 1.2.6 (https://github.com/NixOS/nixpkgs/pull/607596)
    nixpkgs-patch-pr-607596 = {
      url = "https://github.com/NixOS/nixpkgs/pull/607596.diff";
      flake = false;
    };
    systems = {
      url = "github:nix-systems/default";
    };
  };

  outputs =
    { self, ... }@inputs:
    let
      commonModuleImports = inputs.nixpkgs.lib.fileset.toList (
        inputs.nixpkgs.lib.fileset.fileFilter (f: f.name == "default.nix") ./src
      );
    in
    {
      lib = import ./src/common/ai/packages.nix { inherit inputs; };
      homeManagerModules =
        inputs.nixpkgs.lib.concatMapAttrs (_: agent: {
          ${agent.moduleName} = import ./src/common/ai/home-module.nix agent;
        }) self.lib.agents
        // {
          ai-proxy = import ./src/common/ai/proxy-home-module.nix;
        };

      agenix-rekey = inputs.agenix-rekey.configure {
        userFlake = self;
        nixosConfigurations = self.nixosConfigurations;
      };
      nixosConfigurationArgs = {
        "gjuvekar-lt.client.nvidia.com" = {
          nixpkgsPatcher.inputs = inputs;
          system = inputs.flake-utils.lib.system.x86_64-linux;
          specialArgs = {
            inputs = inputs;
            moduleContext = "nixos-system";
          };
          modules = commonModuleImports ++ [
            inputs.agenix.nixosModules.default
            inputs.agenix-rekey.nixosModules.default
            ./hosts/gjuvekar-lt.client.nvidia.com/configuration.nix
            {
              home-manager.useGlobalPkgs = true;
              home-manager.extraSpecialArgs = {
                moduleContext = "home-manager";
                inputs = inputs;
              };
              home-manager.users."gjuvekar" = {
                imports = commonModuleImports ++ [
                  ./homes/hosts/gjuvekar-lt.client.nvidia.com/gjuvekar/home.nix
                ];
              };
            }
            inputs.home-manager.nixosModules.home-manager
          ];
        };
        "gjuvekar-dt.client.nvidia.com" = {
          nixpkgsPatcher.inputs = inputs;
          system = inputs.flake-utils.lib.system.x86_64-linux;
          specialArgs = {
            inputs = inputs;
            moduleContext = "nixos-system";
          };
          modules = commonModuleImports ++ [
            inputs.agenix.nixosModules.default
            inputs.agenix-rekey.nixosModules.default
            ./hosts/gjuvekar-dt.client.nvidia.com/configuration.nix
            {
              home-manager.useGlobalPkgs = true;
              home-manager.extraSpecialArgs = {
                moduleContext = "home-manager";
                inputs = inputs;
              };
              home-manager.users."gjuvekar" = {
                imports = commonModuleImports ++ [
                  ./homes/hosts/gjuvekar-dt.client.nvidia.com/gjuvekar/home.nix
                ];
              };
            }
            inputs.home-manager.nixosModules.home-manager
          ];
        };
        "rpi.sc.gjuvekar.com" = {
          nixpkgsPatcher.inputs = inputs;
          system = "aarch64-linux";
          specialArgs = {
            inherit inputs;
            moduleContext = "nixos-system";
          };
          modules = commonModuleImports ++ [
            inputs.agenix.nixosModules.default
            inputs.agenix-rekey.nixosModules.default
            inputs.disko.nixosModules.default
            ./hosts/rpi.sc.gjuvekar.com/configuration.nix
          ];
        };
        "lt1.roam.gjuvekar.com" = {
          nixpkgsPatcher.inputs = inputs;
          system = inputs.flake-utils.lib.system.x86_64-linux;
          specialArgs = {
            inputs = inputs;
            moduleContext = "nixos-system";
          };
          modules = commonModuleImports ++ [
            inputs.agenix.nixosModules.default
            inputs.agenix-rekey.nixosModules.default
            ./hosts/lt1.roam.gjuvekar.com/configuration.nix
          ];
        };
        "dt.sc.gjuvekar.com" = {
          nixpkgsPatcher.inputs = inputs;
          system = inputs.flake-utils.lib.system.x86_64-linux;
          specialArgs = {
            inputs = inputs;
            moduleContext = "nixos-system";
          };
          modules = commonModuleImports ++ [
            inputs.agenix.nixosModules.default
            inputs.agenix-rekey.nixosModules.default
            ./hosts/dt.sc.gjuvekar.com/configuration.nix
            inputs.home-manager.nixosModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.extraSpecialArgs = {
                moduleContext = "home-manager";
                inputs = inputs;
              };
              home-manager.users."gaurav" = {
                imports = commonModuleImports ++ [
                  ./homes/hosts/dt.sc.gjuvekar.com/gaurav/home.nix
                ];
              };
            }
          ];
        };
        "lt2.roam.gjuvekar.com" = {
          nixpkgsPatcher.inputs = inputs;
          system = inputs.flake-utils.lib.system.x86_64-linux;
          specialArgs = {
            inputs = inputs;
            moduleContext = "nixos-system";
          };
          modules = commonModuleImports ++ [
            inputs.agenix.nixosModules.default
            inputs.agenix-rekey.nixosModules.default
            inputs.disko.nixosModules.default
            ./hosts/lt2.roam.gjuvekar.com/configuration.nix
            inputs.home-manager.nixosModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.extraSpecialArgs = {
                moduleContext = "home-manager";
                inputs = inputs;
              };
              home-manager.users."gaurav" = {
                imports = commonModuleImports ++ [
                  ./homes/hosts/lt2.roam.gjuvekar.com/gaurav/home.nix
                ];
              };
            }
          ];
        };
        live = {
          nixpkgsPatcher.inputs = inputs;
          system = inputs.flake-utils.lib.system.x86_64-linux;
          specialArgs = {
            inputs = inputs;
            moduleContext = "nixos-system";
          };
          modules = commonModuleImports ++ [
            inputs.agenix.nixosModules.default
            inputs.agenix-rekey.nixosModules.default
            (inputs.nixpkgs + "/nixos/modules/installer/cd-dvd/installation-cd-graphical-calamares-gnome.nix")
            ./hosts/live/configuration.nix
          ];
        };
      };
      nixosConfigurations = builtins.mapAttrs (
        _: args: inputs.nixpkgs-patcher.lib.nixosSystem args
      ) self.nixosConfigurationArgs;

      # Reading remote host metadata must not build patches for another architecture.
      nixosHostInfo = map (
        args:
        (inputs.nixpkgs.lib.nixosSystem (builtins.removeAttrs args [ "nixpkgsPatcher" ])).config.hostinfo
      ) (builtins.attrValues self.nixosConfigurationArgs);
    }
    // inputs.flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import inputs.nixpkgs {
          inherit system;
          overlays = [
            inputs.agenix-rekey.overlays.default
          ];
        };
      in
      {
        packages = pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux (
          pkgs.lib.concatMapAttrs (_: agent: {
            "${agent.bin}-jailed" = agent.makeJailed { inherit pkgs; };
            "${agent.bin}-restricted" = agent.makeRestricted { inherit pkgs; };
          }) self.lib.agents
        );

        devShells.deploy = import ./deploy/shell.nix { inherit pkgs; };
        devShells.yubikey-provision = import ./scripts/yubikey-provision/shell.nix { inherit pkgs; };

        formatter = pkgs.writeShellApplication {
          name = "treefmt-repo";
          runtimeInputs = [
            pkgs.alejandra
            pkgs.nixfmt
            pkgs.treefmt
          ];
          text = "treefmt";
        };
      }
    )
    // (
      let
        system = "x86_64-linux";
        pkgs = import inputs.nixpkgs {
          system = system;
          config = {
            allowUnfreePredicate = (
              pkgname:
              builtins.elem (inputs.nixpkgs.lib.getName pkgname) [
              ]
            );
          };
        };
        extraSpecialArgs = {
          inputs = inputs;
        };
      in
      {
        homeConfigurations."gaurav@dt.sc.gjuvekar.com" = inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          inherit extraSpecialArgs;
          modules = [
            ./homes/hosts/dt.sc.gjuvekar.com/gaurav/home.nix
          ];
        };
        homeConfigurations."gaurav@lt1.roam.gjuvekar.com" =
          inputs.home-manager.lib.homeManagerConfiguration
            {
              inherit pkgs;
              inherit extraSpecialArgs;
              modules = [
                ./homes/hosts/lt1.roam.gjuvekar.com/gaurav/home.nix
              ];
            };
      }
    );
}
