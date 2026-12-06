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


function Win() { $A::RootElement.FindFirst($TS::Children, (New-Object $PC($A::ProcessIdProperty, $script:p.Id))) }
function Texts() { $w = Win; if (-not $w) { return @() }; @($w.FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Text))) | ForEach-Object { $_.Current.Name } | Where-Object { $_ }) }
function BtnByName($name) { $w = Win; if (-not $w) { return $null }; $w.FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, $name))))) }
function BtnById($id) { $w = Win; if (-not $w) { return $null }; $w.FindFirst($TS::Descendants, (New-Object $PC($A::AutomationIdProperty, $id))) }
function Invoke-El($e) { try { $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch { $b = $e.Current.BoundingRectangle; [void][SW]::SetCursorPos([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2)); Start-Sleep -Milliseconds 300; [SW]::mouse_event(0x0002,0,0,0,[UIntPtr]::Zero); [SW]::mouse_event(0x0004,0,0,0,[UIntPtr]::Zero) } }
function WaitText($needle, $secs) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt $secs) { if (@(Texts) | Where-Object { $_ -like "*$needle*" }) { return [math]::Round($sw.Elapsed.TotalSeconds, 1) }; Start-Sleep -Milliseconds 250 }; return $null }
function Start-App() {
  $script:p = Start-Process -FilePath $exe.FullName -PassThru
  $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt 60) { $script:p.Refresh(); if ($script:p.HasExited -or $script:p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 500 }
  Start-Sleep -Seconds 2
  [void][SW]::SetWindowPos($script:p.MainWindowHandle, [IntPtr]::Zero, 0, 0, 0, 0, 0x0015); Start-Sleep -Milliseconds 400
}
function Stop-App() { if ($script:p -and -not $script:p.HasExited) { $script:p.CloseMainWindow() | Out-Null; if (-not $script:p.WaitForExit(5000)) { $script:p.Kill() } } }

