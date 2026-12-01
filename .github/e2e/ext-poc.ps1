# Edge extension bridge POC: protocol, browser-closed behavior, app-started Edge, name+icon lookups, load test.
# Disposable CI profile only. Nothing is installed from or published to any store.
param([string]$OutDir = 'ext-poc-out')
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force "$OutDir/icons" | Out-Null
$log = "$OutDir/log.txt"
function L($m) { $l = "[{0:HH:mm:ss.fff}] {1}" -f (Get-Date), $m; $l; $l | Out-File -Append -Encoding utf8 $log }
$extId = 'pmpfghghjgkepmphkkaddfhbifapgpgd'
$work = Join-Path $PWD 'ext-poc-work'
Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force "$work" | Out-Null
Copy-Item -Recurse extension/edge "$work/ext"
$csc = @('C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe') | Where-Object { Test-Path $_ } | Select-Object -First 1
$o = & $csc /nologo /out:"$work\host.exe" (Join-Path $PWD "tools\bridge-host\BridgeHost.cs") 2>&1; L "csc: $($o -join ' | ') exists=$(Test-Path "$work\host.exe")"
$hm = "$work/host-manifest.json"
@{ name = 'com.startapp.sitebridge'; description = 'Start-app site bridge host (POC)'; path = "$work\host.exe"; type = 'stdio'; allowed_origins = @("chrome-extension://$extId/") } | ConvertTo-Json | Out-File -Encoding ascii $hm
reg add "HKCU\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge" /ve /d "$hm" /f | Out-Null
$edgeExe = @('C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe','C:\Program Files\Microsoft\Edge\Application\msedge.exe') | Where-Object { Test-Path $_ } | Select-Object -First 1
L "edge: $edgeExe version=$((Get-Item $edgeExe).VersionInfo.ProductVersion)"
$env:STARTAPP_HOST_LOG = Join-Path (Resolve-Path $OutDir).Path 'host-log.txt'
$summary = [ordered]@{}

function Kill-Edge { Get-Process msedge, msedgewebview2, host -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -ne 'msedgewebview2' } | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 800 }
function Open-Pipe($ms) {
  $c = New-Object System.IO.Pipes.NamedPipeClientStream('.', 'startapp-sitebridge', [System.IO.Pipes.PipeDirection]::InOut, [System.IO.Pipes.PipeOptions]::Asynchronous)
  try { $c.Connect($ms); return $c } catch { $c.Dispose(); return $null }
}
function Send-Frame($pipe, $obj) {
  $b = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Compress -Depth 6))
  $pipe.Write([BitConverter]::GetBytes($b.Length), 0, 4); $pipe.Write($b, 0, $b.Length); $pipe.Flush()
}
function Read-Exact($pipe, $n, $ms) {
  $buf = New-Object byte[] $n; $o = 0
  while ($o -lt $n) {
    $t = $pipe.ReadAsync($buf, $o, $n - $o)
    if (-not $t.Wait($ms)) { return $null }
    if ($t.Result -le 0) { return $null }
    $o += $t.Result
  }
  return $buf
}
function Read-Frame($pipe, $ms) {
  $h = Read-Exact $pipe 4 $ms; if ($null -eq $h) { return $null }
  $n = [BitConverter]::ToInt32($h, 0); $b = Read-Exact $pipe $n $ms; if ($null -eq $b) { return $null }
  return ([Text.Encoding]::UTF8.GetString($b) | ConvertFrom-Json)
}
function Ask($pipe, $obj, $ms) { Send-Frame $pipe $obj; $r = Read-Frame $pipe $ms; return $r }
function Start-Edge($extra, $urls) {
  $prof = Join-Path $env:TEMP ('ext-poc-profile-' + [guid]::NewGuid().ToString('N').Substring(0,6))
  $a = @("--user-data-dir=$prof", "--load-extension=$work\ext", '--disable-features=DisableLoadExtensionCommandLineSwitch,ExtensionManifestV2Unsupported', '--no-first-run', '--no-default-browser-check') + $extra + $urls
  return Start-Process -FilePath $edgeExe -ArgumentList $a -PassThru
}
function Wait-Pipe($sec) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt $sec) { $p = Open-Pipe 500; if ($p) { return @{ pipe = $p; secs = [math]::Round($sw.Elapsed.TotalSeconds, 1) } }; Start-Sleep -Milliseconds 500 }; return $null }
function Visible-EdgeWindows { @(Get-Process msedge -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 }).Count }

