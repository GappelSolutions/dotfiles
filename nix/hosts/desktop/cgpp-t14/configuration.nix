{ inputs, pkgs, ... }:

let
  sshKeys = import ../../../modules/shared/ssh-keys.nix;
in
{
  imports = [
    ./hardware-configuration.nix
    ../../../modules/desktop/base.nix
    ../../../modules/desktop/boot.nix
    ../../../modules/desktop/networking.nix
    ../../../modules/desktop/hyprland.nix
    ../../../modules/desktop/audio.nix
    ../../../modules/desktop/bluetooth.nix
    ../../../modules/desktop/printing.nix
    ../../../modules/desktop/power.nix
    ../../../modules/desktop/tablet.nix
    ../../../modules/desktop/hardware-lenovo.nix
    ../../../modules/desktop/windows-vm.nix
  ];

  networking.hostName = "cgpp-t14-nix";

  # Compressed swap in RAM. Without any swap, a memory spike (e.g. the Sunlit modpack, ~9.6 GB
  # on its own) makes the kernel OOM killer take out the biggest process instead of paging.
  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  # Lets cgpp manage `tailscale serve` without sudo (T3 Code is served on the tailnet over HTTPS).
  services.tailscale.extraSetFlags = [ "--operator=cgpp" ];

  users.users.cgpp = {
    isNormalUser = true;
    initialPassword = "ASDQWEasdqweASDQWE123";
    extraGroups = [
      "wheel"
      "networkmanager"
      "audio"
      "video"
      "input"
      "lp"
      "scanner"
      "i2c"
      "dialout"
    ];
    shell = pkgs.zsh;
    openssh.authorizedKeys.keys = sshKeys.cgpp ++ [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHflEu2znFC9TVaJ4dfVGzNZF0k/qmFWgJMYaIVCBe3r cgpp@wsl-box"
    ];
  };

  users.users.wife = {
    isNormalUser = true;
    description = "Wife";
    initialPassword = "ASDQWEasdqweASDQWE123";
    extraGroups = [
      "networkmanager"
      "audio"
      "video"
      "input"
      "lp"
      "scanner"
      # windows-rdp waits for the VM's journald logs (modules/desktop/home-windows-vm.nix).
      "systemd-journal"
    ];
    shell = pkgs.zsh;
  };

  security.sudo.wheelNeedsPassword = false;
  programs.zsh.enable = true;

  services.xserver.xkb = {
    layout = "de,us";
    options = "grp:alts_toggle";
  };

  console.keyMap = "de";

  environment.systemPackages = (with pkgs; [
    git
    gh
    codex
    curl
    wget
    vim
    neovim
    pciutils
    usbutils
  ]);

  nixpkgs.config.allowUnfree = true;
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  system.stateVersion = "25.11";
}
