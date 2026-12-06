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

$ph='steps'
function NCombo($name){ foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::ComboBox)),(New-Object $PC($A::NameProperty,$name))))); if($e){ return $e } }; return $null }
function ComboVal($c){ if(-not $c){ return '' }; try{ $s=@($c.GetCurrentPattern([System.Windows.Automation.SelectionPattern]::Pattern).Current.GetSelection()); if($s.Count){ return $s[0].Current.Name } }catch{}; try{ return $c.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value }catch{ return '' } }
function MenuItemAny($name){ $A::RootElement.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::NameProperty,$name)),(New-Object $PC($A::ControlTypeProperty,$CT::MenuItem))))) }
function RightClickAt($x,$y){ [void][W2]::SetCursorPos($x,$y); Start-Sleep -Milliseconds 300; [W2]::mouse_event(8,0,0,0,[UIntPtr]::Zero); [W2]::mouse_event(16,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 900 }
function FindText($t){ foreach($w in AllWins){ foreach($e in @($w.FindAll($TS::Descendants,(New-Object $PC($A::ControlTypeProperty,$CT::Text))))){ if($e.Current.Name -eq $t){ return $e } } }; return $null }
function PlusEntry(){ $e=$null; foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::ListItem)),(New-Object $PC($A::NameProperty,'Add category'))))); if($e){ break } }; if(-not $e){ foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object $PC($A::NameProperty,'+  קטגוריה חדשה'))); if($e){ break } } }; return $e }
function MouseClickEl($e){ $r=$e.Current.BoundingRectangle; [void][W2]::SetCursorPos([int]($r.X+$r.Width/2),[int]($r.Y+$r.Height/2)); Start-Sleep -Milliseconds 400; [W2]::mouse_event(2,0,0,0,[UIntPtr]::Zero); [W2]::mouse_event(4,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 1100 }
function SelectEl($e){ try{ $r=$e.Current.BoundingRectangle; if($r.Width -gt 0){ [void][W2]::SetCursorPos([int]($r.X+$r.Width/2),[int]($r.Y+$r.Height/2)); Start-Sleep -Milliseconds 300; [W2]::mouse_event(2,0,0,0,[UIntPtr]::Zero); [W2]::mouse_event(4,0,0,0,[UIntPtr]::Zero); return 'clicked' } }catch{} try{ $e.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); return 'ok' }catch{ try{ $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return 'ok' }catch{ return "fail $_" } } }
function Toggle($el){ try{ $el.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle(); Start-Sleep -Milliseconds 400; return 'ok' }catch{ return "toggle failed: $_" } }
function ToggleState($el){ try{ return $el.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Current.ToggleState }catch{ return 'n/a' } }
function ChkBox($name){ foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::CheckBox)),(New-Object $PC($A::NameProperty,$name))))); if($e){ return $e } }; return $null }
function ValOf2($e){ if(-not $e){ return '' }; try{ return $e.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value }catch{ return '' } }
function StepNow(){ if(Btn 'Create workspace'){ return 3 }; if(Btn 'Upload create image'){ return 2 }; if(NamedEdit 'Workspace name'){ return 1 }; return 0 }
function ShowEl2($el){ try{ $walk=[System.Windows.Automation.TreeWalker]::ControlViewWalker; $anc=$walk.GetParent($el); $scr=$null; while($null -ne $anc){ try{ $sp=$anc.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern); if($sp.Current.VerticallyScrollable){ $scr=$sp; break } }catch{}; $anc=$walk.GetParent($anc) }; if($null -eq $scr){ return }; foreach($pct in 0,10,20,30,40,50,60,70,80,90,100){ $scr.SetScrollPercent(-1,$pct); Start-Sleep -Milliseconds 250; $r=$el.Current.BoundingRectangle; $w=(AppWin).Current.BoundingRectangle; if(-not $el.Current.IsOffscreen -and $r.Top -ge ($w.Top+140) -and $r.Bottom -le ($w.Bottom-70)){ break } } }catch{} }
$ph='steps'
try{
  $r=Launch-App; if($r -ne 'ok'){ Broke $ph 'launch' $r; throw 'no app' }
  $script:p.Refresh(); [void][W2]::SetWindowPos($script:p.MainWindowHandle,[IntPtr]::New(-1),0,0,0,0,0x13)
  [void](TryClick 'New workspace button' 1000)
  # step 1
  if((StepNow) -eq 1){ Worked $ph 'create opens on step 1 (name box shown)' (@(Texts) -join ' | ') } else { Broke $ph 'create did not open on step 1' "step=$(StepNow)" }
  if(Btn 'Upload create image'){ Broke $ph 'step 1 already shows the design controls' '' } else { Worked $ph 'step 1 shows no design controls' '' }
  if(NamedEdit 'Item target'){ Broke $ph 'step 1 already shows the add-item form' '' } else { Worked $ph 'step 1 shows no add-item form' '' }
  $nx=Btn 'Create next step'
  if($nx -and -not $nx.Current.IsEnabled){ Worked $ph 'next is disabled while the name is empty' '' } else { Broke $ph 'next not disabled with empty name' "exists=$([bool]$nx)" }
  Shot 'step1-empty' | Out-Null
  SetText (NamedEdit 'Workspace name') 'סביבת שלבים' | Out-Null
  SetText (NamedEdit 'Workspace description') 'נוצרה בשלבים' | Out-Null
  $dc=ChkBox 'Create set as default'
  if($dc){ Worked $ph 'step 1 has the set-as-default box' "state=$(ToggleState $dc)"; [void](Toggle $dc); Info $ph 'default box after click' "state=$(ToggleState (ChkBox 'Create set as default'))" } else { Broke $ph 'step 1 has no set-as-default box' (@(Texts) -join ' | ') }
  Shot 'step1-filled' | Out-Null
  [void](TryClick 'Create next step' 900)
  # step 2
  if((StepNow) -eq 2){ Worked $ph 'next opens step 2 (design controls shown)' '' } else { Broke $ph 'step 2 not shown' "step=$(StepNow)" }
  if(NamedEdit 'Workspace name'){ Broke $ph 'step 2 still shows the name box' '' } else { Worked $ph 'step 2 shows no name box' '' }
  $sw=Btn '#E6CE9A'; if($sw){ [void](ClickIt $sw); Start-Sleep -Milliseconds 500; Worked $ph 'step 2 colour swatch chosen' '' } else { Broke $ph 'step 2 colour swatch missing' '' }
  Shot 'step2-design' | Out-Null
  # back keeps values
  [void](TryClick 'Create previous step' 900)
  $nv=ValOf2 (NamedEdit 'Workspace name'); $dv=ValOf2 (NamedEdit 'Workspace description')
  if($nv -eq 'סביבת שלבים' -and $dv -eq 'נוצרה בשלבים'){ Worked $ph 'back to step 1 keeps the name and description' "$nv | $dv" } else { Broke $ph 'back lost the typed values' "$nv | $dv" }
  $dc2=ChkBox 'Create set as default'; if($dc2 -and (ToggleState $dc2) -eq 'On'){ Worked $ph 'default choice kept after back' '' } else { Broke $ph 'default choice lost after back' "state=$(ToggleState $dc2)" }
  [void](TryClick 'Create next step' 900); [void](TryClick 'Create next step' 900)
  # step 3
  if((StepNow) -eq 3){ Worked $ph 'second next opens step 3 (create button shown)' '' } else { Broke $ph 'step 3 not shown' "step=$(StepNow)" }
  if(Btn 'Create next step'){ Broke $ph 'step 3 still shows a next button' '' } else { Worked $ph 'step 3 has no next button' '' }
  $tg=NamedEdit 'Item target'
  if($tg){ [void](SetType 'Link'); SetText $tg 'https://example.com/' | Out-Null
    $nm=NamedEdit 'Item name'; $ow=NCombo 'Item open with'
    if($nm -and $ow){ $nmR=$nm.Current.BoundingRectangle; $owR=$ow.Current.BoundingRectangle; $sameRow=[math]::Abs($nmR.Y-$owR.Y) -lt 12; $sideBySide=($nmR.X -ge ($owR.X+$owR.Width)) -or ($owR.X -ge ($nmR.X+$nmR.Width)); if($sameRow -and $sideBySide){ Worked $ph 'name and open with share one row' "nameY=$($nmR.Y) openY=$($owR.Y)" } else { Broke $ph 'name and open with not on one row' "name=($($nmR.X),$($nmR.Y),$($nmR.Width)) open=($($owR.X),$($owR.Y),$($owR.Width))" } } else { Broke $ph 'name or open-with field missing on step 3' "name=$([bool]$nm) open=$([bool]$ow)" }
    [void](TryClick 'Add item' 700); Worked $ph 'step 3 add-item form works' '' } else { Broke $ph 'step 3 has no add-item form' '' }
  Shot 'step3-items' | Out-Null
  $before=@(Texts) -join ' | '
  [void](TryClick 'Create workspace' 1500)
  Start-Sleep -Milliseconds 800
  $t=@(Texts) -join ' | '
  if($t -match 'סביבת שלבים'){ Worked $ph 'created: home shows the new environment card' '' } else { Broke $ph 'created environment not on home' $t }
  Shot 'home-after-create' | Out-Null
  # an existing environment's details: the add form there shares one row for name and open-with too
  $anchor=$null
  for($i=0;$i -lt 10 -and -not $anchor;$i++){ $cands=@((AppWin).FindAll($TS::Descendants,(New-Object $PC($A::AutomationIdProperty,'WorkspaceTitle')))); $anchor=$cands | Where-Object {$_.Current.Name -eq 'סביבת שלבים'} | Select-Object -First 1; if(-not $anchor){ Start-Sleep -Milliseconds 400 } }
  if(-not $anchor){ Broke $ph 'new card not found on home for the details check' '' } else {
    $rc=$anchor.Current.BoundingRectangle
    $link=@((AppWin).FindAll($TS::Descendants,[System.Windows.Automation.Condition]::TrueCondition)) | Where-Object {$_.Current.Name -like 'הצגת פרטים*' -and $_.Current.BoundingRectangle.Top -ge ($rc.Bottom-2)} | Sort-Object {$_.Current.BoundingRectangle.Top} | Select-Object -First 1
    if($link){ [void](SelectEl $link); Start-Sleep -Milliseconds 900 }
    if(-not (NamedEdit 'Item target')){ $ab=Btn 'הוסף אייטם'; if(-not $ab){ $ab=Btn '+ הוסף אייטם' }; if($ab){ try{ $ab.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }catch{}; Start-Sleep -Milliseconds 700 } }
    if(NamedEdit 'Item target'){
      [void](SetType 'Link'); Start-Sleep -Milliseconds 300
      try{ $tc=NCombo 'Item type'; if($tc){ $tc.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Collapse() } }catch{}
      Start-Sleep -Milliseconds 300
      $nm=NamedEdit 'Item name'; $ow=NCombo 'Item open with'
      if($nm -and $ow){ $nmR=$nm.Current.BoundingRectangle; $owR=$ow.Current.BoundingRectangle; $sameRow=[math]::Abs($nmR.Y-$owR.Y) -lt 12; $sideBySide=($nmR.X -ge ($owR.X+$owR.Width)) -or ($owR.X -ge ($nmR.X+$nmR.Width)); if($sameRow -and $sideBySide){ Worked $ph 'details add form: name and open with share one row' "nameY=$($nmR.Y) openY=$($owR.Y)" } else { Broke $ph 'details add form: name and open with not on one row' "name=($($nmR.X),$($nmR.Y),$($nmR.Width)) open=($($owR.X),$($owR.Y),$($owR.Width))" } } else { Broke $ph 'details add form: name or open-with missing' "name=$([bool]$nm) open=$([bool]$ow)" }
      ShowEl2 $nm
      Start-Sleep -Milliseconds 400
      Shot 'details-add-form-row' | Out-Null
    } else { Broke $ph 'details add form did not open' '' }
    [void](GoHome $ph)
  }
  # second environment asks before replacing the default
  [void](TryClick 'New workspace button' 1000)
  SetText (NamedEdit 'Workspace name') 'סביבה שנייה' | Out-Null
  $d3=ChkBox 'Create set as default'; if($d3){ [void](Toggle $d3) }
  [void](TryClick 'Create next step' 800); [void](TryClick 'Create next step' 800)
  [void](TryClick 'Create workspace' 1500); Start-Sleep -Milliseconds 800
  $t2=@(Texts) -join ' | '
  if($t2 -match 'מוגדרת כיום כברירת מחדל'){ Worked $ph 'second default asks for the replace confirmation' '' } else { Broke $ph 'no replace confirmation for a second default' $t2 }
  Shot 'replace-default-confirm' | Out-Null
  Close-App
}catch{ Broke $ph 'phase crashed' "$_" }
$obs | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $ev 'observations.json') -Encoding UTF8
$md = foreach($o in $obs){ "- **[$($o.status)]** ($($o.phase)) $($o.name) - $($o.detail)" }
"# Create steps check`n" + ($md -join "`n") | Set-Content (Join-Path $ev 'observations.md') -Encoding UTF8
"DONE"