# ---- T1: browser closed ----
Kill-Edge
$p = Open-Pipe 2000
$summary.T1_browserClosed_pipeAvailable = [bool]$p
L "T1 browser closed: pipe available = $([bool]$p)  (expected False: the extension cannot run without its browser)"
if ($p) { $p.Dispose() }

# ---- T2: app starts Edge itself ----
$modes = @(
  @{ name = 'no-startup-window'; extra = @('--no-startup-window'); urls = @() },
  @{ name = 'minimized-blank'; extra = @('--start-minimized'); urls = @('about:blank') }
)
$session = $null
foreach ($m in $modes) {
  Kill-Edge
  $proc = Start-Edge $m.extra $m.urls
  $w = Wait-Pipe 25
  $vis = Visible-EdgeWindows
  $summary["T2_start_$($m.name)"] = [ordered]@{ pipeReady = [bool]$w; secondsToReady = if ($w) { $w.secs } else { $null }; visibleWindowsAfterStart = $vis }
  L "T2 start mode $($m.name): ready=$([bool]$w) secs=$(if ($w) { $w.secs }) visibleWindows=$vis"
  if ($w -and -not $session) { $session = $w.pipe; $summary.T2_modeUsedForRest = $m.name; break }
  if ($w) { $w.pipe.Dispose() }
}
if (-not $session) { L 'NO SESSION: extension never connected; stopping'; $summary | ConvertTo-Json -Depth 6 | Out-File "$OutDir/summary.json"; exit 0 }

L 'session ready, starting T3'
# ---- T3: ping + lookups ----
$r = Ask $session @{ id = 1; cmd = 'ping' } 10000
L "ping: $($r | ConvertTo-Json -Compress)"
$summary.ping = $r
$sites = @(
 'https://www.google.com/', 'https://github.com/', 'https://www.ynet.co.il/', 'https://www.haaretz.co.il/', 'https://www.notion.so/', 'https://discord.com/',
 'https://www.dropbox.com/', 'https://en.wikipedia.org/', 'https://www.reddit.com/', 'https://www.booking.com/', 'https://example.com/', 'https://www.instagram.com/',
 'https://www.canva.com/', 'https://chatgpt.com/', 'https://www.imdb.com/', 'https://stackoverflow.com/', 'https://www.walla.co.il/', 'https://www.gov.il/',
 'https://this-site-does-not-exist-startapp-poc-12345.com/', 'https://example.com/this-page-does-not-exist-404'
)
$results = @(); $id = 100
foreach ($u in $sites) {
  $id++; $sw = [Diagnostics.Stopwatch]::StartNew()
  $resp = Ask $session @{ id = $id; cmd = 'lookup'; url = $u } 20000
  $ms = $sw.ElapsedMilliseconds
  if ($null -eq $resp) { L "lookup $u : NO RESPONSE (${ms}ms)"; $results += [ordered]@{ url = $u; response = $false; ms = $ms }; continue }
  $x = $resp.result
  $hasIcon = [bool]$x.iconBase64
  if ($hasIcon) { $ext = if ($x.iconMime -match 'png') { 'png' } elseif ($x.iconMime -match 'gif') { 'gif' } elseif ($x.iconMime -match 'jpeg') { 'jpg' } else { 'ico' }; $safe = ($u -replace '[^a-z0-9]+','_'); [IO.File]::WriteAllBytes("$OutDir/icons/$safe.$ext", [Convert]::FromBase64String($x.iconBase64)) }
  $row = [ordered]@{ url = $u; response = $true; ms = $ms; reachable = $x.reachable; status = $x.status; title = $x.title; siteName = $x.siteName; hasIcon = $hasIcon; iconUrl = $x.iconUrl; iconMime = $x.iconMime; iconBytes = $x.iconBytes; error = $x.error; browserFaviconBytes = $x.browserFavicon.bytes; browserFaviconSha = $x.browserFavicon.sha }
  $results += $row
  L ("lookup {0} : reachable={1} status={2} title='{3}' icon={4} ({5}) {6}ms browserApi={7}B" -f $u, $x.reachable, $x.status, $x.title, $hasIcon, $x.iconMime, $ms, $x.browserFavicon.bytes)
}
$results | ConvertTo-Json -Depth 5 | Out-File -Encoding utf8 "$OutDir/lookups.json"
$summary.lookups_total = $results.Count; $summary.lookups_reachable = @($results | Where-Object { $_.reachable }).Count
$summary.lookups_with_name = @($results | Where-Object { $_.title }).Count; $summary.lookups_with_icon = @($results | Where-Object { $_.hasIcon }).Count

