# Runs cmd.exe lines in a Rex app of its own: own Rex server (so the terminal app's sidebar never
# lists it), maximized (komorebi too) with the sidebar collapsed (only the window buttons stay),
# transparent like the terminal app, gone when the lines are done. Returns once it is. For
# yazi-wide.ps1 (yazi) and vis-open.ps1 (vis from Explorer). Not full screen: Rex drops the
# transparency there.
#
#   rex-solo.ps1 -Dir <folder> -Command <cmd.exe lines>    double the % in -Command yourself
param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$Command)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$rexDir = "$env:LOCALAPPDATA\Superlogical\Rex"
# rex.exe and rex.com inherit it: an app lists every session of its server
$env:REX_RUNTIME_DIR = "$env:LOCALAPPDATA\rex-solo"
$runs = "$env:REX_RUNTIME_DIR\runs"
$saved = "$env:REX_RUNTIME_DIR\saved"
New-Item -ItemType Directory -Force $runs, $saved | Out-Null
function Rex { & "$rexDir\rex.com" @args }
function Json { Rex @args --json | ConvertFrom-Json }
# A client's session_ids are all the server's sessions: its own is the one with its blocks
function SessionOf($clientId) {
  foreach ($s in (Json session ls).sessions.session_id) {
    if ((Json block ls -s $s).blocks.owner -contains $clientId) { return $s }
  }
}

# Every Rex app saves its window and session over the main app's: that one would reopen at this
# one's size, attached to its dead session. The first launcher running saves them, the last puts
# them back. Running launchers: their batch files in $runs, named by PID.
$state = 'window.json', 'last_sessions.json'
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
    foreach ($f in $state) { if (Test-Path "$rexDir\$f") { Copy-Item "$rexDir\$f" $saved -Force } }
  }
  [IO.File]::WriteAllText($script, $batch, [Text.UTF8Encoding]::new($false))
  # what the app opens with (a toggle after start would flip whatever the last one left)
  $window = '{"x": 0, "y": 0, "width": 1600, "height": 1000, "maximized": true, ' +
    '"sidebar": {"width": 44.0, "collapsed": true}}'
  [IO.File]::WriteAllText("$rexDir\window.json", $window)
}

$app = Start-Process "$rexDir\rex.exe" -PassThru -ArgumentList @(
  '--new-session'
  '--config:shells.solo.name=solo', "`"--config:shells.solo.command=cmd.exe /d /c $script`""
  '--config:default_shell=solo'
)

try {
  # its client and session show up once it has connected
  $deadline = (Get-Date).AddSeconds(15)
  do {
    Start-Sleep -Milliseconds 200
    $client = (Json client ls).clients | Where-Object { $_.principal.pid -eq $app.Id }
    if ($client) { $session = SessionOf $client.client_id }
  } until ($session -or $app.HasExited -or (Get-Date) -gt $deadline)

  if ($session) {
    # komorebi tiles it next to the other windows and ignores its own maximize: maximize it there
    # (the focused window, so only while it still is)
    if (Get-Command komorebic -ErrorAction SilentlyContinue) {
      Add-Type -Namespace RexSolo -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
'@
      function Focused {
        $owner = 0
        [RexSolo.Win]::GetWindowThreadProcessId([RexSolo.Win]::GetForegroundWindow(), [ref]$owner) | Out-Null
        $owner -eq $app.Id
      }
      $deadline = (Get-Date).AddSeconds(5)
      while (-not (Focused) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 100 }
      if (Focused) { komorebic toggle-maximize | Out-Null }
    }
    # the session ends with the batch; closing the window leaves it running (killed below)
    $wait = Start-Process "$rexDir\rex.com" -ArgumentList 'wait', $session -PassThru -WindowStyle Hidden
    while (-not ($app.HasExited -or $wait.HasExited)) { Start-Sleep -Milliseconds 200 }
  }
} finally {
  # it normally quits with its session
  if (-not $app.WaitForExit(3000)) {
    Stop-Process -Id $app.Id -Force -ErrorAction SilentlyContinue
    $app.WaitForExit()
  }
  if ($session -and $session -in @((Json session ls).sessions.session_id)) {
    Rex kill $session | Out-Null
  }
  Locked {
    Remove-Item $script -ErrorAction SilentlyContinue
    if (-not (Others)) {
      foreach ($f in $state) {
        if (Test-Path "$saved\$f") { Move-Item "$saved\$f" "$rexDir\$f" -Force }
      }
    }
  }
}
