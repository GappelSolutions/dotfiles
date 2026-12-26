# Dotfiles

Personal dotfiles for every machine: **nix-darwin / NixOS + home-manager + agenix**, one flake in `nix/`.

## Nix Flake Rules

Flakes only see git-tracked files. `git add` new files/directories BEFORE rebuilding, or you get
`error: Path 'X' in the repository is not tracked by Git`.

## Daily Usage

```bash
rb                       # rebuild + switch this host (macOS: nix-darwin; NixOS: attr = hostname)
rbw                      # WSL: rebuild + switch nixosConfigurations.wsl
rollback                 # NixOS/WSL: back to the previous generation
nix/scripts/check-hosts  # evaluate EVERY host (incl. the Mac) from any machine -- run before pushing
win-host/sync.sh         # Windows-native configs: status (default) | diff | pull | push
```

NixOS/WSL hosts run a daily `update-flake-lock` timer: bumps the lock, builds, switches, and
commits `nix/flake.lock` on success (never pushes).

Fresh Mac: `curl -fsSL https://raw.githubusercontent.com/GappelSolutions/dotfiles/main/nix/bootstrap.sh | bash`

## Hosts

| Host | Flake attr | Notes |
|------|------------|-------|
| MacBook | `darwinConfigurations.Christians-MacBook-Pro` | nix-darwin + Homebrew |
| WSL (Windows laptop) | `nixosConfigurations.wsl` | NixOS-WSL; Windows side via `win-host/` (Rio, komorebi, pwsh, native zellij) |
| ThinkPad T14 | `nixosConfigurations.cgpp-t14-nix` (`-lite`: no Caelestia) | Hyprland desktop, users `cgpp` + `wife`; `cgpp-t14-recovery` / `cgpp-recovery-iso` for recovery |
| dev, minix, nix-cc | `nixosConfigurations.<name>` (`minix-iso` installer) | headless servers; nix-cc user is `cga` |

Shared files must work on every host that deploys them. Host-specific bits go in the host module,
behind a runtime check (e.g. `nix/scripts/zellij-copy`), or in a per-host override that imports a
shared base (e.g. Alacritty `base.toml`).

## Structure

Top-level dirs mirror `$HOME` (`<tool>/.config/<tool>/...`) and are deployed by home-manager as
read-only symlinks — edit here, never the deployed file.

```
nix/
├── flake.nix                 # all hosts
├── hosts/<host>/             # per-host system + home config (desktop/cgpp-t14 for the T14)
├── modules/shared/           # home-manager modules used by several hosts (home-*.nix)
├── modules/{darwin,desktop,nixos}/  # platform modules
├── pkgs/  rust/              # own packages (agent-of-empires, codex, opencode, zellij-welcome, ...)
├── scripts/                  # check-hosts, update-flake-lock, zellij-copy, browser-scratch, ...
├── secrets/                  # agenix-encrypted secrets
└── bootstrap.sh              # fresh machine setup

claude/      # Claude Code: CLAUDE.md, settings.json, statusline, skills/
codex/       # Codex skills
t3/          # T3 Code settings.json (seeded, not managed) + projects.txt UUID map
win-host/    # Windows-native configs + sync.sh (copied, not symlinked)
windows/     # Dockur Windows VM for the T14 (medtronic.md: CareLink setup inside it)
wife/        # helper script + cheatsheet for the T14 `wife` user
zellij/      # config.kdl, per-project layouts/, plugins/
vis/ television/ bat/                                # vis editor + its picker (tv) and preview theme
nvim/ vim/ alacritty/ yazi/ lazygit/ k9s/   # shared CLI/terminal configs
ghostty/     # Ghostty (T14 terminal)
librewolf/   # LibreWolf config shared by the T14 (nix/modules/desktop/home-librewolf.nix) and Windows
             # (win-host/bin/librewolf-install.ps1); extensions.txt is the AMO add-on list for both
aerospace/ jetbrains/ vscode/                        # macOS only
```

Not deployed by nix: `init.sh` (pre-nix setup). The pre-nix Stow
setup lives on the `stow` branch.

## Editor

vis (`nix/modules/shared/home-vis.nix`, patched) is `$EDITOR`/`$VISUAL`, `vi`/`vim`, and the editor
in lazygit, yazi and zellij on every host but the slim servers (vim). nvim stays installed, not
default. Windows has no vis build: `%USERPROFILE%\.local\bin\vis.cmd` (cmd, pwsh, lazygit, yazi)
and `vis` (Git for Windows' sh) run WSL's through `vis-win` (`nix/hosts/wsl/home.nix`), which
turns Windows paths into WSL ones. `win-host/register-vis.ps1` makes it Explorer's "Open with" and
default app for text formats (Rio + `vis-open.cmd`); extensions with a picked "Always" app need
vis picked there once.

## Secrets

agenix with an age master key at `~/.age/master.key` (passphrase-protected backup
`~/.age/master.key.age`); secrets are decrypted at activation time to `/run/agenix/`.

This repo is public: work config lives only in secrets. `work-zsh` (→ `~/.work.zsh`: OpenShift
clusters for `ocl`, work zellij sessions) and `lazyops-config`. Edit with
`cd nix/secrets && agenix -i ~/.age/master.key -e <name>.age`.

## Zellij Layouts

One layout per project in `zellij/.config/zellij/layouts/<project>.kdl` (+ `.swap.kdl`). Tabs are
named by number key: `1-aoe` (agents), `2-vis`, `3-tools`, then empty `4`–`0`.
