# FortiClient VPN without FortiClient's windows: state, connect, disconnect. The backend of
# forti-tui.exe (Raycast "Forti VPN"); prints one JSON object per line.
#
#   forti-vpn.ps1 status        current state, once
#   forti-vpn.ps1 watch         current state every 2 s until killed
#   forti-vpn.ps1 connect       connect and sign in; the Authenticator approval is the only step left
#   forti-vpn.ps1 disconnect
#   forti-vpn.ps1 cancel        abort a sign-in in progress (closes the hidden sign-in window)
#
# Windows PowerShell 5.1 on purpose: the MSAA interop (Accessibility.dll) doesn't compile under pwsh 7.
#
# How, and why this way:
# - Connect and disconnect are the FortiClient console's buttons, pressed through MSAA on the hidden
#   console window. The console shows itself and takes the focus whenever it starts (a hidden start
#   doesn't help), so it gets hidden within ~20 ms and the focus handed back; once running it stays
#   hidden. komorebi ignores FortiClient's windows (ignore_rules in komorebi.json), so the moment it
#   is visible doesn't reshuffle the tiling.
# - The sign-in is Microsoft's page in FortiClient's own "FortiClient VPN Authentication" window. It
#   gets hidden the moment it appears; its page is still readable and clickable through MSAA
#   (Chromium's accessibility tree), so the email, the Authenticator choice and the number all work
#   on the hidden window. komorebi ignores that window (ignore_rules in komorebi.json).
# - The passkey ("Face, fingerprint, PIN or security key") fails in that window: Windows rejects
#   FortiClient's WebAuthn request (0x80070491) before trying the phone, though the same passkey works
#   in LibreWolf. Its Windows Security dialog gets cancelled and the Authenticator push is used.
param([Parameter(Mandatory, Position = 0)][ValidateSet('status', 'watch', 'connect', 'disconnect', 'cancel')][string]$Action)
$ErrorActionPreference = 'Stop'

$Tunnel = 'SMX-REM-VPN-SMX'
# the Entra sign-in name; only connect needs it (whoami takes ~250 ms)
function Email { (whoami /upn).Trim() }
$IkeLog = "C:\Program Files\Fortinet\FortiClient\logs\trace\iked_parent_${Tunnel}CA672142_1.log"

$LogFile = "$env:LOCALAPPDATA\forti-vpn\forti-vpn.log"
New-Item -ItemType Directory -Force (Split-Path $LogFile) | Out-Null
function Log([string]$msg) {
  try {
    if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 1MB) { Move-Item $LogFile "$LogFile.old" -Force }
    Add-Content -LiteralPath $LogFile -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg)
  } catch {}
}
function Emit([hashtable]$o) {
  $json = $o | ConvertTo-Json -Compress
  if ($o.type -ne 'state') { Log $json }
  [Console]::Out.WriteLine($json); [Console]::Out.Flush()
}

$HelperSource = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using Accessibility;

public static class Fw {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint f, UIntPtr e);

  static string Text(IntPtr h) { var s = new StringBuilder(512); GetWindowText(h, s, 512); return s.ToString(); }
  static string Class(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }

  // First top-level window of a process (pid 0 = any) with this class (null = any) whose title starts with `title`.
  public static IntPtr Find(int[] pids, string cls, string title) {
    IntPtr r = IntPtr.Zero;
    EnumWindows((h, l) => {
      int pid; GetWindowThreadProcessId(h, out pid);
      if (pids != null && Array.IndexOf(pids, pid) < 0) return true;
      if (cls != null && Class(h) != cls) return true;
      if (!Text(h).StartsWith(title, StringComparison.Ordinal)) return true;
      r = h; return false;
    }, IntPtr.Zero);
    return r;
  }

  // FortiClient's sign-in window: a Chrome_WidgetWin_1 of a FortiClient process that isn't the
  // console. By title it can't be found: that follows the page while it loads ("Redirecting",
  // "Face, fingerprint, PIN or security key", ...) before FortiClient puts its own back.
  public static IntPtr FindAuth(int[] pids) {
    IntPtr r = IntPtr.Zero;
    EnumWindows((h, l) => {
      int pid; GetWindowThreadProcessId(h, out pid);
      if (Array.IndexOf(pids, pid) < 0 || Class(h) != "Chrome_WidgetWin_1") return true;
      string t = Text(h);
      if (t.Length == 0 || t.StartsWith("FortiClient - ", StringComparison.Ordinal)) return true;
      r = h; return false;
    }, IntPtr.Zero);
    return r;
  }

  // Focus back to `h`: Windows only lets the foreground process move the focus, unless the last
  // input was an Alt press (the documented way around the foreground lock).
  public static bool Refocus(IntPtr h) {
    if (h == IntPtr.Zero || !IsWindow(h) || GetForegroundWindow() == h) return true;
    keybd_event(0x12, 0, 0, UIntPtr.Zero); keybd_event(0x12, 0, 2, UIntPtr.Zero);
    return SetForegroundWindow(h);
  }
}