# ---- T4: load: 60 sites, all requests at once ----
$many = @('google.com','youtube.com','facebook.com','wikipedia.org','amazon.com','netflix.com','apple.com','microsoft.com','linkedin.com','github.com','cnn.com','bbc.com','nytimes.com','ynet.co.il','walla.co.il','mako.co.il','gov.il','paypal.com','ebay.com','medium.com','twitch.tv','spotify.com','adobe.com','zoom.us','slack.com','dropbox.com','mozilla.org','python.org','nodejs.org','npmjs.com','stackoverflow.com','reddit.com','imdb.com','booking.com','airbnb.com','tripadvisor.com','etsy.com','shopify.com','wordpress.org','cloudflare.com','oracle.com','ibm.com','intel.com','nvidia.com','samsung.com','sony.com','bing.com','duckduckgo.com','yahoo.com','aliexpress.com','walmart.com','target.com','bestbuy.com','nasa.gov','who.int','un.org','w3.org','openai.com','figma.com') | ForEach-Object { "https://www.$_/" }
$sw = [Diagnostics.Stopwatch]::StartNew(); $pending = @{}; $id = 1000
foreach ($u in $many) { $id++; $pending[[string]$id] = $u; Send-Frame $session @{ id = $id; cmd = 'lookup'; url = $u } }
$got = 0; $withIcon = 0; $withName = 0; $ok = $true
while ($pending.Count -gt 0) { $f = Read-Frame $session 60000; if ($null -eq $f) { $ok = $false; break }; if ($pending.ContainsKey([string]$f.id)) { $pending.Remove([string]$f.id); $got++; if ($f.result.iconBase64) { $withIcon++ }; if ($f.result.title) { $withName++ } } }
$summary.T4_load = [ordered]@{ sites = $many.Count; answered = $got; withIcon = $withIcon; withName = $withName; totalSeconds = [math]::Round($sw.Elapsed.TotalSeconds, 1); allAnswered = $ok }
L "T4 load: $($summary.T4_load | ConvertTo-Json -Compress)"

# ---- T5: tabs ----
$t = Ask $session @{ id = 2000; cmd = 'tabs' } 10000
L "tabs: $(@($t.tabs).Count) tabs; urls=$((@($t.tabs) | ForEach-Object { $_.url }) -join ', ')"
$summary.T5_tabsCount = @($t.tabs).Count

# ---- T6: idle 75s then lookup (does the worker stay alive?) ----
Start-Sleep -Seconds 75
$r = Ask $session @{ id = 3000; cmd = 'lookup'; url = 'https://example.com/' } 20000
$summary.T6_afterIdle75s_answered = [bool]$r
L "T6 after 75s idle: answered=$([bool]$r)"

# ---- T7: browser closed while app is connected ----
$sw = [Diagnostics.Stopwatch]::StartNew()
Kill-Edge
$r = $null; try { Send-Frame $session @{ id = 4000; cmd = 'ping' }; $r = Read-Frame $session 3000 } catch { L "T7 write failed: $($_.Exception.Message)" }
$p2 = Open-Pipe 1500
$summary.T7_afterClose = [ordered]@{ answered = [bool]$r; newPipeAvailable = [bool]$p2 }
L "T7 after browser closed: answered=$([bool]$r) pipeAvailableAgain=$([bool]$p2)"
$summary | ConvertTo-Json -Depth 6 | Out-File -Encoding utf8 "$OutDir/summary.json"
L 'SUMMARY'; ($summary | ConvertTo-Json -Depth 6)
