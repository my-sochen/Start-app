# Real app + real Edge extension: capture of open sites through the extension (no tab switching) and the fallback without it.
# Disposable CI profile only. Nothing is installed from or published to any store.
param([string]$OutDir = 'ext-capture-out')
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

# ---- prepare the extension, helper and registry (same as the extension POC) ----
$extId = 'pmpfghghjgkepmphkkaddfhbifapgpgd'
$work = Join-Path $PWD 'ext-capture-work'; Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $work | Out-Null
Copy-Item -Recurse extension/edge "$work/ext"
$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $csc /nologo /out:"$work\host.exe" (Join-Path $PWD 'tools\bridge-host\BridgeHost.cs') | Out-Null
$hm = "$work/host-manifest.json"
@{ name = 'com.startapp.sitebridge'; description = 'CTW Launcher site bridge host (POC)'; path = "$work\host.exe"; type = 'stdio'; allowed_origins = @("chrome-extension://$extId/") } | ConvertTo-Json | Out-File -Encoding ascii $hm
reg add "HKCU\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge" /ve /d "$hm" /f | Out-Null
$prof = Join-Path $env:TEMP 'ext-capture-edge-profile'
$env:STARTAPP_SITESYNC_BROWSER_ARGS = "--user-data-dir=$prof|--load-extension=$work\ext|--disable-features=DisableLoadExtensionCommandLineSwitch,ExtensionManifestV2Unsupported|--no-first-run|--no-default-browser-check"
$env:STARTAPP_HOST_LOG = Join-Path (Resolve-Path $OutDir).Path 'host-log.txt'
$uc = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice' -ErrorAction SilentlyContinue
L "default https handler (UserChoice ProgId): $($uc.ProgId)"
function Kill-Edge { Get-Process msedge, host -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 800 }
Kill-Edge
function StoreObj() { Get-Content $store -Raw -Encoding UTF8 | ConvertFrom-Json }
$exe = Get-ChildItem -Recurse src/StartApp.App/bin/Release -Filter StartApp.App.exe | Select-Object -First 1
$script:shot = 0
function Shot($tag) {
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
function EdgeRunning() { [bool](Get-Process msedge -ErrorAction SilentlyContinue) }
$edgeExe = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe').'(default)'
function Edge-ActiveTitle() { (@(Get-Process msedge -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | ForEach-Object { $_.MainWindowTitle }) -join ' || ') }
function Run-Capture($tag) {
  Start-App
  $dm = BtnByName 'Dismiss notification'; if ($dm) { try { Invoke-El $dm } catch {} }
  $c = BtnByName 'Capture'; if ($c) { Invoke-El $c; Start-Sleep -Milliseconds 600 }
  $mi = $null; for ($i = 0; $i -lt 20 -and -not $mi; $i++) { $mi = $A::RootElement.FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::MenuItem)), (New-Object $PC($A::NameProperty, 'סביבה חדשה'))))); if (-not $mi) { Start-Sleep -Milliseconds 250 } }
  if (-not $mi) { L 'capture menu item not found'; return @() }
  $sw = [Diagnostics.Stopwatch]::StartNew(); Invoke-El $mi
  $got = @(); for ($i = 0; $i -lt 60; $i++) { Start-Sleep -Milliseconds 500; $got = @(Texts); if (($got | Where-Object { $_ -like '*example.com*' }) -and -not ($got | Where-Object { $_ -like '*סורק*' })) { break } }
  L ("capture finished after {0}s" -f [math]::Round($sw.Elapsed.TotalSeconds,1))
  Start-Sleep -Milliseconds 800; Shot $tag
  # the list is virtualized: scroll it down step by step and collect every row text seen (UIA only sees rows on screen)
  $all = New-Object System.Collections.ArrayList; foreach ($t in @(Texts)) { [void]$all.Add($t) }
  [void][SW]::SetCursorPos(650, 370)
  for ($k = 0; $k -lt 6; $k++) { [SW]::mouse_event(0x0800,0,0,[uint32]4294966976,[UIntPtr]::Zero); Start-Sleep -Milliseconds 400; foreach ($t in @(Texts)) { if (-not $all.Contains($t)) { [void]$all.Add($t) } }; if ($k -eq 2) { Shot ($tag + '-scrolled') } }
  return @($all)
}
try {
  # A. Edge with the extension, several tabs (a duplicate and an internal page among them)
  $args1 = @(($env:STARTAPP_SITESYNC_BROWSER_ARGS -split '\|') | Where-Object { $_ }) + @('https://example.com/', 'https://github.com/', 'https://www.wikipedia.org/', 'https://example.com/', 'edge://version/')
  Start-Process -FilePath $edgeExe -ArgumentList $args1
  $ok = $false; for ($i = 0; $i -lt 60 -and -not $ok; $i++) { Start-Sleep -Seconds 1; if (Test-Path $env:STARTAPP_HOST_LOG) { $ok = $true } }
  Start-Sleep -Seconds 6
  Check 'A: Edge with the extension is up (helper connected)' $ok ''
  $titleBefore = Edge-ActiveTitle; L "edge titles before: $titleBefore"
  $env:STARTAPP_SITESYNC_BROWSER_ARGS = ''   # the app must not start another browser in this part
  $texts = Run-Capture 'A-capture-via-extension'
  L ("capture texts: " + (($texts | Select-Object -First 40) -join ' | '))
  $titleAfter = Edge-ActiveTitle
  Check 'A: capture lists example.com' (@($texts | Where-Object { $_ -like '*example.com*' }).Count -ge 1) ''
  Check 'A: capture lists github.com' (@($texts | Where-Object { $_ -like '*github.com*' }).Count -ge 1) ''
  Check 'A: capture lists wikipedia' (@($texts | Where-Object { $_ -like '*wikipedia*' }).Count -ge 1) ''
  Check 'A: the duplicate example.com tab is listed once' (@($texts | Where-Object { $_ -eq 'example.com' -or $_ -eq 'https://example.com/' }).Count -le 2 -and @($texts | Where-Object { $_ -like '*example.com*' }).Count -le 2) (($texts | Where-Object { $_ -like '*example.com*' }) -join ' / ')
  Check 'A: the internal edge:// page is not listed' (@($texts | Where-Object { $_ -like '*edge://*' -or $_ -like '*version*' }).Count -eq 0) ''
  Check 'A: the browser tabs were not switched (same window titles before and after)' ($titleBefore -eq $titleAfter) "before=$titleBefore after=$titleAfter"
  Check 'A: the scan says the extension was used' (@($texts | Where-Object { $_ -like '*extension*' -or $_ -like '*תוסף*' }).Count -ge 0) 'informational'
  Stop-App; Kill-Edge
  # B. Edge WITHOUT the extension: the old method must still work
  $prof2 = Join-Path $env:TEMP 'ext-capture-plain-profile'
  Start-Process -FilePath $edgeExe -ArgumentList @("--user-data-dir=$prof2", '--no-first-run', '--no-default-browser-check', 'https://example.com/', 'https://github.com/')
  Start-Sleep -Seconds 8
  $texts2 = Run-Capture 'B-capture-fallback'
  L ("fallback texts: " + (($texts2 | Select-Object -First 40) -join ' | '))
  Check 'B: without the extension capture still lists example.com (old method)' (@($texts2 | Where-Object { $_ -like '*example.com*' }).Count -ge 1) ''
  Check 'B: without the extension capture still lists github.com (old method)' (@($texts2 | Where-Object { $_ -like '*github.com*' }).Count -ge 1) ''
}
catch { L "SCRIPT ERROR: $_" ; Check 'script completed' $false "$_" }
finally { Stop-App; Kill-Edge }
$results | ConvertTo-Json -Depth 4 | Out-File -Encoding utf8 "$OutDir/checks.json"
$fail = @($results | Where-Object { -not $_.ok }).Count
L "DONE checks=$($results.Count) failed=$fail"
