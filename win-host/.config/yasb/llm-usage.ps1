# yasb claude_usage: the llm-proxy pool's Claude usage (NOVA/Infra docs/cloud-hetzner/llm-proxy.md).
# Pool % = mean over the Claude accounts (share of the pooled capacity used); reset = the soonest.
# Key: %USERPROFILE%\.claude\llm-proxy-key, written by the WSL rebuild (nix/hosts/wsl/llm-proxy.nix).
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

# Invoke-RestMethod already turns ISO timestamps into DateTime.
function Rel($t) {
  if (-not $t) { return '?' }
  $at = if ($t -is [datetime]) { [datetimeoffset]$t } else { [datetimeoffset]::Parse($t, [cultureinfo]::InvariantCulture) }
  $s = ($at - [datetimeoffset]::UtcNow).TotalMinutes
  if ($s -le 0) { return 'now' }
  if ($s -lt 60) { return '{0}m' -f [int]$s }
  if ($s -lt 1440) { return '{0}h{1:00}' -f [int][math]::Floor($s / 60), [int]($s % 60) }
  return '{0}d{1}h' -f [int][math]::Floor($s / 1440), [int][math]::Floor(($s % 1440) / 60)
}

try {
  $key = (Get-Content -Raw "$env:USERPROFILE\.claude\llm-proxy-key").Trim()
  $auth = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("laptop:$key"))
  $u = Invoke-RestMethod -TimeoutSec 10 -Headers @{ Authorization = "Basic $auth" } https://dev.ensor.com/llm/usage
  $c = @($u.accounts | Where-Object { $_.provider -eq 'claude' -and $_.ok })
  if ($c.Count -eq 0) { throw 'no claude account' }
  $five = ($c | ForEach-Object { $_.five_hour.used } | Measure-Object -Average).Average
  $seven = ($c | ForEach-Object { $_.seven_day.used } | Measure-Object -Average).Average
  $fr = ($c | ForEach-Object { $_.five_hour.resets_at } | Where-Object { $_ } | Sort-Object | Select-Object -First 1)
  $sr = ($c | ForEach-Object { $_.seven_day.resets_at } | Where-Object { $_ } | Sort-Object | Select-Object -First 1)
  $lines = $u.accounts | ForEach-Object {
    if ($_.ok) { '{0} {1}: {2}% · 7d {3}%' -f $_.provider, $_.email, [int]$_.five_hour.used, [int]$_.seven_day.used }
    else { '{0} {1}: unreachable' -f $_.provider, $_.email }
  }
  [ordered]@{
    five = [int][math]::Round($five); seven = [int][math]::Round($seven)
    five_reset = Rel $fr; seven_reset = Rel $sr; n = $c.Count
    tip = ($lines -join "`n")
  } | ConvertTo-Json -Compress
} catch {
  [ordered]@{ five = '?'; seven = '?'; five_reset = '?'; seven_reset = '?'; n = 0; tip = "llm-proxy: $($_.Exception.Message)" } | ConvertTo-Json -Compress
}
