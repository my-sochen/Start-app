# Does a normal close and reopen of Edge bring the extension (and its helper) back? Compared with a force-kill and reopen.
# Disposable CI profile, extension loaded as a normal unpacked copy. Nothing is installed from or published to any store.
param([string]$OutDir = 'ext-relaunch-out')
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force $OutDir | Out-Null
$log = Join-Path $OutDir 'log.txt'
function L($m) { $l = "[{0:HH:mm:ss.fff}] {1}" -f (Get-Date), $m; $l; $l | Out-File -Append -Encoding utf8 $log }
$results = New-Object System.Collections.ArrayList
function Check($n, $ok, $d) { [void]$results.Add([ordered]@{ name = $n; ok = [bool]$ok; detail = "$d" }); L ("CHECK {0} {1} :: {2}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $n, $d) }
$extId = 'pmpfghghjgkepmphkkaddfhbifapgpgd'
$work = Join-Path $PWD 'relaunch-work'; Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $work | Out-Null
Copy-Item -Recurse extension/edge "$work/ext"
& 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe' /nologo /out:"$work\host.exe" (Join-Path $PWD 'tools\bridge-host\BridgeHost.cs') | Out-Null
$hm = "$work/host-manifest.json"
@{ name = 'com.startapp.sitebridge'; description = 'Start-app site bridge host (test)'; path = "$work\host.exe"; type = 'stdio'; allowed_origins = @("chrome-extension://$extId/") } | ConvertTo-Json | Out-File -Encoding ascii $hm
reg add "HKCU\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge" /ve /d "$hm" /f | Out-Null
$env:STARTAPP_HOST_LOG = Join-Path (Resolve-Path $OutDir).Path 'host-log.txt'
$edge = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe' -ErrorAction SilentlyContinue).'(default)'
if (-not $edge) { $edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe" }
L "edge: $edge"
$prof = Join-Path $env:TEMP 'relaunch-edge-profile'; Remove-Item -Recurse -Force $prof -ErrorAction SilentlyContinue
$features = '--disable-features=DisableLoadExtensionCommandLineSwitch,ExtensionManifestV2Unsupported'
function Pipe-Up($secs) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt $secs) { try { $pc = New-Object System.IO.Pipes.NamedPipeClientStream('.', 'startapp-sitebridge', [System.IO.Pipes.PipeDirection]::InOut); $pc.Connect(800); $pc.Dispose(); return [int]$sw.Elapsed.TotalSeconds } catch { Start-Sleep -Milliseconds 700 } }; return -1 }
function Start-Edge($withLoad) {
  $a = @("--user-data-dir=$prof", $features, '--no-first-run', '--no-default-browser-check', '--start-minimized')
  if ($withLoad) { $a += "--load-extension=$work\ext" }
  $a += 'about:blank'
  Start-Process $edge -ArgumentList $a | Out-Null
}
function Edge-Count() { @(Get-Process msedge -ErrorAction SilentlyContinue).Count }
function Host-Count() { @(Get-Process host -ErrorAction SilentlyContinue).Count }
function Close-Edge-Normally() { Get-Process msedge -ErrorAction SilentlyContinue | ForEach-Object { try { [void]$_.CloseMainWindow() } catch {} }; $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt 20 -and (Edge-Count) -gt 0) { Start-Sleep -Milliseconds 500 }; if ((Edge-Count) -gt 0) { & taskkill /im msedge.exe | Out-Null; Start-Sleep -Seconds 5 }; return (Edge-Count) }
function Kill-Edge() { Get-Process msedge, host -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 2 }
try {
  Kill-Edge
  # 1. first start with the extension loaded
  Start-Edge $true; $t = Pipe-Up 40; Check '1 first start: the extension helper answers' ($t -ge 0) "after ${t}s"
  # 2. ordinary close, then reopen with the same launch flags the app uses
  $left = Close-Edge-Normally; Check '2 ordinary close: Edge exits' ($left -eq 0) "left=$left host=$(Host-Count)"
  Start-Edge $true; $t = Pipe-Up 40; Check '3 reopen with the same flags after an ordinary close: helper answers' ($t -ge 0) "after ${t}s"
  # 3. ordinary close, then reopen WITHOUT the load flag (the profile should remember the extension)
  [void](Close-Edge-Normally)
  Start-Edge $false; $t = Pipe-Up 40; Check '4 reopen without the load flag after an ordinary close: helper answers' ($t -ge 0) "after ${t}s (profile remembers the unpacked extension?)"
  # 4. force-kill, reopen with the same flags
  Kill-Edge
  Start-Edge $true; $t = Pipe-Up 40; Check '5 reopen with the same flags after a force-kill: helper answers' ($t -ge 0) "after ${t}s"
  # 5. force-kill, reopen without the flag
  Kill-Edge
  Start-Edge $false; $t = Pipe-Up 40; Check '6 reopen without the load flag after a force-kill: helper answers' ($t -ge 0) "after ${t}s"
  # 6. force-kill, then a second launch of the same command (a second window into the running Edge)
  Kill-Edge; Start-Edge $true; Start-Sleep -Seconds 3; Start-Edge $true; $t = Pipe-Up 40; Check '7 two launches in a row after a force-kill: helper answers' ($t -ge 0) "after ${t}s"
} catch { L "SCRIPT ERROR: $_"; Check 'script completed' $false "$_" }
finally { Kill-Edge }
L ('host starts logged: ' + @(Select-String -Path $env:STARTAPP_HOST_LOG -Pattern 'host start' -ErrorAction SilentlyContinue).Count)
$results | ConvertTo-Json -Depth 4 | Out-File -Encoding utf8 (Join-Path $OutDir 'checks.json')
