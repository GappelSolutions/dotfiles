# Runs cmd.exe lines in a Rex app of its own: own Rex server (so the terminal app's sidebar never
# lists it), tiled by komorebi like any window, with the sidebar collapsed (only the window buttons
# stay), transparent like the terminal app, gone when the lines are done. Returns once it is. For
# yazi-wide.ps1 (yazi) and vis-open.ps1 (vis from Explorer).
#
# -Wide: a full-width tile across the top third of the screen (long file names need the width).
# komorebi has no per-window placement, so while the app is open its workspace switches to
# HorizontalStack with the app as the full-width primary row; the other windows share the bottom
# two thirds and alt+hjkl still reaches everything. When it closes, the workspace gets its previous
# layout back. Never komorebi's maximize: that lifts the window out of the tiling, over everything.
#
#   rex-solo.ps1 -Dir <folder> -Command <cmd.exe lines> [-Wide]    double the % in -Command yourself
param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$Command, [switch]$Wide)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

# Since Windows 0.1.1-preview.54 the app is rexapp.exe and the CLI bin\rex.exe (no more rex.com);
# the app keeps its window and session state in data\
$rexDir = "$env:LOCALAPPDATA\Superlogical\Rex"
$rexApp = "$rexDir\rexapp.exe"
$rexCli = "$rexDir\bin\rex.exe"
$rexData = "$rexDir\data"
# check before touching the app's state: a missing exe used to leave it behind
foreach ($exe in $rexApp, $rexCli) { if (-not (Test-Path $exe)) { throw "$exe is missing (Rex moved it again?)" } }
# rexapp.exe and rex.exe inherit it: an app lists every session of its server
$env:REX_RUNTIME_DIR = "$env:LOCALAPPDATA\rex-solo"
$runs = "$env:REX_RUNTIME_DIR\runs"
$saved = "$env:REX_RUNTIME_DIR\saved"
New-Item -ItemType Directory -Force $runs, $saved | Out-Null
function Rex { & $rexCli @args }
function Json { Rex @args --json | ConvertFrom-Json }
# A client's session_ids are all the server's sessions: its own is the one with its blocks
function SessionOf($clientId) {
  foreach ($s in (Json session ls).sessions.session_id) {
    if ((Json block ls -s $s).blocks.owner -contains $clientId) { return $s }
  }
}

# Every Rex app reads its window and session from the main app's files at start and saves over them
# at exit: the main app would reopen at this one's size, sidebar collapsed, attached to its dead
# session. The first launcher running saves them, and puts them back as soon as its app has read
# them (so a main app started meanwhile doesn't pick this one's up and keep it) and again when the
# last launcher is done. Running launchers: their batch files in $runs, named by PID.
$state = 'window.json', 'last_sessions.json'
function Restore([switch]$Move) {
  foreach ($f in $state) {
    if (-not (Test-Path "$saved\$f")) { continue }
    if ($Move) { Move-Item "$saved\$f" "$rexData\$f" -Force } else { Copy-Item "$saved\$f" "$rexData\$f" -Force }
  }
}
$lock = [Threading.Mutex]::new($false, 'Local\rex-solo')
function Locked([scriptblock]$Do) {
  try { $lock.WaitOne() | Out-Null } catch [Threading.AbandonedMutexException] {}
  try { & $Do } finally { $lock.ReleaseMutex() }
}
function Others {
  Get-ChildItem $runs -Filter *.cmd | Where-Object {
    $_.BaseName -ne "$PID" -and (Get-Process -Id ([int]$_.BaseName) -ErrorAction SilentlyContinue)
  }
}

