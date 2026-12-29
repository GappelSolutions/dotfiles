{ config, enableCaelestia ? true, lib, pkgs, ... }:

let
  # hypridle only sees keyboard/mouse input (via Hyprland), so playing on a controller lets the
  # screensaver start. This watches every gamepad (logind gives the seat user access to joystick
  # evdev nodes) and holds a logind idle inhibitor, which hypridle honours, until HOLD seconds
  # after the last real input. Stick noise inside the dead zone is not input.
  gamepadIdleInhibit = pkgs.writers.writePython3Bin "gamepad-idle-inhibit" {
    libraries = [ pkgs.python3Packages.evdev ];
    flakeIgnore = [ "E501" ]; # interpolated store paths
  } ''
    import selectors
    import subprocess
    import time

    import evdev
    from evdev import ecodes

    HOLD = 60
    RESCAN = 3
    DEADZONE = 0.25
    STICKS = {ecodes.ABS_X, ecodes.ABS_Y, ecodes.ABS_RX, ecodes.ABS_RY}
    TRIGGERS = {ecodes.ABS_Z, ecodes.ABS_RZ}
    HATS = {ecodes.ABS_HAT0X, ecodes.ABS_HAT0Y}
    INHIBIT = [
        "${pkgs.systemd}/bin/systemd-inhibit", "--what=idle",
        "--who=gamepad-idle-inhibit", "--why=Controller in use",
        "--mode=block", "${pkgs.coreutils}/bin/sleep", "infinity",
    ]

    sel = selectors.DefaultSelector()
    devices = {}
    last_input = 0.0
    inhibitor = None


    def is_gamepad(dev):
        return ecodes.BTN_SOUTH in dev.capabilities().get(ecodes.EV_KEY, [])


    def rescan():
        for path in evdev.list_devices():
            if path in devices:
                continue
            try:
                dev = evdev.InputDevice(path)
            except OSError:
                continue
            if not is_gamepad(dev):
                dev.close()
                continue
            absinfo = dict(dev.capabilities().get(ecodes.EV_ABS, []))
            devices[path] = (dev, absinfo)
            sel.register(dev, selectors.EVENT_READ, path)
            print(f"watching {path}: {dev.name}", flush=True)


    def drop(path):
        dev, _ = devices.pop(path)
        sel.unregister(dev)
        try:
            dev.close()
        except OSError:
            pass
        print(f"lost {path}", flush=True)


    def is_input(event, absinfo):
        if event.type == ecodes.EV_KEY:
            return event.value == 1
        if event.type != ecodes.EV_ABS:
            return False
        if event.code in HATS:
            return event.value != 0
        info = absinfo.get(event.code)
        if info is None:
            return False
        span = info.max - info.min
        if span <= 0:
            return False
        if event.code in STICKS:
            centre = (info.max + info.min) / 2
            return abs(event.value - centre) > DEADZONE * span / 2
        if event.code in TRIGGERS:
            return event.value - info.min > DEADZONE * span
        return False


    next_scan = 0.0
    while True:
        now = time.monotonic()
        if now >= next_scan:
            rescan()
            next_scan = now + RESCAN
        for key, _ in sel.select(timeout=1):
            path = key.data
            dev, absinfo = devices[path]
            try:
                events = list(dev.read())
            except BlockingIOError:
                continue
            except OSError:
                drop(path)
                continue
            if any(is_input(e, absinfo) for e in events):
                last_input = time.monotonic()
        now = time.monotonic()
        active = now - last_input < HOLD
        if active and inhibitor is None:
            inhibitor = subprocess.Popen(INHIBIT)
            print("controller active: idle inhibited", flush=True)
        elif not active and inhibitor is not None:
            inhibitor.terminate()
            inhibitor.wait()
            inhibitor = None
            print("controller idle: inhibitor released", flush=True)
  '';

  cursorName = "catppuccin-mocha-sky-cursors";
  cursorSize = 24;
  desktopIconOverrides = pkgs.runCommand "desktop-icon-overrides" { } ''
    install -D -m 0644 \
      ${pkgs.networkmanagerapplet}/share/icons/hicolor/scalable/apps/nm-device-wired.svg \
      $out/share/icons/hicolor/scalable/apps/preferences-system-network.svg

    install -D -m 0644 \
      ${pkgs.yazi}/share/pixmaps/yazi.png \
      $out/share/icons/hicolor/256x256/apps/yazi.png
  '';
  recordScreenIconSvg = pkgs.writeText "cgpp-record-screen.svg" ''
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
      <rect width="50" height="34" x="7" y="13" fill="#1e2132" rx="7"/>
      <path fill="none" stroke="#c6c8d1" stroke-width="4" d="M13 19h38v22H13z"/>
      <circle cx="25" cy="30" r="7" fill="#e27878"/>
      <path fill="#84a0c6" d="m33 25 13-7v24l-13-7z"/>
      <path fill="none" stroke="#c6c8d1" stroke-linecap="round" stroke-width="5" d="M24 55h16"/>
      <path fill="none" stroke="#c6c8d1" stroke-linecap="round" stroke-width="4" d="M32 47v8"/>
    </svg>
  '';
