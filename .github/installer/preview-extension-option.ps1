# Builds two throw-away installers from the real script (one with a placeholder store address, one without) and shows only the
# first wizard page of each, then cancels. Nothing is installed, nothing is published. The placeholder address is never a real store page.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms
Add-Type @'
using System;using System.Runtime.InteropServices;
public class MI2 { [DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);[DllImport("user32.dll")]public static extern void mouse_event(int f,int dx,int dy,int d,UIntPtr e); }
'@
$out = Join-Path $PWD 'installer-preview'; New-Item $out -ItemType Directory -Force | Out-Null
$checks = New-Object System.Collections.ArrayList
function Check($n, $ok, $d) { [void]$checks.Add([ordered]@{ name = $n; ok = [bool]$ok; detail = "$d" }); "CHECK $n $ok $d" }
$iscc = 'C:\Program Files (x86)\Inno Setup 6\ISCC.exe'
$payload = Join-Path $PWD 'preview-payload'; New-Item $payload -ItemType Directory -Force | Out-Null
Copy-Item 'src/StartApp.App/Assets/start-app-ufo.ico' (Join-Path $payload 'x.ico'); New-Item (Join-Path $payload 'Assets') -ItemType Directory -Force | Out-Null; Copy-Item 'src/StartApp.App/Assets/start-app-ufo.ico' (Join-Path $payload 'Assets/start-app-ufo.ico')
Set-Content (Join-Path $payload 'StartApp.App.exe') 'placeholder'
function Shot($name, $w) { $r = $w.Current.BoundingRectangle; $b = New-Object Drawing.Bitmap([int]$r.Width, [int]$r.Height); $g = [Drawing.Graphics]::FromImage($b); $g.CopyFromScreen([int]$r.X, [int]$r.Y, 0, 0, $b.Size); $b.Save((Join-Path $out "$name.png")); $g.Dispose(); $b.Dispose() }
function Run-Variant($tag, $defs) {
  $outDir = Join-Path $PWD "preview-out-$tag"
  & $iscc "/DAppVersion=0.0.0-preview" "/DSourceDir=$payload" "/O$outDir" @defs 'installer\StartApp.iss' | Out-Null
  $exe = (Get-ChildItem "$outDir/StartApp-Setup-*.exe" | Select-Object -First 1).FullName
  Check "$tag compiled" ($null -ne $exe) $exe
  $p = Start-Process $exe -ArgumentList '/SP-', '/NORESTART', "/DIR=$(Join-Path $env:TEMP "preview-target-$tag")" -PassThru
  $w = $null; $until = [DateTime]::UtcNow.AddSeconds(30)
  do { $w = [Windows.Automation.AutomationElement]::RootElement.FindAll([Windows.Automation.TreeScope]::Children, [Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.Name -match 'Install Start App|Setup.*Start App' -and $_.Current.ControlType -eq [Windows.Automation.ControlType]::Window } | Select-Object -First 1; if (-not $w) { Start-Sleep -Milliseconds 500 } } until ($w -or [DateTime]::UtcNow -gt $until)
  Check "$tag wizard window found" ($null -ne $w) ''
  if ($null -eq $w) { return }
  Start-Sleep -Milliseconds 800
  $all = $w.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
  $names = @($all | ForEach-Object { $_.Current.Name })
  $names | ConvertTo-Json | Set-Content (Join-Path $out "names-$tag.json")
  Shot "wizard-$tag" $w
  $rect = $w.Current.BoundingRectangle
  $ext = @($names | Where-Object { $_ -match 'Edge extension' })
  Check "$tag extension option $(if ($tag -eq 'with-extension') {'is offered'} else {'is not offered'})" (($tag -eq 'with-extension') -eq ($ext.Count -gt 0)) ($ext -join '|')
  Check "$tag the three original options are still there" (@($names | Where-Object { $_ -match 'desktop shortcut|setup finishes|sign in to Windows' }).Count -ge 3) ''
  $cancel = $all | Where-Object { $_.Current.Name -match '^Cancel$' } | Select-Object -First 1
  if ($cancel) { $r = $cancel.Current.BoundingRectangle; Check "$tag cancel button inside the window" ($r.Bottom -le $rect.Bottom -and $r.Right -le $rect.Right) "cancel=$($r.Bottom) window=$($rect.Bottom)" }
  Get-Process -Id $p.Id -ErrorAction SilentlyContinue | Stop-Process -Force
  Get-Process | Where-Object { $_.ProcessName -like 'StartApp-Setup*' -or $_.ProcessName -like '*.tmp' } | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 1
}
try {
  Run-Variant 'without-extension' @()
  Run-Variant 'with-extension' @('/DExtensionStoreUrl=https://placeholder.invalid/store-page')
} catch { "SCRIPT ERROR: $_"; Check 'script completed' $false "$_" }
$checks | ConvertTo-Json | Set-Content (Join-Path $out 'checks.json')
if (@($checks | Where-Object { -not $_.ok }).Count -gt 0) { exit 1 }
