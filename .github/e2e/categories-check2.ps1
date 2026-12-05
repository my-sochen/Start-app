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

$ph='categories gaps'
function NCombo($name){ foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty,$CT::ComboBox)),(New-Object $PC($A::NameProperty,$name))))); if($e){ return $e } }; return $null }
function ComboVal($c){ if(-not $c){ return '' }; try{ $s=@($c.GetCurrentPattern([System.Windows.Automation.SelectionPattern]::Pattern).Current.GetSelection()); if($s.Count){ return $s[0].Current.Name } }catch{}; try{ return $c.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value }catch{ return '' } }
function MenuItems($name){ @($A::RootElement.FindAll($TS::Descendants,(New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::NameProperty,$name)),(New-Object $PC($A::ControlTypeProperty,$CT::MenuItem)))))) }
function InvokeMI($e){ try{ $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true }catch{ return $false } }
function HasText($t){ return (@(Texts) | Where-Object { $_ -like "*$t*" }).Count -gt 0 }
function ExpandCombo($c){ try{ $c.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand() }catch{}; Start-Sleep -Milliseconds 700 }
function OpenOptions(){ $ob=Btn 'Options menu'; if($ob){ [void](ClickIt $ob); Start-Sleep -Milliseconds 900 } }
$disp='קפצ'; $disp2='קפצ2'
try{
  # ---- Part 1: capture screen
  $r=Launch-App; if($r -ne 'ok'){ Broke $ph 'launch' $r; throw 'no app' }
  $script:p.Refresh(); [void][W2]::SetWindowPos($script:p.MainWindowHandle,[IntPtr]::New(-1),0,0,0,0,0x13)
  OpenOptions
  $cap=@(MenuItems 'לכידה') | Select-Object -First 1
  if(-not $cap){ Broke $ph 'capture: Options has no capture entry' ''; throw 'no cap' }
  try{ $cap.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand() }catch{ [void](InvokeMI $cap) }
  Start-Sleep -Milliseconds 800
  $ex=@(MenuItems 'סביבה קיימת') | Select-Object -First 1
  $new=$null
  if($ex){ $er=$ex.Current.BoundingRectangle; foreach($m in @(MenuItems 'סביבה חדשה')){ $mr=$m.Current.BoundingRectangle; if([math]::Abs($mr.X-$er.X) -lt 20 -and $mr.Y -gt $er.Y -and $mr.Y -lt $er.Y+80){ $new=$m } } }
  if(-not $new){ Broke $ph 'capture: could not find the capture new-environment entry' ((@(MenuItems 'סביבה חדשה')).Count); throw 'no new' }
  [void](InvokeMI $new); Start-Sleep -Milliseconds 1500
  $cb=NCombo 'Workspace category'
  if(-not $cb){ Broke $ph 'capture: category dropdown not on screen' ((Texts) -join ' | '); Shot 'capture-missing' | Out-Null; throw 'no capture combo' }
  Worked $ph 'capture: form with category dropdown is open' (ComboVal $cb)
  if(Btn 'Manage workspace categories'){ Broke $ph 'capture: old manage button present' '' } else { Worked $ph 'capture: manage button is gone' '' }
  ExpandCombo $cb; Shot 'capture-dropdown-open' | Out-Null
  $pe=Btn 'Add category'; if($pe -and -not $pe.Current.IsOffscreen){ Worked $ph 'capture: plus row visible without scrolling' '' } else { Broke $ph 'capture: plus row not visible' '' }
  Shot 'capture-plus-pinned' | Out-Null
  if($pe){ $r=$pe.Current.BoundingRectangle; [void][W2]::SetCursorPos([int]($r.X+$r.Width/2),[int]($r.Y+$r.Height/2)); Start-Sleep -Milliseconds 400; [W2]::mouse_event(2,0,0,0,[UIntPtr]::Zero); [W2]::mouse_event(4,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 1200 }
  $ne=NamedEdit 'New category name'
  if(-not $ne){ Broke $ph 'capture: plus did not open the add popup' ''; Shot 'capture-no-popup' | Out-Null; throw 'no popup' }
  Worked $ph 'capture: plus opens the add popup' ''; Shot 'capture-add-popup' | Out-Null
  SetText $ne $disp | Out-Null; [void](TryClick 'Add category' 1200)
  $cv=ComboVal (NCombo 'Workspace category')
  if($cv -eq $disp){ Worked $ph 'capture: new category selected at once' $cv } else { Broke $ph 'capture: new category not selected' "value='$cv'" }
  Shot 'capture-new-category-selected' | Out-Null
  Close-App
  # ---- Part 2: relaunch (the category was saved at once), assign it to a workspace, then rename and delete it in Options
  $r=Launch-App; if($r -ne 'ok'){ Broke $ph 'relaunch' $r; throw 'no app2' }
  $script:p.Refresh(); [void][W2]::SetWindowPos($script:p.MainWindowHandle,[IntPtr]::New(-1),0,0,0,0,0x13)
  [void](TryClick 'New workspace button' 1000)
  SetText (NamedEdit 'Workspace name') 'סביבת מחיקה' | Out-Null
  $cb=NCombo 'Workspace category'; ExpandCombo $cb
  [System.Windows.Forms.SendKeys]::SendWait('{END}'); Start-Sleep -Milliseconds 400; [System.Windows.Forms.SendKeys]::SendWait('{ENTER}'); Start-Sleep -Milliseconds 900
  $cv=ComboVal (NCombo 'Workspace category')
  if($cv -eq $disp){ Worked $ph 'capture category survived a restart and is in the dropdown' $cv } else { Broke $ph 'saved category not found as last custom row' "value='$cv'"; throw 'no saved cat' }
  [void](TryClick 'Create workspace' 1500)
  [void](TryClick 'Home' 900)
  OpenOptions
  $oi=@(MenuItems 'קטגוריות') | Select-Object -First 1
  if(-not $oi){ Broke $ph 'Options: no categories entry' ''; throw 'no opt' }
  [void](InvokeMI $oi); Start-Sleep -Milliseconds 1000
  $list=$null; foreach($w in AllWins){ $list=$w.FindFirst($TS::Descendants,(New-Object $PC($A::NameProperty,'Category list'))); if($list){ break } }
  if($list){ try{ $list.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern).SetScrollPercent(-1,100); Start-Sleep -Milliseconds 700 }catch{ Info $ph 'scroll list' "$_" } }
  if(HasText $disp){ Worked $ph 'Options popup lists the disposable category' '' } else { Broke $ph 'disposable category not listed' ((Texts) -join ' | ') }
  Shot 'options-list-disposable' | Out-Null
  $rn=Btn 'Rename category'
  if(-not $rn){ Broke $ph 'rename button not found' ''; throw 'no rename' }
  [void](ClickIt $rn); Start-Sleep -Milliseconds 700
  $re=NamedEdit 'Rename category text'; if($re){ SetText $re $disp2 | Out-Null } else { Broke $ph 'rename box not found' '' }
  Shot 'rename-box' | Out-Null
  [void](TryClick 'Save category rename' 1200)
  if($list){ try{ $list.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern).SetScrollPercent(-1,100); Start-Sleep -Milliseconds 600 }catch{} }
  if((HasText $disp2)){ Worked $ph 'rename works: new name shown in the list' $disp2 } else { Broke $ph 'rename did not show' ((Texts) -join ' | ') }
  Shot 'after-rename' | Out-Null
  $dl=Btn 'Delete category'
  if(-not $dl){ Broke $ph 'delete button not found' ''; throw 'no delete' }
  [void](ClickIt $dl); Start-Sleep -Milliseconds 900
  if(HasText 'משויכת'){ Worked $ph 'delete shows the warning for the assigned workspace' '' } else { Broke $ph 'delete warning not shown' ((Texts) -join ' | ') }
  Shot 'delete-warning' | Out-Null
  [void](TryClick 'Confirm category delete' 1200)
  if($list){ try{ $list.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern).SetScrollPercent(-1,100); Start-Sleep -Milliseconds 600 }catch{} }
  if(-not (HasText $disp2)){ Worked $ph 'delete confirmed: category gone from the list' '' } else { Broke $ph 'category still listed after delete' '' }
  Shot 'after-delete' | Out-Null
  [void](TryClick 'Close category popup' 900)
  Start-Sleep -Milliseconds 600
  $t=@(Texts); if(($t -contains 'כללי')){ Worked $ph 'the workspace card moved to כללי' '' } else { Info $ph 'card category after delete' ($t -join ' | ') }
  Shot 'card-after-delete' | Out-Null
  Close-App
}catch{ Broke $ph 'phase crashed' "$_" }
$obs | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $ev 'observations.json') -Encoding UTF8
$md = foreach($o in $obs){ "- **[$($o.status)]** ($($o.phase)) $($o.name) - $($o.detail)" }
"# Categories gaps check`n" + ($md -join "`n") | Set-Content (Join-Path $ev 'observations.md') -Encoding UTF8
"DONE"
