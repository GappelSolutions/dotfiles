{ pkgs, ... }:

let
  muteLed = "/sys/class/leds/platform::mute";
  # The kernel's audio-mute trigger only follows the built-in card's ALSA Master, so the LED stays
  # dark while a Bluetooth/HDMI sink is muted. Drive it from the default sink's mute state instead.
  mute-led-sync = pkgs.writeShellApplication {
    name = "mute-led-sync";
    runtimeInputs = [ pkgs.pulseaudio ];
    text = ''
      export LC_ALL=C
      update() {
        if [ "$(pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null)" = "Mute: yes" ]; then
          echo 1 > "${muteLed}/brightness"
        else
          echo 0 > "${muteLed}/brightness"
        fi
      }
      update
      # "on sink": mute toggled; "on server": default sink changed.
      pactl subscribe | while read -r event; do
        case "$event" in *"on sink #"* | *"on server"*) update ;; esac
      done
    '';
  };
in
{
  hardware.enableRedistributableFirmware = true;
  hardware.trackpoint.enable = true;
  services.hardware.bolt.enable = true;
  hardware.i2c.enable = true;

  services.libinput = {
    enable = true;
    mouse.middleEmulation = true;
    touchpad = {
      tapping = true;
      naturalScrolling = true;
      disableWhileTyping = true;
      middleEmulation = true;
    };
  };

  services.udev.extraRules = ''
    SUBSYSTEM=="leds", KERNEL=="platform::mute", ATTR{trigger}="none", RUN+="${pkgs.coreutils}/bin/chgrp audio /sys%p/brightness", RUN+="${pkgs.coreutils}/bin/chmod g+w /sys%p/brightness"
  '';

  systemd.user.services.mute-led-sync = {
    description = "Mirror the default sink's mute state on the ThinkPad mute LED";
    after = [ "pipewire-pulse.service" ];
    wants = [ "pipewire-pulse.service" ];
    wantedBy = [ "default.target" ];
    unitConfig.ConditionPathExists = muteLed;
    serviceConfig = {
      ExecStart = "${mute-led-sync}/bin/mute-led-sync";
      Restart = "always";
      RestartSec = 2;
    };
  };

  environment.systemPackages = with pkgs; [
    ddcutil
    lm_sensors
    libinput
  ];
}
