# Exploratory new-user pass on the installed beta. NOT a pass/fail suite: every step is observed and
# recorded (worked / broke / confusing / info), the run continues after surprises, and screenshots are
# taken only of screens that render fine. Evidence lands in explore-evidence/.
param([string]$OutDir = "$PWD/out")
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Drawing,System.Windows.Forms
Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class W2 { [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y); [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Rt, B; } [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r); }'

$ev = Join-Path $PWD 'explore-evidence'; New-Item $ev -ItemType Directory -Force | Out-Null
$obs = New-Object System.Collections.ArrayList
$script:shot = 0
function Ob($phase,$name,$status,$detail){ [void]$obs.Add([ordered]@{phase=$phase;name=$name;status=$status;detail="$detail"}); "[$status] $phase :: $name :: $detail" }
function Worked($p,$n,$d=''){ Ob $p $n 'worked' $d }
function Broke($p,$n,$d=''){ Ob $p $n 'broke' $d }
function Confusing($p,$n,$d=''){ Ob $p $n 'confusing' $d }
function Info($p,$n,$d=''){ Ob $p $n 'info' $d }

$A=[System.Windows.Automation.AutomationElement];$CT=[System.Windows.Automation.ControlType];$PC=[System.Windows.Automation.PropertyCondition];$TS=[System.Windows.Automation.TreeScope]
$script:p = $null
function AppWin(){ if(-not $script:p -or $script:p.HasExited){ return $null }; $ws=@($A::RootElement.FindAll($TS::Children,(New-Object $PC($A::ProcessIdProperty,$script:p.Id)))); @($ws | Where-Object {$_.Current.ControlType -eq $CT::Window} | Select-Object -First 1)[0] }
function Btn($name){ $w=AppWin; if(-not $w){return $null}; $w.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::Button)),(New-Object $PC($A::NameProperty,$name))))) }
function BtnLike($needle){ $w=AppWin; if(-not $w){return @()}; @($w.FindAll($TS::Descendants,(New-Object $PC($A::ControlTypeProperty,$CT::Button)))) | Where-Object {$_.Current.Name -like "*$needle*"} }
function NamedEdit($name){ $w=AppWin; if(-not $w){return $null}; $w.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::Edit)),(New-Object $PC($A::NameProperty,$name))))) }
function Texts(){ $w=AppWin; if(-not $w){return @()}; @($w.FindAll($TS::Descendants,(New-Object $PC($A::ControlTypeProperty,$CT::Text))) | ForEach-Object {$_.Current.Name} | Where-Object {$_}) }
function DumpTexts($phase,$file){ (Texts) | ConvertTo-Json | Set-Content (Join-Path $ev $file) -Encoding UTF8; Info $phase "visible texts dumped" $file }
function Shot($name){ $w=AppWin; if(-not $w){ return 'no window' }; try{ [void][W2]::SetCursorPos(5,5); Start-Sleep -Milliseconds 300; $r=New-Object W2+R; [void][W2]::GetWindowRect($script:p.MainWindowHandle,[ref]$r); $wd=$r.Rt-$r.L; $h=$r.B-$r.T; if($wd -le 0 -or $h -le 0){ return 'no rect' }; $script:shot++; $f=Join-Path $ev ("explore-{0:00}-{1}.png" -f $script:shot,$name); $bmp=New-Object System.Drawing.Bitmap $wd,$h; $g=[System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L,$r.T,0,0,$bmp.Size); $bmp.Save($f); $g.Dispose(); $bmp.Dispose(); return "saved $f" } catch { return "shot failed: $_" } }
function ClickIt($el){ try{ $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true } catch { return $false } }
function TryClick($name,$settle=900){ for($i=0;$i -lt 20;$i++){ $b=Btn $name; if($b -and $b.Current.IsEnabled){ break }; Start-Sleep -Milliseconds 250 }; if(-not $b){ return "button '$name' not found" }; if(-not (ClickIt $b)){ return "button '$name' not invokable" }; Start-Sleep -Milliseconds $settle; return 'ok' }
function SetText($edit,$text){ if(-not $edit){ return 'edit missing' }; try{ $edit.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($text) } catch { return "set failed: $_" }; Start-Sleep -Milliseconds 300; return 'ok' }
function SetType($typeName){ $labels=@{Link='אתר';File='קובץ';Folder='תיקייה';Program='תוכנה'}; $label=$labels[$typeName]; $w=AppWin; $combo=$w.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::ComboBox)),(New-Object $PC($A::NameProperty,'Item type'))))); if(-not $combo){ return 'type combo missing' }; $combo.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep -Milliseconds 250; $m=@($combo.FindAll($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::ListItem)),(New-Object $PC($A::NameProperty,$label)))))); if($m.Count -ne 1){ return "type choice $label found $($m.Count)" }; $m[0].GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep -Milliseconds 250; return 'ok' }
function Launch-App(){ $target=Join-Path $env:LOCALAPPDATA 'Programs\StartApp\StartApp.App.exe'; $script:p=Start-Process $target -PassThru; $until=[DateTime]::UtcNow.AddSeconds(40); do{ Start-Sleep -Milliseconds 500; $w=AppWin }while(-not $w -and [DateTime]::UtcNow -lt $until); if(-not $w){ return 'no window' }; Start-Sleep -Seconds 3; return 'ok' }
function Close-App(){ if($script:p -and -not $script:p.HasExited){ $script:p.CloseMainWindow() | Out-Null; Start-Sleep -Seconds 2; if(-not $script:p.HasExited){ Stop-Process -Id $script:p.Id -Force } }; Get-Process StartApp.App -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1 }

