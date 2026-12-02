# Builds the Edge extension helper with the csc.exe that ships with Windows (no extra install).
# Usage: tools/bridge-host/build.ps1 <output folder>   (the installer expects <payload>\bridge\CTWBridgeHost.exe)
param([Parameter(Mandatory)][string]$OutDir)
$ErrorActionPreference = 'Stop'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "csc.exe not found: $csc" }
New-Item $OutDir -ItemType Directory -Force | Out-Null
$exe = Join-Path $OutDir 'CTWBridgeHost.exe'
& $csc /nologo /target:exe /optimize+ "/out:$exe" (Join-Path $PSScriptRoot 'BridgeHost.cs')
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $exe)) { throw 'helper build failed' }
"built $exe"
