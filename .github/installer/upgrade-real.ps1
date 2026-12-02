$ErrorActionPreference='Stop'
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Drawing,System.Windows.Forms
$ev=Join-Path $PWD 'upgrade-evidence';New-Item $ev -ItemType Directory -Force|Out-Null
Add-Type @'
using System;using System.Runtime.InteropServices;
public class MouseInput2 { [DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);[DllImport("user32.dll")]public static extern void mouse_event(uint f,uint dx,uint dy,uint d,UIntPtr e); }
'@
$checks=[Collections.Generic.List[object]]::new()
function Check($name,$ok){$checks.Add(@{name=$name;ok=[bool]$ok});if(-not $ok){throw $name}}
function Shot($name){$w=[Windows.Forms.Screen]::PrimaryScreen.Bounds.Width;$h=[Windows.Forms.Screen]::PrimaryScreen.Bounds.Height;$b=New-Object Drawing.Bitmap($w,$h);$g=[Drawing.Graphics]::FromImage($b);$g.CopyFromScreen(0,0,0,0,$b.Size);$b.Save((Join-Path $ev "$name.png"));$g.Dispose();$b.Dispose()}
function ClickElement($b){$r=$b.Current.BoundingRectangle;[MouseInput2]::SetCursorPos([int]($r.X+$r.Width/2),[int]($r.Y+$r.Height/2))|Out-Null;[MouseInput2]::mouse_event(2,0,0,0,[UIntPtr]::Zero);[MouseInput2]::mouse_event(4,0,0,0,[UIntPtr]::Zero)}
function DismissPopups(){
 for($i=0;$i -lt 3;$i++){
  $all=[Windows.Automation.AutomationElement]::RootElement.FindAll([Windows.Automation.TreeScope]::Children,[Windows.Automation.Condition]::TrueCondition)
  $pop=$all|Where-Object {$_.Current.Name -match '^System Properties$'}|Select-Object -First 1
  if(-not $pop){break}
  $ok=$pop.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition)|Where-Object {$_.Current.Name -match '^OK$'}|Select-Object -First 1
  if($ok){ClickElement $ok;Start-Sleep -Seconds 1}
 }
}
function CleanDesktopShot($name){
 DismissPopups
 (New-Object -ComObject Shell.Application).MinimizeAll();Start-Sleep -Seconds 2
 DismissPopups
 Shot $name
}
function StartMenuShot($name,$query){
 try{
  [Windows.Forms.SendKeys]::SendWait('^{ESC}');Start-Sleep -Seconds 3
  [Windows.Forms.SendKeys]::SendWait($query);Start-Sleep -Seconds 4
  Shot $name
  [Windows.Forms.SendKeys]::SendWait('{ESC}');Start-Sleep -Seconds 1
 }catch{$_.ToString()|Set-Content (Join-Path $ev "$name-error.txt")}
}
function FolderShot($path,$name){
 try{
  Start-Process explorer.exe -ArgumentList ('"'+$path+'"');Start-Sleep -Seconds 5
  Shot $name
  $sh=New-Object -ComObject Shell.Application
  foreach($sw in @($sh.Windows())){try{if($sw.Document.Folder.Self.Path -eq $path){$sw.Quit()}}catch{}}
 }catch{$_.ToString()|Set-Content (Join-Path $ev "$name-error.txt")}
}
$oldExe=(Get-ChildItem old-out/StartApp-Setup-*.exe|Select-Object -First 1).FullName
$newExe=(Get-ChildItem out/CTW-Launcher-Setup-*.exe|Select-Object -First 1).FullName
$desk=[Environment]::GetFolderPath('Desktop')
$programs=[Environment]::GetFolderPath('Programs')
$runKey='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$uninst='HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{B7E4A1C2-5F3D-4E8A-9C60-2D1F8A5B3E77}_is1'
$data=Join-Path $env:LOCALAPPDATA 'CTWLauncher'
$sentinel=Join-Path $data 'upgrade-keep-test.txt'
$store=Join-Path $data 'store.json'
try{
 # 1. Real install of the older installer (built from dev, still named Start App), with desktop shortcut and start-up on.
 $p=Start-Process $oldExe -ArgumentList '/VERYSILENT','/NORESTART','/TASKS="desktopicon,startup,!launchafter"' -PassThru -Wait
 Check 'older installer installs' ($p.ExitCode -eq 0)
 New-Item $data -ItemType Directory -Force|Out-Null
 [IO.File]::WriteAllText($sentinel,'keep-me')
 [IO.File]::WriteAllText($store,'{"schemaVersion":6,"items":{},"workspaces":[]}')
 $storeHash=(Get-FileHash $store -Algorithm SHA256).Hash
 Check 'older install: desktop shortcut "Start App" exists' (Test-Path (Join-Path $desk 'Start App.lnk'))
 Check 'older install: start-menu folder "Start App" exists' (Test-Path (Join-Path $programs 'Start App\Start App.lnk'))
 Check 'older install: start-up entry "Start App" exists' ([bool](Get-ItemProperty $runKey -Name 'Start App' -ErrorAction SilentlyContinue))
 Check 'older install: Windows app list name is Start App' ((Get-ItemProperty $uninst).DisplayName -eq 'Start App')
 CleanDesktopShot 'A-older-installed-desktop'
 StartMenuShot 'A-older-installed-startmenu' 'Start App'
 # 2. Rename-branch installer over it, desktop shortcut on, start-up left at its default (off).
 $p=Start-Process $newExe -ArgumentList '/VERYSILENT','/NORESTART','/TASKS="desktopicon,!launchafter"' -PassThru -Wait
 Check 'rename installer upgrades over the older install' ($p.ExitCode -eq 0)
 Check 'old desktop shortcut removed' (-not(Test-Path (Join-Path $desk 'Start App.lnk')))
 Check 'old start-menu folder removed' (-not(Test-Path (Join-Path $programs 'Start App')))
 Check 'old start-up entry removed' (-not(Get-ItemProperty $runKey -Name 'Start App' -ErrorAction SilentlyContinue))
 Check 'new desktop shortcut CTW Launcher exists' (Test-Path (Join-Path $desk 'CTW Launcher.lnk'))
 Check 'new start-menu entry CTW Launcher exists' (Test-Path (Join-Path $programs 'CTW Launcher\CTW Launcher.lnk'))
 Check 'Windows app list name is CTW Launcher' ((Get-ItemProperty $uninst).DisplayName -eq 'CTW Launcher')
 Check 'data file kept' ((Get-Content $sentinel -Raw) -eq 'keep-me')
 Check 'store kept byte for byte' ((Get-FileHash $store -Algorithm SHA256).Hash -eq $storeHash)
 Get-ChildItem $desk -Filter *.lnk|ForEach-Object Name|Set-Content (Join-Path $ev 'desktop-after.txt')
 Get-ChildItem $programs|ForEach-Object Name|Set-Content (Join-Path $ev 'startmenu-programs-after.txt')
 CleanDesktopShot 'B-after-upgrade-desktop'
 StartMenuShot 'B-after-upgrade-startmenu' 'CTW Launcher'
 FolderShot (Join-Path $programs 'CTW Launcher') 'B-after-upgrade-startmenu-folder'
 $checks|ConvertTo-Json -Depth 4|Set-Content (Join-Path $ev 'checks.json')
}catch{
 $_.ToString()|Set-Content (Join-Path $ev 'error.txt');try{Get-ChildItem $programs -Recurse|ForEach-Object FullName|Set-Content (Join-Path $ev 'startmenu-tree-on-failure.txt')}catch{};try{Shot 'failure'}catch{}
 $checks|ConvertTo-Json -Depth 4|Set-Content (Join-Path $ev 'checks.json');exit 1
}
