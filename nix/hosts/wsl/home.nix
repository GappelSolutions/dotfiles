{ lib, pkgs, ... }:

{
  imports = [
    ../dev/home.nix
    ./p-backup.nix
    ./hitch-reaper.nix
    ./hitch-graph.nix
    ./rex.nix
    ./llm-proxy.nix
  ];

  # T3 Code runs every agent session (and the builds it starts) in this slice.
  # Each long session holds 3-4 GB; uncapped, seven of them pushed the VM into
  # swap and every session stalled. Over MemoryHigh the slice is reclaimed and
  # slowed, at MemoryMax the kernel kills the largest session, so the shell,
  # T3 itself and Windows stay usable. Little swap: swapping is the stall.
  xdg.configFile."systemd/user/app-t3code-agents.slice.d/memory.conf".text = ''
    [Slice]
    MemoryHigh=34G
    MemoryMax=37G
    MemorySwapMax=2G
  '';

  # Hand git credentials to the Windows GCM, which keeps them in Windows
  # Credential Manager (DPAPI-encrypted) and shares them with Windows-side
  # git -- instead of dev's plaintext ~/.gcm/store. wincredman is set
  # explicitly so GCM can never be steered into writing plaintext files on
  # the Windows side either. The escaped space is required: git runs the
  # helper string through the shell.
  # Imported by the shared ~/.claude/CLAUDE.md: Windows paths (Y:\...) map to /mnt/<drive>.
  home.file.".claude/wsl.md".source = ../../../claude/.claude/wsl.md;

  programs.git.settings.credential = {
    helper = lib.mkForce "/mnt/c/Program\\ Files/Git/mingw64/bin/git-credential-manager.exe";
    credentialStore = "wincredman";
  };

  # Windows' vis (win-host/.local/bin): vis has no native Windows build and its plugins, language
  # servers and pickers live here, so Windows runs this one through wsl.exe, which costs ~150 ms
  # (Windows nvim takes 8 s). The caller's Windows paths become WSL ones; relative paths already
  # resolve, wsl.exe starts in the caller's directory.
  home.packages = [
    pkgs.powershell

    (pkgs.writeShellScriptBin "vis-win" ''
      for arg; do
        shift
        case $arg in
          [+-]*) ;;
          [A-Za-z]:[\\/]* | \\\\*) arg=$(wslpath -u "$arg") ;;
          *\\*) arg=''${arg//\\//} ;;
        esac
        set -- "$@" "$arg"
      done
      exec vis "$@"
    '')

    # No X/Wayland here, so tools that only know xclip/xsel/wl-copy can't copy (cotp: "Cannot
    # copy"). This xclip ignores selections and goes to the Windows clipboard via win32yank (clip.exe
    # mangles UTF-8, see scripts/clip-copy); -o pastes, anything else copies stdin.
    (pkgs.writeShellScriptBin "xclip" ''
      win32yank='/mnt/c/Program Files/Neovim/bin/win32yank.exe'
      for arg; do
        case $arg in
          -o*) exec "$win32yank" -o --lf ;;
        esac
      done
      exec "$win32yank" -i --crlf
    '')
  ];
}