# The lines go through a batch file: nothing to quote into Rex's shell setting, and a server
# started earlier doesn't hand them a stale environment
$script = "$runs\$PID.cmd"
if ($script -match ' ') { throw "$script has a space" }
$batch = "@echo off`r`nchcp 65001 >nul`r`ncd /d `"$($Dir -replace '%', '%%')`"`r`n$Command`r`n"
Locked {
  if (-not (Others)) {
    foreach ($f in $state) { if (Test-Path "$rexData\$f") { Copy-Item "$rexData\$f" $saved -Force } }
  }
  [IO.File]::WriteAllText($script, $batch, [Text.UTF8Encoding]::new($false))
  # what the app opens with (a toggle after start would flip whatever the last one left). Not
  # maximized: komorebi places it.
  $window = '{"x": 0, "y": 0, "width": 1600, "height": 1000, "maximized": false, ' +
    '"sidebar": {"width": 44.0, "collapsed": true}}'
  [IO.File]::WriteAllText("$rexData\window.json", $window)
}

# Only -Wide needs these, and compiling them costs ~0.5 s before the app can start: compiled there.
function LoadWin {
  if ('RexSolo.Win' -as [type]) { return }
  Add-Type -Namespace RexSolo -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
'@
}
function KomorebiState { komorebic state | Out-String | ConvertFrom-Json }

# change-layout's names for komorebi's layouts; custom layouts have no Default and are left alone
$layouts = @{
  BSP = 'bsp'; Columns = 'columns'; Rows = 'rows'; VerticalStack = 'vertical-stack'
  UltrawideVerticalStack = 'ultrawide-vertical-stack'; Grid = 'grid'
  RightMainVerticalStack = 'right-main-vertical-stack'; Scrolling = 'scrolling'
}

# -Wide: makes the app's window the wide row. Returns monitor, workspace and previous layout when
# it changed the workspace's layout (and so has to restore it), else $null.
function Arrange {
  LoadWin
  # the app's window, once it has the focus (komorebi's commands act on the focused window)
  $deadline = (Get-Date).AddSeconds(10)
  while ($true) {
    $fg = [RexSolo.Win]::GetForegroundWindow()
    $owner = 0
    [RexSolo.Win]::GetWindowThreadProcessId($fg, [ref]$owner) | Out-Null
    if ($owner -eq $app.Id) { break }
    if ((Get-Date) -gt $deadline -or $app.HasExited) { return }
    Start-Sleep -Milliseconds 50
  }
  $hwnd = [int64]$fg

  # monitor and workspace tiling the window; komorebi takes a moment to pick it up
  $deadline = (Get-Date).AddSeconds(5)
  while ($true) {
    $monitors = @((KomorebiState).monitors.elements)
    for ($m = 0; $m -lt $monitors.Count; $m++) {
      $workspaces = @($monitors[$m].workspaces.elements)
      for ($w = 0; $w -lt $workspaces.Count; $w++) {
        if ($workspaces[$w].containers.elements.windows.elements.hwnd -contains $hwnd) {
          $found = @{ Monitor = $m; Workspace = $w; Layout = [string]$workspaces[$w].layout.Default }
        }
      }
    }
    if ($found) { break }
    if ((Get-Date) -gt $deadline) { return }
    Start-Sleep -Milliseconds 100
  }

  # HorizontalStack already: another wide app set the workspace up, and that one restores it
  if ($found.Layout -eq 'HorizontalStack') { komorebic promote | Out-Null; return }
  if (-not $layouts.ContainsKey($found.Layout)) { return }

  # all act on the focused workspace, ours: our window has the focus
  komorebic change-layout horizontal-stack | Out-Null
  komorebic promote | Out-Null
  # 0.1.41's HorizontalStack takes the primary row's height from row_ratios[0] (its schema says
  # column_ratios). The row ratio stays behind afterwards; BSP and the column layouts ignore it.
  komorebic layout-ratios --rows 0.33 | Out-Null
  # No flip-layout to put the row at the bottom: with a row ratio set, 0.1.41 flips the primary row
  # but not the stack, so the two overlap.
  $found
}

try {
  $app = Start-Process $rexApp -PassThru -ArgumentList @(
    '--new-session'
    '--config:shells.solo.name=solo', "`"--config:shells.solo.command=cmd.exe /d /c $script`""
    '--config:default_shell=solo'
  )

  # its client and session show up once it has connected
  $deadline = (Get-Date).AddSeconds(15)
  do {
    Start-Sleep -Milliseconds 200
    $client = (Json client ls).clients | Where-Object { $_.principal.pid -eq $app.Id }
    if ($client) { $session = SessionOf $client.client_id }
  } until ($session -or $app.HasExited -or (Get-Date) -gt $deadline)

  # connected: it has read the files, so the main app gets its own back right away. Not while
  # another launcher runs, whose app may not have read them yet.
  Locked { if (-not (Others)) { Restore } }

  if ($session) {
    if ($Wide -and (Get-Command komorebic -ErrorAction SilentlyContinue)) { $tile = Arrange }
    # the session ends with the batch; closing the window leaves it running (killed below).
    # rex wait also returns when the server drops its connection: the server closes it after 3
    # unanswered keepalive pings, minutes into a session. Ending there killed yazi and everything
    # it had opened, Word included. Only a 0 (session ended) or a session that is gone ends it.
    while (-not $app.HasExited) {
      $wait = Start-Process $rexCli -ArgumentList 'wait', $session -PassThru -WindowStyle Hidden
      $null = $wait.Handle # ExitCode stays empty without a handle taken while it runs
      while (-not ($app.HasExited -or $wait.HasExited)) { Start-Sleep -Milliseconds 200 }
      if ($app.HasExited -or $wait.ExitCode -eq 0) { break }
      if ($session -notin @((Json session ls).sessions.session_id)) { break }
      Start-Sleep -Seconds 1
    }
  }
} finally {
  # it normally quits with its session
  if ($app -and -not $app.WaitForExit(3000)) {
    Stop-Process -Id $app.Id -Force -ErrorAction SilentlyContinue
    $app.WaitForExit()
  }
  if ($session -and $session -in @((Json session ls).sessions.session_id)) {
    Rex kill $session | Out-Null
  }
  # it saved over them again when it quit
  Locked {
    Remove-Item $script -ErrorAction SilentlyContinue
    if (-not (Others)) { Restore -Move }
  }
}

# -Wide: restore the layout unless it was changed meanwhile. change-layout only acts on the focused
# workspace: if the user is elsewhere, wait until they come back.
if (-not $tile) { return }
while (Get-Process komorebi -ErrorAction SilentlyContinue) {
  $k = KomorebiState
  $monitor = @($k.monitors.elements)[$tile.Monitor]
  if (@($monitor.workspaces.elements)[$tile.Workspace].layout.Default -ne 'HorizontalStack') { return }
  if ($k.monitors.focused -eq $tile.Monitor -and $monitor.workspaces.focused -eq $tile.Workspace) {
    komorebic change-layout $layouts[$tile.Layout] | Out-Null
    return
  }
  Start-Sleep -Seconds 1
}
