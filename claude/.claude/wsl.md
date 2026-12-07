# WSL

This host is NixOS-WSL on my Windows laptop. Windows paths I paste are real files here:

- `X:\a\b` → `/mnt/x/a/b` (drive letter lowercased, `\` → `/`); `wslpath -u '<path>'` converts, quote it. Never reply that a Windows path is unreachable before trying `/mnt/<drive>`.
- `C:` is always mounted. Windows home (`%USERPROFILE%`, `~` in my Windows paths): `wslpath -u "$(cmd.exe /c echo %USERPROFILE% 2>/dev/null | tr -d '\r')"`.
- `Y:` (network share, VPN-only) automounts at `/mnt/y` on first access (≤ 15 s). Fails or looks empty → VPN is down (see # VPN).
- Other network drives and `\\server\share` UNC paths aren't mounted: say so and offer `sudo mount -t drvfs '<X:>' /mnt/<x>`.
- `/mnt/*` is 9p: slow for big trees. Search narrowly (`rg`/`fd` with a path), never `find /mnt/c`.
- Windows tools run from here: `pwsh.exe`, `cmd.exe /c`, `explorer.exe .`, `clip.exe`; `wslpath -w` turns a WSL path into a Windows one for them.
