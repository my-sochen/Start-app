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
$payload = Join-Path $PWD 'host-payload'; New-Item $payload -ItemType Directory -Force | Out-Null
Copy-Item 'src/StartApp.App/Assets/start-app-ufo.ico' (Join-Path $payload 'x.ico')
New-Item (Join-Path $payload 'Assets') -ItemType Directory -Force | Out-Null
Copy-Item 'src/StartApp.App/Assets/start-app-ufo.ico' (Join-Path $payload 'Assets/start-app-ufo.ico')
Set-Content (Join-Path $payload 'StartApp.App.exe') 'placeholder'
./tools/bridge-host/build.ps1 (Join-Path $payload 'bridge') | Out-Null
$target = Join-Path $env:TEMP 'ctw-host-target'
$regKey = 'HKCU:\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge'
function Build($tag, $defs) { $o = Join-Path $PWD "host-out-$tag"; & $iscc '/DAppVersion=0.0.0-hosttest' "/DSourceDir=$payload" "/O$o" @defs installer\StartApp.iss | Out-Null; return (Get-ChildItem "$o/CTW-Launcher-Setup-*.exe" | Select-Object -First 1).FullName }
# Variant without an ID: nothing is registered.
$exeNo = Build 'noid' @()
Check 'installer without id compiled' ($null -ne $exeNo)
Start-Process $exeNo -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=$target" -Wait
Check 'no id: Edge registration absent' (-not (Test-Path $regKey))
Check 'no id: no registration file' (-not (Test-Path (Join-Path $target 'bridge/com.startapp.sitebridge.json')))
Start-Process (Join-Path $target 'unins000.exe') -ArgumentList '/VERYSILENT', '/NORESTART' -Wait
# Variant with an ID: registered for the current user.
$exe = Build 'id' @("/DExtensionId=$extId")
Check 'installer with id compiled' ($null -ne $exe)
Start-Process $exe -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=$target" -Wait
Check 'Edge registration key present' (Test-Path $regKey)
$jsonPath = (Get-ItemProperty $regKey).'(default)'
Check 'registration points inside the install folder' ($jsonPath -like "$target*")
Check 'registration file exists' (Test-Path $jsonPath)
$j = Get-Content $jsonPath -Raw | ConvertFrom-Json
Check 'registration name' ($j.name -eq 'com.startapp.sitebridge')
Check 'registration type stdio' ($j.type -eq 'stdio')
Check 'only the given extension is allowed' (@($j.allowed_origins).Count -eq 1 -and $j.allowed_origins[0] -eq "chrome-extension://$extId/")
Check 'helper path exists' (Test-Path $j.path)
$psi = New-Object Diagnostics.ProcessStartInfo $j.path
$psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
$p = [Diagnostics.Process]::Start($psi)   # stdin stays open, like the browser keeps it
Start-Sleep -Seconds 2
$pipe = Test-Path '\\.\pipe\startapp-sitebridge'
Check 'helper starts and opens its local pipe' ($pipe)
Get-Process -Id $p.Id -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
# Upgrade over the same folder keeps the registration; uninstall removes it.
Start-Process $exe -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=$target" -Wait
Check 'registration survives reinstall' ((Test-Path $regKey) -and (Test-Path $jsonPath))
Start-Process (Join-Path $target 'unins000.exe') -ArgumentList '/VERYSILENT', '/NORESTART' -Wait
Start-Sleep -Seconds 2
Check 'uninstall removes Edge registration key' (-not (Test-Path $regKey))
Check 'uninstall removes registration file' (-not (Test-Path $jsonPath))
$checks | ConvertTo-Json | Set-Content (Join-Path $out 'edge-host-checks.json')
if ($failed) { exit 1 }
