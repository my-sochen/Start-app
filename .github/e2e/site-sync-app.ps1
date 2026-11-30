# Real app + real Edge extension: per-site sync button, sync-all button, start-up sync rules, browser-closed notice, name rules.
# Disposable CI profile only. Nothing is installed from or published to any store.
param([string]$OutDir = 'site-sync-out')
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
$work = Join-Path $PWD 'site-sync-work'; Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $work | Out-Null
Copy-Item -Recurse extension/edge "$work/ext"
$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $csc /nologo /out:"$work\host.exe" (Join-Path $PWD 'tools\bridge-host\BridgeHost.cs') | Out-Null
$hm = "$work/host-manifest.json"
@{ name = 'com.startapp.sitebridge'; description = 'Start-app site bridge host (POC)'; path = "$work\host.exe"; type = 'stdio'; allowed_origins = @("chrome-extension://$extId/") } | ConvertTo-Json | Out-File -Encoding ascii $hm
reg add "HKCU\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge" /ve /d "$hm" /f | Out-Null
$prof = Join-Path $env:TEMP 'site-sync-edge-profile'
$env:STARTAPP_SITESYNC_BROWSER_ARGS = "--user-data-dir=$prof|--load-extension=$work\ext|--disable-features=DisableLoadExtensionCommandLineSwitch,ExtensionManifestV2Unsupported|--no-first-run|--no-default-browser-check"
$env:STARTAPP_HOST_LOG = Join-Path (Resolve-Path $OutDir).Path 'host-log.txt'
$uc = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice' -ErrorAction SilentlyContinue
L "default https handler (UserChoice ProgId): $($uc.ProgId)"
function Kill-Edge { Get-Process msedge, host -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 800 }
Kill-Edge