$storeDir = Join-Path $env:LOCALAPPDATA 'CTWLauncher'
$store = Join-Path $storeDir 'store.json'
$exe = Get-ChildItem -Recurse src/StartApp.App/bin/Release -Filter StartApp.App.exe | Select-Object -First 1
New-Item -ItemType Directory -Force 'C:\Demo' | Out-Null
'דוגמה לקובץ' | Out-File -Encoding utf8 'C:\Demo\notes.txt'
function Reset-Store($json) { Stop-App; if (Test-Path $storeDir) { Remove-Item -Recurse -Force $storeDir }; New-Item -ItemType Directory -Force $storeDir | Out-Null; if ($json) { $json | Out-File -Encoding utf8 $store } }
function Dismiss() { try { $d = (Win).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'לא עכשיו'))); if ($d) { $d.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds 700 } } catch {} }
function Shot($name, [bool]$keepCursor = $false, [bool]$dismiss = $true) {
  if ($dismiss) { Dismiss }
  $script:p.Refresh(); $h = $script:p.MainWindowHandle; if ($h -eq 0) { L "no window for $name"; return }
  [void][SW]::SetWindowPos($h, [IntPtr](-1), 0, 0, 0, 0, 0x0003); Start-Sleep -Milliseconds 300
  if (-not $keepCursor) { [void][SW]::SetCursorPos(5, 5); Start-Sleep -Milliseconds 300 }
  $r = New-Object SW+R; [void][SW]::GetWindowRect($h, [ref]$r); $w = $r.Rt - $r.L; $hh = $r.B - $r.T
  $f = "$OutDir/shots/$name.png"
  $bmp = New-Object System.Drawing.Bitmap $w, $hh; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size); $bmp.Save("$PWD/$f"); L "shot $f ${w}x${hh}"
}
function ByName($n) { $w = Win; if (-not $w) { return $null }; $w.FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, $n))) }
function RootByName($n) { ([System.Windows.Automation.AutomationElement]::RootElement).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, $n))) }
function SetT($n, $v) { $e = ByName $n; if ($e) { $e.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($v); Start-Sleep -Milliseconds 400; return $true }; return $false }
function Click($n, $ms = 900) { $e = ByName $n; if ($e) { Invoke-El $e; Start-Sleep -Milliseconds $ms; return $true }; return $false }
function Wheel($x, $y, $n) { [void][SW]::SetCursorPos($x, $y); for ($k = 0; $k -lt $n; $k++) { [SW]::mouse_event(0x0800, 0, 0, [uint32]4294966696, [UIntPtr]::Zero); Start-Sleep -Milliseconds 120 }; Start-Sleep -Milliseconds 400 }
function WheelUp($x, $y, $n) { [void][SW]::SetCursorPos($x, $y); for ($k = 0; $k -lt $n; $k++) { [SW]::mouse_event(0x0800, 0, 0, [uint32]600, [UIntPtr]::Zero); Start-Sleep -Milliseconds 120 }; Start-Sleep -Milliseconds 400 }
function RightClickText($t) { $e = (Win).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Text)), (New-Object $PC($A::NameProperty, $t))))); if (-not $e) { return $false }; $b = $e.Current.BoundingRectangle; [void][SW]::SetCursorPos([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2)); Start-Sleep -Milliseconds 300; [SW]::mouse_event(0x0008,0,0,0,[UIntPtr]::Zero); [SW]::mouse_event(0x0010,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 800; return $true }
function MouseClick($e) { $b = $e.Current.BoundingRectangle; [void][SW]::SetCursorPos([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2)); Start-Sleep -Milliseconds 300; [SW]::mouse_event(0x0002,0,0,0,[UIntPtr]::Zero); [SW]::mouse_event(0x0004,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 900 }
function LaunchFromPicker() { $b = ByName 'Confirm opening selection'; if ($b) { Invoke-El $b } else { L 'no picker launch button' } }
function Clear-Ext() { Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; try { (New-Object -ComObject Shell.Application).Windows() | ForEach-Object { $_.Quit() } } catch {}; Start-Sleep -Milliseconds 700; try { (Win).SetFocus() } catch {}; Start-Sleep -Milliseconds 300 }
function Step($name, [scriptblock]$b) { try { & $b; L "STEP ok $name" } catch { L "STEP FAIL $name :: $_" } }
function Seed($items, $members, $wsName) { $seed = [ordered]@{ schemaVersion = 7; items = $items; workspaces = @([ordered]@{ id = 'w1'; name = $wsName; items = $members; createdAt = '2026-12-01T00:00:00Z' }) }; ($seed | ConvertTo-Json -Depth 8) }

$items = [ordered]@{
  a = [ordered]@{ id = 'a'; type = 'program'; name = 'notepad'; target = 'C:\Windows\System32\notepad.exe' }
  b = [ordered]@{ id = 'b'; type = 'file'; name = 'notes.txt'; target = 'C:\Demo\notes.txt' }
  c = [ordered]@{ id = 'c'; type = 'folder'; name = 'Demo'; target = 'C:\Demo' }
}
$ok = @([ordered]@{ itemId = 'a'; id = 'm_a' }, [ordered]@{ itemId = 'b'; id = 'm_b' }, [ordered]@{ itemId = 'c'; id = 'm_c' })
Reset-Store (Seed $items $ok 'דוגמה')
$env:CTW_SHOT_UPDATE = '1'
Step 'popup' {
  Start-App
  [void](WaitText 'עדכון חדש זמין' 20)
  Start-Sleep -Milliseconds 800
  Shot '13-ctw-update-popup' $false $false
  $dm = RootByName 'Dismiss update and continue'; if ($dm) { Invoke-El $dm } else { L 'no dismiss' }
  Start-Sleep -Milliseconds 500
  $n = ByName 'הגדרות'; if ($n) { Invoke-El $n; Start-Sleep -Milliseconds 1200 } else { L 'no settings button' }
  for ($i = 0; $i -lt 30; $i++) {
    $e = BtnById 'UpdateNowButton'
    if ($e -and -not $e.Current.IsOffscreen -and $e.Current.BoundingRectangle.Y -gt 150 -and $e.Current.BoundingRectangle.Y -lt 440) { L 'update now visible'; break }
    Wheel 450 300 1
  }
  Shot '12-ctw-update-settings-available' $false $false
}

Remove-Item Env:CTW_SHOT_UPDATE -ErrorAction SilentlyContinue
Add-Type -AssemblyName System.Windows.Forms
Start-Sleep -Seconds 3
Reset-Store (Seed $items $ok 'דוגמה')
Step 'verify' {
  Start-App; Dismiss
  Shot 'v1-home' $false $false
  [void](RightClickText 'דוגמה'); Start-Sleep -Milliseconds 700
  Shot 'v2-home-rightclick' $true $false
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 400
  $c = ByName 'Capture'; if ($c) { try { $c.SetFocus() } catch {}; Start-Sleep -Milliseconds 400; [System.Windows.Forms.SendKeys]::SendWait('+{F10}'); Start-Sleep -Milliseconds 800 } else { L 'no capture btn' }
  Shot 'v3-home-shiftf10' $true $false
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 400
  $d = ByName 'הצגת פרטים ←'; if (-not $d) { $d = BtnByName 'הצגת פרטים ←' }; if ($d) { MouseClick $d; Start-Sleep -Milliseconds 1200 } else { L 'no details btn' }
  Shot 'v4-details' $false $false
  $h = ByName 'בית'; if ($h) { MouseClick $h; Start-Sleep -Milliseconds 900 }
  $c = ByName 'Capture'; if ($c) { MouseClick $c; Start-Sleep -Milliseconds 900 }
  Shot 'v5-capture-menu' $true $false
}
Stop-App
Get-ChildItem "$OutDir/shots" | ForEach-Object { L ("file " + $_.Name + " " + $_.Length) }
L 'DONE'
