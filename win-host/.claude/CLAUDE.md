# Windows host

## Config changes land in the dotfiles repo

Any change to a Windows-side config (komorebi, whkd, yasb, LibreWolf, Rex, pwsh profile, yazi,
.wslconfig, Raycast scripts, helper scripts in `~\bin` / `~\.local\bin`, this file, ...) must also land in the
dotfiles repo in NixOS-WSL: `~/dev/misc/dotfiles` as user `cgpp`, under `win-host/`.

- `win-host/manifest` maps repo paths to paths under `%USERPROFILE%`; `win-host/sync.sh` copies them
  (`status` | `diff` | `pull` = Windows -> repo | `push` = repo -> Windows). Run it from WSL:
  `wsl -d NixOS -u cgpp -- bash -lc 'cd ~/dev/misc/dotfiles && win-host/sync.sh status'`.
- `sync.sh pull` copies *every* differing file, and some drift goes the other way (repo newer than
  Windows). Check `sync.sh diff` first and copy only the files you changed, or pull only when every
  difference is Windows-newer.
- A config that isn't in the manifest yet: add a `file`/`dir` line for it, then copy it into the repo.
- Committing follows the usual rule: only when the user asks.
