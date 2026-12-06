# Real app: alias (כינוי) shown on the item with the original name small beneath; edit form shows the original name read-only.
param([string]$OutDir = 'alias-out')
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force "$OutDir/shots" | Out-Null
$log = "$OutDir/log.txt"
function L($m) { $l = "[{0:HH:mm:ss.fff}] {1}" -f (Get-Date), $m; $l; $l | Out-File -Append -Encoding utf8 $log }
$results = New-Object System.Collections.ArrayList
function Check($name, $ok, $detail) { [void]$results.Add([ordered]@{ name = $name; ok = [bool]$ok; detail = "$detail" }); L ("CHECK {0} {1} :: {2}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $name, $detail) }
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class W2 { [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h); }'
Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class SW { [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Rt, B; } [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r); [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int cx, int cy, uint f); [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y); [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, UIntPtr e); }'
$A = [System.Windows.Automation.AutomationElement]; $CT = [System.Windows.Automation.ControlType]; $PC = [System.Windows.Automation.PropertyCondition]; $TS = [System.Windows.Automation.TreeScope]


$storeDir = Join-Path $env:LOCALAPPDATA 'CTWLauncher'; if (Test-Path $storeDir) { Remove-Item -Recurse -Force $storeDir }
New-Item -ItemType Directory -Force $storeDir | Out-Null
$store = Join-Path $storeDir 'store.json'
$items = [ordered]@{
  a = [ordered]@{ id = 'a'; type = 'link'; name = 'GitHub'; target = 'https://github.com/' }
  b = [ordered]@{ id = 'b'; type = 'link'; name = 'Example Domain'; target = 'https://example.com/' }
  c = [ordered]@{ id = 'c'; type = 'file'; name = 'report.txt'; target = 'C:\Windows\win.ini' }
}
$members = @([ordered]@{ itemId = 'a'; id = 'm_a'; name = 'הריפו שלי' }, [ordered]@{ itemId = 'b'; id = 'm_b' }, [ordered]@{ itemId = 'c'; id = 'm_c'; name = 'הגדרות ישנות' })
$seed = [ordered]@{ schemaVersion = 7; items = $items; workspaces = @([ordered]@{ id = 'w1'; name = 'Alias test'; items = $members; createdAt = '2026-11-30T00:00:00Z' }) }
$seed | ConvertTo-Json -Depth 8 | Out-File -Encoding utf8 $store
function StoreObj() { Get-Content $store -Raw -Encoding UTF8 | ConvertFrom-Json }
$exe = Get-ChildItem -Recurse src/StartApp.App/bin/Release -Filter StartApp.App.exe | Select-Object -First 1
$script:shot = 0
function Shot($tag) {
  try { $d = (Win).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'לא עכשיו'))); if ($d) { $ip = $d.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern); $ip.Invoke(); Start-Sleep -Milliseconds 800; L 'dismissed notice' } } catch { L "dismiss failed: $_" }
  $script:p.Refresh(); $h = $script:p.MainWindowHandle; if ($h -eq 0) { return }
  [void][SW]::SetCursorPos(5, 5); Start-Sleep -Milliseconds 300
  $r = New-Object SW+R; [void][SW]::GetWindowRect($h, [ref]$r); $w = $r.Rt - $r.L; $hh = $r.B - $r.T; if ($w -le 0 -or $hh -le 0) { return }
  $script:shot++; $f = "$OutDir/shots/{0:00}-$tag.png" -f $script:shot
  $bmp = New-Object System.Drawing.Bitmap $w, $hh; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size); $bmp.Save("$PWD/$f"); L "shot $f ${w}x${hh}"
}
function Win() { $A::RootElement.FindFirst($TS::Children, (New-Object $PC($A::ProcessIdProperty, $script:p.Id))) }
function Texts() { $w = Win; if (-not $w) { return @() }; @($w.FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Text))) | ForEach-Object { $_.Current.Name } | Where-Object { $_ }) }
function BtnByName($name) { $w = Win; if (-not $w) { return $null }; $w.FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, $name))))) }
function BtnById($id) { $w = Win; if (-not $w) { return $null }; $w.FindFirst($TS::Descendants, (New-Object $PC($A::AutomationIdProperty, $id))) }
function Invoke-El($e) { $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }
function WaitText($needle, $secs) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt $secs) { if (@(Texts) | Where-Object { $_ -like "*$needle*" }) { return [math]::Round($sw.Elapsed.TotalSeconds, 1) }; Start-Sleep -Milliseconds 250 }; return $null }
function Start-App() {
  $script:p = Start-Process -FilePath $exe.FullName -PassThru
  $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt 60) { $script:p.Refresh(); if ($script:p.HasExited -or $script:p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 500 }
  Start-Sleep -Seconds 2
  [void][SW]::SetWindowPos($script:p.MainWindowHandle, [IntPtr]::Zero, 0, 0, 0, 0, 0x0015); Start-Sleep -Milliseconds 400
}
function Stop-App() { if ($script:p -and -not $script:p.HasExited) { $script:p.CloseMainWindow() | Out-Null; if (-not $script:p.WaitForExit(5000)) { $script:p.Kill() } } }
function SyncViaMenu($needle) {
  # rows are not UIA elements; right-click the address text of the row (inside the row, so the row menu opens)
  $t = (Win).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Text)), (New-Object $PC($A::NameProperty, $needle)))))
  if (-not $t) { L "address text not found: $needle" | Out-Null; return $null }
  $b = $t.Current.BoundingRectangle; [void][SW]::SetCursorPos([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2)); Start-Sleep -Milliseconds 300
  [SW]::mouse_event(0x0008,0,0,0,[UIntPtr]::Zero); [SW]::mouse_event(0x0010,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 700
  Shot 'B-after-rightclick' | Out-Null
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $mi = $root.FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'סנכרן שם ואייקון')))
  if (-not $mi) { $mi = (Win).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'סנכרן שם ואייקון'))) }
  return $mi
}
function EdgeRunning() { [bool](Get-Process msedge -ErrorAction SilentlyContinue) }

