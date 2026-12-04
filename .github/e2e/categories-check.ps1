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

$ph='categories'
function NCombo($name){ foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::ComboBox)),(New-Object $PC($A::NameProperty,$name))))); if($e){ return $e } }; return $null }
function ComboVal($c){ if(-not $c){ return '' }; try{ $s=@($c.GetCurrentPattern([System.Windows.Automation.SelectionPattern]::Pattern).Current.GetSelection()); if($s.Count){ return $s[0].Current.Name } }catch{}; try{ return $c.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value }catch{ return '' } }
function MenuItemAny($name){ $A::RootElement.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::NameProperty,$name)),(New-Object $PC($A::ControlTypeProperty,$CT::MenuItem))))) }
function RightClickAt($x,$y){ [void][W2]::SetCursorPos($x,$y); Start-Sleep -Milliseconds 300; [W2]::mouse_event(8,0,0,0,[UIntPtr]::Zero); [W2]::mouse_event(16,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 900 }
function FindText($t){ foreach($w in AllWins){ foreach($e in @($w.FindAll($TS::Descendants,(New-Object $PC($A::ControlTypeProperty,$CT::Text))))){ if($e.Current.Name -eq $t){ return $e } } }; return $null }
function PlusEntry(){ $e=$null; foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::ListItem)),(New-Object $PC($A::NameProperty,'Add category'))))); if($e){ break } }; if(-not $e){ foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object $PC($A::NameProperty,'+  קטגוריה חדשה'))); if($e){ break } } }; return $e }
function SelectEl($e){ try{ $r=$e.Current.BoundingRectangle; if($r.Width -gt 0){ [void][W2]::SetCursorPos([int]($r.X+$r.Width/2),[int]($r.Y+$r.Height/2)); Start-Sleep -Milliseconds 300; [W2]::mouse_event(2,0,0,0,[UIntPtr]::Zero); [W2]::mouse_event(4,0,0,0,[UIntPtr]::Zero); return 'clicked' } }catch{} try{ $e.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); return 'ok' }catch{ try{ $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return 'ok' }catch{ return "fail $_" } } }
try{
  $r=Launch-App; if($r -ne 'ok'){ Broke $ph 'launch' $r; throw 'no app' }
  $script:p.Refresh(); [void][W2]::SetWindowPos($script:p.MainWindowHandle,[IntPtr]::New(-1),0,0,0,0,0x13)
  # 1. create screen
  [void](TryClick 'New workspace button' 1000)
  SetText (NamedEdit 'Workspace name') 'סביבת בדיקה' | Out-Null
  if(Btn 'Manage workspace categories'){ Broke $ph 'create: old manage button still there' '' } else { Worked $ph 'create: manage button is gone' '' }
  $cb=NCombo 'Workspace category'
  if(-not $cb){ Broke $ph 'create: category dropdown missing' ''; throw 'no combo' }
  try{ $cb.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand() }catch{}; Start-Sleep -Milliseconds 700
  Shot 'create-dropdown-open' | Out-Null
  $pe=PlusEntry
  if(-not $pe){ Broke $ph 'create: no plus row at the end of the dropdown' ''; throw 'no plus' }
  Worked $ph 'create: dropdown has the plus row' ''
  try{ $pe.GetCurrentPattern([System.Windows.Automation.ScrollItemPattern]::Pattern).ScrollIntoView(); Start-Sleep -Milliseconds 500; Shot 'create-dropdown-plus-visible' | Out-Null }catch{}
  $pr=$pe.Current.BoundingRectangle; Info $ph 'plus row box' "$([int]$pr.X),$([int]$pr.Y),$([int]$pr.Width)x$([int]$pr.Height) offscreen=$($pe.Current.IsOffscreen)"
  [System.Windows.Forms.SendKeys]::SendWait('{END}'); Start-Sleep -Milliseconds 500; Shot 'create-dropdown-end' | Out-Null; [System.Windows.Forms.SendKeys]::SendWait('{ENTER}'); Start-Sleep -Milliseconds 1200
  $ne=NamedEdit 'New category name'
  if($ne){ Worked $ph 'create: plus opens the add popup' ''; Shot 'add-popup-from-plus' | Out-Null } else { Broke $ph 'create: plus did not open the add popup' ((Texts) -join ' | '); throw 'no popup' }
  if(Btn 'Pick category'){ Broke $ph 'popup still has a Pick button' '' } else { Worked $ph 'popup has no Pick button' '' }
  if(FindText 'קטגוריה חדשה'){ Worked $ph 'add-only popup title' '' } else { Info $ph 'add-only popup title not found' ((Texts) -join ' | ') }
  SetText $ne 'מותאמת בדיקה' | Out-Null
  [void](TryClick 'Add category' 1200)
  if(NamedEdit 'New category name'){ Broke $ph 'popup stayed open after add' '' } else { Worked $ph 'popup closes after add' '' }
  $cv=ComboVal (NCombo 'Workspace category')
  if($cv -eq 'מותאמת בדיקה'){ Worked $ph 'create: new category selected at once' $cv } else { Broke $ph 'create: new category not selected' "value='$cv'" }
  Shot 'create-new-category-selected' | Out-Null
  [void](TryClick 'Create workspace' 1500)
  # 2. Options -> קטגוריות
  [void](TryClick 'Home' 900)
  $ob=Btn 'Options menu'
  if($ob){ [void](ClickIt $ob); Start-Sleep -Milliseconds 900 }
  $oi=MenuItemAny 'קטגוריות'
  if($oi){ Worked $ph 'Options has a categories entry' ''; Shot 'options-menu' | Out-Null; try{ $oi.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }catch{}; Start-Sleep -Milliseconds 1000
    if(NamedEdit 'New category name'){ Worked $ph 'Options entry opens the category popup' ''; Shot 'options-categories-popup' | Out-Null } else { Broke $ph 'Options entry did not open popup' '' }
    if(Btn 'Pick category'){ Broke $ph 'options popup has a Pick button' '' } else { Worked $ph 'options popup has no Pick button' '' }
    if(Btn 'Rename category'){ Worked $ph 'options popup offers rename for own category' '' } else { Info $ph 'no rename button visible (list scroll?)' '' }
    [void](TryClick 'Close category popup' 900)
  } else { Broke $ph 'Options has no categories entry' ''; [System.Windows.Forms.SendKeys]::SendWait('{ESC}') }
  # 3. card right-click
  Start-Sleep -Milliseconds 600
  Start-Sleep -Milliseconds 500
  $wa=BtnLike 'סביבת בדיקה' | Select-Object -First 1
  if(-not $wa){ Broke $ph 'card button not found' ((Texts) -join ' | '); throw 'no card' }
  $wr=$wa.Current.BoundingRectangle; Info $ph 'card box' "$([int]$wr.X),$([int]$wr.Y),$([int]$wr.Width)x$([int]$wr.Height) name=$($wa.Current.Name)"
  RightClickAt ([int]($wr.X+$wr.Width/2)) ([int]($wr.Y+$wr.Height/2))
  if(-not (MenuItemAny 'Workspace category menu')){ Info $ph 'right-click gave no menu, trying Shift+F10' ''; try{ $wa.SetFocus() }catch{}; Start-Sleep -Milliseconds 400; [System.Windows.Forms.SendKeys]::SendWait('+{F10}'); Start-Sleep -Milliseconds 1000 }
  $mn=@(); foreach($x in @($A::RootElement.FindAll($TS::Descendants,(New-Object $PC($A::ControlTypeProperty,$CT::MenuItem))))){ $mn += $x.Current.Name }; Info $ph 'menu items on screen' ($mn -join ' | ')
  Shot 'card-menu-attempt' | Out-Null
  $ci=MenuItemAny 'Workspace category menu'
  if(-not $ci){ Broke $ph 'card menu has no category entry' ''; throw 'no card menu' }
  try{ $ci.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand() }catch{ try{ $ci.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }catch{} }
  Start-Sleep -Milliseconds 900; Shot 'card-category-submenu' | Out-Null
  $sub=MenuItemAny 'מדיה'
  $own=MenuItemAny 'מותאמת בדיקה'
  if($own){ Worked $ph 'card submenu lists the custom category' '' } else { Info $ph 'custom category not visible in submenu (scroll?)' '' }
  $pl=MenuItemAny '+  קטגוריה חדשה'
  if($pl){ Worked $ph 'card submenu has the plus entry' '' } else { Info $ph 'plus entry not visible yet (submenu scroll)' '' }
  $pick=MenuItemAny 'עבודה'; if(-not $pick){ $pick=$own }
  if($pick){ try{ $pick.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }catch{ Broke $ph 'choose category' "$_" }; Start-Sleep -Milliseconds 1200
    $t=@(Texts)
    if($t -contains $pick.Current.Name){ Worked $ph 'card shows the chosen category at once' $pick.Current.Name; Shot 'card-after-category-choice' | Out-Null } else { Broke $ph 'card did not show chosen category' ($t -join ' | ') } }
  # 4. details screen
  $card=BtnLike 'סביבת בדיקה' | Select-Object -First 1
  if($card){ [void](ClickIt $card); Start-Sleep -Milliseconds 1500 }
  if(Btn 'Manage workspace categories'){ Broke $ph 'details: old manage button still there' '' } else { Worked $ph 'details: manage button is gone' '' }
  $dc=NCombo 'Workspace category'
  if($dc){ Worked $ph 'details: category dropdown present' (ComboVal $dc); Shot 'details-category' | Out-Null } else { Broke $ph 'details: dropdown missing' '' }
  Close-App
}catch{ Broke $ph 'phase crashed' "$_" }
$obs | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $ev 'observations.json') -Encoding UTF8
$md = foreach($o in $obs){ "- **[$($o.status)]** ($($o.phase)) $($o.name) - $($o.detail)" }
"# Categories check`n" + ($md -join "`n") | Set-Content (Join-Path $ev 'observations.md') -Encoding UTF8
"DONE"
