# Builds the Edge extension helper with the csc.exe that ships with Windows (no extra install).
# Usage: tools/bridge-host/build.ps1 <output folder> [-ExpectedOrigin <chrome-extension://id/>]
# The installer expects <output folder>\CTWBridgeHost.exe.
# -ExpectedOrigin bakes the one allowed caller origin into the exe (the host refuses to start for any
# other origin). Local test builds omit it. The release build passes the pinned store ID origin.
# Prints the csc version and the SHA-256 of the produced exe so the pipeline can record them.
# Note: /deterministic is a Roslyn flag; the C# 5 compiler that ships with Windows rejects it, so the
# recorded SHA-256 (plus the pinned runner image and compiler path) is the reproducibility anchor here.
param([Parameter(Mandatory)][string]$OutDir, [string]$ExpectedOrigin = '')
$ErrorActionPreference = 'Stop'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "csc.exe not found: $csc" }
New-Item $OutDir -ItemType Directory -Force | Out-Null
$exe = Join-Path $OutDir 'CTWBridgeHost.exe'
$cfg = Join-Path $OutDir 'BridgeHostConfig.cs'
$esc = $ExpectedOrigin.Replace('\', '\\').Replace('"', '\"')
Set-Content -Encoding ASCII $cfg "static class BridgeHostConfig { public const string ExpectedOrigin = `"$esc`"; }"
& $csc /nologo /target:exe /optimize+ /debug- /platform:x64 "/out:$exe" (Join-Path $PSScriptRoot 'BridgeHost.cs') $cfg
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $exe)) { throw 'helper build failed' }
Remove-Item $cfg -Force
$cscVersion = (Get-Item $csc).VersionInfo.FileVersion
$sha = (Get-FileHash $exe -Algorithm SHA256).Hash.ToLower()
"built $exe"
"csc version: $cscVersion ($csc)"
"SHA256 $sha  CTWBridgeHost.exe"
