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

$ph='details wheel scroll'
function ViewportPct(){ foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object $PC($A::NameProperty,'Workspace details viewport'))); if($e){ try{ $sp=$e.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern); return [math]::Round($sp.Current.VerticalScrollPercent,1) }catch{ return -1 } } }; return -2 }
function ViewSize(){ foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object $PC($A::NameProperty,'Workspace details viewport'))); if($e){ try{ $sp=$e.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern); return "viewSize=$([math]::Round($sp.Current.VerticalViewSize,1)) scrollable=$($sp.Current.VerticallyScrollable)" }catch{ return 'no scroll pattern' } } }; return 'no viewport' }
function ResetTop(){ foreach($w in AllWins){ $e=$w.FindFirst($TS::Descendants,(New-Object $PC($A::NameProperty,'Workspace details viewport'))); if($e){ try{ $e.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern).SetScrollPercent(-1,0) }catch{} } }; Start-Sleep -Milliseconds 400 }
function WheelAt($x,$y,$notches){ [void][W2]::SetCursorPos($x,$y); Start-Sleep -Milliseconds 300; for($i=0;$i -lt $notches;$i++){ [W2]::mouse_event(0x0800,0,0,[uint32]4294966976,[UIntPtr]::Zero); Start-Sleep -Milliseconds 120 }; Start-Sleep -Milliseconds 600 }
try{
  $r=Launch-App; if($r -ne 'ok'){ Broke $ph 'launch' $r; throw 'no app' }
  [void](TryClick 'New workspace button' 900)
  SetText (NamedEdit 'Workspace name') 'רשימה ארוכה' | Out-Null
  $tb=NamedEdit 'Item target'; $nb=NamedEdit 'Item name'; [void](SetType 'File')
  for($i=1;$i -le 24;$i++){ SetText $tb "C:\wheeltest\file$i.txt" | Out-Null; SetText $nb "פריט $i" | Out-Null; [void](TryClick 'Add item' 400) }
  $r=TryClick 'Create workspace' 1200
  $card=BtnLike 'רשימה ארוכה' | Select-Object -First 1
  if(-not $card){ Broke $ph 'card' 'not found'; throw 'no card' }
  [void](ClickIt $card); Start-Sleep -Milliseconds 1500
  $script:p.Refresh(); [void][W2]::SetWindowPos($script:p.MainWindowHandle,[IntPtr]::New(-1),0,0,0,0,0x13)
  Start-Sleep -Milliseconds 800
  Info $ph 'viewport scroll info' (ViewSize); Shot 'details-before-wheel' | Out-Null
  $p0=ViewportPct; Info $ph 'scroll position at start (0-100, -1 = cannot scroll, -2 = viewport missing)' $p0
  # find an item row on screen
  $row=$null; foreach($w in AllWins){ foreach($e in @($w.FindAll($TS::Descendants,(New-Object $PC($A::ControlTypeProperty,$CT::Text))))){ if($e.Current.Name -eq 'פריט 1'){ $row=$e; break } } }
  if(-not $row){ Broke $ph 'item row' 'פריט 1 not found'; throw 'no row' }
  $rc=$row.Current.BoundingRectangle; Info $ph 'item row box' "$([int]$rc.X),$([int]$rc.Y),$([int]$rc.Width)x$([int]$rc.Height)"
  # A: wheel with the cursor over an item
  ResetTop
  WheelAt ([int]($rc.X+$rc.Width/2)) ([int]($rc.Y+$rc.Height/2)) 6
  $pa=ViewportPct; Info $ph 'scroll position after wheel over an item' $pa
  Shot 'after-wheel-over-item' | Out-Null
  if($pa -gt 0){ Worked $ph 'wheel over an item scrolls the screen' "position $pa"; Shot 'scrolled-with-cursor-on-item' | Out-Null } else { Broke $ph 'wheel over an item does not scroll the screen' "position $pa" }
  # control: wheel over the screen's own scrollbar (proves the wheel reaches the window)
  ResetTop; $script:p.Refresh(); $wr=New-Object W2+R; [void][W2]::GetWindowRect($script:p.MainWindowHandle,[ref]$wr); WheelAt ($wr.L+37) ($wr.T+420) 6; $pc=ViewportPct; Info $ph 'control: scroll position after wheel over the scrollbar' $pc
  ResetTop
  # B: wheel with the cursor over the heading above the list
  ResetTop
  $hd=$null; foreach($w in AllWins){ foreach($e in @($w.FindAll($TS::Descendants,(New-Object $PC($A::ControlTypeProperty,$CT::Text))))){ if($e.Current.Name -like 'אייטמים בסביבה*'){ $hd=$e; break } } }
  if($hd){ $hc=$hd.Current.BoundingRectangle; WheelAt ([int]($hc.X+$hc.Width/2)) ([int]($hc.Y+$hc.Height/2)) 6; $pb=ViewportPct; Info $ph 'scroll position after wheel over the heading' $pb; Shot 'after-wheel-over-heading' | Out-Null; if($pb -gt 0){ Info $ph 'wheel over non-item area scrolls' $pb } else { Info $ph 'wheel over non-item area does not scroll' $pb } } else { Info $ph 'heading' 'not found' }
  Close-App
}catch{ Broke $ph 'phase crashed' "$_" }
$obs | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $ev 'observations.json') -Encoding UTF8
$md = foreach($o in $obs){ "- **[$($o.status)]** ($($o.phase)) $($o.name) - $($o.detail)" }
"# Details wheel scroll check`n" + ($md -join "`n") | Set-Content (Join-Path $ev 'observations.md') -Encoding UTF8
"DONE"
