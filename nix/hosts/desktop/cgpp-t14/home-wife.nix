{ enableCaelestia ? true, lib, pkgs, ... }:

{
  imports = [
    ../../../modules/shared/home-cli.nix
    ../../../modules/shared/home-dotfiles.nix
    ../../../modules/desktop/home-hyprland.nix
    ../../../modules/desktop/home-owncloud.nix
    ../../../modules/desktop/home-shortcuts.nix
    ../../../modules/desktop/home-windows-vm.nix
  ] ++ lib.optionals enableCaelestia [
    ../../../modules/desktop/home-caelestia.nix
  ];

  home.username = "wife";
  home.homeDirectory = "/home/wife";

  # Plain LibreWolf; the configured one (Sidebery workspaces etc.) is cgpp's only.
  home.packages = [ pkgs.librewolf ];

  xdg.configFile."ghostty".source =
    ../../../../ghostty/.config/ghostty;

  # gnome-keyring runs on this host (modules/desktop/hyprland.nix).
  programs.git.settings.credential.credentialStore = "secretservice";
}