function Texts() { $w = Win; if (-not $w) { return @() }; @($w.FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Text))) | ForEach-Object { $_.Current.Name } | Where-Object { $_ }) }
function BtnByName($name) { $w = Win; if (-not $w) { return $null }; $w.FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, $name))))) }
function BtnById($id) { $w = Win; if (-not $w) { return $null }; $w.FindFirst($TS::Descendants, (New-Object $PC($A::AutomationIdProperty, $id))) }
function Invoke-El($e) { $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }
function WaitText($needle, $secs) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt $secs) { if (@(Texts) | Where-Object { $_ -like "*$needle*" }) { return [math]::Round($sw.Elapsed.TotalSeconds, 1) }; Start-Sleep -Milliseconds 250 }; return $null }
function Start-App() {
  $script:p = Start-Process -FilePath $exe.FullName -PassThru
  $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt 60) { $script:p.Refresh(); if ($script:p.HasExited -or $script:p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 500 }
  Start-Sleep -Seconds 2
  [void][SW]::SetWindowPos($script:p.MainWindowHandle, [IntPtr]::Zero, 0, 0, 0, 0, 0x0015); Start-Sleep -Milliseconds 400
}
function Stop-App() { if ($script:p -and -not $script:p.HasExited) { $script:p.CloseMainWindow() | Out-Null; if (-not $script:p.WaitForExit(5000)) { $script:p.Kill() } } }
function SyncViaMenu($needle) {
  # rows are not UIA elements; right-click the address text of the row (inside the row, so the row menu opens)
  $t = (Win).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Text)), (New-Object $PC($A::NameProperty, $needle)))))
  if (-not $t) { L "address text not found: $needle" | Out-Null; return $null }
  $b = $t.Current.BoundingRectangle; [void][SW]::SetCursorPos([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2)); Start-Sleep -Milliseconds 300
  [SW]::mouse_event(0x0008,0,0,0,[UIntPtr]::Zero); [SW]::mouse_event(0x0010,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 700
  Shot 'B-after-rightclick' | Out-Null
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $mi = $root.FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'סנכרן שם ואייקון')))
  if (-not $mi) { $mi = (Win).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'סנכרן שם ואייקון'))) }
  return $mi
}