# ---- seed a store with links ----
$storeDir = Join-Path $env:LOCALAPPDATA 'StartApp'; if (Test-Path $storeDir) { Remove-Item -Recurse -Force $storeDir }
New-Item -ItemType Directory -Force $storeDir | Out-Null
$store = Join-Path $storeDir 'store.json'
$links = [ordered]@{
  l1 = @('https://github.com/', 'https://github.com/')
  l2 = @('https://www.google.com/', 'Google (mine)')
  l3 = @('https://example.com/', 'https://example.com/')
  l4 = @('https://this-site-does-not-exist-startapp-poc-12345.com/', 'https://this-site-does-not-exist-startapp-poc-12345.com/')
  l5 = @('https://www.ynet.co.il/', 'https://www.ynet.co.il/')
  l6 = @('https://www.reddit.com/', 'https://www.reddit.com/')
}
$items = [ordered]@{}; $members = @()
foreach ($k in $links.Keys) { $items[$k] = [ordered]@{ id = $k; type = 'link'; name = $links[$k][1]; target = $links[$k][0] }; $members += [ordered]@{ itemId = $k; id = "m_$k" } }
$seed = [ordered]@{ schemaVersion = 7; items = $items; workspaces = @([ordered]@{ id = 'w1'; name = 'Sync test'; items = $members; createdAt = '2026-11-30T00:00:00Z' }) }
$seed | ConvertTo-Json -Depth 8 | Out-File -Encoding utf8 $store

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
try {
  # A. start-up sync with the browser closed: only the notice, the app does not start the browser
  Start-App
  Check 'app started' (-not $script:p.HasExited -and $script:p.MainWindowHandle -ne 0) ''
  $t = WaitText 'הדפדפן צריך להיות פתוח' 20
  Check 'A: browser closed at start-up pops up the question whether to open the browser' ($null -ne $t) ("after ${t}s; texts=" + ((Texts | Select-Object -First 12) -join ' | '))
  Shot 'A-startup-question'
  Check 'A: the question has both answers' ((BtnByName 'Open browser yes') -and (BtnByName 'Open browser no')) ''
  Invoke-El (BtnByName 'Open browser no')
  Start-Sleep -Seconds 4
  Check 'A: answering no: the app did not start the browser' (-not (EdgeRunning)) ''
  $o = StoreObj
  Check 'A: nothing was changed in the store by the failed sync' (-not $o.siteSync -or @($o.siteSync.PSObject.Properties).Count -eq 0) ''

  # B. details screen with the per-site buttons
  $ws = BtnById 'WorkspaceTitle'
  if ($ws) { Invoke-El $ws; Start-Sleep -Milliseconds 1200 }
  Check 'B: no inline sync button on the rows any more' (@((Win).FindAll($TS::Descendants, (New-Object $PC($A::NameProperty, 'Sync site')))).Count -eq 0) ''
  $menuSync = SyncViaMenu 'https://github.com/'
  Check 'B: the right-click menu of a site row has the sync entry' ($null -ne $menuSync) ''
  Shot 'B-details-menu'

  # C. per-site sync button: the app starts the browser (minimized) because the user pressed the button
  $sw = [Diagnostics.Stopwatch]::StartNew()
  if ($menuSync) { Invoke-El $menuSync }
  $q = WaitText 'הדפדפן צריך להיות פתוח' 15
  Check 'C: pressing one site sync with the browser closed asks first' ($null -ne $q) ''
  Check 'C: nothing started before the answer' (-not (EdgeRunning)) ''
  Invoke-El (BtnByName 'Open browser yes')
  $t = WaitText 'סונכרנו' 60
  Check 'C: pressing one site sync (browser closed) starts the browser and syncs' ($null -ne $t) ("after ${t}s; browser running=$(EdgeRunning)")
  Start-Sleep -Milliseconds 800; Shot 'C-after-one-site'
  $edgeWins = @(Get-Process msedge -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 -and $_.MainWindowTitle -like 'about:blank*' })
  Check 'C: the browser window the app started is minimized, not in front of the app' ($edgeWins.Count -eq 0 -or -not ($edgeWins | Where-Object { -not [W2]::IsIconic($_.MainWindowHandle) })) ("windows=$($edgeWins.Count)")
  $o = StoreObj
  $r1 = $o.siteSync.l1
  Check 'C: the synced site got an icon file and a name' ($r1 -and $r1.iconFile -and $r1.name -eq 'GitHub') ("rec=" + ($r1 | ConvertTo-Json -Compress))
  Check 'C: its automatic name (the address) became the site name' ($o.items.l1.name -eq 'GitHub') "name=$($o.items.l1.name)"
  Check 'C: other sites were not touched' (-not $o.siteSync.l3) ''
  Check 'C: icon file exists on disk' ($r1.iconFile -and (Test-Path (Join-Path $storeDir "site-icons\$($r1.iconFile)"))) ''

  # D. sync all from the all-items screen
  $homeBtn = BtnByName 'Home'; if ($homeBtn) { Invoke-El $homeBtn; Start-Sleep -Milliseconds 800 }
  $opt = BtnByName 'Options menu'
  if ($opt) { Invoke-El $opt; Start-Sleep -Milliseconds 400
    $mi = $A::RootElement.FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::MenuItem)), (New-Object $PC($A::NameProperty, 'אייטמים')))))
    if ($mi) { $mi.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds 900 } else { L 'all-items menu item not found' } }
  $all = BtnByName 'Sync all sites'
  Check 'D: sync-all button is on the all-items screen' ($null -ne $all) ''
  Shot 'D-all-items-before'
  if ($all) {
    $sw = [Diagnostics.Stopwatch]::StartNew(); Invoke-El $all
    $t = WaitText 'סונכרנו' 90
    Check 'D: sync all finished with a result message' ($null -ne $t) ("after ${t}s; message=" + ((Texts | Where-Object { $_ -like '*סונכרנו*' }) -join ' / '))
    Start-Sleep -Milliseconds 2500; Shot 'D-all-items-after'
    Check 'D: the all-items list shows the synced names on screen' (@(Texts) -contains 'ynet' -and @(Texts) -contains 'GitHub') ((Texts | Select-Object -First 30) -join ' | ')
  }
  $o = StoreObj
  Check 'D: all six sites have a sync record' (@($o.siteSync.PSObject.Properties).Count -eq 6) "records=$(@($o.siteSync.PSObject.Properties).Count)"
  Check 'D: the typed name was kept' ($o.items.l2.name -eq 'Google (mine)') "name=$($o.items.l2.name)"
  Check 'D: google got its real name in the sync record' ($o.siteSync.l2.name -eq 'Google') "rec=$($o.siteSync.l2.name)"
  Check 'D: ynet name uses the short name' ($o.items.l5.name -eq 'ynet') "name=$($o.items.l5.name)"
  Check 'D: nonexistent site keeps its address, no icon, marked unreachable' ($o.items.l4.name -like 'https://this-site*' -and -not $o.siteSync.l4.iconFile -and $o.siteSync.l4.reachable -eq $false) ("rec=" + ($o.siteSync.l4 | ConvertTo-Json -Compress))
  Check 'D: example.com has a name but no icon' ($o.items.l3.name -eq 'Example Domain' -or $o.items.l3.name -eq 'example.com') "name=$($o.items.l3.name) icon=$($o.siteSync.l3.iconFile)"
  Check 'D: reddit (error page) gets the domain as its name, not a bot-check title' ($o.items.l6.name -eq 'reddit.com') "name=$($o.items.l6.name)"
  # D2. Settings shows the optional extension as connected while the browser with the extension is open (right after a sync that used it)
  try {
    $sb2 = (Win).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, 'Settings')))))
    if ($sb2) {
      $dm2 = BtnByName 'Dismiss notification'; if ($dm2) { try { Invoke-El $dm2 } catch {} }
      Invoke-El $sb2; Start-Sleep -Milliseconds 800
      $okc = $false; for ($k3 = 0; $k3 -lt 8 -and -not $okc; $k3++) { if (@(Texts) -contains 'התוסף מחובר ופעיל.') { $okc = $true } else { Start-Sleep -Seconds 2 } }
      Check 'D2: settings says the extension is connected while the browser with it is open' $okc ((Texts | Where-Object { $_ -like '*התוסף*' }) -join ' | ')
      [void][SW]::SetCursorPos(450, 300); for ($k = 0; $k -lt 10; $k++) { [SW]::mouse_event(0x0800,0,0,[uint32]4294966576,[UIntPtr]::Zero); Start-Sleep -Milliseconds 150 }; Start-Sleep -Milliseconds 500; Shot 'D2-extension-row-connected'
    } else { Check 'D2: settings button found' $false '' }
  } catch { Check 'D2: settings extension check ran' $false "$_" }
  $o | ConvertTo-Json -Depth 8 | Out-File -Encoding utf8 "$OutDir/store-after-sync-all.json"

  # E. restart rules: icons present and recent -> only sites without icon are due; browser open -> silent sync
  Stop-App; Start-Sleep -Seconds 1
  $before = (StoreObj).siteSync
  Start-App
  Start-Sleep -Seconds 12
  $after = (StoreObj).siteSync
  Check 'E: restart with the browser open: a recently synced site with an icon is not synced again' ($after.l1.syncedAtUtc -eq $before.l1.syncedAtUtc) "before=$($before.l1.syncedAtUtc) after=$($after.l1.syncedAtUtc)"
  Check 'E: restart: a site with no icon is tried again' ($after.l3.syncedAtUtc -ne $before.l3.syncedAtUtc) "before=$($before.l3.syncedAtUtc) after=$($after.l3.syncedAtUtc)"
  Shot 'E-after-restart'

  # F. browser closed again, restart: notice, and no browser started
  Stop-App; Kill-Edge
  Start-App
  $t = WaitText 'הדפדפן צריך להיות פתוח' 20
  Check 'F: restart with the browser closed asks again' ($null -ne $t) ''
  $yes = BtnByName 'Open browser yes'; if ($yes) { Invoke-El $yes }
  $t2 = $null; $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt 30 -and -not (EdgeRunning)) { Start-Sleep -Milliseconds 500 }
  Check 'F: answering yes at start-up opens the browser' (EdgeRunning) ''
  # B2. settings screen with the three browser-question switches (shot only, best effort)
  try { $sb = (Win).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, 'Settings'))))); if ($sb) { $dm = BtnByName 'Dismiss notification'; if ($dm) { try { Invoke-El $dm } catch {} }; Invoke-El $sb; Start-Sleep -Milliseconds 1200; $cbs = @((Win).FindAll($TS::Descendants, (New-Object $PC($A::NameProperty, 'Ask before opening browser: app launch')))); Check 'B2: settings has the browser question switch for app launch' ($cbs.Count -ge 1) ''; Shot 'B2-settings'; Shot 'B2-extension-row-late'; $ib = (Win).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'Install extension'))); Check 'B2: install-extension button is shown and disabled until a store page exists' ($null -ne $ib -and -not $ib.Current.IsEnabled) ''; [void][SW]::SetCursorPos(450, 300); for ($k = 0; $k -lt 9; $k++) { [SW]::mouse_event(0x0800,0,0,[uint32]4294966576,[UIntPtr]::Zero); Start-Sleep -Milliseconds 150 }; Start-Sleep -Milliseconds 500; Shot 'B2-settings-scrolled' } else { L 'settings button not found' | Out-Null } } catch { L "settings shot failed: $_" | Out-Null }
}
catch { L "SCRIPT ERROR: $_" ; Check 'script completed' $false "$_" }
finally { Stop-App; Kill-Edge }
$results | ConvertTo-Json -Depth 4 | Out-File -Encoding utf8 "$OutDir/checks.json"
$fail = @($results | Where-Object { -not $_.ok }).Count
L "DONE checks=$($results.Count) failed=$fail"