// While a connect runs: every 15 ms, hide any FortiClient window that shows itself (the sign-in
// window re-shows on every page it loads, taking the focus each time) and make Windows Security's
// passkey dialog invisible and close it (passkeys fail in that window anyway). Whatever had the
// focus before gets it back.
public static class Guard {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
  [DllImport("user32.dll")] static extern bool SetLayeredWindowAttributes(IntPtr h, uint key, byte alpha, uint flags);

  static volatile bool run;
  static IntPtr focus;
  static readonly Dictionary<int, bool> forti = new Dictionary<int, bool>();
  static readonly Dictionary<IntPtr, DateTime> closed = new Dictionary<IntPtr, DateTime>();
  public static int Hidden, Dialogs;

  static string Class(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }
  static bool IsForti(int pid) {
    bool r;
    if (!forti.TryGetValue(pid, out r)) {
      try { r = Process.GetProcessById(pid).ProcessName.Equals("FortiClient", StringComparison.OrdinalIgnoreCase); } catch { r = false; }
      forti[pid] = r;
    }
    return r;
  }

  public static void Start(IntPtr userFocus) {
    focus = userFocus; run = true;
    new Thread(Loop) { IsBackground = true }.Start();
  }
  public static void Stop() { run = false; }

  static void Loop() {
    while (run) {
      IntPtr fg = Fw.GetForegroundWindow();
      bool stolen = false, ours = false;
      EnumWindows((h, l) => {
        if (!Fw.IsWindowVisible(h)) return true;
        string cls = Class(h);
        int pid; GetWindowThreadProcessId(h, out pid);
        if (cls == "Chrome_WidgetWin_1" && IsForti(pid)) {
          if (h == fg) { stolen = true; ours = true; }
          Fw.ShowWindow(h, 0 /* SW_HIDE */); Hidden++;
        } else if (cls == "Credential Dialog Xaml Host") {
          if (h == fg) { stolen = true; ours = true; }
          // invisible first (layered, alpha 0), then closed: closing cancels the passkey request
          SetWindowLong(h, -20 /* GWL_EXSTYLE */, GetWindowLong(h, -20) | 0x80000 /* WS_EX_LAYERED */);
          SetLayeredWindowAttributes(h, 0, 0, 2 /* LWA_ALPHA */);
          // again every 500 ms while it stays (it turns into "Something went wrong" in place)
          DateTime last;
          bool first = !closed.TryGetValue(h, out last);
          if (first || (DateTime.Now - last).TotalMilliseconds > 500) {
            Fw.PostMessage(h, 0x0010 /* WM_CLOSE */, IntPtr.Zero, IntPtr.Zero);
            closed[h] = DateTime.Now;
            if (first) Dialogs++;
          }
        }
        return true;
      }, IntPtr.Zero);
      if (stolen) Fw.Refocus(focus);
      else if (fg != IntPtr.Zero && fg != focus && !ours) {
        // the user switched windows meanwhile: that's where the focus goes back to next time
        int pid; GetWindowThreadProcessId(fg, out pid);
        if (!IsForti(pid) && Class(fg) != "Credential Dialog Xaml Host") focus = fg;
      }
      Thread.Sleep(15);
    }
  }
}

