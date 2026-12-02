# alt + q in whkdrc. Dot-sourced into whkd's long-lived shell, so the Add-Type
# below compiles once per whkd session and later presses are instant.
#
# `komorebic close` sends WM_CLOSE to the foreground window. Launcher-style apps
# (Raycast) destroy their only window on WM_CLOSE while the process keeps running,
# so the global hotkey has nothing left to show until the app is restarted.
# For those, do nothing: they dismiss themselves as soon as they lose focus.
# Same for the yasb status bar: clicking it makes it the foreground window.

if (-not ('KomorebiClose.Fg' -as [type])) {
    Add-Type -Namespace KomorebiClose -Name Fg -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
'@
}

# Raycast: launcher window breaks. yasb: WM_CLOSE on the bar closes the bar.
$komorebiCloseSkip = '^(Raycast|Raycast\.UIAccess|yasb)$'

$fgPid = [uint32]0
[void][KomorebiClose.Fg]::GetWindowThreadProcessId([KomorebiClose.Fg]::GetForegroundWindow(), [ref]$fgPid)
$fgName = (Get-Process -Id $fgPid -ErrorAction SilentlyContinue).ProcessName

if ($fgName -notmatch $komorebiCloseSkip) { komorebic close }