try {
  Start-App
  Check 'app started' (-not $script:p.HasExited -and $script:p.MainWindowHandle -ne 0) ''
  $ws = BtnById 'WorkspaceTitle'; if ($ws) { Invoke-El $ws; Start-Sleep -Milliseconds 1200 }
  $nn = BtnByName 'לא עכשיו'; if ($nn) { Invoke-El $nn; Start-Sleep -Milliseconds 800 }
  $t = @(Texts)
  Check 'alias is shown big on the item' ($t -contains 'הריפו שלי') ($t -join ' | ')
  Check 'original name is shown small beneath the alias' ($t -contains 'GitHub') ''
  Check 'an item with no alias shows its own name once' (@($t | Where-Object { $_ -eq 'Example Domain' }).Count -eq 1) ''
  Shot 'details-with-alias'
  # open the item editor from the right-click menu of the first item
  $addr = (Win).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Text)), (New-Object $PC($A::NameProperty, 'https://github.com/')))))
  if ($addr) {
    $b = $addr.Current.BoundingRectangle; [void][SW]::SetCursorPos([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2)); Start-Sleep -Milliseconds 300
    [SW]::mouse_event(0x0008,0,0,0,[UIntPtr]::Zero); [SW]::mouse_event(0x0010,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 700
    $mi = ([System.Windows.Automation.AutomationElement]::RootElement).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'ערוך')))
    if ($mi) { Invoke-El $mi; Start-Sleep -Milliseconds 1000 }
  }
  $nameBox = (Win).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'Edit item name')))
  Check 'edit form has the alias field holding the alias' ($nameBox -and $nameBox.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value -eq 'הריפו שלי') ''
  $orig = (Win).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'Item original name')))
  Check 'edit form shows the original name read-only' ($null -ne $orig) ''
  Shot 'edit-form'
  # Flow 2: add an alias to an item that has none
  $cn = BtnByName 'Cancel item edit'; if (-not $cn) { $cn = BtnById 'Cancel item edit' }
  if ($cn) { Invoke-El $cn; Start-Sleep -Milliseconds 800 }
  $addr2 = (Win).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Text)), (New-Object $PC($A::NameProperty, 'https://example.com/')))))
  if ($addr2) {
    $b = $addr2.Current.BoundingRectangle; [void][SW]::SetCursorPos([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2)); Start-Sleep -Milliseconds 300
    [SW]::mouse_event(0x0008,0,0,0,[UIntPtr]::Zero); [SW]::mouse_event(0x0010,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 700
    Shot 'C-rowmenu-example'
    $mi = ([System.Windows.Automation.AutomationElement]::RootElement).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'ערוך')))
    if ($mi) { Invoke-El $mi; Start-Sleep -Milliseconds 1000 }
  }
  Shot 'D-edit-empty-alias'
  $nb = (Win).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'Edit item name')))
  if ($nb) { $nb.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue('האתר לדוגמה'); Start-Sleep -Milliseconds 600 }
  Shot 'E-alias-typed'
  $sv = (Win).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'Save item edit')))
  if ($sv) { Invoke-El $sv; Start-Sleep -Milliseconds 1200 }
  $t2 = @(Texts)
  Check 'new alias shown big and original name small beneath' (($t2 -contains 'האתר לדוגמה') -and ($t2 -contains 'Example Domain')) ($t2 -join ' | ')
  Shot 'F-after-save'
}
catch { L "SCRIPT ERROR: $_" ; Check 'script completed' $false "$_" }
finally { Stop-App }
$results | ConvertTo-Json -Depth 4 | Out-File -Encoding utf8 "$OutDir/checks.json"
$fail = @($results | Where-Object { -not $_.ok }).Count
L "DONE checks=$($results.Count) failed=$fail"
