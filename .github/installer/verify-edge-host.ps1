# Checks the installer's Edge helper registration with a throw-away payload. Nothing is published.
$ErrorActionPreference = 'Stop'
$checks = New-Object System.Collections.ArrayList
function Check($n, $ok) { [void]$checks.Add([ordered]@{ name = $n; ok = [bool]$ok }); "CHECK $n $([bool]$ok)"; if (-not $ok) { $script:failed = $true } }
$failed = $false
$out = Join-Path $PWD 'installer-evidence'; New-Item $out -ItemType Directory -Force | Out-Null
$iscc = 'C:\Program Files (x86)\Inno Setup 6\ISCC.exe'
# Test extension ID from the local test key in the manifest (same rule Edge uses: first 16 bytes of SHA-256 of the key, hex to a-p).
$key = (Get-Content extension/edge/manifest.json -Raw | ConvertFrom-Json).key
$sha = [Security.Cryptography.SHA256]::Create().ComputeHash([Convert]::FromBase64String($key))
$extId = -join ($sha[0..15] | ForEach-Object { 'abcdefghijklmnop'[$_ -shr 4]; 'abcdefghijklmnop'[$_ -band 15] })
Check 'test extension id has 32 letters' ($extId -match '^[a-p]{32}$')
# The pinned store ID: the only ID a shipping build may use. Read from the single file that owns it.
$pinnedId = (Get-Content installer/extension-id.txt -Raw).Trim()
Check 'pinned store id file is 32 a-p letters' ($pinnedId -match '^[a-p]{32}$')
$payload = Join-Path $PWD 'host-payload'; New-Item $payload -ItemType Directory -Force | Out-Null
Copy-Item 'src/StartApp.App/Assets/start-app-ufo.ico' (Join-Path $payload 'x.ico')
New-Item (Join-Path $payload 'Assets') -ItemType Directory -Force | Out-Null
Copy-Item 'src/StartApp.App/Assets/start-app-ufo.ico' (Join-Path $payload 'Assets/start-app-ufo.ico')
Set-Content (Join-Path $payload 'StartApp.App.exe') 'placeholder'
$buildLog = ./tools/bridge-host/build.ps1 (Join-Path $payload 'bridge') | Out-String
$buildLog
$helperSha = ($buildLog | Select-String 'SHA256 ([0-9a-f]{64})').Matches.Groups[1].Value
Check 'helper build recorded a sha256' ($helperSha -match '^[0-9a-f]{64}$')
Set-Content (Join-Path $out 'helper-sha256.txt') "SHA256 $helperSha  CTWBridgeHost.exe"
$helperExe = Join-Path $payload 'bridge\CTWBridgeHost.exe'
Check 'helper exe hash matches the recorded one' (((Get-FileHash $helperExe -Algorithm SHA256).Hash.ToLower()) -eq $helperSha)
$target = Join-Path $env:TEMP 'ctw-host-target'
$regKey = 'HKCU:\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge'
function Build($tag, $defs) { $o = Join-Path $PWD "host-out-$tag"; & $iscc '/DAppVersion=0.0.0-hosttest' "/DSourceDir=$payload" "/O$o" @defs installer\StartApp.iss | Out-Null; return (Get-ChildItem "$o/CTW-Launcher-Setup-*.exe" | Select-Object -First 1).FullName }
function Install-To($exe, $dir) { Start-Process $exe -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=$dir" -Wait -PassThru }
function Uninstall-From($dir) { Start-Process (Join-Path $dir 'unins000.exe') -ArgumentList '/VERYSILENT', '/NORESTART' -Wait }
function Start-Helper($exe) {
  $psi = New-Object Diagnostics.ProcessStartInfo $exe
  $psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
  return [Diagnostics.Process]::Start($psi)
}
function Write-Frame($stream, [byte[]]$body) {
  $stream.Write([BitConverter]::GetBytes($body.Length), 0, 4); $stream.Write($body, 0, $body.Length); $stream.Flush()
}
function Read-Chunk($stream, [byte[]]$buf, $off, $count, $timeoutMs) {
  $t = $stream.ReadAsync($buf, $off, $count)
  if (-not $t.Wait($timeoutMs)) { return -1 }
  return $t.Result
}
function Read-Frame($stream, $timeoutMs) {
  if ($null -eq $stream) { return $null }
  $head = New-Object byte[] 4; $o = 0
  while ($o -lt 4) { $r = Read-Chunk $stream $head $o (4 - $o) $timeoutMs; if ($r -le 0) { return $null }; $o += $r }
  $n = [BitConverter]::ToInt32($head, 0); if ($n -le 0) { return $null }
  $body = New-Object byte[] $n; $o = 0
  while ($o -lt $n) { $r = Read-Chunk $stream $body $o ($n - $o) $timeoutMs; if ($r -le 0) { return $null }; $o += $r }
  return ,$body
}
# Compile-time guards: an ID build without the helper in the payload must fail to compile.
& $iscc '/DAppVersion=0.0.0-hosttest' "/DSourceDir=$env:TEMP" "/DExtensionId=$extId" "/O$env:TEMP\ctw-guard-out" installer\StartApp.iss 2>&1 | Out-Null
Check 'compile with id but no helper exe fails' ($LASTEXITCODE -ne 0)
& $iscc '/DAppVersion=0.0.0-hosttest' "/DSourceDir=$payload" '/DExtensionId=TOOSHORT' "/O$env:TEMP\ctw-guard-out2" installer\StartApp.iss 2>&1 | Out-Null
Check 'compile with a malformed id fails' ($LASTEXITCODE -ne 0)
# Variant without an ID: nothing is registered.
$exeNo = Build 'noid' @()
Check 'installer without id compiled' ($null -ne $exeNo)
Install-To $exeNo $target | Out-Null
Check 'no id: Edge registration absent' (-not (Test-Path $regKey))
Check 'no id: no registration file' (-not (Test-Path (Join-Path $target 'bridge/com.startapp.sitebridge.json')))
Uninstall-From $target
# Variant with an ID: registered for the current user.
$exe = Build 'id' @("/DExtensionId=$extId")
Check 'installer with id compiled' ($null -ne $exe)
Install-To $exe $target | Out-Null
Check 'Edge registration key present' (Test-Path $regKey)
$jsonPath = (Get-ItemProperty $regKey).'(default)'
Check 'registration points inside the install folder' ($jsonPath -like "$target*")
Check 'registration file exists' (Test-Path $jsonPath)
$j = Get-Content $jsonPath -Raw | ConvertFrom-Json
Check 'registration name' ($j.name -eq 'com.startapp.sitebridge')
Check 'registration type stdio' ($j.type -eq 'stdio')
Check 'only the given extension is allowed' (@($j.allowed_origins).Count -eq 1 -and $j.allowed_origins[0] -eq "chrome-extension://$extId/")
Check 'helper path exists' (Test-Path $j.path)
Check 'registration file is utf-8 (no bom, parses as utf-8)' ((-not (Get-Content $jsonPath -AsByteStream -TotalCount 3 | Where-Object { $_ -eq 0xEF })) -and ($null -ne ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($jsonPath)) | ConvertFrom-Json)))
# Variant with the pinned store ID: the registration names exactly the store origin.
$exePinned = Build 'pinned' @("/DExtensionId=$pinnedId")
$targetPinned = Join-Path $env:TEMP 'ctw-host-pinned'
Install-To $exePinned $targetPinned | Out-Null
$jp = Get-Content (Get-ItemProperty $regKey).'(default)' -Raw | ConvertFrom-Json
Check 'pinned id: only the store origin is allowed' (@($jp.allowed_origins).Count -eq 1 -and $jp.allowed_origins[0] -eq "chrome-extension://$pinnedId/")
Uninstall-From $targetPinned
# Non-ASCII install path (Hebrew + accented letters): registration file must still land and parse.
$targetUni = Join-Path $env:TEMP 'ctw-host-àבת'
Install-To $exe $targetUni | Out-Null
$ju = Get-Content (Get-ItemProperty $regKey).'(default)' -Raw | ConvertFrom-Json
Check 'non-ascii path: registration file exists and parses' ((Test-Path $ju.path) -and ($ju.path -like "$targetUni*"))
Uninstall-From $targetUni
# Helper protocol: round trip both directions, oversize frame, second instance.
$p = Start-Helper $helperExe
Start-Sleep -Seconds 2
$pipeOk = Test-Path '\\.\pipe\startapp-sitebridge'
Check 'helper starts and opens its local pipe' $pipeOk
if ($pipeOk) {
  $client = New-Object IO.Pipes.NamedPipeClientStream('.', 'startapp-sitebridge', [IO.Pipes.PipeDirection]::InOut)
  $client.Connect(5000)
  $msg = [Text.Encoding]::UTF8.GetBytes('{"id":1,"ok":true}')
  # app -> browser
  Write-Frame $client $msg
  $got = Read-Frame $p.StandardOutput.BaseStream 5000
  Check 'round trip: app frame reaches the browser side unchanged' (($got -is [byte[]]) -and ([Text.Encoding]::UTF8.GetString($got) -eq '{"id":1,"ok":true}'))
  # browser -> app
  $msg2 = [Text.Encoding]::UTF8.GetBytes('{"id":2,"tabs":[]}')
  Write-Frame $p.StandardInput.BaseStream $msg2
  $got2 = Read-Frame $client 5000
  Check 'round trip: browser frame reaches the app unchanged' (($got2 -is [byte[]]) -and ([Text.Encoding]::UTF8.GetString($got2) -eq '{"id":2,"tabs":[]}'))
  # app -> browser over the 1 MB browser limit: dropped, connection stays alive
  $big = New-Object byte[] (1024 * 1024 + 10)
  Write-Frame $client $big
  $msg3 = [Text.Encoding]::UTF8.GetBytes('{"id":3,"ok":true}')
  Write-Frame $client $msg3
  $got3 = Read-Frame $p.StandardOutput.BaseStream 8000
  Check 'over-limit app frame dropped, next frame still delivered' (($got3 -is [byte[]]) -and ([Text.Encoding]::UTF8.GetString($got3) -eq '{"id":3,"ok":true}'))
  $client.Dispose()
  # second host instance: must not crash the first or itself; waits for the name
  $p2 = Start-Helper $helperExe
  Start-Sleep -Seconds 3
  Check 'second helper instance stays up waiting (no crash)' (-not $p2.HasExited)
  $client2 = New-Object IO.Pipes.NamedPipeClientStream('.', 'startapp-sitebridge', [IO.Pipes.PipeDirection]::InOut)
  try { $client2.Connect(3000); $stillUp = $true } catch { $stillUp = $false }
  Check 'first helper still serves after the second started' $stillUp
  if ($stillUp) { $client2.Dispose() }
  Get-Process -Id $p2.Id -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  # oversize browser->host header: host ends the session
  Write-Frame $p.StandardInput.BaseStream (New-Object byte[] 0) -ErrorAction SilentlyContinue
  $p.StandardInput.BaseStream.Write([BitConverter]::GetBytes(5 * 1024 * 1024), 0, 4); $p.StandardInput.BaseStream.Flush()
  $p.WaitForExit(10000) | Out-Null
  Check 'oversize browser frame ends the host process' $p.HasExited
}
Get-Process -Id $p.Id -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
# Locked helper during a silent in-app update: install again while the helper is running.
Install-To $exe $target | Out-Null
$running = Start-Helper (Join-Path $target 'bridge\CTWBridgeHost.exe')
Start-Sleep -Seconds 2
# The build is deterministic, so a replaced exe keeps the same timestamp as the first install.
# Age the installed file first: after the update, only a real replacement carries the newer build time.
$aged = (Get-Date).ToUniversalTime().AddDays(-2)
(Get-Item (Join-Path $target 'bridge\CTWBridgeHost.exe')).LastWriteTimeUtc = $aged
$proc = Install-To $exe $target
Start-Sleep -Seconds 2
Check 'update with the helper running: installer exit code 0' ($proc.ExitCode -eq 0)
Check 'update with the helper running: exe replaced' ((Get-Item (Join-Path $target 'bridge\CTWBridgeHost.exe')).LastWriteTimeUtc -gt $aged)
Get-Process -Id $running.Id -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
# Upgrade directions between id and no-id builds.
Install-To $exeNo $target | Out-Null   # no-id over id: registration must go
Start-Sleep -Seconds 1
Check 'no-id over id: registration key removed' (-not (Test-Path $regKey))
Check 'no-id over id: registration file removed' (-not (Test-Path (Join-Path $target 'bridge/com.startapp.sitebridge.json')))
Install-To $exe $target | Out-Null    # id over no-id: registration appears
Start-Sleep -Seconds 1
Check 'id over no-id: registration key present' (Test-Path $regKey)
Check 'id over no-id: registration file present' (Test-Path (Join-Path $target 'bridge/com.startapp.sitebridge.json'))
# Upgrade over the same folder keeps the registration; uninstall removes it.
Install-To $exe $target | Out-Null
Check 'registration survives reinstall' ((Test-Path $regKey) -and (Test-Path (Get-ItemProperty $regKey).'(default)'))
Uninstall-From $target
Start-Sleep -Seconds 2
Check 'uninstall removes Edge registration key' (-not (Test-Path $regKey))
$checks | ConvertTo-Json | Set-Content (Join-Path $out 'edge-host-checks.json')
if ($failed) { exit 1 }
