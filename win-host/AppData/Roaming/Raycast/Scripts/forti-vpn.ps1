# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Forti VPN
# @raycast.mode silent
# @raycast.packageName Network

# Optional parameters:
# @raycast.platform windows
# @raycast.icon 🔒
# @raycast.description FortiClient VPN state; Enter connects or disconnects (forti-tui in a Rex tile)

# Keep ASCII only: Windows PowerShell 5.1 misreads BOM-less UTF-8 (the icon
# line above is a comment and only read by Raycast).
# forti-tui.exe drives ~\.local\bin\forti-vpn.ps1; source in ~\.local\src\forti-tui (cargo build
# --release, copy the exe to ~\.local\bin). rex-solo.ps1 stays until the tile closes: detach it from
# Raycast, hidden like yazi-downloads.ps1.
$tui = "$env:USERPROFILE\.local\bin\forti-tui.exe"
Start-Process conhost.exe -ArgumentList '--headless', "`"$env:LOCALAPPDATA\Microsoft\WindowsApps\pwsh.exe`"",
  '-NoProfile', '-NonInteractive', '-File', "`"$env:USERPROFILE\.local\bin\rex-solo.ps1`"",
  '-Dir', "`"$env:USERPROFILE`"", '-Command', "`"$tui`""