public static class Msaa {
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint id, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o);
  [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible p, int start, int count, [Out] object[] kids, out int got);

  static IAccessible Root(IntPtr h) {
    var g = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71"); object o;
    AccessibleObjectFromWindow(h, 0xFFFFFFFC /* OBJID_CLIENT */, ref g, out o);
    return o as IAccessible;
  }
  static IEnumerable<IAccessible> Kids(IAccessible p) {
    int n = 0; try { n = p.accChildCount; } catch { }
    if (n <= 0) yield break;
    var k = new object[n]; int got;
    if (AccessibleChildren(p, 0, n, k, out got) != 0) yield break;
    for (int i = 0; i < got; i++) { var a = k[i] as IAccessible; if (a != null) yield return a; }
  }
  static string S(Func<object> f) { try { var v = f(); return v == null ? "" : v.ToString(); } catch { return ""; } }
  static string Name(IAccessible a) { return S(() => a.get_accName(0)).Trim(); }
  static string Role(IAccessible a) { return S(() => a.get_accRole(0)); }

  static void Walk(IAccessible a, int d, Action<IAccessible> f) {
    if (a == null || d > 40) return;
    foreach (var k in Kids(a)) { f(k); Walk(k, d + 1, f); }
  }

  // Every element as "role|name", in document order.
  public static string[] Lines(IntPtr h) {
    var r = new List<string>();
    Walk(Root(h), 0, a => { var n = Name(a); if (n.Length > 0) r.Add(Role(a) + "|" + n); });
    return r.ToArray();
  }

  static IAccessible Find(IntPtr h, int role, string name) {
    IAccessible hit = null;
    Walk(Root(h), 0, a => {
      if (hit == null && (role == 0 || Role(a) == role.ToString()) && string.Equals(Name(a), name, StringComparison.OrdinalIgnoreCase)) hit = a;
    });
    return hit;
  }
  public static bool Has(IntPtr h, int role, string name) { return Find(h, role, name) != null; }
  public static bool Click(IntPtr h, int role, string name) {
    var a = Find(h, role, name);
    if (a == null) return false;
    try { a.accDoDefaultAction(0); return true; } catch { return false; }
  }
  // First editable text (role 42): focus it and set its value.
  public static bool Type(IntPtr h, string value) {
    IAccessible hit = null;
    Walk(Root(h), 0, a => { if (hit == null && Role(a) == "42") hit = a; });
    if (hit == null) return false;
    try { hit.accSelect(1 /* SELFLAG_TAKEFOCUS */, 0); } catch { }
    try { hit.set_accValue(0, value); return true; } catch { return false; }
  }
}
'@

# Compiling the helpers takes ~3 s, every start: compile once into a DLL named by the source's hash
# and load that afterwards (~50 ms). A changed source gets a new DLL.
$sha = [Security.Cryptography.SHA256]::Create()
$hash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($HelperSource))[0..7] | ForEach-Object { $_.ToString('x2') })
$dll = "$env:LOCALAPPDATA\forti-vpn\helpers-$hash.dll"
if (-not (Test-Path $dll)) {
  # compiled under a temp name, then moved: two backends starting at once don't load half a file
  $tmp = "$dll.$PID.tmp"
  Add-Type -ReferencedAssemblies Accessibility -TypeDefinition $HelperSource -OutputAssembly $tmp -OutputType Library
  Move-Item $tmp $dll -Force -ErrorAction SilentlyContinue
  Remove-Item $tmp -ErrorAction SilentlyContinue
  Get-ChildItem (Split-Path $dll) -Filter 'helpers-*.dll' | Where-Object FullName -ne $dll | Remove-Item -ErrorAction SilentlyContinue
}
if (-not ('Msaa' -as [type])) { Add-Type -Path $dll }

