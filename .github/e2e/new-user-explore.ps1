# Exploratory new-user pass on the installed beta. NOT a pass/fail suite: every step is observed and
# recorded (worked / broke / confusing / info), the run continues after surprises, and screenshots are
# taken only of screens that render fine. Evidence lands in explore-evidence/.
param([string]$OutDir = "$PWD/out")
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Drawing,System.Windows.Forms
Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class W2 { [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y); [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Rt, B; } [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r); [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags); [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, UIntPtr e); }'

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
function AppWin(){ if(-not $script:p -or $script:p.HasExited){ return $null }; $ws=@($A::RootElement.FindAll($TS::Children,(New-Object $PC($A::ProcessIdProperty,$script:p.Id)))) | Where-Object {$_.Current.ControlType -eq $CT::Window -and $_.Current.Name}; if(-not $ws){ return $null }; return @($ws)[0] }
function AllWins(){ if(-not $script:p -or $script:p.HasExited){ return @() }; @($A::RootElement.FindAll($TS::Children,(New-Object $PC($A::ProcessIdProperty,$script:p.Id)))) | Where-Object {$_.Current.ControlType -eq $CT::Window} }
function Btn($name){ $fallback=$null; foreach($w in AllWins){ foreach($b in @($w.FindAll($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::Button)),(New-Object $PC($A::NameProperty,$name))))))){ if($b.Current.IsEnabled){ return $b }; if(-not $fallback){ $fallback=$b } } }; return $fallback }
function BtnLike($needle){ $found=@(); foreach($w in AllWins){ $found += @($w.FindAll($TS::Descendants,(New-Object $PC($A::ControlTypeProperty,$CT::Button)))) | Where-Object {$_.Current.Name -like "*$needle*"} }; $found }
function NamedEdit($name){ foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::Edit)),(New-Object $PC($A::NameProperty,$name))))); if($e){ return $e } }; return $null }
function Texts(){ foreach($w in AllWins){ @($w.FindAll($TS::Descendants,(New-Object $PC($A::ControlTypeProperty,$CT::Text))) | ForEach-Object {$_.Current.Name} | Where-Object {$_}) } }
function DumpTexts($phase,$file){ @(Texts) | ConvertTo-Json | Set-Content (Join-Path $ev $file) -Encoding UTF8; Info $phase "visible texts dumped" $file }
function Shot($name){ if(-not $script:p){ return 'no process' }; try{ $script:p.Refresh(); [void][W2]::SetWindowPos($script:p.MainWindowHandle, [IntPtr]::New(-1), 0,0,0,0, 0x13); [void][W2]::SetCursorPos(5,5); Start-Sleep -Milliseconds 400; $r=New-Object W2+R; [void][W2]::GetWindowRect($script:p.MainWindowHandle,[ref]$r); $wd=$r.Rt-$r.L; $h=$r.B-$r.T; if($wd -le 0 -or $h -le 0){ return 'no rect' }; $script:shot++; $f=Join-Path $ev ("explore-{0:00}-{1}.png" -f $script:shot,$name); $bmp=New-Object System.Drawing.Bitmap $wd,$h; $g=[System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L,$r.T,0,0,$bmp.Size); $bmp.Save($f); $g.Dispose(); $bmp.Dispose(); [void][W2]::SetWindowPos($script:p.MainWindowHandle, [IntPtr]::New(-2), 0,0,0,0, 0x13); return "saved" } catch { return "shot failed: $_" } }
function ClickIt($el){ try{ $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true } catch { return $false } }
# clicks any control whose Name matches, whatever its control type; walks up to 3 parents for InvokePattern, then falls back to a real mouse click on the element's box
function ClickAny($needle,$settle=900){ for($i=0;$i -lt 20;$i++){ foreach($w in AllWins){ $tw=[System.Windows.Automation.TreeWalker]::ControlViewWalker; foreach($e in @($w.FindAll($TS::Descendants,(New-Object $PC($A::NameProperty,$needle))))){ $t=$e; for($up=0;$up -lt 3 -and $t;$up++){ if($t.Current.IsEnabled -and (ClickIt $t)){ Start-Sleep -Milliseconds $settle; return 'ok' }; try{$t=$tw.GetParent($t)}catch{$t=$null} }; try{ $rc=$e.Current.BoundingRectangle; if($rc.Width -gt 0){ $script:p.Refresh(); [void][W2]::SetWindowPos($script:p.MainWindowHandle,[IntPtr]::New(-1),0,0,0,0,0x13); Start-Sleep -Milliseconds 300; [void][W2]::SetCursorPos([int]($rc.X+$rc.Width/2),[int]($rc.Y+$rc.Height/2)); Start-Sleep -Milliseconds 150; [W2]::mouse_event(0x02,0,0,0,[UIntPtr]::Zero); [W2]::mouse_event(0x04,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds $settle; [void][W2]::SetWindowPos($script:p.MainWindowHandle,[IntPtr]::New(-2),0,0,0,0,0x13); return 'ok-mouse' } }catch{} } }; Start-Sleep -Milliseconds 250 }; return "clickable '$needle' not found or not invokable" }
function TryClick($name,$settle=900){ for($i=0;$i -lt 20;$i++){ $b=Btn $name; if($b -and $b.Current.IsEnabled){ break }; Start-Sleep -Milliseconds 250 }; if(-not $b){ return "button '$name' not found" }; if(-not $b.Current.IsEnabled){ return "button '$name' stayed disabled" }; if(-not (ClickIt $b)){ return "button '$name' not invokable" }; Start-Sleep -Milliseconds $settle; return 'ok' }
function SetText($edit,$text){ if(-not $edit){ return 'edit missing' }; try{ $edit.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($text) } catch { return "set failed: $_" }; Start-Sleep -Milliseconds 300; return 'ok' }
function SetType($typeName){ $labels=@{Link='אתר';File='קובץ';Folder='תיקייה';Program='תוכנה'}; $label=$labels[$typeName]; $combo=$null; foreach($w in AllWins){ $combo=$w.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::ComboBox)),(New-Object $PC($A::NameProperty,'Item type'))))); if($combo){break} }; if(-not $combo){ return 'type combo missing' }; $combo.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep -Milliseconds 250; $m=@($combo.FindAll($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::ListItem)),(New-Object $PC($A::NameProperty,$label)))))); if($m.Count -ne 1){ return "type choice $label found $($m.Count)" }; $m[0].GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep -Milliseconds 250; return 'ok' }
function Launch-App(){ $target=Join-Path $env:LOCALAPPDATA 'Programs\StartApp\StartApp.App.exe'; $script:p=Start-Process $target -PassThru; $until=[DateTime]::UtcNow.AddSeconds(40); do{ Start-Sleep -Milliseconds 500; $w=AppWin }while(-not $w -and [DateTime]::UtcNow -lt $until); if(-not $w){ return 'no window' }; Start-Sleep -Seconds 3; return 'ok' }
function Close-App(){ if($script:p -and -not $script:p.HasExited){ $script:p.CloseMainWindow() | Out-Null; Start-Sleep -Seconds 2; if(-not $script:p.HasExited){ Stop-Process -Id $script:p.Id -Force } }; Get-Process StartApp.App -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1 }
function OnOverview(){ return ($null -ne (Btn 'New workspace button')) }
function Close-Modals($phase){ foreach($closer in @('Close last opening results','לא עכשיו')){ $b=Btn $closer; if($b){ $r=TryClick $closer 700; Info $phase "closed overlay: $closer" $r } }; $ab=Btn 'פריטים שזוהו כפתוחים'; if(-not $ab){ $t=@(Texts); if($t -match 'פריטים שזוהו כפתוחים'){ $r=TryClick 'ביטול' 700; Info $phase 'dismissed already-open dialog' $r } } }
function GoHome($phase){ for($i=0;$i -lt 4;$i++){ if(OnOverview){ return $true }; Close-Modals $phase; [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 500; $r=TryClick 'Home' 900; Info $phase "navigate home attempt $i" $r; if(OnOverview){ return $true } }; return $false }
# After confirming a launch the app may ask about items it sees as already open; answer "continue opening".
function Handle-AlreadyOpen($phase){ $deadline=[DateTime]::UtcNow.AddSeconds(12); while([DateTime]::UtcNow -lt $deadline){ if(Btn 'המשך לפתיחה'){ Worked $phase 'app notices items that are already open and asks before reopening' ''; Shot 'already-open-prompt' | Out-Null; DumpTexts $phase 'already-open-texts.json'; $r=TryClick 'המשך לפתיחה' 1200; Info $phase 'answer continue-opening' $r; return $true }; Start-Sleep -Milliseconds 500 }; return $false }
function DoLaunch($phase,$expectNote){
  $r=TryClick 'שגר' 1200; if($r -ne 'ok'){ Broke $phase 'launch button' $r; return $false }
  Start-Sleep -Milliseconds 800
  if(Btn 'Confirm opening selection'){ Worked $phase 'launch asks what to open first' ''; Shot ("launch-selection" + $expectNote) | Out-Null; DumpTexts $phase ("selection" + $expectNote + ".json"); $r=TryClick 'Confirm opening selection' 1500; Info $phase 'confirm selection' $r }
  [void](Handle-AlreadyOpen $phase)
  Start-Sleep -Seconds 10
  [void](Handle-AlreadyOpen $phase)
  return $true
}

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
  if($runVal){ Info $ph 'default install adds a Windows start-up entry' $runVal } else { Info $ph 'default install adds no Windows start-up entry (opt-in checkbox in the installer)' '' }
  $r=Launch-App
  if($r -eq 'ok'){
    Worked $ph 'first launch opens the main window' ''
    DumpTexts $ph 'a-first-launch-texts.json'
    Shot 'first-launch-home' | Out-Null
    $t=@(Texts)
    if($t -match 'ראשונה|צור|חדשה|להתחיל'){ Worked $ph 'home guides a brand-new user' '' } else { Confusing $ph 'a brand-new user lands on a mostly empty home with no guidance text, only a small + button' (($t|Select-Object -First 12) -join ' | ') }
  } else { Broke $ph 'first launch' $r }
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase B: wander the empty app ----------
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
  $r=TryClick 'Create workspace' 900
  $stillHere = NamedEdit 'Workspace name'
  if($stillHere){ Worked $ph 'create with an empty name stays on the form (no half-save)' ''; DumpTexts $ph 'c-empty-name.json' } else { Info $ph 'create with an empty name left the form' 'nameless environment may have been created' }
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
  if($r -eq 'ok' -and (OnOverview)){ Worked $ph 'environment created and home shows it' ''; Shot 'home-with-first-card' | Out-Null }
  else { Broke $ph 'create workspace' $r }
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase D: details + single-item open ----------
$ph='D. environment details'
try{
  $card=BtnLike 'הסביבה הראשונה שלי' | Select-Object -First 1
  if(-not $card){ Broke $ph 'find the new card' 'not on home'; throw 'no card' }
  [void](ClickIt $card); Start-Sleep -Milliseconds 900
  if(NamedEdit 'Workspace name'){ Worked $ph 'whole-card click opens details' ''; Shot 'details-screen' | Out-Null; DumpTexts $ph 'd-details-texts.json' }
  else { Info $ph 'whole-card click did not open details' ((@(Texts)|Select-Object -First 8) -join ' | ') }
  $r=TryClick 'קובץ לדוגמה' 800
  if($r -eq 'ok'){
    Start-Sleep -Seconds 3
    if(Get-Process notepad -ErrorAction SilentlyContinue){ Worked $ph 'clicking one item opens just it (file opened in notepad)' ''; Get-Process notepad | Stop-Process -Force }
    else{ Info $ph 'single item click' 'item clicked, no notepad detected' }
    $r2=TryClick 'Last opening results' 1000
    if($r2 -eq 'ok'){ Worked $ph 'single-item result panel' ''; DumpTexts $ph 'd-single-result.json'; TryClick 'Close last opening results' 500 | Out-Null }
  } else { Info $ph 'click one item by name' $r }
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase E: launch the environment ----------
$ph='E. first launch of a saved environment'
try{
  if(DoLaunch $ph ''){
    $opened=@()
    if(Get-Process notepad -ErrorAction SilentlyContinue){ $opened+='notepad' }
    if(Get-Process msedge -ErrorAction SilentlyContinue){ $opened+='edge' }
    $r2=TryClick 'Last opening results' 1200
    if($r2 -eq 'ok' -and (@(Texts) -match 'תוצאות הפתיחה').Count -gt 0){ Worked $ph 'opening results panel' ''; Shot 'opening-results' | Out-Null; DumpTexts $ph 'e-opening-results.json'; TryClick 'Close last opening results' 500 | Out-Null }
    else { Info $ph 'opening results panel' $r2 }
    if($opened.Count -gt 0){ Worked $ph 'launch opened apps' ($opened -join ', ') } else { Broke $ph 'launch opened nothing visible' '' }
  }
  Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  try{ (New-Object -ComObject Shell.Application).Windows() | Where-Object { $_.LocationURL -like '*explore-fixtures*' } | ForEach-Object { $_.Quit() } }catch{}
  Start-Sleep -Seconds 2
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase F: missing file ----------
$ph='F. launch with a missing file'
try{
  Remove-Item (Join-Path $fixtureRoot 'ok.txt') -Force
  if(DoLaunch $ph '-missing'){
    $r2=TryClick 'Last opening results' 1200
    if($r2 -eq 'ok' -and (@(Texts) -match 'תוצאות הפתיחה').Count -gt 0){
      Shot 'results-missing-file' | Out-Null; DumpTexts $ph 'f-results-missing.json'
      $rt = @(Texts) -join ' | '
      $sentAll = (@(Texts) | Where-Object { $_ -eq 'בקשת הפתיחה נשלחה. אין בכך אישור שהפריט נטען.' }).Count
      Info $ph 'rows all saying only open-request-sent' $sentAll
      if($rt -match 'ok.txt'){ Info $ph 'missing file row shown like the rest' '' } else { Info $ph 'missing file row absent from results' '' }
      # expand the technical details of the file row (second expander) to see if the failure hides there
      $exp=@(); foreach($w in AllWins){ $exp += @($w.FindAll($TS::Descendants,(New-Object $PC($A::ControlTypeProperty,$CT::Button)))) | Where-Object {$_.Current.Name -eq 'פרטים טכניים'} }
      if($exp.Count -ge 2){ [void](ClickIt $exp[1]); Start-Sleep -Milliseconds 900; Shot 'results-missing-file-details' | Out-Null; DumpTexts $ph 'f-results-technical.json' }
      else { Info $ph 'technical details expanders found' $exp.Count }
      $r3=TryClick 'Close last opening results' 700; Info $ph 'close results panel' $r3
    } else { Info $ph 'results panel after missing file' $r2 }
  }
  'hello again' | Set-Content (Join-Path $fixtureRoot 'ok.txt') -Encoding UTF8
  Get-Process notepad,msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase G: empty environment ----------
$ph='G. empty environment'
try{
  if(-not (GoHome $ph)){ Broke $ph 'get back home' 'overview unreachable'; throw 'no home' }
  $r=TryClick 'New workspace button' 900
  if($r -eq 'ok'){
    SetText (NamedEdit 'Workspace name') 'ריקה' | Out-Null
    TryClick 'Create workspace' 1000 | Out-Null
    $card=BtnLike 'ריקה' | Select-Object -First 1
    if($card){ [void](ClickIt $card); Start-Sleep -Milliseconds 800 }
    $r=TryClick 'שגר' 1000
    Start-Sleep -Milliseconds 800
    $t=@(Texts)
    if($t -match 'ריקה|אין אייטמים|להוסיף'){ Worked $ph 'launching an empty environment explains itself' ''; Shot 'empty-environment-dialog' | Out-Null; DumpTexts $ph 'g-empty-env.json' }
    else { Confusing $ph 'launching an empty environment' (($t|Select-Object -First 10) -join ' | ') }
  } else { Broke $ph 'create empty environment' $r }
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase H: first capture (Edge + extension) ----------
$ph='H. first capture'
try{
  if(-not (GoHome $ph)){ Broke $ph 'get back home' 'overview unreachable'; throw 'no home' }
  $extId='pmpfghghjgkepmphkkaddfhbifapgpgd'
  $work=Join-Path $PWD 'explore-ext'; New-Item $work -ItemType Directory -Force | Out-Null
  Copy-Item -Recurse extension/edge "$work/ext"
  $csc='C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  & $csc /nologo /out:"$work\host.exe" (Join-Path $PWD 'tools\bridge-host\BridgeHost.cs') | Out-Null
  $hm="$work/host-manifest.json"
  @{ name='com.startapp.sitebridge'; description='Start-app site bridge host (POC)'; path="$work\host.exe"; type='stdio'; allowed_origins=@("chrome-extension://$extId/") } | ConvertTo-Json | Out-File -Encoding ascii $hm
  reg add "HKCU\Software\Microsoft\Edge\NativeMessagingHosts\com.startapp.sitebridge" /ve /d "$hm" /f | Out-Null
  Info $ph 'extension connected' 'Edge only; bridge host registered and unpacked extension loaded'
  $edgeProfile=Join-Path $PWD 'edge-explore-profile'
  $np=Start-Process notepad.exe -PassThru
  Start-Process explorer.exe -ArgumentList "`"$fixtureRoot`""
  try{ Start-Process msedge -ArgumentList '--new-window','--no-first-run','--no-default-browser-check',"--user-data-dir=$edgeProfile","--load-extension=$work\ext",'--disable-features=DisableLoadExtensionCommandLineSwitch,ExtensionManifestV2Unsupported','https://example.com/','https://example.org/','https://example.net/' | Out-Null }catch{ Info $ph 'edge start' "$_" }
  Start-Sleep -Seconds 10
  $r=TryClick 'Capture' 900
  if($r -ne 'ok'){ Broke $ph 'capture button' $r; throw 'no capture' }
  $m=$null; for($i=0;$i -lt 20 -and -not $m;$i++){ $m=$A::RootElement.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::MenuItem)),(New-Object $PC($A::NameProperty,'סביבה חדשה'))))); if(-not $m){Start-Sleep -Milliseconds 250} }
  if($m){ [void](ClickIt $m); Start-Sleep -Milliseconds 1200 } else { Broke $ph 'capture menu new environment' 'menu item missing' }
  $deadline=[DateTime]::UtcNow.AddSeconds(90); $shown=$false; $countLine=''
  while([DateTime]::UtcNow -lt $deadline -and -not $shown){ $tt=@(Texts); $cl=$tt | Where-Object {$_ -like '*נמצאו * פריטים*'} | Select-Object -First 1; if($cl -and -not ($tt | Where-Object {$_ -like '*סורק*'})){ $shown=$true; $countLine=$cl }; Start-Sleep -Milliseconds 500 }
  Info $ph 'capture scan result line' $countLine
  if($shown){
    Worked $ph 'capture screen lists what is open, sites come through the extension' ''; Shot 'capture-screen' | Out-Null; DumpTexts $ph 'h-capture-texts.json'
    $usedExt = @((Texts) | Where-Object { $_ -like '*extension*' -or $_ -like '*תוסף*' }).Count -gt 0
    Info $ph 'capture scan mentions the extension' $usedExt
    $nameEdit = NamedEdit 'Capture workspace name'; if(-not $nameEdit){ $nameEdit = NamedEdit 'שם הסביבה' }
    $sr = SetText $nameEdit 'מהלכידה'
    Info $ph 'name the captured environment' $sr
    $cb = BtnLike 'צור סביבה' | Select-Object -First 1
    if($cb -and $cb.Current.IsEnabled){ [void](ClickIt $cb); Start-Sleep -Milliseconds 1500; $r='ok' }
    elseif($cb){ $r="create button 'צור סביבה מהלכידה' stayed disabled" }
    else { $r=ClickAny 'צור סביבה מהלכידה' 1500 }
    if($r -eq 'ok'){ Worked $ph 'captured environment created' ''; Shot 'home-after-capture' | Out-Null }
    else {
      Broke $ph 'create from capture' $r
      # evidence fallback: scroll the virtualized list and collect the row texts
      $script:p.Refresh(); $rr=New-Object W2+R; [void][W2]::GetWindowRect($script:p.MainWindowHandle,[ref]$rr); [void][W2]::SetCursorPos(($rr.L+$rr.Rt)/2, ($rr.T+$rr.B)/2)
      $allRows = New-Object System.Collections.ArrayList
      foreach($t in @(Texts)){ [void]$allRows.Add($t) }
      for($k=0;$k -lt 8;$k++){ [W2]::mouse_event(0x0800,0,0,[uint32]4294966976,[UIntPtr]::Zero); Start-Sleep -Milliseconds 450; foreach($t in @(Texts)){ if(-not $allRows.Contains($t)){ [void]$allRows.Add($t) } } }
      Info $ph 'all capture rows seen (scrolled)' (($allRows | Where-Object { $_ -match 'example|notepad|Notepad|explore-fixtures|Terminal|Edge|\.' }) -join ' | ')
      Info $ph 'capture found the Edge tabs through the extension' ([bool]($allRows | Where-Object { $_ -like '*example*' }))
    }
  } else { Broke $ph 'capture screen did not finish scanning in 90s' ((@(Texts)|Select-Object -First 12) -join ' | '); DumpTexts $ph 'h-capture-stuck.json'; Shot 'capture-stuck' | Out-Null }
  # always leave capture mode before moving on; a stuck capture screen disables home and poisons later phases
  $xcap = BtnLike 'סגירת הלכידה' | Select-Object -First 1
  if($xcap){
    [void](ClickIt $xcap); Start-Sleep -Milliseconds 900
  } else { [void](ClickAny 'סגירת הלכידה' 900) }
  if($xcap -or $true){ DumpTexts $ph 'h-close-capture.json'
    foreach($c in @('סגירת הלכידה','סגירה','אישור','המשך','Close capture')){ $rr=ClickAny $c 700; if($rr -like 'ok*'){ break } }
  }
  Get-Process notepad,msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase I: launch the captured environment ----------
$ph='I. launch the captured environment'
try{
  if(-not (GoHome $ph)){ Broke $ph 'get back home' 'overview unreachable'; throw 'no home' }
  $card=BtnLike 'מהלכידה' | Select-Object -First 1
  if(-not $card){ Info $ph 'captured card' 'not found on home'; throw 'no captured card' }
  [void](ClickIt $card); Start-Sleep -Milliseconds 900
  [void](DoLaunch $ph '-captured')
  $titles = @(Get-Process msedge -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | ForEach-Object { $_.MainWindowTitle })
  if($titles -match 'example'){ Worked $ph 'captured sites reopen in Edge' ($titles -join ' || ') } else { Info $ph 'captured sites reopen' ('edge window titles: ' + ($titles -join ' || ')) }
  Get-Process notepad,msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 2
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase J: switching while another environment is open ----------
$ph='J. switching environments'
try{
  if(-not (GoHome $ph)){ Broke $ph 'get back home' 'overview unreachable'; throw 'no home' }
  $card=BtnLike 'מהלכידה' | Select-Object -First 1
  if($card){ [void](ClickIt $card); Start-Sleep -Milliseconds 800; [void](DoLaunch $ph '-switch-first') }
  $beforeNp=@(Get-Process notepad -ErrorAction SilentlyContinue).Count
  $beforeEdge=@(Get-Process msedge -ErrorAction SilentlyContinue).Count
  [void](GoHome $ph)
  $card2=BtnLike 'הסביבה הראשונה שלי' | Select-Object -First 1
  if($card2){
    [void](ClickIt $card2); Start-Sleep -Milliseconds 800
    $r=TryClick 'שגר' 900
    Start-Sleep -Milliseconds 1500
    $t=@(Texts)
    if($t -match 'פתוחה כרגע|לסגור את|להשאיר'){ Worked $ph 'switching asks about the currently open environment' ''; Shot 'switch-prompt' | Out-Null; DumpTexts $ph 'j-switch-texts.json' }
    else { Info $ph 'switching shows no keep-or-close prompt for the open environment' (($t|Select-Object -First 12) -join ' | ') }
    if(Btn 'Confirm opening selection'){ $r=TryClick 'Confirm opening selection' 1500; Info $ph 'confirm selection (switch)' $r }
    [void](Handle-AlreadyOpen $ph)
    Start-Sleep -Seconds 8
    [void](Handle-AlreadyOpen $ph)
    $afterNp=@(Get-Process notepad -ErrorAction SilentlyContinue).Count
    $afterEdge=@(Get-Process msedge -ErrorAction SilentlyContinue).Count
    Info $ph 'windows before/after switching' "notepad $beforeNp->$afterNp, edge $beforeEdge->$afterEdge"
  } else { Info $ph 'manual card for switching' 'not found' }
  Get-Process notepad,msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase K: settings + update check as a user sees it ----------
$ph='K. settings and update area'
try{
  [void](GoHome $ph)
  $r=TryClick 'Settings' 1200
  if($r -eq 'ok'){
    Worked $ph 'settings opens' ''; Shot 'settings' | Out-Null; DumpTexts $ph 'k-settings-texts.json'
    # the updates group sits low on the settings page; raise the app and wheel-scroll down so it is realized
    $script:p.Refresh(); [void][W2]::SetWindowPos($script:p.MainWindowHandle, [IntPtr]::New(-1), 0,0,0,0, 0x13); $r3=New-Object W2+R; [void][W2]::GetWindowRect($script:p.MainWindowHandle,[ref]$r3); [void][W2]::SetCursorPos(($r3.L+$r3.Rt)/2, ($r3.T+$r3.B)/2)
    for($k=0;$k -lt 6;$k++){ [W2]::mouse_event(0x0800,0,0,[uint32]4294966976,[UIntPtr]::Zero); Start-Sleep -Milliseconds 400 }
    [void][W2]::SetWindowPos($script:p.MainWindowHandle, [IntPtr]::New(-2), 0,0,0,0, 0x13)
    $r=TryClick 'בדוק עדכונים' 2000
    if($r -ne 'ok'){ $r=ClickAny 'בדוק עדכונים' 2000 }
    if($r -eq 'ok'){ Start-Sleep -Seconds 6; Worked $ph 'manual update check clickable' ''; Shot 'settings-update-check' | Out-Null; DumpTexts $ph 'k-update-result.json' }
    else { Info $ph 'manual update check button' $r }
  } else { Info $ph 'settings button' $r }
}catch{ Broke $ph 'phase crashed' "$_" }

# ---------- Phase L: tray ----------
$ph='L. tray presence'
try{
  $tray=$A::RootElement.FindAll($TS::Descendants,(New-Object $PC($A::NameProperty,'CTW Launcher')))
  Info $ph 'tray icon named CTW Launcher present' ($tray.Count -gt 0)
}catch{ Broke $ph 'phase crashed' "$_" }

Close-App

# ---------- Phase M: real update beta.1 -> beta.2, then beta.2 opens beta.1 data ----------
$ph='M. update keeps my environments'
try{
  $storeBackup = Join-Path $ev 'my-store-before-update.json'
  if(Test-Path $store){ Copy-Item $store $storeBackup -Force; Worked $ph 'backed up my environments before the update' '' } else { Broke $ph 'my store before update' 'missing' }
  & dotnet run --project tests/StartApp.InstallerUpdate -c Release -- $OutDir (Join-Path $ev 'update') *>&1 | Out-File (Join-Path $ev 'm-update-harness.log') -Encoding UTF8
  if($LASTEXITCODE -eq 0){ Worked $ph 'installer update harness beta.1 to beta.2 (product path, seeded store survives)' 'exit 0' }
  else { Broke $ph 'installer update harness' "exit $LASTEXITCODE (log in artifact)" }
  # the harness reseeds the store with its own marks by design; put MY store back and see beta.2 read it
  if(Test-Path $storeBackup){ Copy-Item $storeBackup $store -Force }
  $r=Launch-App
  if($r -eq 'ok'){
    Start-Sleep -Seconds 2
    $names = @(Texts) -join ' | '
    $first = $names -match 'הסביבה הראשונה שלי'
    $captured = $names -match 'מהלכידה'
    $ver = (Get-Item (Join-Path $env:LOCALAPPDATA 'Programs\StartApp\StartApp.App.dll')).VersionInfo.ProductVersion
    Info $ph 'installed version after update' $ver
    if($first -and $captured){ Worked $ph 'the updated app opens both environments I made before the update' ''; Shot 'after-update-home' | Out-Null }
    elseif($first){ Worked $ph 'the updated app opens the environment I made before the update (capture env not created this run)' ''; Shot 'after-update-home' | Out-Null }
    else { Broke $ph 'my environments under the updated app' $names }
    $syncPrompt = @(Texts) | Where-Object { $_ -like '*לסנכרן אתרים*' }
    if($syncPrompt){ Info $ph 'on launch the app asks to open the browser for site sync' ($syncPrompt -join ' | '); TryClick 'לא עכשיו' 700 | Out-Null }
  } else { Broke $ph 'launch after update' $r }
  Close-App
}catch{ Broke $ph 'phase crashed' "$_" }

$obs | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $ev 'observations.json') -Encoding UTF8
$md = foreach($o in $obs){ "- **[$($o.status)]** ($($o.phase)) $($o.name) — $($o.detail)" }
"# Exploratory new-user pass`n" + ($md -join "`n") | Set-Content (Join-Path $ev 'observations.md') -Encoding UTF8
"DONE. observations=$($obs.Count)"