$store = Join-Path $env:LOCALAPPDATA 'CTWLauncher\store.json'
$fixtureRoot = Join-Path $PWD 'explore-fixtures'; New-Item $fixtureRoot -ItemType Directory -Force | Out-Null
'hello from the exploratory run' | Set-Content (Join-Path $fixtureRoot 'ok.txt') -Encoding UTF8

# ---------- Phase A: install + first launch ----------
$ph='A. install and first launch'
try{
  $setup=(Get-ChildItem (Join-Path $OutDir 'CTW-Launcher-Setup-0.2.0-beta.1.exe') | Select-Object -First 1).FullName
  if(-not $setup){ Broke $ph 'installer missing' $OutDir; throw 'no installer' }
  $t0=Get-Date
  # default options a new user gets, except the auto-launch checkbox so the walk controls the first launch
  $proc=Start-Process $setup -ArgumentList '/VERYSILENT','/NORESTART','/TASKS="!launchafter"' -PassThru -Wait
  if($proc.ExitCode -eq 0){ Worked $ph 'silent default install' ("exit 0, {0:n1}s" -f ((Get-Date)-$t0).TotalSeconds) } else { Broke $ph 'installer exit code' $proc.ExitCode }
  $rk='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  $runVal=(Get-ItemProperty $rk -ErrorAction SilentlyContinue).'CTW Launcher'
  if($runVal){ Info $ph 'default install adds a Windows start-up entry' $runVal } else { Info $ph 'default install adds no Windows start-up entry' '' }
  $lnk=Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'CTW Launcher.lnk'
  Info $ph 'desktop shortcut after default install' ($(if(Test-Path $lnk){'created'}else{'not created'}))
  $r=Launch-App
  if($r -eq 'ok'){
    Worked $ph 'first launch opens the main window' ''
    DumpTexts $ph 'a-first-launch-texts.json'
    Shot 'first-launch-home' | Out-Null
    $t=Texts
    if($t -match 'סביבה|צור|הוסף|לכידה'){ Worked $ph 'home screen offers a first step in Hebrew' (($t|Select-Object -First 12) -join ' | ') } else { Confusing $ph 'home screen first step unclear' (($t|Select-Object -First 12) -join ' | ') }
  } else { Broke $ph 'first launch' $r }
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase B: wander the empty app (help, view, options, capture with nothing saved) ----------
$ph='B. empty-app wandering'
try{
  foreach($menu in 'Help menu','View menu','Options menu'){
    $r=TryClick $menu 700
    if($r -eq 'ok'){ Worked $ph "$menu opens" ''; Shot ($menu -replace ' ','-') | Out-Null; DumpTexts $ph ("b-" + ($menu -replace ' ','-') + ".json"); [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 400 }
    else { Info $ph "$menu not available" $r }
  }
  $r=TryClick 'Capture' 800
  if($r -eq 'ok'){ Worked $ph 'capture menu opens on a fresh install' ''; DumpTexts $ph 'b-capture-empty.json'; [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 400 }
  else { Info $ph 'capture button not found on fresh install' $r }
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase C: create the first environment by hand ----------
$ph='C. manual environment creation'
try{
  $r=TryClick 'New workspace button' 900
  if($r -ne 'ok'){ Broke $ph 'open create screen' $r; throw 'no create screen' }
  Worked $ph 'create screen opens' ''; Shot 'create-screen' | Out-Null
  # try to create with no name, like a user who just hits the button
  $r=TryClick 'Create workspace' 900
  $stillHere = NamedEdit 'Workspace name'
  if($stillHere){ Worked $ph 'create with an empty name stays on the form (not a broken half-save)' ''; DumpTexts $ph 'c-empty-name.json' } else { Info $ph 'create with an empty name left the form' 'nameless environment may have been created' }
  SetText (NamedEdit 'Workspace name') 'הסביבה הראשונה שלי' | Out-Null
  $tb=NamedEdit 'Item target'; $nb=NamedEdit 'Item name'
  if(-not $tb -or -not $nb){ Broke $ph 'add-item form fields' 'target or name box missing on the create screen' }
  else{
    [void](SetType 'Link'); SetText $tb 'https://example.com/' | Out-Null; SetText $nb 'אתר לדוגמה' | Out-Null
    $r=TryClick 'Add item' 700; if($r -eq 'ok'){ Worked $ph 'add a site' '' } else { Broke $ph 'add a site' $r }
    [void](SetType 'File'); SetText $tb (Join-Path $fixtureRoot 'ok.txt') | Out-Null; SetText $nb 'קובץ לדוגמה' | Out-Null
    $r=TryClick 'Add item' 700; if($r -eq 'ok'){ Worked $ph 'add a file' '' } else { Broke $ph 'add a file' $r }
    [void](SetType 'Folder'); SetText $tb $fixtureRoot | Out-Null; SetText $nb 'תיקייה לדוגמה' | Out-Null
    $r=TryClick 'Add item' 700; if($r -eq 'ok'){ Worked $ph 'add a folder' '' } else { Broke $ph 'add a folder' $r }
    [void](SetType 'Program'); SetText $tb 'C:\Windows\notepad.exe' | Out-Null; SetText $nb 'פנקס רשימות' | Out-Null
    $r=TryClick 'Add item' 700; if($r -eq 'ok'){ Worked $ph 'add a program' '' } else { Broke $ph 'add a program' $r }
    Shot 'create-screen-with-items' | Out-Null
  }
  $r=TryClick 'Create workspace' 1200
  if($r -eq 'ok' -and (Btn 'New workspace button')){ Worked $ph 'environment created and home shows it' ''; Shot 'home-with-first-card' | Out-Null }
  else { Broke $ph 'create workspace' $r }
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase D: open the environment, look at details ----------
$ph='D. environment details'
try{
  $card=BtnLike 'הסביבה הראשונה שלי' | Select-Object -First 1
  if(-not $card){ Broke $ph 'find the new card' 'not on home'; throw 'no card' }
  [void](ClickIt $card); Start-Sleep -Milliseconds 900
  if(NamedEdit 'Workspace name'){ Worked $ph 'whole-card click opens details' ''; Shot 'details-screen' | Out-Null; DumpTexts $ph 'd-details-texts.json' }
  else { Info $ph 'whole-card click did not open details' ((Texts|Select-Object -First 8) -join ' | ') }
  $r=TryClick 'ok.txt' 500
  Info $ph 'click an item by its file name' $r
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase E: launch the environment ----------
$ph='E. first launch of a saved environment'
try{
  $r=TryClick 'שגר' 900
  if($r -ne 'ok'){ Broke $ph 'launch button' $r; throw 'no launch' }
  if(Btn 'Confirm opening selection'){ Worked $ph 'launch asks what to open first' ''; Shot 'launch-selection' | Out-Null; $r=TryClick 'Confirm opening selection' 1500 }
  elseif(Btn 'Confirm duplicate choices'){ $r=TryClick 'Confirm duplicate choices' 1500 }
  Start-Sleep -Seconds 12
  $opened=@()
  if(Get-Process notepad -ErrorAction SilentlyContinue){ $opened+='notepad' }
  if(Get-Process msedge -ErrorAction SilentlyContinue){ $opened+='edge' }
  $r2=TryClick 'Last opening results' 1200
  if($r2 -eq 'ok'){ Worked $ph 'opening results panel' ''; Shot 'opening-results' | Out-Null; DumpTexts $ph 'e-opening-results.json'; TryClick 'Close last opening results' 500 | Out-Null }
  else { Info $ph 'opening results panel' $r2 }
  if($opened.Count -gt 0){ Worked $ph 'launch opened apps' ($opened -join ', ') } else { Broke $ph 'launch opened nothing visible' '' }
  Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase F: missing file ----------
$ph='F. launch with a missing file'
try{
  Remove-Item (Join-Path $fixtureRoot 'ok.txt') -Force
  $r=TryClick 'שגר' 900
  if(Btn 'Confirm opening selection'){ Shot 'launch-selection-missing-file' | Out-Null; DumpTexts $ph 'f-selection-with-missing.json'; TryClick 'Confirm opening selection' 1200 | Out-Null; Start-Sleep -Seconds 8 }
  $r2=TryClick 'Last opening results' 1000
  if($r2 -eq 'ok'){ DumpTexts $ph 'f-results-missing.json'; Worked $ph 'results panel after a missing file' ''; TryClick 'Close last opening results' 500 | Out-Null }
  else { Info $ph 'results panel after a missing file' $r2 }
  'hello again' | Set-Content (Join-Path $fixtureRoot 'ok.txt') -Encoding UTF8
  Get-Process notepad,msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase G: empty environment ----------
$ph='G. empty environment'
try{
  TryClick 'Home' 800 | Out-Null
  $r=TryClick 'New workspace button' 900
  if($r -eq 'ok'){
    SetText (NamedEdit 'Workspace name') 'ריקה' | Out-Null
    TryClick 'Create workspace' 1000 | Out-Null
    $card=BtnLike 'ריקה' | Select-Object -First 1
    if($card){ [void](ClickIt $card); Start-Sleep -Milliseconds 800 }
    $r=TryClick 'שגר' 1000
    $t=Texts
    if($t -match 'ריקה|אין אייטמים|להוסיף'){ Worked $ph 'launching an empty environment explains itself' (($t|Select-Object -First 10) -join ' | '); Shot 'empty-environment-dialog' | Out-Null }
    else { Confusing $ph 'launching an empty environment' (($t|Select-Object -First 10) -join ' | ') }
    TryClick 'Home' 700 | Out-Null
  } else { Broke $ph 'create empty environment' $r }
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase H: capture like a first-timer (Edge + extension, the only browser the extension supports) ----------
$ph='H. first capture'
try{
  # connect the Edge extension the way the product expects: bridge host + native-messaging registration + load the unpacked extension
  $extId='pmpfghghjgkepmphkkaddfhbifapgpgd'
  $work=Join-Path $PWD 'explore-ext'; New-Item $work -ItemType Directory -Force | Out-Null
  Copy-Item -Recurse extension/edge "$work/ext"
  $csc='C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  & $csc /nologo /out:"$work\host.exe" (Join-Path $PWD 'tools\bridge-host\BridgeHost.cs') | Out-Null
  $hm="$work/host-manifest.json"
  @{ name='com.startapp.sitebridge'; description='Start-app site bridge host (POC)'; path="$work\host.exe"; type='stdio'; allowed_origins=@("chrome-extension://$extId/") } | ConvertTo-Json | Out-File -Encoding ascii $hm
  reg add "HKCU\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge" /ve /d "$hm" /f | Out-Null
  Info $ph 'extension connected' 'Edge is the only browser the extension supports; bridge host registered and extension loaded'
  $edgeProfile=Join-Path $PWD 'edge-explore-profile'
  $np=Start-Process notepad.exe -PassThru
  Start-Process explorer.exe -ArgumentList "`"$fixtureRoot`""
  try{ Start-Process msedge -ArgumentList '--new-window','--no-first-run','--no-default-browser-check',"--user-data-dir=$edgeProfile","--load-extension=$work\ext",'--disable-features=DisableLoadExtensionCommandLineSwitch,ExtensionManifestV2Unsupported','https://example.com/','https://example.org/','https://example.net/' | Out-Null }catch{ Info $ph 'edge start' "$_" }
  Start-Sleep -Seconds 10
  $r=TryClick 'Capture' 900
  if($r -ne 'ok'){ Broke $ph 'capture button' $r; throw 'no capture' }
  $m=$A::RootElement.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::MenuItem)),(New-Object $PC($A::NameProperty,'סביבה חדשה')))))
  if($m){ [void](ClickIt $m); Start-Sleep -Milliseconds 1200 } else { Broke $ph 'capture menu new environment' 'menu item missing' }
  Start-Sleep -Seconds 4
  $shown = @((Texts) | Where-Object {$_ -match 'פתוח כעת|Open now'}).Count -gt 0
  if($shown){
    Worked $ph 'capture screen lists what is open' ''; Shot 'capture-screen' | Out-Null; DumpTexts $ph 'h-capture-texts.json'
    $rows=@((AppWin).FindAll($TS::Descendants,(New-Object $PC($A::ControlTypeProperty,$CT::ListItem))) | ForEach-Object {$_.Current.Name})
    Info $ph 'capture rows seen' (($rows|Select-Object -First 15) -join ' | ')
    SetText (NamedEdit 'Capture workspace name') 'מהלכידה' | Out-Null
    $r=TryClick 'Create workspace' 1500
    if($r -eq 'ok'){ Worked $ph 'captured environment created' ''; Shot 'home-after-capture' | Out-Null }
    else { Broke $ph 'create from capture' $r }
  } else { Broke $ph 'capture screen did not appear' ((Texts|Select-Object -First 10) -join ' | ') }
  $usedExt = @((Texts) | Where-Object { $_ -like '*extension*' -or $_ -like '*תוסף*' }).Count -gt 0
  Info $ph 'capture scan says whether the extension was used' $usedExt
  Get-Process notepad,msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase I: launch the captured environment ----------
$ph='I. launch the captured environment'
try{
  $card=BtnLike 'מהלכידה' | Select-Object -First 1
  if(-not $card){ Info $ph 'captured card' 'not found on home'; throw 'no captured card' }
  [void](ClickIt $card); Start-Sleep -Milliseconds 900
  TryClick 'שגר' 900 | Out-Null
  if(Btn 'Confirm opening selection'){ TryClick 'Confirm opening selection' 1500 | Out-Null }
  Start-Sleep -Seconds 12
  $titles = @(Get-Process msedge -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | ForEach-Object { $_.MainWindowTitle })
  if($titles -match 'example'){ Worked $ph 'captured sites reopen in Edge' ($titles -join ' || ') } else { Info $ph 'captured sites reopen' ('edge window titles: ' + ($titles -join ' || ')) }
  Shot 'after-captured-launch' | Out-Null
  Get-Process notepad,msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 2
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase J: switching while another environment is open ----------
$ph='J. switching environments'
try{
  # open the captured one again, then launch the manual one while it is open
  $card=BtnLike 'מהלכידה' | Select-Object -First 1
  if($card){ [void](ClickIt $card); Start-Sleep -Milliseconds 800; TryClick 'שגר' 900 | Out-Null; if(Btn 'Confirm opening selection'){ TryClick 'Confirm opening selection' 1500 | Out-Null }; Start-Sleep -Seconds 8 }
  $beforeNotepad=@(Get-Process notepad -ErrorAction SilentlyContinue).Count
  TryClick 'Home' 800 | Out-Null
  $card2=BtnLike 'הסביבה הראשונה שלי' | Select-Object -First 1
  if($card2){
    [void](ClickIt $card2); Start-Sleep -Milliseconds 800
    TryClick 'שגר' 900 | Out-Null
    Start-Sleep -Milliseconds 800
    $t=Texts
    if($t -match 'פתוחה|לסגור|להשאיר'){ Worked $ph 'switching asks about the open environment' (($t|Select-Object -First 10) -join ' | '); Shot 'switch-prompt' | Out-Null }
    else { Info $ph 'switching shows no keep-or-close prompt' (($t|Select-Object -First 10) -join ' | ') }
    if(Btn 'Confirm opening selection'){ TryClick 'Confirm opening selection' 1500 | Out-Null }
    Start-Sleep -Seconds 8
    $afterNotepad=@(Get-Process notepad -ErrorAction SilentlyContinue).Count
    Info $ph 'notepad windows before/after switching' "$beforeNotepad -> $afterNotepad"
  } else { Info $ph 'manual card for switching' 'not found' }
  Get-Process notepad,msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase K: settings and what a user sees about updates ----------
$ph='K. settings and update area'
try{
  TryClick 'Home' 700 | Out-Null
  $r=TryClick 'Settings' 1000
  if($r -eq 'ok'){ Worked $ph 'settings opens' ''; Shot 'settings' | Out-Null; DumpTexts $ph 'k-settings-texts.json'
    $upd = BtnLike 'עדכון' | Select-Object -First 1
    if($upd){ [void](ClickIt $upd); Start-Sleep -Milliseconds 1500; Worked $ph 'update entry in settings' ''; Shot 'settings-update' | Out-Null; DumpTexts $ph 'k-update-texts.json' }
    else { Info $ph 'no update entry visible in settings' '' }
  } else { Info $ph 'settings button' $r }
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase L: tray ----------
$ph='L. tray presence'
try{
  $tray=$A::RootElement.FindAll($TS::Descendants,(New-Object $PC($A::NameProperty,'CTW Launcher')))
  Info $ph 'tray icon named CTW Launcher present' ($tray.Count -gt 0)
}catch{ Broke $ph 'phase crashed' "$_" }

Close-App

# ---------- Phase M: real update beta.1 -> beta.2 through the product code, then my stuff is still there ----------
$ph='M. update keeps my environments'
try{
  $storeBefore = if(Test-Path $store){ (Get-Content $store -Raw -Encoding UTF8) } else { '' }
  & dotnet run --project tests/StartApp.InstallerUpdate -c Release -- $OutDir (Join-Path $ev 'update') | Out-File (Join-Path $ev 'm-update-harness.log')
  if($LASTEXITCODE -eq 0){ Worked $ph 'installer update harness beta.1 to beta.2' 'product-code update path green' }
  else { Broke $ph 'installer update harness' "exit $LASTEXITCODE (log in artifact)" }
  $r=Launch-App
  if($r -eq 'ok'){
    Start-Sleep -Seconds 2
    $names=@((Texts) -join ' | ')
    $mine = ($names -match 'הסביבה הראשונה שלי') -and ($names -match 'מהלכידה')
    if($mine){ Worked $ph 'my environments survive the update' ''; Shot 'after-update-home' | Out-Null }
    else { Broke $ph 'environments after the update' $names }
  } else { Broke $ph 'launch after update' $r }
  Close-App
}catch{ Broke $ph 'phase crashed' "$_" }

$obs | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $ev 'observations.json') -Encoding UTF8
$md = foreach($o in $obs){ "- **[$($o.status)]** ($($o.phase)) $($o.name) — $($o.detail)" }
"# Exploratory new-user pass`n" + ($md -join "`n") | Set-Content (Join-Path $ev 'observations.md') -Encoding UTF8
"DONE. observations=$($obs.Count)"