function TrayWindow {
  $p = @(Get-Process FortiTray -ErrorAction SilentlyContinue).Id
  if (-not $p) { return [IntPtr]::Zero }
  [Fw]::Find([int[]]$p, '#32770', 'FortiTray Desktop')
}
function AuthWindow {
  $p = @(Get-Process FortiClient -ErrorAction SilentlyContinue).Id
  if (-not $p) { return [IntPtr]::Zero }
  [Fw]::FindAuth([int[]]$p)
}
# The tunnel's adapter is hidden and FortiClient names it per connect: "SMX-REM-VPN-SMX", or
# "SMX-REM-VPN-SMX # 1" after a reconnect. Up one first. .NET's list, not Get-NetAdapter: that one
# goes through WMI and takes ~1.5 s a call; this ~5 ms once warm.
function Adapter {
  [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
    Where-Object { $_.Description -like 'Fortinet VPN-V*' -and $_.Name -like "$Tunnel*" } |
    Sort-Object { $_.OperationalStatus -ne 'Up' } | Select-Object -First 1
}
function IsUp { (Adapter).OperationalStatus -eq 'Up' }

function State {
  $a = Adapter
  $s = @{ type = 'state'; tunnel = $Tunnel; state = 'disconnected' }
  if (-not (TrayWindow)) { $s.state = 'no-forticlient' }
  elseif ($a.OperationalStatus -eq 'Up') {
    $s.state = 'connected'
    $s.ip = ($a.GetIPProperties().UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' } | Select-Object -First 1).Address.ToString()
    $st = $a.GetIPStatistics()
    $s.rx = [int64]$st.BytesReceived; $s.tx = [int64]$st.BytesSent
    # connected since: the tunnel's last DNS setup in the IKE log (the adapter itself has no start time)
    $line = Select-String -LiteralPath $IkeLog -Pattern 'Dns configuring' -ErrorAction SilentlyContinue | Select-Object -Last 1
    if ($line -and $line.Line -match '^\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)') {
      $s.since = ([datetime]::ParseExact($Matches[1], 'yyyy-MM-dd HH:mm:ss', $null)).ToString('o')
    }
  }
  elseif (AuthWindow) { $s.state = 'signing-in' }
  $s
}

$FcDir = 'C:\Program Files\Fortinet\FortiClient'
# Chromium pauses windows it thinks nobody sees (covered by others, in the background), and
# Microsoft's sign-in page then stalls: FortiClient runs with that turned off
$FcFlags = '--force-renderer-accessibility', '--disable-renderer-backgrounding',
  '--disable-background-timer-throttling', '--disable-backgrounding-occluded-windows'

# A FortiClient started from elsewhere (Start menu, tray) runs without those flags: restart it.
# Only before a connect, when there's no tunnel to lose.
function Restart-Unflagged {
  $main = Get-CimInstance Win32_Process -Filter "Name='FortiClient.exe'" |
    Where-Object { $_.CommandLine -notmatch '--type=' }
  if (-not $main -or @($main | Where-Object { $_.CommandLine -notmatch 'disable-backgrounding-occluded-windows' }).Count -eq 0) { return }
  Log 'restarting FortiClient with its flags'
  Get-Process FortiClient -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  for ($i = 0; $i -lt 50 -and (Get-Process FortiClient -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 100 }
}
function ConsoleWindow {
  $p = @(Get-Process FortiClient -ErrorAction SilentlyContinue).Id
  if (-not $p) { return [IntPtr]::Zero }
  [Fw]::Find([int[]]$p, 'Chrome_WidgetWin_1', 'FortiClient - ')
}

# The console window, hidden, on its VPN page. Starting it (or switching its page) shows it for a
# moment: hidden within ~20 ms, focus handed back.
function Console-Ready([IntPtr]$focus) {
  $h = ConsoleWindow
  $ready = { param($w) [Msaa]::Has($w, 43, 'Connect') -or [Msaa]::Has($w, 43, 'Disconnect') }
  if ($h -ne [IntPtr]::Zero -and (& $ready $h)) { return $h }
  # a FortiClient started from elsewhere fails to load its native module and never opens a window:
  # it has to run from its own folder (it loads FortiElevate.exe and its DLLs relative to it)
  Start-Process "$FcDir\FortiClient.exe" -WorkingDirectory $FcDir -ArgumentList ($FcFlags + 'fabricagent://navPage=vpn')
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.Elapsed.TotalSeconds -lt 30) {
    $h = ConsoleWindow
    if ($h -ne [IntPtr]::Zero -and [Fw]::IsWindowVisible($h)) { [void][Fw]::ShowWindow($h, 0); [void][Fw]::Refocus($focus) }
    if ($h -ne [IntPtr]::Zero -and (& $ready $h)) { return $h }
    Start-Sleep -Milliseconds 20
  }
  throw 'the FortiClient console did not come up'
}

function Click-Console([string]$button, [IntPtr]$focus) {
  $h = Console-Ready $focus
  if (-not [Msaa]::Click($h, 43, $button)) { throw "no '$button' button in FortiClient" }
}

# The tray menu's VPN entry (command 1000) is no use: it connects or disconnects according to the
# state when the menu was last opened, so posted on its own it is a no-op half the time.

# Windows Security's passkey dialog (chooser or "Something went wrong"): press its Cancel button.
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
function Cancel-PasskeyDialog {
  $A = [System.Windows.Automation.AutomationElement]
  $all = [System.Windows.Automation.Condition]::TrueCondition
  $done = $false
  foreach ($w in $A::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $all)) {
    if ($w.Current.Name -notmatch '^Windows(-| )(Security|Sicherheit)$') { continue }
    $b = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, $all) |
      Where-Object { $_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button -and $_.Current.Name -match '^(Cancel|Abbrechen)$' } |
      Select-Object -First 1
    $p = $null
    if ($b -and $b.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$p)) { $p.Invoke(); $done = $true }
  }
  $done
}

