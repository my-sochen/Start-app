# Results-notice UI check on the installed beta. NOT a pass/fail suite: every step is observed and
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
function Launch-App(){ $target=$env:APP_EXE; $script:p=Start-Process $target -PassThru; $until=[DateTime]::UtcNow.AddSeconds(40); do{ Start-Sleep -Milliseconds 500; $w=AppWin }while(-not $w -and [DateTime]::UtcNow -lt $until); if(-not $w){ return 'no window' }; Start-Sleep -Seconds 3; return 'ok' }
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

$fixtureRoot = Join-Path $PWD 'notice-fixtures'; New-Item $fixtureRoot -ItemType Directory -Force | Out-Null
$gone = Join-Path $fixtureRoot 'gone.txt'
'temporary' | Set-Content $gone -Encoding UTF8
function NoticeShown(){ return (@(Texts) | Where-Object { $_ -like 'נשלחה בקשת פתיחה ל-*' } | Select-Object -First 1) }
$ph='notice check'
try{
  $r=Launch-App; if($r -ne 'ok'){ Broke $ph 'launch' $r; throw 'no app' }
  Worked $ph 'app starts' ''
  [void](TryClick 'New workspace button' 900)
  SetText (NamedEdit 'Workspace name') 'בדיקת הודעה' | Out-Null
  $tb=NamedEdit 'Item target'; $nb=NamedEdit 'Item name'
  [void](SetType 'File'); SetText $tb $gone | Out-Null; SetText $nb 'קובץ שייעלם' | Out-Null; [void](TryClick 'Add item' 700)
  [void](SetType 'Program'); SetText $tb 'C:\Windows\notepad.exe' | Out-Null; SetText $nb 'פנקס רשימות' | Out-Null; [void](TryClick 'Add item' 700)
  $r=TryClick 'Create workspace' 1200
  if(-not (OnOverview)){ Broke $ph 'create environment' $r; throw 'no env' }
  Worked $ph 'test environment created' ''
  Remove-Item $gone -Force
  for($round=1;$round -le 2;$round++){
    $card=BtnLike 'בדיקת הודעה' | Select-Object -First 1
    if(-not $card){ Broke $ph "card (round $round)" 'not found'; throw 'no card' }
    [void](ClickIt $card); Start-Sleep -Milliseconds 900
    [void](DoLaunch $ph "-round$round")
    $n=NoticeShown
    if($n){ Worked $ph "round ${round}: the notice shows after launching" $n; if($round -eq 1){ Shot 'notice-on-details' | Out-Null } } else { Broke $ph "round ${round}: no notice after launching" ((@(Texts)|Select-Object -First 15) -join ' | '); DumpTexts $ph "no-notice-$round.json" }
    if($round -eq 1){
      $r=TryClick 'Home' 1500
      Info $ph 'go home' $r
      $n2=NoticeShown
      if(-not $n2 -and (OnOverview)){ Worked $ph 'moving from details to home dismisses the notice' ''; Shot 'home-without-notice' | Out-Null } else { Broke $ph 'notice still visible after going home' $n2; DumpTexts $ph 'notice-after-home.json' }
      $r2=TryClick 'Last opening results' 1200
      if($r2 -eq 'ok' -and (@(Texts) -match 'תוצאות הפתיחה').Count -gt 0){ Worked $ph 'last-results entry still opens the full results after the notice is gone' ''; Shot 'last-results-after-dismiss' | Out-Null; DumpTexts $ph 'last-results.json'; [void](TryClick 'Close last opening results' 700) }
      else { Broke $ph 'last-results entry' $r2; DumpTexts $ph 'last-results-failed.json' }
      Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    } else {
      $r=TryClick 'Capture' 900; Info $ph 'open capture menu' $r
      $m=$null; for($i=0;$i -lt 20 -and -not $m;$i++){ $m=$A::RootElement.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::MenuItem)),(New-Object $PC($A::NameProperty,'סביבה חדשה'))))); if(-not $m){Start-Sleep -Milliseconds 250} }
      if($m){ [void](ClickIt $m); Start-Sleep -Milliseconds 2500 }
      $n3=NoticeShown
      if(-not $n3 -and (@(Texts) -match 'לכידה לסביבה').Count -gt 0){ Worked $ph 'moving to the capture screen dismisses the notice' ''; Shot 'capture-without-notice' | Out-Null } else { Broke $ph 'notice still on capture screen or capture did not open' $n3; DumpTexts $ph 'notice-on-capture.json' }
    }
  }
  Close-App
}catch{ Broke $ph 'phase crashed' "$_" }
Get-Process notepad,msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
$obs | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $ev 'observations.json') -Encoding UTF8
$md = foreach($o in $obs){ "- **[$($o.status)]** ($($o.phase)) $($o.name) - $($o.detail)" }
"# Results notice UI check`n" + ($md -join "`n") | Set-Content (Join-Path $ev 'observations.md') -Encoding UTF8
"DONE. observations=$($obs.Count)"
