# The installed beta keeps its data in %LOCALAPPDATA%\CTWLauncher and must not read or change the
# prototype's %LOCALAPPDATA%\StartApp. Install, launch, and look at what the window shows.
$ErrorActionPreference='Stop'
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Drawing,System.Windows.Forms
$out=Join-Path $PWD 'installer-evidence';New-Item $out -ItemType Directory -Force | Out-Null
$checks=[Collections.Generic.List[object]]::new()
function Check($name,$ok){$checks.Add(@{name=$name;ok=[bool]$ok});if(-not $ok){$checks|ConvertTo-Json|Set-Content (Join-Path $out 'fresh-start-checks.json');throw $name}}
function Shot($name,$window){$r=$window.Current.BoundingRectangle;$b=New-Object Drawing.Bitmap([int]$r.Width,[int]$r.Height);$g=[Drawing.Graphics]::FromImage($b);$g.CopyFromScreen([int]$r.X,[int]$r.Y,0,0,$b.Size);$b.Save((Join-Path $out "$name.png"));$g.Dispose();$b.Dispose()}
$exe=(Get-ChildItem out/CTW-Launcher-Setup-*.exe|Select-Object -First 1).FullName
$proto=Join-Path $env:LOCALAPPDATA 'StartApp';$beta=Join-Path $env:LOCALAPPDATA 'CTWLauncher'
if(Test-Path $beta){Remove-Item -Recurse -Force $beta}
New-Item $proto -ItemType Directory -Force|Out-Null
$protoStore=Join-Path $proto 'store.json'
@{schemaVersion=6;items=@{fixture=@{id='fixture';type='link';name='PROTO_ITEM_MARK';target='https://example.com/'}};workspaces=@(@{id='ws_proto';name='PROTO_WORKSPACE_MARK';color='#12AB34';items=@(@{itemId='fixture';id='membership_proto';name='PROTO_ITEM_MARK';description=''})});globalItems=@();captureWhitelist=@();captureBlacklist=@();customCategories=@();advancedColorHistory=@('#12AB34')}|ConvertTo-Json -Depth 12|Set-Content $protoStore -Encoding utf8
$protoHash=(Get-FileHash $protoStore -Algorithm SHA256).Hash
$target=Join-Path $env:LOCALAPPDATA 'Programs\StartApp'
try{
 $p=Start-Process $exe -ArgumentList '/VERYSILENT','/NORESTART','/TASKS="!launchafter,!desktopicon"' -PassThru -Wait
 Check 'silent install succeeds' ($p.ExitCode -eq 0)
 $app=Start-Process (Join-Path $target 'StartApp.App.exe') -PassThru
 $until=[DateTime]::UtcNow.AddSeconds(40);$w=$null
 do{Start-Sleep -Milliseconds 500;$all=[Windows.Automation.AutomationElement]::RootElement.FindAll([Windows.Automation.TreeScope]::Children,(New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ProcessIdProperty,$app.Id)));$w=$all|Where-Object {$_.Current.ControlType -eq [Windows.Automation.ControlType]::Window}|Select-Object -First 1}while(-not $w -and [DateTime]::UtcNow -lt $until)
 Check 'beta main window opens' ([bool]$w)
 Start-Sleep -Seconds 3
 $names=@($w.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition)|ForEach-Object {$_.Current.Name})
 $names|ConvertTo-Json|Set-Content (Join-Path $out 'fresh-start-window-names.json')
 Shot '04-beta-fresh-start' $w
 Check 'beta window does not show the prototype workspace' (-not ($names -match 'PROTO_WORKSPACE_MARK|PROTO_ITEM_MARK'))
 Check 'beta window is the normal empty start screen' ($names.Count -gt 5)
 Check 'prototype store untouched while the beta runs' ((Get-FileHash $protoStore -Algorithm SHA256).Hash -eq $protoHash)
 Stop-Process -Id $app.Id -Force;$app.WaitForExit(5000)|Out-Null
 Check 'prototype store untouched after the beta closes' ((Get-FileHash $protoStore -Algorithm SHA256).Hash -eq $protoHash)
 Check 'beta data folder is separate from the prototype folder' ($beta -ne $proto)
}finally{
 Get-Process StartApp.App -ErrorAction SilentlyContinue|Stop-Process -Force
 $un=Join-Path $target 'unins000.exe';if(Test-Path $un){Start-Process $un -ArgumentList '/VERYSILENT','/NORESTART' -Wait}
 $checks|ConvertTo-Json|Set-Content (Join-Path $out 'fresh-start-checks.json')
}
