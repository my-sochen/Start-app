# The store-first sequence: Edge runs with the extension BEFORE the app is installed (no host registration).
# Then the registration appears (what the app's installer writes) while Edge keeps running.
# The extension must pick it up on its own retry, with no Edge restart, and answer a ping through the helper.
# Disposable CI profile only. Nothing is installed from or published to any store.
param([string]$OutDir = 'ext-first-out')
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force $OutDir | Out-Null
$log = "$OutDir/log.txt"
function L($m) { $l = "[{0:HH:mm:ss.fff}] {1}" -f (Get-Date), $m; $l; $l | Out-File -Append -Encoding utf8 $log }
$results = New-Object System.Collections.ArrayList
function Check($name, $ok, $detail) { [void]$results.Add([ordered]@{ name = $name; ok = [bool]$ok; detail = "$detail" }); L ("CHECK {0} {1} :: {2}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $name, $detail) }
$regKey = 'HKCU:\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge'
# Test extension ID from the local test key in the manifest (same rule Edge uses).
$key = (Get-Content extension/edge/manifest.json -Raw | ConvertFrom-Json).key
$sha = [Security.Cryptography.SHA256]::Create().ComputeHash([Convert]::FromBase64String($key))
$extId = -join ($sha[0..15] | ForEach-Object { 'abcdefghijklmnop'[$_ -shr 4]; 'abcdefghijklmnop'[$_ -band 15] })
$work = Join-Path $PWD 'ext-first-work'; Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $work | Out-Null
Copy-Item -Recurse extension/edge "$work/ext"
./tools/bridge-host/build.ps1 "$work/bridge" | Out-Null
$hostExe = "$work\bridge\CTWBridgeHost.exe"
$env:STARTAPP_HOST_LOG = Join-Path (Resolve-Path $OutDir).Path 'host-log.txt'
function Kill-Edge { Get-Process msedge, CTWBridgeHost -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 800 }
Kill-Edge
# Start from a clean slate: no registration, as for a user who added the extension from the store first.
reg delete 'HKCU\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge' /f 2>$null | Out-Null
Check 'clean start: no registration' (-not (Test-Path $regKey)) ''
$edgeExe = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe').'(default)'
$prof = Join-Path $env:TEMP 'ext-first-edge-profile'
Remove-Item -Recurse -Force $prof -ErrorAction SilentlyContinue
Start-Process -FilePath $edgeExe -ArgumentList @("--user-data-dir=$prof", "--load-extension=$work\ext", '--disable-features=DisableLoadExtensionCommandLineSwitch,ExtensionManifestV2Unsupported', '--no-first-run', '--no-default-browser-check', 'https://example.com/')
Start-Sleep -Seconds 12
Check 'edge running with the extension, registration still absent' (([bool](Get-Process msedge -ErrorAction SilentlyContinue)) -and (-not (Test-Path $regKey))) ''
Check 'no helper started before the registration exists' (-not (Test-Path '\\.\pipe\startapp-sitebridge')) ''
# What the app's installer does: write the manifest and register it, while Edge stays open.
$hm = "$work/host-manifest.json"
@{ name = 'com.startapp.sitebridge'; description = 'CTW Launcher site bridge'; path = $hostExe; type = 'stdio'; allowed_origins = @("chrome-extension://$extId/") } | ConvertTo-Json | Out-File -Encoding ascii $hm
reg add "HKCU\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge" /ve /d "$hm" /f | Out-Null
# The extension retries connectNative with backoff (max 30s). No Edge restart, no extension reload.
$sw = [Diagnostics.Stopwatch]::StartNew(); $pipeUp = $false
while ($sw.Elapsed.TotalSeconds -lt 75) { if (Test-Path '\\.\pipe\startapp-sitebridge') { $pipeUp = $true; break }; Start-Sleep -Seconds 2 }
Check 'extension picked up the registration without an Edge restart' $pipeUp ("pipe appeared after {0:n0}s" -f $sw.Elapsed.TotalSeconds)
if ($pipeUp) {
  $client = New-Object IO.Pipes.NamedPipeClientStream('.', 'startapp-sitebridge', [IO.Pipes.PipeDirection]::InOut)
  try {
    $client.Connect(5000)
    $msg = [Text.Encoding]::UTF8.GetBytes('{"id":1,"cmd":"ping"}')
    $client.Write([BitConverter]::GetBytes($msg.Length), 0, 4); $client.Write($msg, 0, $msg.Length); $client.Flush()
    $sw2 = [Diagnostics.Stopwatch]::StartNew(); $head = New-Object byte[] 4; $got = $false; $reply = ''
    while ($sw2.Elapsed.TotalSeconds -lt 10 -and -not $got) {
      if ($client.Read($head, 0, 4) -eq 4) {
        $n = [BitConverter]::ToInt32($head, 0); $body = New-Object byte[] $n; $o = 0
        while ($o -lt $n) { $r = $client.Read($body, $o, $n - $o); if ($r -le 0) { break }; $o += $r }
        $reply = [Text.Encoding]::UTF8.GetString($body); $got = $true
      }
    }
    Check 'ping through the helper answered by the extension' ($got -and $reply -match '"ok"\s*:\s*true') $reply
  } catch { Check 'ping through the helper answered by the extension' $false $_.Exception.Message }
  $client.Dispose()
}
Kill-Edge
reg delete 'HKCU\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge' /f 2>$null | Out-Null
$results | ConvertTo-Json | Set-Content "$OutDir/checks.json"
$bad = @($results | Where-Object { -not $_.ok })
if ($bad.Count -gt 0) { exit 1 }
