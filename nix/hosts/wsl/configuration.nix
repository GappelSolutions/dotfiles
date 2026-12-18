{ pkgs, ... }:

{
  imports = [
    ../../modules/nixos/server-base.nix
    ../../modules/nixos/wsl.nix
  ];

  environment.systemPackages = [ pkgs.secretspec pkgs.devenv ];

  # Client key `laptop` of the company llm-proxy (llm-proxy.nix)
  age.secrets.ensor-llm-proxy-key = {
    file = ../../secrets/ensor-llm-proxy-key.age;
    path = "/home/cgpp/.secrets/ensor/llm-proxy-key";
    owner = "cgpp";
    mode = "600";
  };

  # Backstop for memory outside the agents' slice (home.nix): kill the largest
  # process early instead of letting the VM swap-thrash for an hour (load 147
  # on 2026-12-16). T3 itself is never picked: it would take every session down.
  services.earlyoom = {
    enable = true;
    freeMemThreshold = 5;
    freeSwapThreshold = 10;
    extraArgs = [ "--avoid" "^(t3|t3-resource-mon|systemd|init)$" ];
  };

  # Acts only on units that ask for it: the agents' slice (home.nix). No
  # default slices, so nothing outside it is ever picked.
  systemd.oomd.enable = true;

  # T3 Code's preview browser: its own chrome-headless-shell (~/.t3/tools), run through nix-ld
  programs.nix-ld.libraries = with pkgs; [
    glib nspr nss atk at-spi2-atk at-spi2-core dbus expat libgbm libxkbcommon systemd alsa-lib
    xorg.libX11 xorg.libXcomposite xorg.libXdamage xorg.libXext xorg.libXfixes xorg.libXrandr
    xorg.libxcb
  ];

  # devenv: avoids rebuilding its closure from source. 172.25.65.28: the work CI's cache, VPN-only;
  # connect-timeout and fallback make it cost seconds when the VPN is down.
  nix.settings = {
    extra-substituters = [ "https://devenv.cachix.org" "http://172.25.65.28:5000" ];
    extra-trusted-public-keys = [
      "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
      "vm-runners-1:g/PbJBF0cAb7l8otNzMtaHsfl9o3U9KiGhDJgQL0zGc="
    ];
    connect-timeout = 5;
    fallback = true;
  };

  networking.hostName = "wsl";

  wsl.enable = true;
  wsl.defaultUser = "cgpp";
  # boot.binfmt.emulatedSystems (aarch64 cross-build, in wsl.nix) makes
  # systemd-binfmt own the binfmt_misc table, stomping Windows' own
  # WSLInterop registration. Re-register it ourselves or .exe calls break.
  wsl.interop.register = true;

  # Windows network drive Y: at /mnt/y. WSL only automounts local drives, so
  # mount it through drvfs (/sbin/mount.drvfs is WSL's /init). "Y:" follows
  # the Windows mapping (net use) and keeps the share's hostname out of this
  # public repo. Automount: mounted on first access, so boot never waits on
  # the share and off-VPN only that access fails; idle-timeout drops it again.
  fileSystems."/mnt/y" = {
    device = "Y:";
    fsType = "drvfs";
    options = [
      "uid=1000" "gid=100"
      "nofail"
      "x-systemd.automount"
      "x-systemd.idle-timeout=10min"
      "x-systemd.mount-timeout=15s"
    ];
  };
  # Off-VPN, a file manager probing /mnt/y fails the mount several times a
  # second; the default start limit then fails the automount for good and
  # /mnt/y stays an empty dir after reconnecting. No limit: every access retries.
  systemd.units."mnt-y.mount" = {
    overrideStrategy = "asDropin";
    text = ''
      [Unit]
      StartLimitIntervalSec=0
    '';
  };

  system.autoUpgrade = {
    enable = true;
    flake = "github:GappelSolutions/dotfiles?dir=nix#wsl";
    flags = [ "--update-input" "nixpkgs" ];
    dates = "weekly";
    randomizedDelaySec = "45min";
  };

  system.stateVersion = "24.05";
}
