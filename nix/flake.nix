{
  description = "cgpp's nix-darwin + home-manager configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # Only the .NET SDKs (home-packages.nix): it moves ahead of nixpkgs, which stays on a
    # revision the vis patches (home-vis.nix) still build against. Drop it once nixpkgs catches up.
    nixpkgs-dotnet.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  nixos-wsl.url = "github:nix-community/NixOS-WSL"; nixos-wsl.inputs.nixpkgs.follows = "nixpkgs";

    nix-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    caelestia-shell = {
      url = "github:caelestia-dots/shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser = {
      url = "github:youwen5/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    lazyops = {
      url = "github:GappelSolutions/lazyops";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    claude-code-nix = {
      url = "github:sadjow/claude-code-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Linux Rex client for `rex -S` from WSL (hosts/wsl/rex.nix). Preview: the Windows app's channel.
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/preview.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs@{ self, nixpkgs, nix-darwin, home-manager, agenix, disko, ... }:
    let
      darwinSystem = "aarch64-darwin";
      linuxSystem = "x86_64-linux";
      hostname = "Christians-MacBook-Pro";
      codexOverlay = final: _prev: {
        codex = final.callPackage ./pkgs/codex/package.nix { };
      };

      opencodeOverlay = final: _prev: {
        opencode = final.callPackage ./pkgs/opencode/package.nix { };
      };

      # GdmUi's CI pins bun (src/GdmUi/infrastructure/azure-pipelines.yml bunVersion), and bun
      # versions hoist bun.lock differently; nixpkgs lags behind, so match CI here.
      bunOverlay = final: prev: {
        bun = prev.bun.overrideAttrs (_old: rec {
          version = "1.4.5";
          src = final.fetchurl {
            url = "https://github.com/oven-sh/bun/releases/download/bun-v${version}/bun-${
              { x86_64-linux = "linux-x64"; aarch64-darwin = "darwin-aarch64"; }.${final.stdenv.hostPlatform.system}
            }.zip";
            hash = {
              x86_64-linux = "sha256-lFWbO1KJlaSUUvnyQEzsdPLv19BuCgAKjNIUsCw2Zus=";
              aarch64-darwin = "sha256-tda8LhPK8U5XyJZh6J79Bz/xYWW0G/5DiCYWQQYJzRA=";
            }.${final.stdenv.hostPlatform.system};
          };
        });
      };

      darwinPkgs = import nixpkgs {
        system = darwinSystem;
        config.allowUnfree = true;
        overlays = [ codexOverlay opencodeOverlay bunOverlay inputs.claude-code-nix.overlays.default ];
      };

      linuxPkgs = import nixpkgs {
        system = linuxSystem;
        config.allowUnfree = true;
        overlays = [ codexOverlay opencodeOverlay bunOverlay inputs.claude-code-nix.overlays.default ];
      };

      mkLinuxScript = name: path: linuxPkgs.writeShellApplication {
        inherit name;
        runtimeInputs = with linuxPkgs; [
          bash
          coreutils
          docker
          findutils
          freerdp
          gawk
          gnugrep
          gnused
          gum
          jq
          nix
          rsync
          util-linux
          xdg-utils
        ];
        text = builtins.readFile path;
      };

      cgppWindows = mkLinuxScript "cgpp-windows" ./scripts/cgpp-windows;
      cgppInstall = mkLinuxScript "cgpp-install" ./scripts/cgpp-install;

      desktopSystem = { enableCaelestia ? true }:
        nixpkgs.lib.nixosSystem {
          system = linuxSystem;
          specialArgs = { inherit inputs; };
          modules = [
            { nixpkgs.overlays = [ codexOverlay opencodeOverlay bunOverlay inputs.claude-code-nix.overlays.default ]; }
            ./hosts/desktop/cgpp-t14/configuration.nix
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "hm-backup";
                extraSpecialArgs = { inherit inputs enableCaelestia; };
                sharedModules = nixpkgs.lib.optionals enableCaelestia [
                  inputs.caelestia-shell.homeManagerModules.default
                ];
                users = {
                  cgpp = import ./hosts/desktop/cgpp-t14/home.nix;
                  wife = import ./hosts/desktop/cgpp-t14/home-wife.nix;
                };
              };
            }
          ];
        };

      desktopRecoverySystem = { enableCaelestia ? true }:
        nixpkgs.lib.nixosSystem {
          system = linuxSystem;
          specialArgs = { inherit inputs; };
          modules = [
            { nixpkgs.overlays = [ codexOverlay opencodeOverlay bunOverlay inputs.claude-code-nix.overlays.default ]; }
            disko.nixosModules.disko
            ./disko/cgpp-t14.nix
            ./hosts/desktop/cgpp-t14/recovery-configuration.nix
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "hm-backup";
                extraSpecialArgs = { inherit inputs enableCaelestia; };
                sharedModules = nixpkgs.lib.optionals enableCaelestia [
                  inputs.caelestia-shell.homeManagerModules.default
                ];
                users = {
                  cgpp = import ./hosts/desktop/cgpp-t14/home.nix;
                  wife = import ./hosts/desktop/cgpp-t14/home-wife.nix;
                };
              };
            }
          ];
        };
    in
    {
      packages.${linuxSystem} = {
        cgpp-windows = cgppWindows;
        cgpp-install = cgppInstall;
        default = cgppInstall;
      };

      apps.${linuxSystem} = {
        cgpp-windows = {
          type = "app";
          program = "${cgppWindows}/bin/cgpp-windows";
        };
        cgpp-install = {
          type = "app";
          program = "${cgppInstall}/bin/cgpp-install";
        };
      };

      darwinConfigurations.${hostname} = nix-darwin.lib.darwinSystem {
        system = darwinSystem;
        specialArgs = { inherit inputs; };
        modules = [
          { nixpkgs.overlays = [ codexOverlay opencodeOverlay bunOverlay inputs.claude-code-nix.overlays.default ]; }
          ./hosts/macbook/darwin.nix
          agenix.darwinModules.default
          home-manager.darwinModules.home-manager
          {
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              backupFileExtension = "hm-backup";
              extraSpecialArgs = { inherit inputs; };
              users.cgpp = import ./hosts/macbook/home.nix;
            };
          }
        ];
      };

      nixosConfigurations.dev = nixpkgs.lib.nixosSystem {
        system = linuxSystem;
        specialArgs = { inherit inputs; };
        modules = [
          { nixpkgs.overlays = [ codexOverlay opencodeOverlay bunOverlay inputs.claude-code-nix.overlays.default ]; }
          ./hosts/dev/configuration.nix
          home-manager.nixosModules.home-manager
          {
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              backupFileExtension = "hm-backup";
              extraSpecialArgs = { inherit inputs; };
              users.cgpp = import ./hosts/dev/home.nix;
            };
          }
        ];
      };

      # T3 Code servers outside this flake (the home compute VM, the work agents VM)
      homeConfigurations.headless = home-manager.lib.homeManagerConfiguration {
        pkgs = linuxPkgs;
        extraSpecialArgs = { inherit inputs; };
        modules = [ ./hosts/headless/home.nix ];
      };

      nixosConfigurations.cgpp-t14-nix = desktopSystem { };
      nixosConfigurations.cgpp-t14-nix-lite =
        desktopSystem { enableCaelestia = false; };
      nixosConfigurations.cgpp-t14-recovery = desktopRecoverySystem { };
      nixosConfigurations.cgpp-recovery-iso = nixpkgs.lib.nixosSystem {
        system = linuxSystem;
        specialArgs = { inherit inputs; };
        modules = [
          "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-graphical-calamares-gnome.nix"
          ({ pkgs, ... }: {
            environment.systemPackages = [
              cgppInstall
              cgppWindows
              disko.packages.${linuxSystem}.disko
              pkgs.docker
              pkgs.git
              pkgs.gum
              pkgs.rsync
            ];
            environment.etc."cgpp-recovery".source = ./.;
            image.fileName = "cgpp-recovery.iso";
            nix.settings.experimental-features = [ "nix-command" "flakes" ];
            services.openssh.enable = true;
            users.users.nixos.extraGroups = [ "wheel" "docker" "kvm" "dialout" ];
          })
        ];
      };

      # Convenience alias for rebuild
      # Usage: nix run .#rb
      apps.${darwinSystem}.rb = {
        type = "app";
        program = toString (darwinPkgs.writeShellScript "rb" ''
          darwin-rebuild switch --flake ${self}#${hostname}
        '');
        meta.description = "Rebuild the Darwin host";
      };

      nixosConfigurations.wsl = nixpkgs.lib.nixosSystem {
        system = linuxSystem;
        specialArgs = { inherit inputs; };
        modules = [
          { nixpkgs.overlays = [ codexOverlay opencodeOverlay bunOverlay inputs.claude-code-nix.overlays.default ]; }
          inputs.nixos-wsl.nixosModules.default
          agenix.nixosModules.default
          ./hosts/wsl/configuration.nix
          ./modules/nixos/secrets.nix
          home-manager.nixosModules.home-manager
          {
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              backupFileExtension = "hm-backup";
              extraSpecialArgs = { inherit inputs; };
              users.cgpp = import ./hosts/wsl/home.nix;
            };
          }
        ];
      };
    };
}
