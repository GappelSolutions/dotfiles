{ enableCaelestia ? true, lib, pkgs, ... }:

{
  imports = [
    ../../../modules/shared/home-cli.nix
    ../../../modules/shared/home-dotfiles.nix
    ../../../modules/shared/home-t3-config.nix
    ../../../modules/desktop/home-hyprland.nix
    ../../../modules/desktop/home-librewolf.nix
    ../../../modules/desktop/home-owncloud.nix
    ../../../modules/desktop/home-shortcuts.nix
    ../../../modules/desktop/home-windows-vm.nix
  ] ++ lib.optionals enableCaelestia [
    ../../../modules/desktop/home-caelestia.nix
  ];

  home.username = "cgpp";
  home.homeDirectory = "/home/cgpp";

  # T3 Code desktop app (AppImage, nix/pkgs/t3code). Only this user, not wife.
  home.packages = [ (pkgs.callPackage ../../../pkgs/t3code/package.nix { }) ];

  xdg.configFile."ghostty".source =
    ../../../../ghostty/.config/ghostty;

  # gnome-keyring runs on this host (modules/desktop/hyprland.nix).
  programs.git.settings.credential.credentialStore = "secretservice";

  # Only this host has a lite variant. Plain `rb` (shared) picks the
  # nixosConfigurations attr matching the hostname.
  programs.zsh.shellAliases.rbl =
    "sudo nixos-rebuild switch --flake ~/dev/misc/dotfiles/nix#cgpp-t14-nix-lite";
  programs.bash.shellAliases.rbl =
    "sudo nixos-rebuild switch --flake ~/dev/misc/dotfiles/nix#cgpp-t14-nix-lite";
}