in
{
  home.packages = with pkgs; [
    desktopIconOverrides
    ghostty
    catppuccin-cursors.mochaSky
    cliphist
    flameshot
    hyprpicker
    hyprsunset
    libreoffice-fresh
    localsend
    networkmanagerapplet
    obsidian
    thunderbird
    pavucontrol
    spotify
    terminaltexteffects
    wf-recorder
    wl-clipboard
    wtype
    xdg-desktop-portal-gtk
    xdg-desktop-portal-termfilechooser
  ];

  wayland.windowManager.hyprland = {
    enable = true;
    configType = "lua";
    systemd.enable = true;
    # Plain Lua (Hyprland's own config API); home-manager appends it after its systemd
    # start/stop hooks. `hyprctl dispatch` takes hl.dsp.* Lua here and `hyprctl keyword`
    # is gone (use `hyprctl eval`), see the screensaver scripts below.
    extraConfig = ''
      local mod = "SUPER"
      local caelestia = ${lib.boolToString enableCaelestia}

      local function key(mods, k)
        return (mods ~= "" and mods .. " + " or "") .. k
      end

      hl.env("XCURSOR_THEME", "${cursorName}")
      hl.env("XCURSOR_SIZE", "${toString cursorSize}")
      hl.env("HYPRCURSOR_THEME", "${cursorName}")
      hl.env("HYPRCURSOR_SIZE", "${toString cursorSize}")

      hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.0 })
      -- USB-C leaves two DisplayPort lanes next to USB 3, so the EIZO's preferred 4K mode is 30 Hz.
      hl.monitor({ output = "desc:Eizo Nanao Corporation EV2740X", mode = "2560x1440@59.95", position = "auto", scale = 1.0 })
      -- Lid closed: external monitor only. logind ignores the lid while docked.
      hl.bind("switch:on:Lid Switch", function() hl.monitor({ output = "eDP-1", disabled = true }) end, { locked = true })
      hl.bind("switch:off:Lid Switch", function() hl.monitor({ output = "eDP-1", disabled = false, mode = "preferred", position = "auto", scale = 1.0 }) end, { locked = true })

      hl.config({
        input = {
          kb_layout = "de,us",
          kb_options = "compose:caps",
          repeat_rate = 40,
          repeat_delay = 200,
          follow_mouse = 1,
          numlock_by_default = true,
          sensitivity = 0.0,
          touchpad = {
            natural_scroll = true,
            tap_to_click = true,
            scroll_factor = 0.4,
          },
        },
        general = {
          gaps_in = 3,
          gaps_out = 6,
          border_size = 1,
        },
        decoration = {
          rounding = 8,
        },
        animations = {
          enabled = true,
        },
      })

      hl.window_rule({
        name = "screensaver",
        match = { class = "org.omarchy.screensaver" },
        fullscreen = true,
        float = true,
        animation = "slide",
      })
      hl.window_rule({
        name = "yazi-file-picker",
        match = { title = "YaziFilePicker" },
        float = true,
      })
      hl.window_rule({
        name = "ueberzugpp",
        match = { class = "^(ueberzugpp_.*)$" },
        float = true,
        no_focus = true,
        no_initial_focus = true,
        no_anim = true,
      })

      hl.curve("snappy", { type = "bezier", points = { { 0.15, 0.85 }, { 0.25, 1.0 } } })
      hl.curve("quickExit", { type = "bezier", points = { { 0.30, 0.00 }, { 0.60, 1.00 } } })

      hl.animation({ leaf = "global", enabled = true, speed = 4.5, bezier = "snappy" })
      hl.animation({ leaf = "windows", enabled = true, speed = 4, bezier = "snappy", style = "popin 88%" })
      hl.animation({ leaf = "windowsOut", enabled = true, speed = 2.5, bezier = "quickExit", style = "popin 92%" })
      hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.5, bezier = "snappy" })
      hl.animation({ leaf = "fade", enabled = true, speed = 3, bezier = "quickExit" })
      hl.animation({ leaf = "fadeOut", enabled = true, speed = 2, bezier = "quickExit" })
      hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 2, bezier = "quickExit" })
      hl.animation({ leaf = "workspaces", enabled = true, speed = 4.5, bezier = "snappy" })
      hl.animation({ leaf = "workspacesOut", enabled = true, speed = 3, bezier = "snappy" })
      hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 3, bezier = "snappy" })

      hl.on("hyprland.start", function()
        hl.exec_cmd("hyprctl setcursor ${cursorName} ${toString cursorSize}")
        hl.exec_cmd("wl-paste --type text --watch cliphist store")
        hl.exec_cmd("wl-paste --type image --watch cliphist store")
        hl.exec_cmd("${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1")
        hl.exec_cmd("nm-applet --indicator")
        hl.exec_cmd("swaync")
        if caelestia then
          hl.exec_cmd("systemctl --user start caelestia.service")
        end
      end)

      local function exec(mods, k, cmd, opts)
        hl.bind(key(mods, k), hl.dsp.exec_cmd(cmd), opts)
      end

      exec(mod, "RETURN", "ghostty")
      exec(mod, "T", "ghostty")
      exec(mod .. " + CTRL", "K", "hyprctl switchxkblayout all next")
      exec(mod .. " + CTRL", "code:45", "hyprctl switchxkblayout all next")
      exec(mod, "M", "~/.local/bin/wife-help")
      exec(mod, "S", "env GTK_USE_PORTAL=1 librewolf")
      exec(mod, "E", "ghostty -e yazi")
      exec(mod, "N", "pgrep -x hyprsunset && pkill -x hyprsunset || hyprsunset -t 4000")
      exec(mod, "B", "systemctl suspend")
      exec(mod, "O", "obsidian")
      exec(mod, "P", "xdg-open https://www.perplexity.ai/")
      exec(mod, "A", "xdg-open https://t3.chat/")
      exec(mod, "V", "caelestia clipboard")
      if caelestia then
        exec(mod, "SPACE", "caelestia shell drawers toggle launcher")
        exec(mod, "ESCAPE", "caelestia shell drawers toggle session")
      end

      hl.bind(key(mod, "Q"), hl.dsp.window.close())
      hl.bind(key(mod, "F"), hl.dsp.window.fullscreen({ mode = "fullscreen" }))
      hl.bind(key(mod, "W"), hl.dsp.window.float({ action = "toggle" }))
      hl.bind(key(mod, "TAB"), hl.dsp.focus({ workspace = "previous" }))

      for i = 1, 10 do
        local k = tostring(i % 10)
        hl.bind(key(mod, k), hl.dsp.focus({ workspace = i }))
        hl.bind(key(mod .. " + SHIFT", k), hl.dsp.window.move({ workspace = i }))
      end

      for k, dir in pairs({ H = "left", J = "down", K = "up", L = "right" }) do
        hl.bind(key(mod, k), hl.dsp.focus({ direction = dir }))
        hl.bind(key(mod .. " + SHIFT", k), hl.dsp.window.swap({ direction = dir }))
      end

      local function media(k, cmd, kind, opts)
        if caelestia and kind then
          cmd = cmd .. "; caelestia shell osd " .. kind
        end
        exec("", k, cmd, opts)
      end

      local held = { locked = true, repeating = true }
      media("XF86AudioRaiseVolume", "pamixer -i 5", "volume", held)
      media("XF86AudioLowerVolume", "pamixer -d 5", "volume", held)
      media("XF86MonBrightnessUp", "brightnessctl set 5%+", "brightness", held)
      media("XF86MonBrightnessDown", "brightnessctl set 5%-", "brightness", held)

      local locked = { locked = true }
      media("XF86AudioMute", "pamixer -t", nil, locked)
      media("XF86AudioPlay", "playerctl play-pause", nil, locked)
      media("XF86AudioNext", "playerctl next", nil, locked)
      media("XF86AudioPrev", "playerctl previous", nil, locked)
      media("Print", "env QT_QPA_PLATFORM=wayland flameshot gui", nil, locked)
      media("Menu", "env QT_QPA_PLATFORM=wayland flameshot gui", nil, locked)

      hl.bind(key(mod, "mouse:272"), hl.dsp.window.drag())
      hl.bind(key(mod, "mouse:273"), hl.dsp.window.resize())
    '';
  };

  home.pointerCursor = {
    name = cursorName;
    package = pkgs.catppuccin-cursors.mochaSky;
    size = cursorSize;
    gtk.enable = true;
    x11.enable = true;
  };

  home.file.".local/bin/omarchy-launch-screensaver" = {
    executable = true;
    text = ''
      #!${pkgs.bash}/bin/bash
      set -euo pipefail

      log_dir="''${XDG_STATE_HOME:-$HOME/.local/state}"
      mkdir -p "$log_dir"
      log_file="$log_dir/omarchy-screensaver.log"
      launch_file="$log_dir/omarchy-screensaver-launch"
      log() { printf '%s launcher: %s\n' "$(${pkgs.coreutils}/bin/date -Is)" "$*" >> "$log_file"; }

      log "requested"
      ${pkgs.coreutils}/bin/date +%s > "$launch_file"

      if ${pkgs.hyprland}/bin/hyprctl clients -j | ${pkgs.jq}/bin/jq -e '.[] | select(.class == "org.omarchy.screensaver")' >/dev/null; then
        log "already running"
        exit 0
      fi

      log "dispatch ghostty"
      cmd="${pkgs.ghostty}/bin/ghostty --class=org.omarchy.screensaver --window-decoration=none --fullscreen=true --cursor-style=bar -e ${config.home.homeDirectory}/.local/bin/omarchy-screensaver"
      ${pkgs.hyprland}/bin/hyprctl dispatch "hl.dsp.exec_cmd(\"$cmd\")" >> "$log_file" 2>&1
      log "dispatch returned"
    '';
  };

  home.file.".local/bin/omarchy-screensaver" = {
    executable = true;
    text = ''
      #!${pkgs.bash}/bin/bash
      set -euo pipefail

      log_dir="''${XDG_STATE_HOME:-$HOME/.local/state}"
      mkdir -p "$log_dir"
      log_file="$log_dir/omarchy-screensaver.log"
      log() { printf '%s screensaver[%s]: %s\n' "$(${pkgs.coreutils}/bin/date -Is)" "$$" "$*" >> "$log_file"; }

      screensaver_in_focus() {
        ${pkgs.hyprland}/bin/hyprctl activewindow -j | ${pkgs.jq}/bin/jq -e '.class == "org.omarchy.screensaver"' >/dev/null 2>&1
      }

      exit_screensaver() {
        log "exit"
        printf '\033[?1006l\033[?1003l'
        ${pkgs.hyprland}/bin/hyprctl eval "hl.config({ cursor = { invisible = false } })" >/dev/null 2>&1 || true
        ${pkgs.procps}/bin/pkill -P "$$" 2>/dev/null || true
        ${pkgs.procps}/bin/pkill -u "$USER" -f "[.]tte-wrapped|[t]erminaltexteffects" 2>/dev/null || true
        ${pkgs.procps}/bin/pkill -u "$USER" -f "[o]rg.omarchy.screensaver" 2>/dev/null || true
        exit 0
      }

      trap exit_screensaver SIGINT SIGTERM SIGHUP SIGQUIT
      printf '\033]11;rgb:00/00/00\007'
      # Report every mouse move and click as input (any-event tracking + SGR encoding), so the
      # `read` below sees the mouse too. hypridle's on-resume can't be relied on: it fires
      # during the launch grace and is ignored.
      printf '\033[?1003h\033[?1006h'
      ${pkgs.hyprland}/bin/hyprctl eval "hl.config({ cursor = { invisible = true } })" >/dev/null 2>&1 || true

      input_file="$XDG_RUNTIME_DIR/omarchy-screensaver.txt"
      ascii_source="${config.home.homeDirectory}/.local/share/omarchy-screensaver/nixos-ascii.txt"
      tty_name="$(tty 2>/dev/null)"
      started_at="$(${pkgs.coreutils}/bin/date +%s)"
      log "started tty=$tty_name"

      while true; do
        cols="$(${pkgs.ncurses}/bin/tput cols 2>/dev/null || printf 100)"
        rows="$(${pkgs.ncurses}/bin/tput lines 2>/dev/null || printf 30)"
        log "prepare cols=$cols rows=$rows source=$ascii_source"

        if [ ! -s "$ascii_source" ]; then
          printf 'Missing %s\n' "$ascii_source" > "$input_file"
        else
          ${pkgs.gawk}/bin/awk -v cols="$cols" -v rows="$rows" '
            {
              sub(/[[:space:]]+$/, "")
              lines[NR] = $0
              if ($0 != "") {
                match($0, /[^ ]/)
                if (RSTART > 0 && (min == "" || RSTART - 1 < min))
                  min = RSTART - 1
              }
            }
            END {
              if (min == "")
                min = 0

              for (i = 1; i <= NR; i++)
                print substr(lines[i], min + 1)
            }
          ' "$ascii_source" > "$input_file"
        fi

        ${pkgs.terminaltexteffects}/bin/tte \
          -i "$input_file" \
          --frame-rate 120 \
          --canvas-width 0 \
          --canvas-height 0 \
          --reuse-canvas \
          --anchor-canvas c \
          --anchor-text c \
          --random-effect \
          --no-eol \
          --no-restore-cursor 2>/dev/null &
        tte_pid="$!"
        log "tte started pid=$tte_pid"

        while ${pkgs.coreutils}/bin/kill -0 "$tte_pid" 2>/dev/null; do
          now="$(${pkgs.coreutils}/bin/date +%s)"
          if read -n1 -t 1; then
            log "input received"
            exit_screensaver
          fi
          if (( now - started_at > 3 )) && ! screensaver_in_focus; then
            log "lost focus"
            exit_screensaver
          fi
        done
        wait "$tte_pid" 2>/dev/null || true
        log "tte exited"
      done
    '';
  };

  home.file.".local/bin/omarchy-stop-screensaver" = {
    executable = true;
    text = ''
      #!${pkgs.bash}/bin/bash
      set -euo pipefail

      log_dir="''${XDG_STATE_HOME:-$HOME/.local/state}"
      mkdir -p "$log_dir"
      log_file="$log_dir/omarchy-screensaver.log"
      launch_file="$log_dir/omarchy-screensaver-launch"
      printf '%s stop: requested\n' "$(${pkgs.coreutils}/bin/date -Is)" >> "$log_file"

      if [ -r "$launch_file" ]; then
        launch_at="$(cat "$launch_file" 2>/dev/null || printf 0)"
        now="$(${pkgs.coreutils}/bin/date +%s)"
        if [ "$launch_at" -gt 0 ] 2>/dev/null && (( now - launch_at < 5 )); then
          printf '%s stop: ignored during launch grace\n' "$(${pkgs.coreutils}/bin/date -Is)" >> "$log_file"
          exit 0
        fi
      fi

      ${pkgs.hyprland}/bin/hyprctl eval "hl.config({ cursor = { invisible = false } })" >/dev/null 2>&1 || true
      ${pkgs.procps}/bin/pkill -u "$USER" -f "[.]tte-wrapped|[t]erminaltexteffects" 2>/dev/null || true

      pids="$(${pkgs.hyprland}/bin/hyprctl clients -j | ${pkgs.jq}/bin/jq -r '.[] | select(.class == "org.omarchy.screensaver") | .pid')"
      for pid in $pids; do
        kill "$pid" 2>/dev/null || true
      done
    '';
  };

  home.file.".local/share/omarchy-screensaver/nixos-ascii.txt".source =
    ../../assets/screensaver/nixos-ascii.txt;

  home.file.".local/bin/pick-color" = {
    executable = true;
    text = ''
      #!${pkgs.bash}/bin/bash
      set -euo pipefail

      color="$(${pkgs.hyprpicker}/bin/hyprpicker --format hex)"
      printf '%s' "$color" | ${pkgs.wl-clipboard}/bin/wl-copy
      ${pkgs.libnotify}/bin/notify-send "Color copied" "$color"
    '';
  };

  home.file.".local/bin/record-screen" = {
    executable = true;
    text = ''
      #!${pkgs.bash}/bin/bash
      set -euo pipefail

      state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}"
      video_dir="''${XDG_VIDEOS_DIR:-$HOME/Videos}/Screen Recordings"
      pid_file="$state_dir/wf-recorder.pid"
      mkdir -p "$state_dir" "$video_dir"

      if [ -r "$pid_file" ]; then
        pid="$(cat "$pid_file" 2>/dev/null || true)"
        if [ -n "$pid" ] && ${pkgs.procps}/bin/ps -p "$pid" -o comm= 2>/dev/null | ${pkgs.gnugrep}/bin/grep -q '^wf-recorder$'; then
          ${pkgs.coreutils}/bin/kill -INT "$pid" 2>/dev/null || true
          ${pkgs.coreutils}/bin/rm -f "$pid_file"
          ${pkgs.libnotify}/bin/notify-send "Screen recording stopped" "Saved in $video_dir"
          exit 0
        fi
      fi

      output="$video_dir/screen-$(${pkgs.coreutils}/bin/date +%Y-%m-%d-%H%M%S).mkv"
      ${pkgs.wf-recorder}/bin/wf-recorder -f "$output" >/dev/null 2>&1 &
      printf '%s\n' "$!" > "$pid_file"
      ${pkgs.libnotify}/bin/notify-send "Screen recording started" "$output"
    '';
  };

  xdg.dataFile."xdg-desktop-portal/hyprland-portals.conf".text = ''
    [preferred]
    default=hyprland;gtk
    org.freedesktop.impl.portal.FileChooser=termfilechooser
  '';

  xdg.configFile."hypr/hypridle.conf".text = ''
    general {
      ignore_dbus_inhibit = false
      ignore_systemd_inhibit = false
    }

    listener {
      timeout = 120
      on-timeout = ${config.home.homeDirectory}/.local/bin/omarchy-launch-screensaver
      on-resume = ${config.home.homeDirectory}/.local/bin/omarchy-stop-screensaver
    }
  '';

  systemd.user.services.hypridle = {
    Unit = {
      Description = "Hyprland idle screensaver";
      Documentation = "https://wiki.hyprland.org/Hypr-Ecosystem/hypridle";
      PartOf = [ "hyprland-session.target" ];
      After = [ "hyprland-session.target" ];
      ConditionEnvironment = "WAYLAND_DISPLAY";
    };
    Service = {
      ExecStart = "${pkgs.hypridle}/bin/hypridle -c ${config.xdg.configHome}/hypr/hypridle.conf";
      Restart = "on-failure";
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };

  systemd.user.services.gamepad-idle-inhibit = {
    Unit = {
      Description = "Keep hypridle from firing while a controller is in use";
      PartOf = [ "hyprland-session.target" ];
      After = [ "hyprland-session.target" ];
    };
    Service = {
      ExecStart = "${gamepadIdleInhibit}/bin/gamepad-idle-inhibit";
      Restart = "on-failure";
    };
    Install.WantedBy = [ "hyprland-session.target" ];
  };

  systemd.user.services.huioncore = {
    Unit = {
      Description = "Huion tablet core driver";
      # Started by udev when the tablet is plugged in (modules/desktop/tablet.nix).
      BindsTo = [ "dev-huiontablet.device" ];
      After = [ "dev-huiontablet.device" "hyprland-session.target" ];
      PartOf = [ "hyprland-session.target" ];
    };
    Service = {
      ExecStart = "/run/current-system/sw/bin/huioncore";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };

  xdg.dataFile."applications/yazi.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Yazi
    GenericName=File Manager
    Comment=Terminal file manager
    Icon=yazi
    Exec=ghostty -e yazi %f
    Terminal=false
    Categories=System;FileManager;
    MimeType=inode/directory;
  '';

  xdg.dataFile."applications/omarchy-screensaver.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Screensaver
    GenericName=Terminal Screensaver
    Comment=Start the Omarchy-style screensaver
    Icon=cgpp-screensaver
    Exec=${config.home.homeDirectory}/.local/bin/omarchy-launch-screensaver
    Terminal=false
    Categories=Utility;System;
  '';

  xdg.dataFile."applications/color-picker.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Color Picker
    GenericName=Screen Color Picker
    Comment=Pick a screen color and copy it to the clipboard
    Icon=color-picker
    Exec=${config.home.homeDirectory}/.local/bin/pick-color
    Terminal=false
    Categories=Utility;Graphics;
    Keywords=color;picker;eyedropper;
  '';

  xdg.dataFile."applications/record-screen.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Record Screen
    GenericName=Screen Recorder
    Comment=Start or stop screen recording
    Icon=${config.home.homeDirectory}/.local/share/icons/hicolor/256x256/apps/cgpp-record-screen.png
    Exec=${config.home.homeDirectory}/.local/bin/record-screen
    Terminal=false
    Categories=Utility;AudioVideo;Recorder;
    Keywords=record;screen;video;capture;stop;
  '';

  xdg.dataFile."applications/lock-session.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Lock
    GenericName=Lock Session
    Comment=Lock the current session
    Icon=cgpp-lock
    Exec=caelestia shell lock lock
    Terminal=false
    Categories=System;
    Keywords=lock;screen;session;
  '';

  xdg.dataFile."applications/logout-session.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Log Out
    GenericName=End Session
    Comment=Log out of Hyprland
    Icon=cgpp-logout
    Exec=${pkgs.hyprland}/bin/hyprctl dispatch "hl.dsp.exit()"
    Terminal=false
    Categories=System;
    Keywords=logout;log out;session;exit;
  '';

  xdg.dataFile."applications/suspend-system.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Suspend
    GenericName=Suspend System
    Comment=Suspend the computer
    Icon=cgpp-suspend
    Exec=${pkgs.systemd}/bin/systemctl suspend
    Terminal=false
    Categories=System;
    Keywords=suspend;sleep;
  '';

  xdg.dataFile."applications/restart-system.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Restart
    GenericName=Restart System
    Comment=Restart the computer
    Icon=cgpp-restart
    Exec=${pkgs.systemd}/bin/systemctl reboot
    Terminal=false
    Categories=System;
    Keywords=restart;reboot;
  '';

  xdg.dataFile."applications/shutdown-system.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Shut Down
    GenericName=Power Off
    Comment=Shut down the computer
    Icon=cgpp-shutdown
    Exec=${pkgs.systemd}/bin/systemctl poweroff
    Terminal=false
    Categories=System;
    Keywords=shutdown;shut down;poweroff;power off;
  '';

  xdg.dataFile."icons/hicolor/scalable/apps/preferences-system-network.svg".source =
    "${pkgs.networkmanagerapplet}/share/icons/hicolor/scalable/apps/nm-device-wired.svg";

  xdg.dataFile."icons/hicolor/256x256/apps/yazi.png".source =
    "${pkgs.yazi}/share/pixmaps/yazi.png";

  xdg.dataFile."icons/hicolor/scalable/apps/color-picker.svg".text = ''
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
      <defs>
        <linearGradient id="handle" x1="18" y1="46" x2="50" y2="14" gradientUnits="userSpaceOnUse">
          <stop stop-color="#84a0c6"/>
          <stop offset="1" stop-color="#89b8c2"/>
        </linearGradient>
      </defs>
      <path fill="#c6c8d1" d="M47.7 5.2a7.7 7.7 0 0 0-5.5 2.3l-4.6 4.6-2.1-2.1a3.4 3.4 0 0 0-4.8 4.8l18.5 18.5a3.4 3.4 0 1 0 4.8-4.8l-2.1-2.1 4.6-4.6A7.8 7.8 0 0 0 47.7 5.2Z"/>
      <path fill="url(#handle)" d="M35.5 18.5 13.3 40.7a8 8 0 0 0-2 3.3L8.7 54.4a1.8 1.8 0 0 0 2.1 2.1l10.4-2.6a8 8 0 0 0 3.3-2l22.2-22.2-11.2-11.2Z"/>
      <path fill="#161821" fill-opacity=".55" d="m17.7 45.1 21.2-21.2 3.2 3.2-21.2 21.2a3.4 3.4 0 0 1-1.4.8l-4.1 1 1-4.1a3.4 3.4 0 0 1 1.3-.9Z"/>
      <path fill="#e27878" d="M9.8 54.3c4.1-1.2 7.4-.5 9.8 2.1H10.3a1.8 1.8 0 0 1-.5-2.1Z"/>
    </svg>
  '';

  xdg.dataFile."icons/hicolor/scalable/apps/cgpp-record-screen.svg".source =
    recordScreenIconSvg;

  xdg.dataFile."icons/hicolor/256x256/apps/cgpp-record-screen.png".source =
    pkgs.runCommand "cgpp-record-screen.png" { } ''
      ${pkgs.imagemagick}/bin/magick -background none \
        ${recordScreenIconSvg} \
        -resize 256x256 \
        $out
    '';

  xdg.dataFile."icons/hicolor/scalable/apps/cgpp-shutdown.svg".text = ''
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
      <circle cx="32" cy="32" r="26" fill="#1e2132"/>
      <path fill="none" stroke="#e27878" stroke-linecap="round" stroke-width="7" d="M32 12v21"/>
      <path fill="none" stroke="#c6c8d1" stroke-linecap="round" stroke-width="6" d="M21.3 20.7a18 18 0 1 0 21.4 0"/>
    </svg>
  '';

  xdg.dataFile."icons/hicolor/scalable/apps/cgpp-restart.svg".text = ''
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
      <circle cx="32" cy="32" r="26" fill="#1e2132"/>
      <path fill="none" stroke="#84a0c6" stroke-linecap="round" stroke-linejoin="round" stroke-width="6" d="M47 24a17 17 0 1 0 1.7 13"/>
      <path fill="#84a0c6" d="M47 11v15H32z"/>
    </svg>
  '';

  xdg.dataFile."icons/hicolor/scalable/apps/cgpp-logout.svg".text = ''
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
      <rect width="42" height="42" x="9" y="11" fill="#1e2132" rx="8"/>
      <path fill="none" stroke="#c6c8d1" stroke-linecap="round" stroke-linejoin="round" stroke-width="5" d="M31 21h11v22H31"/>
      <path fill="none" stroke="#e2a478" stroke-linecap="round" stroke-linejoin="round" stroke-width="6" d="M12 32h24"/>
      <path fill="#e2a478" d="m33 20 13 12-13 12z"/>
    </svg>
  '';

  xdg.dataFile."icons/hicolor/scalable/apps/cgpp-suspend.svg".text = ''
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
      <circle cx="32" cy="32" r="26" fill="#1e2132"/>
      <path fill="#89b8c2" d="M24 14h8L21 32h12L20 52h-8l11-17H11z"/>
      <path fill="#c6c8d1" d="M38 18h15L39 41h15v6H28l14-23H38z"/>
    </svg>
  '';

  xdg.dataFile."icons/hicolor/scalable/apps/cgpp-lock.svg".text = ''
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
      <rect width="42" height="32" x="11" y="26" fill="#1e2132" rx="7"/>
      <path fill="none" stroke="#84a0c6" stroke-linecap="round" stroke-width="6" d="M20 27v-7a12 12 0 0 1 24 0v7"/>
      <circle cx="32" cy="40" r="5" fill="#c6c8d1"/>
      <path fill="#c6c8d1" d="M30 42h4l2 10h-8z"/>
    </svg>
  '';

  xdg.dataFile."icons/hicolor/scalable/apps/cgpp-screensaver.svg".text = ''
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
      <rect width="50" height="34" x="7" y="10" fill="#1e2132" rx="6"/>
      <path fill="#89b8c2" d="M22 19h20v4H22zM17 28h30v4H17zM25 37h14v4H25z"/>
      <path fill="none" stroke="#c6c8d1" stroke-linecap="round" stroke-width="5" d="M24 53h16"/>
      <path fill="none" stroke="#c6c8d1" stroke-linecap="round" stroke-width="4" d="M32 44v9"/>
    </svg>
  '';

  xdg.mimeApps = {
    enable = true;
    defaultApplications."inode/directory" = [ "yazi.desktop" ];
  };

  xdg.configFile."xdg-desktop-portal-termfilechooser/config".text = ''
    [filechooser]
    cmd=${pkgs.xdg-desktop-portal-termfilechooser}/share/xdg-desktop-portal-termfilechooser/yazi-wrapper.sh
    create_help_file=0
    default_dir=$HOME
    env=TERMCMD=${pkgs.ghostty}/bin/ghostty --title=YaziFilePicker -e
    open_mode=suggested
    save_mode=suggested
  '';

  xdg.configFile."flameshot/flameshot.ini".text = ''
    [General]
    contrastOpacity=190
    contrastUiColor=#161821
    drawColor=#E27878
    predefinedColorPaletteLarge=false
    uiColor=#84A0C6
    userColors=#E27878, #B4BE82, #E2A478, #84A0C6, #A093C7, #89B8C2, #C6C8D1, #6B7089, picker
  '';

  home.sessionVariables = {
    XCURSOR_THEME = cursorName;
    XCURSOR_SIZE = toString cursorSize;
    HYPRCURSOR_THEME = cursorName;
    HYPRCURSOR_SIZE = toString cursorSize;
    NIXOS_OZONE_WL = "1";
    XDG_CURRENT_DESKTOP = "Hyprland";
    XDG_SESSION_DESKTOP = "Hyprland";
    XDG_SESSION_TYPE = "wayland";
  };
}
