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
$seed = [ordered]@{ schemaVersion = 7; items = [ordered]@{}; workspaces = @() }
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


function ByName($n) { (Win).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, $n))) }
function SetT($n, $v) { $e = ByName $n; if ($e) { $e.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($v); Start-Sleep -Milliseconds 400; return $true }; return $false }
function Click($n, $ms = 900) { $e = ByName $n; if ($e) { Invoke-El $e; Start-Sleep -Milliseconds $ms; return $true }; return $false }
try {
  Start-App
  $nn = BtnByName 'לא עכשיו'; if ($nn) { Invoke-El $nn }
  Check 'new environment button clicked' (Click 'New workspace button' 1200) ''
  Check 'environment name typed' (SetT 'Workspace name' 'סביבת בדיקה') ''
  Check 'step 1 to 2' (Click 'Create next step' 1000) ''
  Check 'step 2 to 3' (Click 'Create next step' 1000) ''
  Shot 'G-create-step3-empty'
  $hasAlias = $null -ne (ByName 'Item name')
  Check 'step 3 has an item name (alias) field' $hasAlias ''
  Check 'target typed' (SetT 'Item target' 'https://example.com/') ''
  Check 'alias typed' (SetT 'Item name' 'האתר שלי') ''
  Shot 'H-create-step3-alias-typed'
  Check 'item added' (Click 'Add item' 1000) ''
  Shot 'I-create-step3-item-added'
  [void][SW]::SetCursorPos(600, 300); for ($k=0; $k -lt 6; $k++) { [SW]::mouse_event(0x0800,0,0,[uint32]4294966696,[UIntPtr]::Zero); Start-Sleep -Milliseconds 150 }; Start-Sleep -Milliseconds 500
  Shot 'I2-create-step3-list-of-added-items'
  Check 'create clicked' (Click 'Create workspace' 1500) ''
  Shot 'J-environment-after-create'
  $ws = BtnById 'WorkspaceTitle'; if ($ws) { Invoke-El $ws; Start-Sleep -Milliseconds 1200 }
  Shot 'K-environment-details'
  $t = @(Texts); L ("texts: " + ($t -join ' | '))
  Check 'alias shown big and original name small after create' (($t -contains 'האתר שלי') -and ($t -contains 'Example Domain')) ($t -join ' | ')
}
catch { L "SCRIPT ERROR: $_" ; Check 'script completed' $false "$_" }
finally { Stop-App }
$results | ConvertTo-Json -Depth 4 | Out-File -Encoding utf8 "$OutDir/checks.json"
L "DONE"
