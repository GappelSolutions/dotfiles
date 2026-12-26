# Registers vis with Explorer, per user: in "Open with", and as the default for the text formats
# below. Opens maximized in a Rex app of its own through .local\bin\vis-open.ps1. Re-run after
# moving Rex or the profile.
#
#   pwsh -NoProfile -ExecutionPolicy Bypass -File win-host\register-vis.ps1
#
# An app picked with "Always" (Explorer's UserChoice) still wins over this default; pick vis there.
$ErrorActionPreference = 'Stop'

# Named when Rio ran it. Kept: an "Always" pick (.csv's) points at it by name, behind a hash
$progId = 'Rio.Vis'
$rex = "$env:LOCALAPPDATA\Superlogical\Rex\rex.exe"
$visOpen = "$env:USERPROFILE\.local\bin\vis-open.ps1"
$exts = -split '
  .adoc .bash .bat .c .cc .cfg .cjs .cmd .conf .cpp .cs .csproj .css .csv .diff .dockerfile .env
  .fish .fs .fsproj .gitignore .go .graphql .h .hpp .htm .html .ini .java .js .json .jsonc .jsx .kt
  .less .log .lua .markdown .md .mjs .nix .patch .php .properties .props .proto .ps1 .psd1 .psm1 .py
  .rb .rs .rst .sass .scss .sh .sln .sql .svelte .swift .targets .tf .tfvars .toml .ts .tsx .txt .vim
  .vue .xml .yaml .yml .zsh
'

foreach ($f in $rex, $visOpen) { if (-not (Test-Path $f)) { throw "$f is missing" } }

# CreateSubKey opens existing keys as they are; New-Item -Force would empty them
function Key($path) { [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("Software\Classes\$path") }

$icon = "`"$rex`",0"
(Key $progId).SetValue('', 'vis')
(Key $progId).SetValue('FriendlyTypeName', 'vis')
(Key "$progId\DefaultIcon").SetValue('', $icon)
(Key "$progId\Application").SetValue('ApplicationName', 'vis')
(Key "$progId\Application").SetValue('ApplicationIcon', $icon)
(Key "$progId\shell\open").SetValue('FriendlyAppName', 'vis')
# vis-open.ps1 waits for vis; conhost --headless hides pwsh's own console
$cmd = Key "$progId\shell\open\command"
$cmd.SetValue('', ('conhost.exe --headless "%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe" -NoProfile ' +
  '-NonInteractive -File "%USERPROFILE%\.local\bin\vis-open.ps1" "%1"'), 'ExpandString')

foreach ($ext in $exts) {
  (Key $ext).SetValue('', $progId)
  (Key "$ext\OpenWithProgids").SetValue($progId, [byte[]]@(), 'None')
}

# Explorer caches associations until told they changed (SHCNE_ASSOCCHANGED)
Add-Type -Namespace Win32 -Name Shell -MemberDefinition '[DllImport("shell32.dll")] public static extern void SHChangeNotify(int e, uint f, IntPtr a, IntPtr b);'
[Win32.Shell]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
"vis registered for $($exts.Count) extensions"
