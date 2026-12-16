# yazi as a full-width row across the top third, in a Rex app of its own (rex-solo.ps1 -Wide), gone
# when yazi quits. Returns once it is (and the layout is back). Win+E (win-host/register-yazi-wine.ps1)
# and Raycast start it detached; yazi-pick.ps1 runs it with -Chooser and waits.
#
#   yazi-wide.ps1 [dir] [-Chooser file]    dir defaults to %USERPROFILE%; -Chooser: yazi writes the
#                                          paths opened with Enter there and quits (a file picker)
param([string]$Dir = $env:USERPROFILE, [string]$Chooser)
$ErrorActionPreference = 'Stop'

# Launchers like Raycast, and the Rex server yazi runs under, keep the environment they started
# with: hand yazi the YAZI_* user vars (YAZI_FILE_ONE, bookmark paths) as they are now
$lines = @(foreach ($v in [Environment]::GetEnvironmentVariables('User').GetEnumerator()) {
  if ($v.Name -like 'YAZI_*') { "set `"$($v.Name)=$($v.Value -replace '%', '%%')`"" }
})
# Rex draws kitty graphics but yazi doesn't know TERM_PROGRAM=rex (falls back to chafa, not
# installed): pass as ghostty, whose engine Rex embeds
$lines += 'set TERM_PROGRAM=ghostty'
$lines += if ($Chooser) { "yazi `"--chooser-file=$($Chooser -replace '%', '%%')`"" } else { 'yazi' }

& "$PSScriptRoot\rex-solo.ps1" -Dir $Dir -Command ($lines -join "`r`n") -Wide
