# Explorer's "Open with" vis (win-host/register-vis.ps1): vis maximized in a Rex app of its own
# (rex-solo.ps1), started in the file's folder like from a shell there.
param([Parameter(Mandatory)][string]$File)
$ErrorActionPreference = 'Stop'

$f = Get-Item -LiteralPath $File
& "$PSScriptRoot\rex-solo.ps1" -Dir $f.DirectoryName `
  -Command "`"$PSScriptRoot\vis.cmd`" `"$($f.Name -replace '%', '%%')`""