function Connect {
  if (IsUp) { Emit @{ type = 'done'; state = 'connected'; message = 'already connected' }; return }
  $focus = [Fw]::GetForegroundWindow()
  # hides FortiClient's windows and the passkey dialog the moment they show, until the end
  [Guard]::Start($focus)
  try { Connect-Guarded $focus } finally { [Guard]::Stop() }
}

function Connect-Guarded([IntPtr]$focus) {
  # a sign-in window left over from an earlier attempt: close it, or the console acts on that one
  $old = AuthWindow
  if ($old -ne [IntPtr]::Zero) {
    [void][Fw]::PostMessage($old, 0x0010 <# WM_CLOSE #>, [IntPtr]::Zero, [IntPtr]::Zero)
    for ($i = 0; $i -lt 50 -and (AuthWindow) -ne [IntPtr]::Zero; $i++) { Start-Sleep -Milliseconds 100 }
    Start-Sleep -Seconds 1
  }
  Emit @{ type = 'step'; message = 'Connecting' }
  Restart-Unflagged
  Click-Console 'Connect' $focus

  $auth = [IntPtr]::Zero
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.Elapsed.TotalSeconds -lt 40) {
    if (IsUp) { Emit @{ type = 'done'; state = 'connected' }; return }   # no sign-in needed
    $auth = AuthWindow
    if ($auth -ne [IntPtr]::Zero) { break }
    Start-Sleep -Milliseconds 20
  }
  if ($auth -eq [IntPtr]::Zero) { Emit @{ type = 'error'; message = 'FortiClient opened no sign-in window' }; return }
  Emit @{ type = 'step'; message = 'Signing in' }

  $typed = $null; $chose = $null; $trying = $null; $number = $null; $lastPage = ''; $dialogs = 0; $sw.Restart()
  while ($sw.Elapsed.TotalSeconds -lt 240) {
    if (IsUp) { Emit @{ type = 'done'; state = 'connected' }; return }
    # the window is followed by its handle: its title follows the page while it loads
    if (-not [Fw]::IsWindow($auth)) {
      # gone: FortiClient took the result (or the sign-in was cancelled); give the tunnel a moment
      for ($i = 0; $i -lt 30 -and -not (IsUp); $i++) { Start-Sleep -Milliseconds 500 }
      if (IsUp) { Emit @{ type = 'done'; state = 'connected' } } else { Emit @{ type = 'error'; message = 'sign-in window closed, VPN not up' } }
      return
    }
    $h = $auth
    if ([Guard]::Dialogs -gt $dialogs) { $dialogs = [Guard]::Dialogs; Emit @{ type = 'step'; message = 'Skipping the passkey' } }
    [void](Cancel-PasskeyDialog)   # backup, should the close not take: its Cancel button

    $page = [Msaa]::Lines($h)
    $text = $page -join "`n"
    # each new page into the log: the sign-in pages change, and this is how to see what it showed
    $short = ($page | Where-Object { $_ -notmatch 'https?://' } | Select-Object -Unique) -join ' / '
    if ($short -ne $lastPage) { $lastPage = $short; Log "page: $short" }
    # "Trying to sign you in" = Entra Seamless SSO: Kerberos against the domain controller, which is
    # only reachable through the VPN. It usually gives up after ~4 s, but some mornings it hangs for
    # minutes (2026-12-21/22). It can't succeed here: press its Cancel, which goes on to the email page.
    $ssoPage = $text -match "(?m)^20\|Trying to sign you in$"
    if (-not $ssoPage) { $trying = $null }
    if ($ssoPage) {
      if (-not $trying) { $trying = [Diagnostics.Stopwatch]::StartNew() }
      elseif ($trying.Elapsed.TotalSeconds -gt 3) {
        Log 'cancelling Seamless SSO'
        [void][Msaa]::Click($h, 30, 'Cancel'); $trying.Restart()
      }
    }
    # the email again only when the page is back to the empty form: while it says "Please wait"
    # it's working, and entering the email again starts it over
    elseif ($text -match "(?m)^42\|Enter your email" -and $text -match "(?m)^43\|Next$" -and $text -notmatch "(?m)^48\|Please wait" -and
        (-not $typed -or $typed.Elapsed.TotalSeconds -gt 15)) {
      $email = Email
      Emit @{ type = 'step'; message = "Entering $email" }
      [void][Msaa]::Type($h, $email); Start-Sleep -Milliseconds 300
      [void][Msaa]::Click($h, 43, 'Next'); $typed = [Diagnostics.Stopwatch]::StartNew()
    }
    elseif ($text -match "(?m)^43\|Approve a request on my Microsoft Authenticator app$" -and (-not $chose -or $chose.Elapsed.TotalSeconds -gt 8)) {
      Emit @{ type = 'step'; message = 'Choosing the Authenticator push' }
      [void][Msaa]::Click($h, 43, 'Approve a request on my Microsoft Authenticator app'); $chose = [Diagnostics.Stopwatch]::StartNew()
    }
    elseif ($text -match "(?m)^43\|Sign in another way$|^41\|Sign in another way$" -and $text -match 'Face, fingerprint, PIN or security key' -and $text -notmatch 'Choose a way to sign in') {
      # passkey page with no dialog left: go to the list of methods
      [void][Msaa]::Click($h, 0, 'Sign in another way')
    }
    elseif ($text -match 'Enter the number if prompted') {
      # the number: a bare 2-3 digit text right after the instruction
      $n = $page | Where-Object { $_ -match '^41\|(\d{2,3})$' } | ForEach-Object { $_.Split('|')[1] } | Select-Object -First 1
      if ($n -and $n -ne $number) { $number = $n; Emit @{ type = 'number'; number = $n } }
    }
    elseif ($text -match "(?m)^43\|Yes$" -and $text -match 'Stay signed in') { [void][Msaa]::Click($h, 43, 'Yes') }
    elseif ($text -match "doesn't exist|Your account or password is incorrect|request was denied|We didn't hear from you|Request denied") {
      $msg = ($page | Where-Object { $_ -match "doesn't exist|incorrect|denied|didn't hear" } | Select-Object -First 1) -replace '^\d+\|', ''
      Emit @{ type = 'error'; message = $msg }
    }
    Start-Sleep -Milliseconds 500
  }
  # the sign-in window would stay, hidden
  if ([Fw]::IsWindow($auth)) { [void][Fw]::PostMessage($auth, 0x0010 <# WM_CLOSE #>, [IntPtr]::Zero, [IntPtr]::Zero) }
  Emit @{ type = 'error'; message = 'timed out waiting for the approval' }
}

function Disconnect {
  if (-not (IsUp)) { Emit @{ type = 'done'; state = 'disconnected'; message = 'not connected' }; return }
  Emit @{ type = 'step'; message = 'Disconnecting' }
  Click-Console 'Disconnect' ([Fw]::GetForegroundWindow())
  for ($i = 0; $i -lt 40 -and (IsUp); $i++) { Start-Sleep -Milliseconds 250 }
  if (IsUp) { Emit @{ type = 'error'; message = 'still connected after 10 s' } } else { Emit @{ type = 'done'; state = 'disconnected' } }
}

try {
  switch ($Action) {
    'status' { Emit (State) }
    'watch' { while ($true) { Emit (State); Start-Sleep -Seconds 2 } }
    'connect' { Connect }
    'disconnect' { Disconnect }
    'cancel' {
      $h = AuthWindow
      if ($h -ne [IntPtr]::Zero) { [void][Fw]::PostMessage($h, 0x0010 <# WM_CLOSE #>, [IntPtr]::Zero, [IntPtr]::Zero) }
      Emit @{ type = 'done'; state = 'cancelled' }
    }
  }
} catch {
  Emit @{ type = 'error'; message = $_.Exception.Message }
  exit 1
}
