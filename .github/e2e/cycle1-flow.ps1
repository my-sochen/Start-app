. "$PSScriptRoot/workspace-colors.ps1"
try {
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class W { [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e); [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Rt, B; } [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r); [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y); [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags); }'
# Native top-level window toolkit for owner-aware dialog discovery. A modal common-item dialog is an OWNED
# top-level HWND. The first live run (43479971420) left the visibly open picker undetected by a
# desktop-children UIA search; the exact topology cause is unproven, so discovery here does not depend on
# the UIA tree at all: it enumerates real native windows of the app process and binds them to the main
# window through the Win32 owner chain.
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class WinN {
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr lparam);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowTextW(IntPtr hWnd, StringBuilder text, int count);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassNameW(IntPtr hWnd, StringBuilder text, int count);
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr hWnd, uint cmd);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr w, IntPtr l);
  delegate bool EnumProc(IntPtr hWnd, IntPtr lparam);
  public const uint WM_CLOSE = 0x0010;
  public static string Esc(string s) {
    var b = new StringBuilder();
    foreach (var ch in s) {
      int c = ch;
      if (c < 0x20 || c == 0x7F || char.GetUnicodeCategory(ch) == System.Globalization.UnicodeCategory.Format) b.Append(string.Format("\\u{0:X4}", c));
      else b.Append(ch);
    }
    return b.ToString();
  }
  public static uint PidOf(IntPtr h) { uint p; GetWindowThreadProcessId(h, out p); return p; }
  public static IntPtr OwnerOf(IntPtr h) { return GetWindow(h, 4); } // GW_OWNER
  public static string TitleOf(IntPtr h) { var sb = new StringBuilder(512); GetWindowTextW(h, sb, sb.Capacity); return sb.ToString(); }
  public static string ClassOf(IntPtr h) { var sb = new StringBuilder(256); GetClassNameW(h, sb, sb.Capacity); return sb.ToString(); }
  public static List<IntPtr> TopLevelOfPid(uint pid) {
    var found = new List<IntPtr>();
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == pid) found.Add(h); return true; }, IntPtr.Zero);
    return found;
  }
}
'@
$A = [System.Windows.Automation.AutomationElement]; $CT = [System.Windows.Automation.ControlType]; $PC = [System.Windows.Automation.PropertyCondition]; $TS = [System.Windows.Automation.TreeScope]
$results = New-Object System.Collections.ArrayList; $script:shot = 0; $runId = $env:GITHUB_RUN_ID
function Assert($name, $ok, $detail) { [void]$results.Add([ordered]@{ name = $name; ok = [bool]$ok; detail = "$detail" }); "ASSERT $(if ($ok) {'PASS'} else {'FAIL'}) $name :: $detail"; if (-not $ok) { throw "UI assertion failed: $name :: $detail" } }
function Info($name, $detail) { [void]$results.Add([ordered]@{ name = $name; ok = $true; info = $true; detail = "$detail" }); "INFO $name :: $detail" }
function Shot($state) {
  [void][W]::SetCursorPos(5, 5); [void][W]::SetWindowPos($p.MainWindowHandle, [IntPtr]::Zero, 0, 0, 0, 0, 0x27); Start-Sleep -Milliseconds 400
  if ($env:GUIDE_SHOTS) { try { $toastBtn = $A::RootElement.FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'Dismiss notification'))); if ($toastBtn) { ([System.Windows.Automation.InvokePattern]$toastBtn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)).Invoke(); Start-Sleep -Milliseconds 600 } } catch { } }
  $script:shot++; $f = "out-images/feat-{0:00}-$state.png" -f $script:shot
  $r = New-Object W+R; [void][W]::GetWindowRect($p.MainWindowHandle, [ref]$r); $w = $r.Rt - $r.L; $h = $r.B - $r.T
  if ($w -le 0 -or $h -le 0) { "no window rect for $state" | Tee-Object -Append diag/errors.txt; return }
  $bmp = New-Object System.Drawing.Bitmap $w, $h; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size); $bmp.Save("$PWD/$f"); "shot $f ${w}x${h}"
}
function ActiveAppWindow() {
  $owned = @([WinN]::TopLevelOfPid([uint32]$p.Id) | Where-Object { $_ -ne $script:mainHwnd -and [WinN]::IsWindowVisible($_) -and (OwnerChainHas $_ $script:mainHwnd) -and [WinN]::ClassOf($_) -ne '#32770' })
  foreach ($handle in $owned) {
    try {
      $candidate = $A::FromHandle($handle)
      # Owned context menus are windows too, but must not replace the form's scope.
      $windowPattern = $candidate.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern)
      if ($windowPattern.Current.IsModal) { return $candidate }
    } catch { }
  }
  return $win
}
# New environment is created in three steps (1 details, 2 card design, 3 items). Step is read from which controls are visible.
function CreateStepNow() { if (Btn 'Create workspace') { return 3 }; if (Btn 'Upload create image') { return 2 }; return 1 }
function CreateStepTo($n) {
  for ($i = 0; $i -lt 4; $i++) {
    $at = CreateStepNow; if ($at -eq $n) { return }
    if ($at -lt $n) { $b = Btn 'Create next step' } else { $b = Btn 'Create previous step' }
    if (-not $b) { return }; [void]$b.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds 700
  }
}
function OpenCreateScreen() {
  if ((Btn 'Create workspace') -or (Btn 'Create next step')) { return }
  $b = Btn 'New workspace button'
  if (-not $b) { throw 'New workspace button missing from home' }
  $b.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
  $deadline = [Diagnostics.Stopwatch]::StartNew()
  while ($deadline.Elapsed.TotalSeconds -lt 10 -and -not ((Btn 'Create workspace') -or (Btn 'Create next step'))) { Start-Sleep -Milliseconds 100 }
  if (-not ((Btn 'Create workspace') -or (Btn 'Create next step'))) { throw 'Dedicated create screen did not open' }
}
function EnsureDetailsAddForm() {
  if (NamedEdit 'Item target') { return }
  $b = Btn '+ הוסף אייטם'
  if (-not $b) { $b = Btn 'הוסף אייטם' }
  if (-not $b) { throw 'Add-item entry missing from details' }
  $b.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
  Start-Sleep -Milliseconds 300
  if (-not (NamedEdit 'Item target')) { throw 'Details add form did not open' }
}
function DetailsShown() { return $null -ne (ActiveAppWindow).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'Workspace heading'))) -and $null -ne (NamedEdit 'Workspace name') }
function HomeShown() { return $null -ne (Btn 'New workspace button') }
function UiaAll($ct) { for ($t = 0; $t -lt 3; $t++) { try { return (ActiveAppWindow).FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $ct))) } catch { if ($t -eq 2) { "UIA read failed after retries: $($_.Exception.Message) | appHasExited=$(if ($p) { $p.HasExited } else { "no-process" }) mainWindowHandle=$(if ($p) { $p.MainWindowHandle } else { "-" })" | Out-File -Append diag/uia-liveness.txt; throw }; Start-Sleep -Milliseconds 400 } } }
function Texts() { @(UiaAll $CT::Text | ForEach-Object { $_.Current.Name } | Where-Object { $_ }) }
function ListLines() { @(UiaAll $CT::ListItem | ForEach-Object { $_.Current.Name } | Where-Object { $_ }) }
function Btn($name) { (ActiveAppWindow).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, $name))))) }
function BtnLike($needle) { @((ActiveAppWindow).FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Button)))) | Where-Object { $_.Current.Name -like "*$needle*" } | Select-Object -First 1 }
function OpenContextEl($el, $settle = 900) {
  if ($null -eq $el) { return 'context anchor missing' }
  try {
    $el.SetFocus()
    [System.Windows.Forms.SendKeys]::SendWait('+{F10}')
    Start-Sleep -Milliseconds $settle
    if ($null -eq (MenuItemByName 'מחיקה') -and $null -eq (MenuItemByName 'הצג') -and $null -eq (MenuItemByName 'מחק')) { return 'native context menu did not open' }
    return 'ok'
  } catch { return "native context menu failed: $_" }
}
function ContextAnchors($name) {
  $hostWindow = $win
  if ($name -eq 'Workspace actions') { return @($hostWindow.FindAll($TS::Descendants, (New-Object $PC($A::AutomationIdProperty, 'WorkspaceTitle')))) }
  if ($name -eq 'Item actions') { return @($hostWindow.FindAll($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::AutomationIdProperty, 'DetailsItemOpen')))))) }
  if ($name -eq 'Staged item actions') { return @($hostWindow.FindAll($TS::Descendants, (New-Object $PC($A::NameProperty, 'Added item name')))) }
  return @()
}
function ClickBtn($name, $settle = 900) {
  if ($name -eq 'Create workspace') { CreateStepTo 3 }
  if ($name -eq 'Back') { $name = 'Home' }
  if ($name -eq 'Global environment') {
    $o = Btn 'Options menu'; if (-not $o) { return 'Options menu missing' }; [void](InvokeEl $o 'options'); Start-Sleep -Milliseconds 300
    $m = MenuItemByName 'סביבה גלובלית'; if (-not $m) { return 'Global environment menu missing' }; [void](InvokeEl $m 'global environment menu'); Start-Sleep -Milliseconds $settle; return 'ok'
  }
  if ($name -in @('Workspace actions','Item actions','Staged item actions')) { return OpenContextEl (@(ContextAnchors $name) | Select-Object -First 1) $settle }
  $b = $null; for ($i = 0; $i -lt 40; $i++) { $b = Btn $name; if ($b -and $b.Current.IsEnabled) { break }; Start-Sleep -Milliseconds 250 }
  if (-not $b) { return "button '$name' not found" }; if (-not $b.Current.IsEnabled) { return "button '$name' stayed disabled" }
  $b.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds $settle; return 'ok'
}
function WaitText($needle, $secs) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt $secs) { if (@(Texts) + @(ListLines) | Where-Object { $_ -like "*$needle*" }) { return $true }; Start-Sleep -Milliseconds 250 }; return $false }
function NamedEdit($name) { (ActiveAppWindow).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Edit)), (New-Object $PC($A::NameProperty, $name))))) }
function NamedCombo($name) { (ActiveAppWindow).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::ComboBox)), (New-Object $PC($A::NameProperty, $name))))) }
function ComboValue($combo) { if ($null -eq $combo) { return '' }; try { $sel = $combo.GetCurrentPattern([System.Windows.Automation.SelectionPattern]::Pattern).Current.GetSelection(); if ($sel.Count -gt 0) { return $sel[0].Current.Name } } catch { }; return '' }
function ValOf($edit) { if ($null -eq $edit) { return '' }; try { return $edit.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value } catch { return '' } }
function InvokeEl($el, $what) { if ($null -eq $el) { Assert "$what found" $false 'element not found'; return $false }; try { $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true } catch { Assert "$what invokable" $false "$_"; return $false } }
function ToggleEl($el, $what) { if ($null -eq $el) { Assert "$what found" $false 'element not found'; return $false }; try { $el.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle(); return $true } catch { Assert "$what toggleable" $false "$_"; return $false } }
# state-aware: the open-with popup re-checks 'Set as default' whenever a saved launch exists (VM: OpenWithSetDefault =
# m?.Launch is not null), so a blind ToggleEl would UNCHECK it there and the save would silently not happen. Toggle only
# when the current state is not already the wanted one, and fail loudly when the wanted state cannot be reached.
function EnsureToggle($el, $what, $wantOn) { if ($null -eq $el) { Assert "$what found" $false 'element not found'; return $false }; $p = $el.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern); $isOn = $p.Current.ToggleState -eq [System.Windows.Automation.ToggleState]::On; if ($isOn -ne $wantOn) { try { $p.Toggle(); Start-Sleep -Milliseconds 300; $p = $el.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern) } catch { Assert "$what toggleable" $false "$_"; return $false } }; $ok = ($p.Current.ToggleState -eq [System.Windows.Automation.ToggleState]::On) -eq $wantOn; Assert "$what is $(if ($wantOn) { 'on' } else { 'off' })" $ok ("state=$($p.Current.ToggleState)"); return $ok }
function MenuItemByName($name) { $A::RootElement.FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::MenuItem)), (New-Object $PC($A::NameProperty, $name))))) }
function MenuInsideWindow($label) { $m = $A::RootElement.FindFirst($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Menu))); if ($null -eq $m) { Assert "$label menu element found" $false 'no open menu'; return }; $mr = $m.Current.BoundingRectangle; $wr = $win.Current.BoundingRectangle; Assert "$label fully inside the app window" ($mr.Left -ge $wr.Left -and $mr.Right -le $wr.Right -and $mr.Top -ge $wr.Top -and $mr.Bottom -le $wr.Bottom) ("menu=$($mr.Left),$($mr.Top)-$($mr.Right),$($mr.Bottom) window=$($wr.Left),$($wr.Top)-$($wr.Right),$($wr.Bottom)") }
function StoreObj() { if (Test-Path $store) { Get-Content $store -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null } }
function SetText($edit, $text) { if ($null -eq $edit) { Assert 'SetText target present' $false 'edit element not found'; return }; try { $edit.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($text) } catch { Assert 'SetText succeeded' $false "$_" }; Start-Sleep -Milliseconds 400 }
function OwnerChainOf($hwnd) { $chain = @(); $h = $hwnd; for ($i = 0; $i -lt 8 -and $h -ne [IntPtr]::Zero; $i++) { $h = [WinN]::OwnerOf($h); if ($h -ne [IntPtr]::Zero) { $chain += ("0x{0:X}" -f $h.ToInt64()) } } return ($chain -join '>') }
function OwnerChainHas($hwnd, $ancestor) { $h = $hwnd; for ($i = 0; $i -lt 8 -and $h -ne [IntPtr]::Zero; $i++) { $h = [WinN]::OwnerOf($h); if ($h -eq $ancestor) { return $true } } return $false }
function PickerEligible($h) {
  # Eligible native picker: a visible top-level window of the app process, not the main window, owned
  # (directly or through its owner chain) by the main app window, and either a native dialog class or
  # carrying the hardcoded picker title. Title alone is NOT required: a queued duplicate must be caught
  # even if its title were to differ unexpectedly.
  if ($h -eq $script:mainHwnd) { return $false }
  if (-not [WinN]::IsWindowVisible($h)) { return $false }
  if (-not (OwnerChainHas $h $script:mainHwnd)) { return $false }
  $cls = [WinN]::ClassOf($h); $title = [WinN]::TitleOf($h)
  return ($cls -eq '#32770' -or $title -like '*העלה תמונה*')
}
function AppWindowDump() {
  # Raw per-window diagnostics for EVERY top-level window of the app process, eligible or not: native
  # HWND/PID/class/owner-chain/visibility/title, the eligibility verdict, and the UIA view (native handle,
  # Name with invisible format marks escaped as \uXXXX, ControlType, WindowPattern IsModal). Logged on
  # success and failure alike so any detection miss - including a visible app-owned window with an
  # unexpected class and title - is classifiable from the artifact.
  $lines = @()
  foreach ($h in [WinN]::TopLevelOfPid([uint32]$p.Id)) {
    $t = [WinN]::TitleOf($h); $c = [WinN]::ClassOf($h); $vis = [WinN]::IsWindowVisible($h); $elig = PickerEligible $h
    $uia = ''; try { $el = [System.Windows.Automation.AutomationElement]::FromHandle($h); $modal = 'n/a'; try { $modal = "$($el.GetCurrentPropertyValue([System.Windows.Automation.WindowPattern]::IsModalProperty))" } catch { }; $uia = ("uiaHandle=0x{0:X} uiaName='{1}' uiaCT={2} uiaModal={3}" -f $el.Current.NativeWindowHandle, [WinN]::Esc($el.Current.Name), $el.Current.ControlType.ProgrammaticName, $modal) } catch { $uia = ("uiaErr='{0}'" -f $_.Exception.Message) }
    $lines += ("hwnd=0x{0:X} pid={1} cls='{2}' ownerChain=[{3}] vis={4} eligible={5} nativeTitle='{6}' {7}" -f $h.ToInt64(), [WinN]::PidOf($h), $c, (OwnerChainOf $h), $vis, $elig, [WinN]::Esc($t), $uia)
  }
  return ($lines -join ' || ')
}
function FindPickers() { @([WinN]::TopLevelOfPid([uint32]$p.Id) | Where-Object { PickerEligible $_ }) }
function ShowEl($el) {
  # scroll the nearest vertically scrollable ancestor in steps until the element sits fully inside the window body
  try {
    $walk = [System.Windows.Automation.TreeWalker]::ControlViewWalker; $anc = $walk.GetParent($el); $scr = $null
    while ($null -ne $anc) { try { $p = $anc.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern); if ($p.Current.VerticallyScrollable) { $scr = $p; break } } catch { }; $anc = $walk.GetParent($anc) }
    if ($null -eq $scr) { return }
    foreach ($pct in 0,10,20,30,40,50,60,70,80,90,100) {
      $scr.SetScrollPercent(-1, $pct); Start-Sleep -Milliseconds 250
      $r = $el.Current.BoundingRectangle; $w = (ActiveAppWindow).Current.BoundingRectangle
      if (-not $el.Current.IsOffscreen -and $r.Top -ge ($w.Top + 140) -and $r.Bottom -le ($w.Bottom - 70)) { break }
    }
  } catch { }
}
function OpenNewCard($wsTitle) {
  # after צור סביבה the app returns to the main screen (agreed 29.11); open the new card to reach its details
  $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt 10 -and -not (HomeShown)) { Start-Sleep -Milliseconds 300 }
  if (-not (HomeShown)) { return 'home not shown after create' }
  $anchor = $null
  for ($try = 0; $try -lt 10 -and $null -eq $anchor; $try++) {
    $all = @((ActiveAppWindow).FindAll($TS::Descendants, (New-Object $PC($A::AutomationIdProperty, 'WorkspaceTitle'))))
    $anchor = $all | Where-Object { $_.Current.Name -eq $wsTitle } | Select-Object -First 1
    if ($null -eq $anchor) { $anchor = $all | Where-Object { $_.Current.Name -like "*$wsTitle*" } | Select-Object -First 1 }
    if ($null -eq $anchor) { Start-Sleep -Milliseconds 400 }
  }
  if ($null -eq $anchor) { return "card not found: $wsTitle" }
  try { $anchor.GetCurrentPattern([System.Windows.Automation.ScrollItemPattern]::Pattern).ScrollIntoView() } catch { }
  $rc = $anchor.Current.BoundingRectangle
  [void][W]::SetCursorPos([int]($rc.Left + 30), [int]($rc.Bottom + 60)); Start-Sleep -Milliseconds 300
  [W]::mouse_event(0x02, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 80; [W]::mouse_event(0x04, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 900
  if (-not (DetailsShown)) {
    # the card body click can land on a design image; use the card's own 'הצגת פרטים' link, the nearest one below the title
    $links = @((ActiveAppWindow).FindAll($TS::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) | Where-Object { $_.Current.Name -like 'הצגת פרטים*' -and $_.Current.BoundingRectangle.Top -ge $rc.Bottom } | Sort-Object { $_.Current.BoundingRectangle.Top }
    $lk = $links | Select-Object -First 1
    if ($null -eq $lk) { return 'card click did not open details and no details link found' }
    $inv = $false; $cur = $lk
    for ($up = 0; $up -lt 5 -and -not $inv -and $null -ne $cur; $up++) {
      try { $cur.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); $inv = $true } catch { $cur = [System.Windows.Automation.TreeWalker]::ControlViewWalker.GetParent($cur) }
    }
    if ($inv) { Start-Sleep -Milliseconds 900; if (DetailsShown) { return 'ok' } }
    ShowEl $lk
    $lr = $lk.Current.BoundingRectangle
    [void][W]::SetCursorPos([int]($lr.Left + $lr.Width / 2), [int]($lr.Top + $lr.Height / 2)); Start-Sleep -Milliseconds 300
    [W]::mouse_event(0x02, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 80; [W]::mouse_event(0x04, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 900
  }
  return 'ok'
}
function SetType($typeName) {
  $labels = @{ Link='אתר'; File='קובץ'; Folder='תיקייה'; Program='תוכנה' }
  if (-not $labels.ContainsKey($typeName)) { throw "Unknown item type: $typeName" }
  $label = $labels[$typeName]; $combo = NamedCombo 'Item type'
  if (-not $combo) { throw 'Item type combo missing' }
  $combo.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep -Milliseconds 200
  $matches = @($combo.FindAll($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::ListItem)), (New-Object $PC($A::NameProperty, $label))))))
  if ($matches.Count -ne 1) { throw "Expected one type choice $label, found $($matches.Count)" }
  $matches[0].GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); Start-Sleep -Milliseconds 200
  Assert "manual type selected: $typeName" ((ComboValue $combo) -eq $label) (ComboValue $combo)
  return 'ok'
}
function NotepadCount() { @(Get-Process notepad -ErrorAction SilentlyContinue).Count }
# the error text of a named TextBlock is exposed as HelpText (its UIA Name is the fixed automation name)
function HelpOf($name) { $e = (ActiveAppWindow).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, $name))); if ($e) { $e.Current.HelpText } else { '' } }
function AnyByName($name) { $e = $win.FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, $name))); if (-not $e) { $e = $A::RootElement.FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, $name))) }; $e }
function StoreJson() { if (Test-Path $store) { (Get-Content $store -Raw -Encoding UTF8) -replace '\s+', ' ' } else { '' } }
try {
  $root = Join-Path $env:RUNNER_TEMP 'open-flow'; New-Item -ItemType Directory -Force $root | Out-Null
  Set-Content "$root\ok.txt" 'synthetic'
  $missing = "$root\missing.txt"   # deliberately NOT created: preflight must flag it
  $storeDir = Join-Path $env:LOCALAPPDATA 'CTWLauncher'; if (Test-Path $storeDir) { Remove-Item -Recurse -Force $storeDir }
  $store = Join-Path $storeDir 'store.json'
  $exe = Get-ChildItem -Recurse src/StartApp.App/bin/Release -Filter StartApp.App.exe | Select-Object -First 1
  $env:STARTAPP_CRASHLOG = '1' # opt the app into crash.log evidence for this harness run
  $p = Start-Process -FilePath $exe.FullName -PassThru
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.Elapsed.TotalSeconds -lt 60) { $p.Refresh(); if ($p.HasExited -or $p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 500 }
  Start-Sleep -Seconds 2
  Assert 'app window opened with no store' (-not $p.HasExited -and $p.MainWindowHandle -ne 0) ''
  $win = $A::RootElement.FindFirst($TS::Children, (New-Object $PC($A::ProcessIdProperty, $p.Id)))
  Assert 'automation window found' ($null -ne $win) ''
  $script:mainHwnd = $p.MainWindowHandle
  # Prior synthetic owned-window captures can change Windows' cascade position.
  # Move only this known app HWND into the runner screen before pixel probes.
  # Keep size/Z-order/activation and retain every existing crop-containment gate.
  if (-not [W]::SetWindowPos($script:mainHwnd, [IntPtr]::Zero, 0, 0, 0, 0, 0x0015)) { throw 'cannot position the test app inside the runner screen' }
  Start-Sleep -Milliseconds 400
  if ($env:GUIDE_SHOTS) { [void][W]::SetWindowPos($script:mainHwnd, [IntPtr]::Zero, 0, 0, 1024, 728, 0x0002 -bor 0x0010); Start-Sleep -Milliseconds 800 }
  $positioned = New-Object W+R
  if (-not [W]::GetWindowRect($script:mainHwnd, [ref]$positioned)) { throw 'cannot verify positioned test app rectangle' }
  $screenBounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $insideScreen = $positioned.L -ge $screenBounds.Left -and $positioned.T -ge $screenBounds.Top -and $positioned.Rt -le $screenBounds.Right -and $positioned.B -le $screenBounds.Bottom
  Assert 'test app positioned fully inside runner screen before pixel probes' $insideScreen ("window=$($positioned.L),$($positioned.T),$($positioned.Rt),$($positioned.B) screen=$screenBounds")
  if (-not $insideScreen) { throw 'test app does not fit runner screen' }

  Info 'main window handle captured for owner-aware dialog discovery' ("mainHwnd=0x{0:X}" -f $script:mainHwnd.ToInt64())
  # 1. overview: create form + create -> details screen opens (spec: אחרי היצירה נפתחים פרטי סביבה)
  Assert 'overview shown at startup' (HomeShown) ((Texts) -join ' | ')
  OpenCreateScreen
  $wsNameBox = NamedEdit 'Workspace name'; $wsDescBox = NamedEdit 'Workspace description'
  Assert 'create form boxes found' ($null -ne $wsNameBox -and $null -ne $wsDescBox) ''
  SetText $wsNameBox 'E2E ws'; SetText $wsDescBox 'first workspace'
  $c = ClickBtn 'Create workspace'; Assert 'create workspace clicked' ($c -eq 'ok') $c
  Assert 'after create the app returns to the main screen' (HomeShown) ((Texts) -join ' | ')
  Assert 'main screen after create is not the details screen' (-not (DetailsShown)) ''
  Shot 'home-after-create'
  $c = OpenNewCard 'E2E ws'; Assert 'new card opens into details' ($c -eq 'ok' -and (DetailsShown)) ("$c | " + ((Texts) -join ' | '))
  Assert 'creation date persisted' ($null -ne (StoreObj).workspaces[0].createdAt) (StoreJson)
  Assert 'empty state message in Hebrew' (WaitText 'עדיין אין אייטמים בסביבה' 10) ((Texts) -join ' | ')
  Assert 'empty state has an add-item button' ($null -ne (Btn 'הוסף אייטם')) ''
  $catCombo = NamedCombo 'Workspace category'
  Assert 'category defaults to כללי' ($null -ne $catCombo -and (ComboValue $catCombo) -eq 'כללי') ($catCombo ? (ComboValue $catCombo) : 'combo not found')
  $o0 = StoreObj; $ws0 = @($o0.workspaces | Where-Object { $_.name -eq 'E2E ws' })[0]
  Assert 'create uses its displayed default blue and no image' ($null -ne $ws0 -and $ws0.color -eq '#315CC5' -and [string]::IsNullOrEmpty($ws0.imagePath)) ("color='$($ws0.color)' image='$($ws0.imagePath)'")
  Shot 'details-after-create-empty'
  if ($env:E2E_STOP_BEFORE -eq '2') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 2. manual adds in the details screen: https link (with instance name), existing file, missing file
  EnsureDetailsAddForm
  $targetBox = NamedEdit 'Item target'; $itemNameBox = NamedEdit 'Item name'; $descBox = NamedEdit 'Item description'
  Assert 'add form boxes found' ($null -ne $targetBox -and $null -ne $itemNameBox -and $null -ne $descBox) ''
  [void](SetType 'Link'); SetText $targetBox 'https://example.com/'; SetText $itemNameBox 'My link'; $c = ClickBtn 'Add item' 600; Assert "add link" ($c -eq 'ok') $c
  Assert 'instance name shown instead of derived name' (WaitText 'My link' 10) ((Texts) -join ' | ')
  Assert 'empty message gone after first add' (-not (WaitText 'עדיין אין אייטמים בסביבה' 2)) ''
  # path rule (user, 29.11): a file needs a full Windows path; the add is refused with a clear message
  [void](SetType 'File'); SetText $targetBox 'relative.txt'; $c = ClickBtn 'Add item' 600; Assert 'add relative file path clicked' ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 400; Assert 'relative file path is refused with the path message' ((HelpOf 'Item target error') -like '*נתיב חייב להיות מלא*') (HelpOf 'Item target error')
  ShowEl ((ActiveAppWindow).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'Item target error'))))
  Start-Sleep -Milliseconds 600
  Shot 'path-rejected'
  SetText $targetBox ''
  # add-form browse (29.11): file type shows the file-kind box, the path label and an עיון button; a link has no עיון
  [void](SetType 'File'); Start-Sleep -Milliseconds 400
  $browseBtn = (ActiveAppWindow).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, 'Browse')))))
  Assert 'file add form has an עיון button' ($null -ne $browseBtn -and -not $browseBtn.Current.IsOffscreen) ''
  Assert 'file add form labels the field נתיב קובץ' (WaitText 'נתיב קובץ' 5) ((Texts) -join ' | ')
  Assert 'file add form has the file-kind box' ($null -ne (NamedCombo 'Browse file kind')) ''
  try { $targetBox.SetFocus() } catch { }
  try { $browseBtn.GetCurrentPattern([System.Windows.Automation.ScrollItemPattern]::Pattern).ScrollIntoView() } catch { }
  Start-Sleep -Milliseconds 600
  Shot 'add-form-browse-file'
  [void](SetType 'Folder'); Start-Sleep -Milliseconds 300
  Assert 'folder add form labels the field נתיב תיקייה' (WaitText 'נתיב תיקייה' 5) ((Texts) -join ' | ')
  [void](SetType 'Link'); Start-Sleep -Milliseconds 300
  $browseLink = (ActiveAppWindow).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, 'Browse')))))
  Assert 'website add form has no עיון button' ($null -eq $browseLink -or $browseLink.Current.IsOffscreen) ''
  # open-with in the add form (user 29.11): the same option as everywhere else an item is edited
  [void](SetType 'File'); Start-Sleep -Milliseconds 400
  Assert 'file add form has the open-with dropdown' ($null -ne (NamedCombo 'Item open with')) ''
  $owCombo = NamedCombo 'Item open with'
  try { $tc = NamedCombo 'Item type'; $tc.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Collapse() } catch { }
  Start-Sleep -Milliseconds 300
  try { $owCombo.SetFocus() } catch { }
  ShowEl $owCombo
  Start-Sleep -Milliseconds 700
  Shot 'add-form-open-with'
  [void](SetType 'Link'); Start-Sleep -Milliseconds 300
  Assert 'site add form has the open-with dropdown' ($null -ne (NamedCombo 'Item open with')) ''
  [void](SetType 'Program'); Start-Sleep -Milliseconds 300
  Assert 'program add form has no open-with dropdown' ($null -eq (NamedCombo 'Item open with')) ''
  [void](SetType 'File'); SetText $targetBox "$root\ok.txt"; $c = ClickBtn 'Add item' 600; Assert "add existing file" ($c -eq 'ok') $c
  [void](SetType 'File'); SetText $targetBox $missing; $c = ClickBtn 'Add item' 600; Assert "add missing file" ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 600
  Assert 'three rows listed (targets visible)' ((@(Texts) | Where-Object { $_ -eq 'https://example.com/' -or $_ -like '*ok.txt' -or $_ -like '*missing.txt' }).Count -ge 3) ((Texts) -join ' | ')
  $groups = @($win.FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Group))) | ForEach-Object { $_.Current.Name })
  Assert 'sites and files groups exposed by current UIA identity' (($groups -contains 'Sites') -and ($groups -contains 'Files')) ("groups: $($groups -join ', ')")
  Assert 'details category combo still shows כללי after adds' ((ComboValue (NamedCombo 'Workspace category')) -eq 'כללי') (ComboValue (NamedCombo 'Workspace category'))
  Shot 'details-items-added'
  # existing-resource picker (design ledger): two tabs; the full list splits items and marks the ones this environment already has
  $pickRes = ClickBtn 'Pick from existing resources' 600; Assert 'picker opens from the add form' ($pickRes -eq 'ok') $pickRes
  Assert 'picker shows the environments tab' (WaitText 'סביבות' 5) ((Texts) -join ' | ')
  Assert 'picker shows the full list tab' (WaitText 'הרשימה המלאה' 5) ((Texts) -join ' | ')
  $pickRes = ClickBtn 'Picker tab full list' 600; Assert 'full list tab opens' ($pickRes -eq 'ok') $pickRes
  Assert 'full list marks items already in the environment' (WaitText 'נוסף ✓' 5) ((Texts) -join ' | ')
  Shot 'resource-picker-full-list'
  $pickRes = ClickBtn 'Close resource picker' 600; Assert 'picker closes' ($pickRes -eq 'ok') $pickRes
  if ($env:E2E_STOP_BEFORE -eq '3') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 3. duplicate add: warn, cancel keeps one instance, confirm adds an independent second instance
  [void](SetType 'Link'); SetText $targetBox 'https://example.com/'; $c = ClickBtn 'Add item' 600; Assert "re-add link clicked" ($c -eq 'ok') $c
  Assert 'duplicate warning shown, nothing added yet' (WaitText 'הכתובת כבר קיימת בסביבה' 10) ((Texts) -join ' | ')
  Shot 'duplicate-warning'
  $c = ClickBtn 'ביטול' 800; Assert 'duplicate cancel clicked' ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 500
  $o = StoreObj; $wsItems = @($o.workspaces[0].items)
  $linkId = ($o.items.PSObject.Properties.Value | Where-Object { $_.target -eq 'https://example.com/' } | Select-Object -First 1).id
  $linkCount = @($wsItems | Where-Object { $_.itemId -eq $linkId }).Count
  Assert 'cancel kept a single instance' ($wsItems.Count -eq 3 -and $linkCount -eq 1) "items=$($wsItems.Count) linkInstances=$linkCount"
  SetText $targetBox 'https://example.com/'; $c = ClickBtn 'Add item' 600; Assert "re-add link clicked again" ($c -eq 'ok') $c
  Assert 'duplicate warning shown again' (WaitText 'הכתובת כבר קיימת בסביבה' 10) ''
  $c = ClickBtn 'הוסף בכל זאת' 800; Assert 'add anyway clicked' ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 500
  $o = StoreObj; $wsItems = @($o.workspaces[0].items); $linkCount = @($wsItems | Where-Object { $_.itemId -eq $linkId }).Count
  Assert 'confirm added a second independent instance' ($wsItems.Count -eq 4 -and $linkCount -eq 2) "items=$($wsItems.Count) linkInstances=$linkCount"
  Shot 'duplicate-added'
  Start-Sleep -Milliseconds 800
  $json = StoreJson
  $inst = @($o.workspaces[0].items | Where-Object { $_.itemId -eq $linkId })
  Assert 'store.json: two separate instances of the link, instance name persisted' ($inst.Count -eq 2 -and $inst[0].id -ne $inst[1].id -and $inst[0].name -eq 'My link') $json
  Assert 'store.json: workspace description and creation date persisted' ($json -match 'first workspace' -and $json -match 'createdAt') $json
  if ($env:E2E_STOP_BEFORE -eq '3b') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 3b. item row: clicking the name opens that one item only (spec שורה של אייטם: לחיצה על השם פותחת)
  $npB = NotepadCount
  $c = ClickBtn 'ok.txt' 300; Assert 'item name click invoked' ($c -eq 'ok') $c
  # Success toast expires after 3s. Read the durable result panel instead of racing UIA enumeration.
  $c = ClickBtn 'Last opening results' 300; Assert 'single-item result panel opened' ($c -eq 'ok') $c
  $singleResults = $win.FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'Opening results')))
  $singleRows = if ($singleResults) { @($singleResults.FindAll($TS::Children, (New-Object $PC($A::ControlTypeProperty, $CT::ListItem)))) } else { @() }
  Assert 'item name click sent exactly its own open request' ($singleRows.Count -eq 1 -and (WaitText 'ok.txt' 10) -and (WaitText 'בקשת הפתיחה נשלחה' 10)) ((Texts) -join ' | ')
  $c = ClickBtn 'Close last opening results' 300; Assert 'single-item result panel closed' ($c -eq 'ok') $c
  $sw3 = [Diagnostics.Stopwatch]::StartNew(); $npC = $npB; while ($sw3.Elapsed.TotalSeconds -lt 15) { $npC = NotepadCount; if ($npC -gt $npB) { break }; Start-Sleep -Milliseconds 400 }
  Assert 'single-item open really started notepad' ($npC -gt $npB) "before=$npB after=$npC"
  Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  if ($env:E2E_STOP_BEFORE -eq '3c') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 3c. item actions menu (no עריכה inside - spec: direct edit button only) and the edit form changes one instance only
  # The details form grew over time (category row, quiet default button), so at 900x560 the first row sits
  # low enough that its menu would overflow the window bottom. Scroll the details viewport down a little
  # first (a normal user action at this height); the containment assertion below is unchanged and still
  # requires the menu fully inside the window.
  # The scroll is OBSERVABLE: an Info record reports whether the viewport was found, the pattern
  # obtained, and VerticalScrollPercent before/after. The previous silent version no-op'd in CI and the
  # containment assert failed with identical menu bounds and no evidence of why.
  $scrollDiag = 'viewport=not-found (FindFirst by Name returned null)'
  $dvp = $win.FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'Workspace details viewport')))
  if ($null -ne $dvp) {
    try {
      $dsp = $dvp.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern)
      if ($null -eq $dsp) { $scrollDiag = 'viewport=found scrollPattern=null' }
      else {
        $pct0 = $dsp.Current.VerticalScrollPercent; $vsize = $dsp.Current.VerticalViewSize; $canScroll = $dsp.Current.VerticallyScrollable
        for ($i = 0; $i -lt 4; $i++) { $dsp.ScrollVertical([System.Windows.Automation.ScrollAmount]::SmallIncrement) }
        Start-Sleep -Milliseconds 500
        $scrollDiag = "viewport=found scrollable=$canScroll pct=$pct0->$($dsp.Current.VerticalScrollPercent) viewSize=$vsize"
      }
    } catch { $scrollDiag = "viewport=found scroll-threw: $($_.Exception.Message)" }
  }
  Info 'details viewport scroll before the first-row menu' $scrollDiag
  $c = ClickBtn 'Item actions' 900; Assert 'item actions menu opened' ($c -eq 'ok') $c
  $ifound = @('פתח','מחק','ערוך','הוסף ל...','העתק כתובת','עריכת כתובת','פתח באמצעות','הזז למעלה','הזז למטה') | Where-Object { $null -ne (MenuItemByName $_) }
  Assert 'item menu offers the current nine actions' (@($ifound).Count -eq 9) ("found: $($ifound -join ', ')")
  MenuInsideWindow 'first-row item menu'
  Assert 'full edit action is offered in the item menu only (no per-row edit button)' ($null -eq (Btn 'Edit item') -and $null -ne (MenuItemByName 'ערוך')) ''
  $shareMi = MenuItemByName 'הוסף ל...'
  Assert 'saved item add-to submenu is available even with one workspace' ($null -ne $shareMi -and $shareMi.Current.IsEnabled) ''
  $shareMi.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep -Milliseconds 400
  $destinations = @('סביבה חדשה','סביבה נבחרת','רשימה שחורה','רשימה לבנה','סביבה גלובלית')
  Assert 'saved item add-to offers all five destinations' (@($destinations | Where-Object { $null -ne (MenuItemByName $_) }).Count -eq 5) ''
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 200
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 500
  # 3c-addr. עריכת כתובת opens the address-only popup (approved 29.11), not the full item editor
  $c = ClickBtn 'Item actions' 900; Assert 'item actions menu opened for address popup' ($c -eq 'ok') $c
  $mi = AnyByName 'עריכת כתובת'; Assert 'address entry exists' ($null -ne $mi) ''
  [void](InvokeEl $mi 'address entry'); Start-Sleep -Milliseconds 800
  $aBox = $null; for ($t=0; $t -lt 40 -and -not $aBox; $t++) { $aBox = NamedEdit 'Full address'; if (-not $aBox) { Start-Sleep -Milliseconds 100 } }
  Assert 'address popup opened' ($null -ne $aBox) ''
  Assert 'address popup is address-only (no item name field)' ($null -eq (NamedEdit 'Edit item name')) ''
  Assert 'website address popup is titled עריכת כתובת' (WaitText 'עריכת כתובת' 5) ((Texts) -join ' | ')
  Shot 'address-popup'
  $c = ClickBtn 'Close address edit' 900; Assert 'address popup closed' ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 400
  # path variant: a folder/file/program row holds a path, so its popup is titled עריכת נתיב (user, 29.11)
  $pathRow = @(ContextAnchors 'Item actions') | Select-Object -Skip 1 | Where-Object { -not $_.Current.IsOffscreen -and $_.Current.BoundingRectangle.Width -gt 0 } | Select-Object -Last 1
  if ($pathRow) {
    $c = OpenContextEl $pathRow 900; Assert 'path row item menu opened' ($c -eq 'ok') $c
    $mi = AnyByName 'עריכת כתובת'; Assert 'path row offers the address entry' ($null -ne $mi) ''
    [void](InvokeEl $mi 'path address entry'); Start-Sleep -Milliseconds 800
    Assert 'path popup is titled עריכת נתיב' (WaitText 'עריכת נתיב' 8) ((Texts) -join ' | ')
    Shot 'address-popup-path'
    $c = ClickBtn 'Close address edit' 900; Assert 'path popup closed' ($c -eq 'ok') $c
    Start-Sleep -Milliseconds 400
  } else { Info 'path row for the path popup variant' 'no visible non-site row' }
  $c = ClickBtn 'Item actions' 900; Assert 'item menu opened for edit' ($c -eq 'ok') $c; $emi = MenuItemByName 'ערוך'; [void](InvokeEl $emi 'ערוך menu entry'); Start-Sleep -Milliseconds 900
  $eName = $null; for ($t=0; $t -lt 40 -and -not $eName; $t++) { $eName = NamedEdit 'Edit item name'; if (-not $eName) { Start-Sleep -Milliseconds 100 } }; Assert 'item edit form opened' ($null -ne $eName) ''
  Assert 'edit form shows the address too' ($null -ne (NamedEdit 'Edit item target')) ''
  SetText $eName 'My link edited'
  $c = ClickBtn 'Save item edit' 900; Assert 'item edit saved' ($c -eq 'ok') $c
  Assert 'edited instance name shown' (WaitText 'My link edited' 10) ((Texts) -join ' | ')
  Assert 'store.json: that instance renamed, target untouched' ((StoreJson) -match 'My link edited' -and (StoreJson) -match 'example\.com') (StoreJson)
  if ($env:E2E_STOP_BEFORE -eq '3e') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 3e. פופאפ פתח באמצעות: per-instance הגדר כברירת מחדל, then the open uses the chosen program
  $c = ClickBtn 'Item actions' 900; Assert 'item actions menu opened for open-with' ($c -eq 'ok') $c
  $mi = AnyByName 'פתח באמצעות'; Assert 'open-with entry exists' ($null -ne $mi) ''
  [void](InvokeEl $mi 'open-with entry'); Start-Sleep -Milliseconds 800
  $prog = NamedCombo 'Open with program'; Assert 'open-with popup uses shared dropdown' ($null -ne $prog) ''
  Assert 'free program-path entry removed' ($null -eq (NamedEdit 'Program path')) ''
  $prog.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep -Milliseconds 300
  Assert 'shared dropdown offers deferred Other action' ($null -ne (AnyByName 'אחר...')) ''
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}');Start-Sleep -Milliseconds 200
  Assert 'ESC collapses list without dismissing context dialog' ($null -ne (NamedCombo 'Open with program') -and $prog.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Current.ExpandCollapseState -eq [System.Windows.Automation.ExpandCollapseState]::Collapsed) ''
  Shot 'open-with-dropdown'
  $beforeCancel=StoreJson
  $c = ClickBtn 'Close open with' 500;Assert 'cancel closes dropdown editor without saving' ($c -eq 'ok' -and (StoreJson) -eq $beforeCancel) ''
  if ($env:E2E_STOP_BEFORE -eq '4') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 4. details editing: change shows Save; save persists
  $wsNameBox2 = NamedEdit 'Workspace name'
  SetText $wsNameBox2 'E2E ws renamed'
  $saveBtn = $null; for ($i = 0; $i -lt 20; $i++) { $saveBtn = Btn 'Save workspace details'; if ($saveBtn) { break }; Start-Sleep -Milliseconds 250 }
  Assert 'any change shows a Save button' ($null -ne $saveBtn) ''
  [void](InvokeEl $saveBtn 'Save button'); Start-Sleep -Milliseconds 900
  Assert 'saved name persisted to store.json' ((StoreJson) -match 'E2E ws renamed') (StoreJson)
  Shot 'details-after-save'
  if ($env:E2E_STOP_BEFORE -eq '5') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 5. unsaved-changes guard: edit, Back -> dialog, X returns to editing, Back -> exit without saving
  SetText (NamedEdit 'Workspace description') 'unsaved edit'
  $c = ClickBtn 'Back' 800; Assert 'back clicked' ($c -eq 'ok') $c
  Assert 'unsaved dialog shown with both spec buttons' ((WaitText 'יש שינויים שלא נשמרו' 10) -and $null -ne (Btn 'שמור וצא') -and $null -ne (Btn 'צא בלי לשמור')) ((Texts) -join ' | ')
  Shot 'unsaved-dialog'
  $c = ClickBtn 'Back to editing' 600; Assert 'dialog X clicked' ($c -eq 'ok') $c
  Assert 'X returned to editing, changes kept' ((DetailsShown) -and (ValOf (NamedEdit 'Workspace description')) -eq 'unsaved edit') ''
  $c = ClickBtn 'Back' 800; Assert 'back clicked again' ($c -eq 'ok') $c
  $c = ClickBtn 'צא בלי לשמור' 900; Assert 'exit without saving clicked' ($c -eq 'ok') $c
  Assert 'back in overview, unsaved edit discarded' ((HomeShown) -and -not ((StoreJson) -match 'unsaved edit')) ((Texts) -join ' | ')
  Shot 'overview-after-guard'
  if ($env:E2E_STOP_BEFORE -eq '6') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 6. Nov17 two-stage open: initial all-selected choice before any checks; cancel sends nothing.
  $card = BtnLike 'E2E ws renamed'; Assert 'workspace card found in overview' ($null -ne $card) ((ListLines) -join ' || ')
  [void](InvokeEl $card 'workspace card'); Start-Sleep -Milliseconds 900
  Assert 'details reopened from card' (DetailsShown) ''
  $npBefore = NotepadCount
  $c = ClickBtn 'שגר' 800; Assert 'open clicked' ($c -eq 'ok') $c
  Assert 'initial item selection is shown before checks' (WaitText 'מה לפתוח בסביבה' 10) ((Texts) -join ' | ')
  Shot 'decision-panel'
  $c = ClickBtn 'Close opening selection' 800; Assert 'selection X cancels before checks' ($c -eq 'ok') $c
  Start-Sleep -Seconds 1
  Assert 'no notepad started after preconfirmation cancel' ((NotepadCount) -eq $npBefore) "before=$npBefore after=$(NotepadCount)"
  $c = ClickBtn 'שגר' 800; Assert 'open clicked again' ($c -eq 'ok') $c
  $c = ClickBtn 'Confirm opening selection' 900; Assert 'selected-only check confirmed' ($c -eq 'ok') $c
  # Existing targets may already be open. Only a confirmed duplicate panel, never an Unknown panel, asks again.
  $dupUntil = [Diagnostics.Stopwatch]::StartNew()
  while ($dupUntil.Elapsed.TotalSeconds -lt 25 -and -not (Btn 'Confirm duplicate choices') -and -not (Btn 'Last opening results')) { Start-Sleep -Milliseconds 200 }
  if (Btn 'Confirm duplicate choices') {
    foreach ($check in @(UiaAll $CT::CheckBox)) { [void](EnsureToggle $check 'explicit duplicate reopen choice' $true) }
    $c = ClickBtn 'Confirm duplicate choices' 900; Assert 'confirmed duplicate choices accepted' ($c -eq 'ok') $c
  }
  $c = ClickBtn 'Last opening results' 1000; Assert 'results explicitly opened' ($c -eq 'ok') $c
  Assert 'report honestly says request sent' (WaitText 'בקשת הפתיחה נשלחה' 30) ((Texts) -join ' | ')
  Assert 'report includes missing target and skip reason' ((WaitText 'missing.txt' 10) -and (WaitText 'לא נמצא בכתובת השמורה' 10)) ((Texts) -join ' | ')
  $npAfter = 0; $sw2 = [Diagnostics.Stopwatch]::StartNew(); while ($sw2.Elapsed.TotalSeconds -lt 20) { $npAfter = NotepadCount; if ($npAfter -gt $npBefore) { break }; Start-Sleep -Milliseconds 500 }
  Assert 'notepad really started for ok.txt' ($npAfter -gt $npBefore) "before=$npBefore after=$npAfter"
  Shot 'after-open-anyway'
  $c = ClickBtn 'Close last opening results' 500; Assert 'results closed explicitly' ($c -eq 'ok') $c
  Assert 'last opened recorded after a real open' ((StoreJson) -match 'lastOpenedAt') (StoreJson)
  if ($env:E2E_STOP_BEFORE -eq '7') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 7. empty workspace: created into details, launch disabled, no dialog
  $c = ClickBtn 'Back' 900; Assert 'back to overview clicked' ($c -eq 'ok') $c
  OpenCreateScreen
  SetText (NamedEdit 'Workspace name') 'E2E empty'; $c = ClickBtn 'Create workspace' 900; Assert 'create empty workspace clicked' ($c -eq 'ok') $c
  $c = OpenNewCard 'E2E empty'; Assert 'empty workspace card opens into details' ($c -eq 'ok' -and (DetailsShown)) ("$c | " + ((Texts) -join ' | '))
  Assert 'empty workspace details show the Hebrew empty message' (WaitText 'עדיין אין אייטמים בסביבה' 15) ((Texts) -join ' | ')
  # Empty details keep launch disabled, without opening a launch decision or changing the store.
  $emptyBeforeLaunch = StoreJson
  $emptyLaunch = Btn 'שגר'
  Assert 'empty workspace launch is present and disabled' ($null -ne $emptyLaunch -and -not $emptyLaunch.Current.IsEnabled) ''
  Assert 'empty workspace has no launch-selection dialog' (-not (Btn 'Confirm opening selection')) ''
  Assert 'empty workspace disabled launch leaves the store unchanged' ((StoreJson) -ceq $emptyBeforeLaunch) ''
  Shot 'empty-workspace-launch-disabled'
  if ($env:E2E_STOP_BEFORE -eq '8') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 8. card actions menu (הצג / שגר / הוסף אייטם / עצב כרטיס / ערוך קטגוריה / מחק סביבה; מחק סביבה approved 29.11)
  Shot 'home-tab-on-details'
  $c = ClickBtn 'Back' 900; Assert 'back to overview for the menu check' ($c -eq 'ok') $c
  Shot 'home-tab-overview'
  Assert 'overview shows no stray delete button outside the card menu' ($null -eq (BtnLike 'Delete') -and $null -eq (BtnLike 'מחק')) ((ListLines) -join ' || ')
  # card-wide click (approved 29.11): a real mouse click on empty card body opens details; the disabled שגר of the empty card does nothing
  function CardBodyClick($title, $dx = 30, $dy = 60) {
    $r = $title.Current.BoundingRectangle
    [void][W]::SetCursorPos([int]($r.Left + $dx), [int]($r.Bottom + $dy)); Start-Sleep -Milliseconds 300
    [W]::mouse_event(0x02, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 80; [W]::mouse_event(0x04, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 900
  }
  $cardTitles = @(ContextAnchors 'Workspace actions')
  Assert 'two cards available for the card-click check' ($cardTitles.Count -ge 2) "cards: $($cardTitles.Count)"
  CardBodyClick $cardTitles[0]
  Assert 'clicking empty card body opens details' (DetailsShown) ((Texts) -join ' | ')
  $c = ClickBtn 'Home' 900; Assert 'home after the card-body click' ($c -eq 'ok' -and (HomeShown)) $c
  $disabledLaunch = @((ActiveAppWindow).FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Button)))) | Where-Object { $_.Current.Name -eq 'שגר' -and -not $_.Current.IsEnabled } | Select-Object -First 1
  if ($disabledLaunch) {
    $dr = $disabledLaunch.Current.BoundingRectangle
    [void][W]::SetCursorPos([int]($dr.Left + $dr.Width / 2), [int]($dr.Top + $dr.Height / 2)); Start-Sleep -Milliseconds 300
    [W]::mouse_event(0x02, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 80; [W]::mouse_event(0x04, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 900
    Assert 'clicking the disabled שגר does not open details' (HomeShown) ((Texts) -join ' | ')
  } else { Assert 'disabled שגר found on the empty card' $false ((Texts) -join ' | ') }
  Shot 'card-click-overview'
  # עזרה menu (approved 29.11): only the online-guide link, About removed
  $c = ClickBtn 'Help menu' 700; Assert 'help menu opened' ($c -eq 'ok') $c
  Assert 'help menu offers the online guide' ($null -ne (MenuItemByName 'מדריך מקוון')) ''
  Assert 'help menu no longer offers About' ($null -eq (MenuItemByName 'אודות CTW Launcher')) ''
  Shot 'help-menu'
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 500
  Assert 'help menu closed' ($null -eq (MenuItemByName 'מדריך מקוון')) ''
  $c = ClickBtn 'Workspace actions' 900; Assert 'card actions menu opened' ($c -eq 'ok') $c
  $found = @('הצג','שגר','הוסף אייטם','עצב כרטיס','Workspace category menu','מחק סביבה') | Where-Object { $null -ne (MenuItemByName $_) }
  Assert 'menu shows the six actions including מחק סביבה' (@($found).Count -eq 6) ("found: $($found -join ', ')")
  MenuInsideWindow 'card actions menu'
  Shot 'card-actions-menu'
  # מחק סביבה: the confirmation names the workspace, and cancel changes nothing
  $delBefore = StoreJson
  [void](InvokeEl (MenuItemByName 'מחק סביבה') 'מחק סביבה menu entry'); Start-Sleep -Milliseconds 900
  Assert 'delete confirmation opened and names the workspace' (WaitText 'למחוק את הסביבה' 10) ((Texts) -join ' | ')
  Shot 'delete-workspace-confirm'
  $c = ClickBtn 'Cancel delete workspace button' 700; Assert 'delete confirmation cancelled' ($c -eq 'ok') $c
  Assert 'delete confirmation closed' ($null -eq (Btn 'Confirm delete workspace')) ''
  Assert 'cancelling the delete leaves the store unchanged' ((StoreJson) -ceq $delBefore) ''
  $c = ClickBtn 'Workspace actions' 900; Assert 'card menu reopened after the delete cancel' ($c -eq 'ok') $c
  $show = MenuItemByName 'הצג'
  [void](InvokeEl $show 'הצג menu entry'); Start-Sleep -Milliseconds 900
  Assert 'details opened from the menu (הצג)' (DetailsShown) ''
  Assert 'details offers מחק סביבה' ($null -ne (Btn 'Delete workspace')) ''
  Shot 'details-delete-button'
  if ($env:E2E_STOP_BEFORE -eq '9') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 9. card design popup + category popup (פופאפ עיצוב כרטיס / פופאפ עריכת קטגוריה)
  $c = ClickBtn 'Back' 900; Assert 'back to overview for the popups' ($c -eq 'ok') $c
  $c = ClickBtn 'Workspace actions' 900; Assert 'card menu opened for design' ($c -eq 'ok') $c
  $mi = MenuItemByName 'עצב כרטיס'; [void](InvokeEl $mi 'design menu entry'); Start-Sleep -Milliseconds 900
  Assert 'design popup opened' (WaitText 'תמונת רקע' 10) ((Texts) -join ' | ')
        Shot 'design-popup-open'
  $colorBox = Btn 'Advanced color selection'; Assert 'shared design color picker found' ($null -ne $colorBox) ''
  # design preview baseline: persisted design BEFORE any edits (autosave would otherwise fake a green unchanged-check)
  $oD = StoreObj; $wsD0 = $oD.workspaces[0]; $wsDId = $wsD0.id
  # Design fields are nullable and the store OMITS nulls by contract (JsonStore.cs: DefaultIgnoreCondition
  # = WhenWritingNull; Model.cs: string? Color / string? ImagePath), so a fresh workspace's JSON has NO
  # color/imagePath properties at all. Absent therefore means the product-defined default (null), not an
  # unknown state. Presence is recorded as evidence below; the values are read defensively either way.
  Assert 'baseline design object present and carries its identity' ($null -ne $wsD0 -and -not [string]::IsNullOrEmpty($wsDId)) ("props=$(if ($null -ne $wsD0) { ($wsD0.PSObject.Properties.Name) -join ',' } else { 'no-workspace' })")
  $hasColProp = ($null -ne $wsD0) -and ($wsD0.PSObject.Properties.Name -contains 'color')
  $hasImgProp = ($null -ne $wsD0) -and ($wsD0.PSObject.Properties.Name -contains 'imagePath')
  $col0 = if ($hasColProp) { $wsD0.color } else { $null }; $img0 = if ($hasImgProp) { $wsD0.imagePath } else { $null }
  Info 'baseline design property presence (store contract: absent means null)' ("colorProp=$hasColProp imagePathProp=$hasImgProp col0='$col0' img0='$img0'")
  Info 'design persisted state before preview edits' ("ws=$wsDId color='$col0' imagePath='$img0'")
  # Regression (PR19 review): one click on 'Upload card image' must open exactly ONE native picker - the
  # window used to subscribe the VM events twice (DataContextChanged + Loaded), queuing a second
  # OpenFileDialog behind the first. Discovery is native and owner-aware (see WinN/PickerEligible above):
  # the first live run's desktop-children UIA search failed to find the visibly open owned dialog (topology
  # cause unproven), so discovery here does not depend on the UIA tree shape. Detection, close,
  # disappearance and duplicate checks all bind to the same native HWND; diagnostics are logged on success
  # too. Any failure snapshots the screen and throws: the outer catch writes errors/assertions and the
  # finally kills the fixture, so the flow never continues to unrelated pixel asserts behind a modal.
  $upBtn = Btn 'Upload card image'; Assert 'upload image button present in the design popup' ($null -ne $upBtn) ''
  if ($upBtn) {
    $pre = @(FindPickers)
    Info 'eligible app-owned dialogs before upload click' ("count=$($pre.Count) windows: $(AppWindowDump)")
    if ($pre.Count -gt 0) { Assert 'no picker already open before the upload click' $false (AppWindowDump); Shot 'picker-failure'; throw 'a picker dialog was already open before the upload click' }
    # InvokeEl writes Assert's result line to the output stream before returning $false, so a plain
    # assignment captures a 2-element array (truthy) - take the LAST element to get the exact boolean.
    $invoked = @(InvokeEl $upBtn 'upload image button')[-1]
    if (-not $invoked) { Shot 'picker-failure'; throw 'upload image button invocation failed' }
    $dlgHwnd = [IntPtr]::Zero; $extra = 0; $hits = @()
    # First native common-dialog startup may outlast the former five-second
    # budget on a cold runner. Wait for identity-bound readiness, never click
    # again. This is a test readiness bound, not a product performance PASS.
    $pickerReady = [Diagnostics.Stopwatch]::StartNew()
    while ($pickerReady.Elapsed -lt [TimeSpan]::FromSeconds(30) -and $dlgHwnd -eq [IntPtr]::Zero) {
      Start-Sleep -Milliseconds 200
      $hits = @(FindPickers)
      if ($hits.Count -gt 0) { $dlgHwnd = $hits[0]; $extra = $hits.Count - 1 }
    }
    Info 'first native picker readiness elapsed (not a performance gate)' ("elapsedMs=$($pickerReady.ElapsedMilliseconds) deadlineMs=30000 singleInvoke=True")
    $opened = $dlgHwnd -ne [IntPtr]::Zero
    Assert 'native picker opened on upload click' $opened (AppWindowDump)
    if (-not $opened) { Shot 'picker-failure'; throw 'picker open detection failed after one upload click' }
    Info 'picker discovered' ("hwnd=0x{0:X} extraEligible={1} windows: {2}" -f $dlgHwnd.ToInt64(), $extra, (AppWindowDump))
    Assert 'exactly one eligible app-owned picker after one upload click' ($extra -eq 0) (AppWindowDump)
    if ($extra -gt 0) { foreach ($x in $hits) { if ($x -ne $dlgHwnd) { try { [void][WinN]::PostMessage($x, [WinN]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero) } catch { } } }; Shot 'picker-failure'; throw 'more than one eligible app-owned picker after a single upload click' }
    # Close THAT specific handle with a bounded native PostMessage WM_CLOSE (UIA WindowPattern.Close and
    # SendMessage can both block on modal message processing). Only the disappearance of the same HWND
    # proves the close.
    [void][WinN]::PostMessage($dlgHwnd, [WinN]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero)
    $gone = $false; for ($t = 0; $t -lt 15 -and -not $gone; $t++) { Start-Sleep -Milliseconds 200; $gone = -not [WinN]::IsWindow($dlgHwnd) }
    Assert 'first native picker actually closed before the duplicate check' $gone ("hwnd=0x{0:X} stillAlive={1} windows: {2}" -f $dlgHwnd.ToInt64(), ([WinN]::IsWindow($dlgHwnd)), (AppWindowDump))
    if (-not $gone) { Shot 'picker-failure'; throw 'picker HWND still alive after close' }
    $dup = [IntPtr]::Zero; for ($t = 0; $t -lt 15 -and $dup -eq [IntPtr]::Zero; $t++) { Start-Sleep -Milliseconds 200; $again = @(FindPickers); if ($again.Count -gt 0) { $dup = $again[0] } }
    Assert 'no second native picker within 3s after the first closed (single VM subscription)' ($dup -eq [IntPtr]::Zero) (AppWindowDump)
    if ($dup -ne [IntPtr]::Zero) { try { [void][WinN]::PostMessage($dup, [WinN]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero) } catch { }; Shot 'picker-failure'; throw 'duplicate picker queued behind the first (double VM subscription regression)' }
    # 'unchanged image path' proof without ValOf's silent '': the editor must EXIST, its ValuePattern read
    # must SUCCEED, and the value is captured once. A fresh workspace persists imagePath as JSON null while
    # the edit Value is '' - interpolation normalizes that to the same 'no image' state without masking a
    # missing editor or failed read, which would otherwise pass a bare '' -eq '' comparison.
    $imgEdit = NamedEdit 'Card image path'
    Assert 'card image path editor present after the cancelled picker' ($null -ne $imgEdit) ''
    if ($null -eq $imgEdit) { Shot 'picker-failure'; throw 'card image path editor not found after the cancelled picker' }
    $imgRead = $false; $imgNow = ''
    try { $imgNow = $imgEdit.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value; $imgRead = $true } catch { }
    Assert 'card image path value readable after the cancelled picker' $imgRead ''
    if (-not $imgRead) { Shot 'picker-failure'; throw 'card image path ValuePattern read failed after the cancelled picker' }
    Assert 'image path unchanged after the cancelled picker' (("$imgNow") -eq ("$img0")) ("box='$imgNow' img0='$img0'")
  }
  SetWorkspaceColor '#BFDBFE'
  if ($env:E2E_STOP_BEFORE -eq '9a') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 9a. design preview reflects UNSAVED values (preview border bound to DesignColor/DesignImagePath via the same converters as the card; save only persists them)
  $prevEl = AnyByName 'Card design preview'; Assert 'design preview element present' ($null -ne $prevEl) ''
  if ($prevEl) {
    $gDpi = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero); $dpiX = $gDpi.DpiX; $dpiY = $gDpi.DpiY; $gDpi.Dispose()
    $scaleX = $dpiX / 96.0; $scaleY = $dpiY / 96.0
    $oD = StoreObj; $wsD = @($oD.workspaces | Where-Object { $_.id -eq $wsDId })[0]
    Assert 'persisted design unchanged after typing the color (preview is unsaved)' ($wsD.color -eq $col0 -and $wsD.imagePath -eq $img0) ("color='$($wsD.color)' imagePath='$($wsD.imagePath)'")
    $pr = $null; $okPix = $false; $seen = ''
    for ($i = 0; $i -lt 20 -and -not $okPix; $i++) {
      $prevEl = AnyByName 'Card design preview'; if ($prevEl) { $pr = $prevEl.Current.BoundingRectangle }
      if ($pr -and $pr.Width -gt 0 -and $pr.Height -gt 0 -and -not $prevEl.Current.IsOffscreen) {
        $bmp = New-Object System.Drawing.Bitmap 1, 1; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen([int]($pr.Left + $pr.Width / 2), [int]($pr.Top + $pr.Height / 2), 0, 0, $bmp.Size)
        $px = $bmp.GetPixel(0, 0); $g.Dispose(); $bmp.Dispose()
        $seen = "rgb($($px.R),$($px.G),$($px.B))"
        $okPix = ([math]::Abs($px.R - 191) -le 8 -and [math]::Abs($px.G - 219) -le 8 -and [math]::Abs($px.B - 254) -le 8)
      }
      if (-not $okPix) { Start-Sleep -Milliseconds 300 }
    }
    Assert 'preview shows the UNSAVED color before save (fresh element rect each poll)' $okPix ("center=$seen expected~rgb(191,219,254) rect=$($pr.Width)x$($pr.Height)")
    $imgPath = "$env:RUNNER_TEMP\preview-probe.png"
    $tb = New-Object System.Drawing.Bitmap 32, 32; $tg = [System.Drawing.Graphics]::FromImage($tb); $tg.Clear([System.Drawing.Color]::FromArgb(220, 30, 30)); $tg.Dispose(); $tb.Save($imgPath, [System.Drawing.Imaging.ImageFormat]::Png); $tb.Dispose()
    SetText (NamedEdit 'Card image path') $imgPath
    $oD = StoreObj; $wsD = @($oD.workspaces | Where-Object { $_.id -eq $wsDId })[0]
    Assert 'persisted design unchanged after typing the probe image path' ($wsD.color -eq $col0 -and $wsD.imagePath -eq $img0) ("color='$($wsD.color)' imagePath='$($wsD.imagePath)'")
    $isFrame = { param($px) ([math]::Abs($px.R - 191) -le 12 -and [math]::Abs($px.G - 219) -le 12 -and [math]::Abs($px.B - 254) -le 12) }
    $isImg = { param($px) ([math]::Abs($px.R - 220) -le 12 -and $px.G -le 60 -and $px.B -le 60) }
    $pw = [int]$pr.Width; $ph = [int]$pr.Height
    $okImg = $false; $topBand = 0; $botBand = 0; $leftBand = 0; $rightBand = 0; $seenC = ''; $belowTop = ''; $rightOfLeft = ''
    for ($i = 0; $i -lt 20 -and -not $okImg; $i++) {
      $prevEl = AnyByName 'Card design preview'; if ($prevEl) { $pr = $prevEl.Current.BoundingRectangle; $pw = [int]$pr.Width; $ph = [int]$pr.Height }
      if ($pw -le 0 -or $ph -le 0) { Start-Sleep -Milliseconds 300; continue }
      $crop = New-Object System.Drawing.Bitmap $pw, $ph; $cg = [System.Drawing.Graphics]::FromImage($crop); $cg.CopyFromScreen([int]$pr.Left, [int]$pr.Top, 0, 0, $crop.Size); $cg.Dispose()
      $colX = [int]($pw / 2); $rowY = [int]($ph / 2)
      $pxc = $crop.GetPixel($colX, $rowY); $seenC = "rgb($($pxc.R),$($pxc.G),$($pxc.B))"
      $okImg = (& $isImg $pxc)
      if ($okImg) {
        $crop.Save("$PWD/out-images/feat-preview-frame-crop.png")
        $topBand = 0; for ($y = 0; $y -lt $ph; $y++) { if (& $isFrame ($crop.GetPixel($colX, $y))) { $topBand++ } else { break } }
        $botBand = 0; for ($y = $ph - 1; $y -ge 0; $y--) { if (& $isFrame ($crop.GetPixel($colX, $y))) { $botBand++ } else { break } }
        $leftBand = 0; for ($x = 0; $x -lt $pw; $x++) { if (& $isFrame ($crop.GetPixel($x, $rowY))) { $leftBand++ } else { break } }
        $rightBand = 0; for ($x = $pw - 1; $x -ge 0; $x--) { if (& $isFrame ($crop.GetPixel($x, $rowY))) { $rightBand++ } else { break } }
        $p1 = $crop.GetPixel($colX, [math]::Min($ph - 1, $topBand + 1)); $belowTop = "rgb($($p1.R),$($p1.G),$($p1.B))"
        $p2 = $crop.GetPixel([math]::Min($pw - 1, $leftBand + 1), $rowY); $rightOfLeft = "rgb($($p2.R),$($p2.G),$($p2.B))"
        # capture the bottom-edge pixels INSIDE the crop lifetime (it is disposed at loop end);
        # System.Drawing.Color is a value type, so the stored structs stay usable after Dispose.
        # PowerShell parses a bare trailing arithmetic expression in a multi-element comma list as
        # applying to the whole array (Object[] op_Subtraction runtime error, gate run 43461297010);
        # precompute the columns as scalars instead - do NOT inline arithmetic here.
        $bc1 = 20; $bc2 = [int]($pw / 4); $bc3 = [int]($pw / 2); $bc4 = [int](3 * $pw / 4); $bc5 = $pw - 21
        $botCols = @($bc1, $bc2, $bc3, $bc4, $bc5)
        $botLast = @(); $botSec = @()
        foreach ($cx in $botCols) { $botLast += ,$crop.GetPixel($cx, $ph - 1); $botSec += ,$crop.GetPixel($cx, $ph - 2) }
        $okImg = (& $isImg $p1) -and (& $isImg $p2)
        if (-not $okImg) { $seenC += " transitions-not-red-yet(belowTop=$belowTop rightOfLeft=$rightOfLeft)" }
      }
      $crop.Dispose()
      if (-not $okImg) { Start-Sleep -Milliseconds 300 }
    }
    Assert 'preview shows the UNSAVED image before save, frame-to-image transitions verified red' $okImg ("center=$seenC")
    $expTop = 8 * $scaleY; $expSide = [math]::Max(1, [math]::Round($scaleX))
    # Bottom-edge VISIBLE SIGNATURE, bounded to the observed red-image scenario of the controlled
    # same-layout comparison (frame-oracle-diagnostic, run 43458843646: 32 cases, A=1,8,1,1 vs
    # B=1,8,1,0, red image/solid controls, sampled origins, 96 DPI). WITH the bottom frame the
    # last interior row was frame-tinted (observed B 199..255, R 191..223, B-R -11..48) over
    # red-dominant content (observed second-to-last R-B 79..195); WITHOUT it the last row was
    # red or red-white (observed B<=142); an unpainted bottom is white (R=255, rejected).
    # Scope limits: this is a visible-edge signature in the red-image scenario, NOT a 1-DIP
    # thickness proof and NOT border-ownership proof - a synthetic one-pixel blue strip over red
    # content would pass it too - and it is calibrated to the observed sampled origins at 96 DPI,
    # not to arbitrary DPI. The frame==background-color ambiguity (no-image case) is out of
    # scope: the frame only exists when an image exists.
    $botOk = ($null -ne $botLast -and $botLast.Count -eq 5); $botDetail = @()
    if ($null -ne $botLast -and $botLast.Count -eq 5) {
      for ($i = 0; $i -lt 5; $i++) {
        $lc = $botLast[$i]; $sc = $botSec[$i]
        $lastTinted = ($lc.B -ge 180 -and $lc.R -le 240 -and ($lc.B - $lc.R) -ge -30)
        $secondRed = (($sc.R - $sc.B) -ge 60)
        if (-not ($lastTinted -and $secondRed)) { $botOk = $false }
        $botDetail += "c$($botCols[$i]):last=rgb($($lc.R),$($lc.G),$($lc.B)),2nd=rgb($($sc.R),$($sc.G),$($sc.B))"
      }
    }
    $bandsOk = ($topBand -ge ($expTop - 2) -and $topBand -le ($expTop + 3) -and $leftBand -ge 1 -and $leftBand -le ($expSide + 2) -and $rightBand -ge 1 -and $rightBand -le ($expSide + 2) -and $botOk -and $topBand -ge ($leftBand + [math]::Round(4 * $scaleY)))
    Assert 'frame bands match FrameThickness 1,8,1,1 scaled by DPI: thick top, thin sides, bottom edge shows the frame-tinted-over-red visible signature (bounded to the observed red-image scenario, 96 DPI), top clearly thickest' $bandsOk ("measured px: top=$topBand left=$leftBand right=$rightBand bottomSolid=$botBand | $($botDetail -join ' ') | dpiX=$dpiX dpiY=$dpiY expected top~$([math]::Round($expTop,1)) side~$expSide | crop=out-images/feat-preview-frame-crop.png ${pw}x${ph}")
    Shot 'design-preview-unsaved'
    $missingPath = "$env:RUNNER_TEMP\missing-preview-probe.png"
    if (Test-Path $missingPath) { Remove-Item $missingPath -Force }
    Assert 'missing preview probe file is actually absent' (-not (Test-Path $missingPath)) $missingPath
    SetText (NamedEdit 'Card image path') $missingPath
    $oD = StoreObj; $wsD = @($oD.workspaces | Where-Object { $_.id -eq $wsDId })[0]
    Assert 'persisted design unchanged after typing the missing image path' ($wsD.color -eq $col0 -and $wsD.imagePath -eq $img0) ("color='$($wsD.color)' imagePath='$($wsD.imagePath)'")
    $okBack = $false; $seenBack = ''
    for ($i = 0; $i -lt 20 -and -not $okBack; $i++) {
      $bmp = New-Object System.Drawing.Bitmap 1, 1; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen([int]($pr.Left + $pr.Width / 2), [int]($pr.Top + $pr.Height / 2), 0, 0, $bmp.Size)
      $px = $bmp.GetPixel(0, 0); $g.Dispose(); $bmp.Dispose()
      $seenBack = "rgb($($px.R),$($px.G),$($px.B))"
      $okBack = ([math]::Abs($px.R - 191) -le 8 -and [math]::Abs($px.G - 219) -le 8 -and [math]::Abs($px.B - 254) -le 8)
      if (-not $okBack) { Start-Sleep -Milliseconds 300 }
    }
    Assert 'preview falls back to the color for a missing image path, before save' $okBack ("center=$seenBack expected~rgb(191,219,254)")
  }
  $c = ClickBtn 'Save card design' 1500; Assert 'design saved from the popup' ($c -eq 'ok') $c
  Assert 'design popup closed after save' (-not (WaitText 'תמונת רקע' 2)) ''
  Assert 'design persisted to the store' ((StoreJson) -like '*#BFDBFE*') (StoreJson)
  $oD = StoreObj; $wsD = @($oD.workspaces | Where-Object { $_.id -eq $wsDId })[0]
  Assert 'after save: persisted design is exactly the new color + missing image path' ($wsD.color -eq '#BFDBFE' -and $wsD.imagePath -eq "$env:RUNNER_TEMP\missing-preview-probe.png") ("color='$($wsD.color)' imagePath='$($wsD.imagePath)'")
  Shot 'card-design-saved'
  # missing/moved source image: the path is a reference, so a missing file must fall back to the color without breaking the card
  $c = ClickBtn 'Workspace actions' 900; Assert 'card menu opened for missing-image check' ($c -eq 'ok') $c
  $mi = MenuItemByName 'עצב כרטיס'; [void](InvokeEl $mi 'design menu entry'); Start-Sleep -Milliseconds 900
  Assert 'design popup reopened with the saved color' ((ReadWorkspaceColor) -eq '#BFDBFE') ''
  SetText (NamedEdit 'Card image path') "$root\no-such-image.png"
  $c = ClickBtn 'Save card design' 1500; Assert 'design with a missing image path saved' ($c -eq 'ok') $c
  Assert 'app survived a missing image path' (-not $p.HasExited) ''
  Assert 'missing image path persisted as a reference' ((StoreJson) -like '*no-such-image.png*') (StoreJson)
  Shot 'card-with-missing-image'
  if ($env:E2E_STOP_BEFORE -eq '9b') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 9b. native picker SUCCESSFUL acceptance + saved-card image/frame + remove-image + explicit no-image background.
  # Closes the audit-flagged proof gaps on the same bounded design flow: until here every run CANCELLED the picker
  # and the only real image reached the preview through a TYPED path; the saved card never carried an uploaded
  # image. This block accepts a real temp PNG through the native picker (MainWindow.xaml.cs OnPickImageRequested),
  # saves it, measures the SAVED card's frame against the agreed rule (with image: the color is a frame - thick
  # top, thin other sides INCLUDING the bottom; without image: the color is the background), then removes the
  # image and proves the explicit no-image background. v3 addresses authoritative CR 5cea20f9 closeout:
  # bottom narrowness enforced vs top/sides; tint is a DECLARED frame-blend predicate (channel ordering + blue
  # dominance of #BFDBFE, blends toward white/image only) applied at every anchor; picker filename identity is
  # verified unique (named combo / AutomationId 1148 / LabeledBy) with count==1 + enabled + visible + identity
  # logged; Open likewise unique+enabled+visible; the Open invoke is WITHHELD unless the filename readback
  # verified (asserts record AND gate, never just log, before the irreversible click); failure cleanup closes
  # every owned picker HWND (PID-scoped FindPickers only - never unrelated windows) before throwing; an invalid
  # crop rect throws before CopyFromScreen; the no-image poll re-acquires and re-validates the SAME card every
  # iteration; all five candidate columns are measured and reported, no first-winner short-circuit.
  $probeImg = "$env:RUNNER_TEMP\picker-accept-probe.png"
  $pb = New-Object System.Drawing.Bitmap 48, 48; $pg = [System.Drawing.Graphics]::FromImage($pb); $pg.Clear([System.Drawing.Color]::FromArgb(30, 60, 220)); $pg.Dispose(); $pb.Save($probeImg, [System.Drawing.Imaging.ImageFormat]::Png); $pb.Dispose()
  Assert 'picker-accept probe image written to disk' ((Test-Path $probeImg) -and ((Get-Item $probeImg).Length -gt 0)) $probeImg
  # explicit present + read-success edit readback (the serializer omits null, so a fail-open '' masks failures)
  function Read-EditValue { param($edit, [ref]$val)
    $val.Value = ''
    if ($null -eq $edit) { return $false }
    try { $val.Value = $edit.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value; return $true } catch { return $false }
  }
  # failure cleanup: close every picker HWND owned by THIS app process (FindPickers is PID-scoped) and wait for
  # each to disappear; never touches unrelated windows.
  function Close-OwnedPickers { param([string]$why)
    $owned = @(FindPickers)
    foreach ($h in $owned) { try { [void][WinN]::PostMessage($h, [WinN]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero) } catch { } }
    foreach ($h in $owned) { for ($t = 0; $t -lt 15 -and [WinN]::IsWindow($h); $t++) { Start-Sleep -Milliseconds 200 } }
    $leftOpen = @(FindPickers).Count
    Info 'owned picker cleanup' ("$why; closed=$($owned.Count) remaining=$leftOpen")
    Assert 'owned picker cleanup left no picker open' ($leftOpen -eq 0) ("$why; remaining=$leftOpen windows: $(AppWindowDump)")
    return $leftOpen
  }
  # v5diag-r2: diagnostic-only OBSERVATION helpers after CR. They never drive input, never throw into the flow
  # (every read best-effort with its own try), are budgeted in every loop, and stay inside the OWNED dialog
  # subtree - no desktop/shell/content crawl. Escaping uses the existing WinN.Esc (control + bidi format marks).
  Add-Type -TypeDefinition @'
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class DlgEnum {
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr lparam);
  delegate bool EnumProc(IntPtr h, IntPtr lp);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, StringBuilder text, int count);
  [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint flags);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  static string EscS(string s) { return s.Replace("|", "/").Replace("\r", " ").Replace("\n", " "); }
  public static string Dump(IntPtr root, int cap) {
    var rows = new List<string>();
    bool hitCap = false;
    EnumProc cb = delegate(IntPtr h, IntPtr lp) {
      if (rows.Count >= cap) { hitCap = true; return false; }
      var sb = new StringBuilder(256); GetClassNameW(h, sb, 256);
      uint pid; GetWindowThreadProcessId(h, out pid);
      rows.Add(string.Format("hwnd=0x{0:X} parent=0x{1:X} ctrlId={2} cls='{3}' pid={4} vis={5} en={6}", h.ToInt64(), GetAncestor(h, 1).ToInt64(), GetDlgCtrlID(h), EscS(sb.ToString()), pid, IsWindowVisible(h), IsWindowEnabled(h)));
      return true;
    };
    bool enumRet = EnumChildWindows(root, cb, IntPtr.Zero);
    return "native-children=" + rows.Count + " cap=" + cap + " truncated=" + hitCap + " enumCompleted=" + (enumRet && !hitCap) + " | " + string.Join(" || ", rows);
  }
}
'@
  Add-Type -TypeDefinition @'
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class DlgDrive {
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr lparam);
  delegate bool EnumProc(IntPtr h, IntPtr lp);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, StringBuilder text, int count);
  [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint flags);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr SendMessageTimeoutW(IntPtr h, uint msg, IntPtr w, string l, uint flags, uint timeout, out IntPtr result);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr SendMessageTimeoutW(IntPtr h, uint msg, IntPtr w, StringBuilder l, uint flags, uint timeout, out IntPtr result);
  [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW")] static extern IntPtr SendMessageTimeoutPtr(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
  const uint WM_SETTEXT = 0x000C, WM_GETTEXT = 0x000D, WM_GETTEXTLENGTH = 0x000E, BM_CLICK = 0x00F5;
  const uint SMTO = 0x0002 | 0x0001; // SMTO_BLOCK | SMTO_ABORTIFHUNG - bounded; never NOTIMEOUTIFNOTHUNG, never HWND_BROADCAST
  const uint TMS = 2000;
  static string EscS(string s) { if (s == null) return ""; return s.Replace("\\", "\\\\").Replace("|", "\\p").Replace(";;", ";."); }
  public static string Rows(IntPtr root, int cap) {
    var rows = new List<string>(); bool hitCap = false;
    EnumProc cb = delegate(IntPtr h, IntPtr lp) {
      if (rows.Count >= cap) { hitCap = true; return false; }
      var sb = new StringBuilder(256); GetClassNameW(h, sb, 256);
      uint pid; GetWindowThreadProcessId(h, out pid);
      rows.Add(h.ToInt64() + "|" + GetAncestor(h, 1).ToInt64() + "|" + GetDlgCtrlID(h) + "|" + EscS(sb.ToString()) + "|" + pid + "|" + IsWindowVisible(h) + "|" + IsWindowEnabled(h));
      return true;
    };
    EnumChildWindows(root, cb, IntPtr.Zero);
    return "truncated=" + hitCap + " count=" + rows.Count + " ;; " + string.Join(" ;; ", rows.ToArray());
  }
  public static IntPtr Foreground() { return GetForegroundWindow(); }
  public static bool Alive(IntPtr h) { return IsWindow(h); }
  public static bool VisEn(IntPtr h) { return IsWindowVisible(h) && IsWindowEnabled(h); }
  public static uint PidOf(IntPtr h) { uint pid; GetWindowThreadProcessId(h, out pid); return pid; }
  public static bool TrySetText(IntPtr h, string text, out long lresult) {
    IntPtr r; IntPtr ok = SendMessageTimeoutW(h, WM_SETTEXT, IntPtr.Zero, text, SMTO, TMS, out r);
    lresult = r.ToInt64(); return ok != IntPtr.Zero;
  }
  public static bool TryGetText(IntPtr h, out string value, out long declaredLen, out long copied) {
    value = null; declaredLen = -1; copied = -1;
    IntPtr r1; if (SendMessageTimeoutPtr(h, WM_GETTEXTLENGTH, IntPtr.Zero, IntPtr.Zero, SMTO, TMS, out r1) == IntPtr.Zero) return false;
    declaredLen = r1.ToInt64(); if (declaredLen < 0 || declaredLen > 32768) return false;
    var sb = new StringBuilder((int)declaredLen + 2);
    IntPtr r2; if (SendMessageTimeoutW(h, WM_GETTEXT, new IntPtr(sb.Capacity), sb, SMTO, TMS, out r2) == IntPtr.Zero) return false;
    copied = r2.ToInt64(); value = sb.ToString(); return true;
  }
  public static bool TryClick(IntPtr h, out long lresult) {
    IntPtr r; IntPtr ok = SendMessageTimeoutPtr(h, BM_CLICK, IntPtr.Zero, IntPtr.Zero, SMTO, TMS, out r);
    lresult = r.ToInt64(); return ok != IntPtr.Zero;
  }
}
'@
  # NATIVEID-FN-BEGIN
  # Pure native identity-selection and gate logic, exercised verbatim by the local fixture probes (extracted
  # between the NATIVEID-FN markers and fed fabricated row sets built from the observed 50-child native dump of
  # run 43525189834). Rows carry hwnd/parent as Int64, ctrlId Int32, cls String, pidN UInt32, vis/en Boolean.
  # Everything here is fail-closed: the caller requires exact counts and treats every other count, every
  # truncation, and every exception as a conflict; nothing ever picks a first match.
  function Select-NativeFilenameEdit { param($rows, $appPid, $dlgHwnd)
    # Observed filename chain: dialog -> ComboBoxEx32(ctrlId 1148) -> ComboBox(ctrlId 1148) -> Edit(ctrlId 1148),
    # direct parent links, ALL chain members same PID + visible + enabled. The address band is a SEPARATE chain
    # (ctrlId 41477, invisible) and must never match. Candidates carry the WHOLE chain identity (edit+combo+
    # comboex handles) so revalidation detects parent-handle changes, not just leaf changes. Every OTHER visible
    # Edit-class window - regardless of ctrlId, including a competing malformed ctrlId-1148 Edit - is reported
    # in otherVisible for the conflict gate.
    $edits = @($rows | Where-Object { $_.cls -eq 'Edit' })
    $byHwnd = @{}; foreach ($r in $rows) { $byHwnd["$($r.hwnd)"] = $r }
    $chain = @()
    foreach ($e in $edits) {
      if ($e.ctrlId -ne 1148 -or -not $e.vis -or -not $e.en -or $e.pidN -ne $appPid) { continue }
      $p = $byHwnd["$($e.parent)"]
      if ($null -eq $p -or $p.ctrlId -ne 1148 -or $p.cls -ne 'ComboBox' -or $p.pidN -ne $appPid -or -not $p.vis -or -not $p.en) { continue }
      $g = $byHwnd["$($p.parent)"]
      if ($null -eq $g -or $g.ctrlId -ne 1148 -or $g.cls -ne 'ComboBoxEx32' -or $g.pidN -ne $appPid -or -not $g.vis -or -not $g.en) { continue }
      if ($g.parent -ne $dlgHwnd) { continue }
      $chain += [pscustomobject]@{ edit = $e; combo = $p; comboex = $g }
    }
    $selHwnd = [long]-1; if ($chain.Count -eq 1) { $selHwnd = [long]$chain[0].edit.hwnd }
    $otherVisible = @($edits | Where-Object { $_.vis -and [long]$_.hwnd -ne $selHwnd })
    return [pscustomobject]@{ candidates = $chain; editsTotal = $edits.Count; otherVisible = $otherVisible; otherVisibleCount = $otherVisible.Count }
  }
  function ConvertTo-TitleLog { param($t)
    # Diagnostic rendering ONLY (matching uses the raw value): backslash/pipe/control/bidi-format marks
    # neutralized so the attempt record stays parseable; len + codepoints keep analytic truth.
    if ($null -eq $t) { return '<null>' }
    return ($t.Replace('\', '\\') -replace '[\x00-\x1F\u202A-\u202E\u2066-\u2069]', '.' -replace '\|', '!')
  }
  function Select-NativeOpenButton { param($rows, $appPid, $dlgHwnd, $titleOf)
    # DIRECT root child Button ctrlId 1 (Open), same PID, visible+enabled. id1Total counts ALL matching direct
    # children BEFORE title corroboration: the caller requires id1Total -eq 1 AND exactly one title-corroborated
    # candidate, so an ID collision is never silently discarded by the title filter. Never ID 2 (Cancel), 1136
    # (file-type filter), or anything that is not a direct child. $titleOf returns a RECORD
    # @{ ok=transport success; value=raw text; declared=WM_GETTEXTLENGTH; copied=WM_GETTEXT result; err=message }
    # from the bounded SendMessageTimeoutW WM_GETTEXTLENGTH+WM_GETTEXT read (SMTO_BLOCK|ABORTIFHUNG, 2000ms) -
    # the documented cross-process control-text mechanism. Microsoft documents that GetWindowTextW cannot
    # retrieve another application's control text, which MAY explain the r3 miss; the actual r3 return value
    # was discarded and remains UNOBSERVED, so no cause is asserted here.
    # ACCEPT requires a VALID structured read, not just transport-ok: ok, non-null/non-empty value,
    # 0<=declared<=32768, 0<=copied<=32768, declared==copied==value.Length, THEN the caption check below.
    # CAPTION CHECK: exact raw equality against the ACCEPTED CAPTION LIST ONLY: 'Open', 'פתיחה', and the
    # OBSERVED variant '&Open' (run 43531688040 id1Titles: raw '&Open' len=5 declared=5 copied=5
    # cp=[0026 004F 0070 0065 006E] read-ok - Win32 accelerator marker on 'O', UIA displays 'Open'). This is an
    # explicit observed-variant acceptance, NOT a general accelerator parser: there is no stripping, trimming,
    # bidi/nonprinting removal, case change, or any other normalization, so '&&Open', 'Open&', 'O&pen',
    # whitespace variants, bidi/nonprinting-marked variants, 'Cancel' and '&Cancel' all REFUSE. The matched
    # variant is recorded on the candidate and in id1Titles (variant='...') alongside the raw caption.
    # Comparison is OrdinalIgnoreCase: it preserves the inherited bounded case-insensitive choice, while
    # PowerShell's culture-aware -eq would IGNORE bidi/nonprinting format marks (e.g. 'Open'+U+202E would
    # falsely equal 'Open') - ordinal comparison refuses them by exact codepoints.
    # id1Titles logs raw
    # escaped title + all length fields + codepoints (short titles) + err + the validity verdict for EVERY
    # direct-child ID1 button BEFORE matching, including failed and partial reads, so every refusal (initial
    # selection and, via the caller's rv evidence, every revalidation) is classifiable from the diagnostics.
    $btns = @($rows | Where-Object { $_.cls -eq 'Button' -and $_.ctrlId -eq 1 -and $_.parent -eq $dlgHwnd -and $_.vis -and $_.en -and $_.pidN -eq $appPid })
    $titled = @(); $titles = @()
    foreach ($b in $btns) {
      $tr = & $titleOf $b.hwnd
      $disp = if ($null -ne $tr.value) { ConvertTo-TitleLog $tr.value } else { '<null>' }
      $lenInfo = "len=$(if ($null -ne $tr.value) { $tr.value.Length } else { -1 }) declared=$($tr.declared) copied=$($tr.copied)"
      $errS = "$($tr.err)"; $errInfo = if ($errS -ne '' -and $errS -ne '0') { " err='$(ConvertTo-TitleLog $errS)'" } else { '' }
      $cps = ''; if ($null -ne $tr.value -and $tr.value.Length -le 16) { $cps = ' cp=[' + (($tr.value.ToCharArray() | ForEach-Object { '{0:X4}' -f [int]$_ }) -join ' ') + ']' }
      $why = $null
      if (-not $tr.ok) { $why = 'transport-failed' }
      elseif ($null -eq $tr.value -or $tr.value.Length -eq 0) { $why = 'null-or-empty' }
      elseif ($tr.declared -lt 0 -or $tr.declared -gt 32768 -or $tr.copied -lt 0 -or $tr.copied -gt 32768) { $why = 'bounds' }
      elseif ($tr.declared -ne $tr.copied -or $tr.declared -ne $tr.value.Length) { $why = 'length-mismatch' }
      $verdict = if ($null -eq $why) { 'read-ok' } else { "read-invalid:$why" }
      $variant = $null
      if ($null -eq $why) { foreach ($v in @('Open', 'פתיחה', '&Open')) { if ([string]::Equals($tr.value, $v, [System.StringComparison]::OrdinalIgnoreCase)) { $variant = $v; break } } }
      $varInfo = if ($null -ne $variant) { " variant='$variant'" } else { '' }
      $titles += ('0x{0:X}' -f [int64]$b.hwnd) + "='$disp' $lenInfo$errInfo$cps $verdict$varInfo"
      if ($null -ne $variant) { $titled += [pscustomobject]@{ row = $b; title = $tr.value; variant = $variant } }
    }
    return [pscustomobject]@{ candidates = $titled; buttonsTotal = @($rows | Where-Object { $_.cls -eq 'Button' }).Count; id1Total = $btns.Count; id1Titles = $titles }
  }
  function Test-RootUnique { param($alive, $hitsCount, $hit0IsDlg, $rootVisEn, $rootPidMatch, $rootClassOk, $rootClass)
    # Root freshness + uniqueness required immediately before each mutation: FindPickers membership alone is not
    # uniqueness (the dialog plus a second owned picker would pass a -contains check), and PickerEligible accepts
    # (class #32770 OR the picker title), so the exact native dialog class #32770 is re-required fresh here.
    if (-not $alive) { return 'dialog gone' }
    if ($hitsCount -ne 1 -or -not $hit0IsDlg) { return "owned picker not unique: hits=$hitsCount" }
    if (-not $rootClassOk) { return "dialog root class drifted: '$rootClass' (expected #32770)" }
    if (-not $rootVisEn) { return 'dialog root not visible/enabled' }
    if (-not $rootPidMatch) { return 'dialog root PID changed' }
    return 'ok'
  }
  function Test-NativeIdentityUnchanged { param($editSel, $openSel, $baseEdit, $baseCombo, $baseComboex, $baseOpen)
    # Revalidation compares the ENTIRE chain identity (edit + combo + comboex handles) and the Open handle,
    # not only the leaf; counts must still be exactly one and no other visible Edit may be present.
    if ($editSel.candidates.Count -ne 1 -or $openSel.id1Total -ne 1 -or $openSel.candidates.Count -ne 1) { return "identity no longer unique: edit=$($editSel.candidates.Count) id1=$($openSel.id1Total) titled=$($openSel.candidates.Count)" }
    if ($editSel.otherVisibleCount -gt 0) { return "other visible Edit present: $($editSel.otherVisibleCount)" }
    $c = $editSel.candidates[0]
    if ([long]$c.edit.hwnd -ne [long]$baseEdit -or [long]$c.combo.hwnd -ne [long]$baseCombo -or [long]$c.comboex.hwnd -ne [long]$baseComboex) { return 'filename chain handles changed' }
    if ([long]$openSel.candidates[0].row.hwnd -ne [long]$baseOpen) { return 'Open handle changed' }
    return 'ok'
  }
  function Test-NativeReadback { param($transport, $value, $declaredLen, $copied, $probe)
    # Transport success is distinct from a valid empty; empty, truncated, or length-mismatched reads never pass.
    if (-not $transport) { return 'transport-failed' }
    if ($null -eq $value) { return 'null-value' }
    if ($declaredLen -ne $probe.Length -or $copied -ne $probe.Length -or $value.Length -ne $probe.Length) { return "length-mismatch declared=$declaredLen copied=$copied value=$($value.Length) probe=$($probe.Length)" }
    if ($value -cne $probe) { return 'value-mismatch' }
    return 'ok'
  }
  function Test-NativeAcceptanceGate { param($clickAttempted, $clickTransportOk, $rv1, $setOk, $rvMid, $readbackOk, $rv2, $fgOk, $closedAcc, $noDupOk, $storeSameOk, $appPathOk)
    # Complete acceptance: every pregate, exactly one attempted click, and ALL empirical acceptance evidence
    # (dialog gone, no queued picker, store unchanged until Save, app path readback equals probe). Transport is
    # recorded separately: an unknown-transport click is never retried, and the empirical checks decide the
    # outcome; the claim detail always carries the transport state honestly.
    $failed = @()
    if (-not $clickAttempted) { $failed += 'click-not-attempted' }
    if ($rv1 -ne 'ok') { $failed += "revalidate-before-settext($rv1)" }
    if (-not $setOk) { $failed += 'wm-settext' }
    if ($rvMid -ne 'ok') { $failed += "revalidate-before-readback($rvMid)" }
    if (-not $readbackOk) { $failed += 'readback' }
    if ($rv2 -ne 'ok') { $failed += "revalidate-before-click($rv2)" }
    if (-not $fgOk) { $failed += 'foreground' }
    if (-not $closedAcc) { $failed += 'dialog-still-open' }
    if (-not $noDupOk) { $failed += 'queued-picker' }
    if (-not $storeSameOk) { $failed += 'store-changed' }
    if (-not $appPathOk) { $failed += 'app-path-readback' }
    return [pscustomobject]@{ ok = ($failed.Count -eq 0); failed = $failed; transport = [bool]$clickTransportOk }
  }
  function Invoke-UiaCrossCheck { param($hwndL, $appPid, $expLeafAid, $expLeafCls, $expChain, $fromHandle, $getParent)
    # Optional UIA corroboration with STICKY per-field conflicts: each successfully read field is checked
    # IMMEDIATELY, and a recorded disagreement is never erased by a later provider exception. Fields never read
    # are explicitly listed as unavailable; a missing parent or a short chain is an explicit status, never a
    # silent skip. $expChain: ordered expected direct ancestors, each @{ aid=../$null; cls=../$null; nwh=<long,
    # 0 = skip round-trip> }. This is corroboration, not proof: provider absence degrades to native-only as
    # scoped, but any AVAILABLE disagreement always rejects.
    $conflicts = @(); $unavail = @(); $read = @()
    $el = $null
    try { $el = & $fromHandle ([IntPtr]$hwndL) } catch { $unavail += "fromHandle: $($_.Exception.Message)" }
    if ($null -ne $el) {
      $v = $null; try { $v = "$($el.Current.AutomationId)"; $read += "leaf.aid='$v'" } catch { $unavail += 'leaf.aid' }
      if ($null -ne $v -and $v -ne $expLeafAid) { $conflicts += "UIA leaf AutomationId disagreement: '$v' (expected '$expLeafAid')" }
      $v = $null; try { $v = "$($el.Current.ClassName)"; $read += "leaf.cls='$v'" } catch { $unavail += 'leaf.cls' }
      if ($null -ne $v -and $v -ne $expLeafCls) { $conflicts += "UIA leaf ClassName disagreement: '$v' (expected '$expLeafCls')" }
      $v = $null; try { $v = $el.Current.ProcessId; $read += "leaf.pid=$v" } catch { $unavail += 'leaf.pid' }
      if ($null -ne $v -and [uint32]$v -ne [uint32]$appPid) { $conflicts += "UIA leaf ProcessId disagreement: $v (expected $appPid)" }
      $v = $null; try { $v = [int64]$el.Current.NativeWindowHandle; $read += "leaf.nwh=0x$($v.ToString('X'))" } catch { $unavail += 'leaf.nwh' }
      if ($null -ne $v -and $v -ne 0 -and $v -ne [int64]$hwndL) { $conflicts += "UIA leaf NativeWindowHandle round-trip disagreement: 0x$($v.ToString('X')) vs 0x$([int64]$hwndL.ToString('X'))" }
      $cur = $el
      for ($i = 0; $i -lt $expChain.Count; $i++) {
        $parent = $null
        try { $parent = & $getParent $cur } catch { $unavail += "parent[$i].read: $($_.Exception.Message)"; break }
        if ($null -eq $parent) { $unavail += "parent[$i]: missing (short chain at depth $i of $($expChain.Count))"; break }
        $exp = $expChain[$i]
        $v = $null; try { $v = "$($parent.Current.AutomationId)"; $read += "parent[$i].aid='$v'" } catch { $unavail += "parent[$i].aid" }
        if ($null -ne $v -and $null -ne $exp.aid -and $v -ne "$($exp.aid)") { $conflicts += "UIA parent[$i] AutomationId disagreement: '$v' (expected '$($exp.aid)')" }
        $v = $null; try { $v = "$($parent.Current.ClassName)"; $read += "parent[$i].cls='$v'" } catch { $unavail += "parent[$i].cls" }
        if ($null -ne $v -and $null -ne $exp.cls -and $v -ne "$($exp.cls)") { $conflicts += "UIA parent[$i] ClassName disagreement: '$v' (expected '$($exp.cls)')" }
        $v = $null; try { $v = [int64]$parent.Current.NativeWindowHandle; $read += "parent[$i].nwh=0x$($v.ToString('X'))" } catch { $unavail += "parent[$i].nwh" }
        if ($null -ne $v -and $v -ne 0 -and [int64]$exp.nwh -ne 0 -and $v -ne [int64]$exp.nwh) { $conflicts += "UIA parent[$i] hwnd disagreement: 0x$($v.ToString('X')) vs 0x$([int64]$exp.nwh.ToString('X'))" }
        $cur = $parent
      }
    }
    $status = if ($conflicts.Count -gt 0) { 'DISAGREEMENT' } elseif ($unavail.Count -gt 0) { "native-only (partial: $($unavail.Count) field(s) unavailable)" } else { 'corroborated' }
    return [pscustomobject]@{ status = $status; conflicts = $conflicts; unavailable = $unavail; read = $read }
  }
  # NATIVEID-FN-END
  # RAWDUMP-FN-BEGIN
  function Dialog-RawTreeDump { param([System.Windows.Automation.AutomationElement]$root, [int]$maxNodes = 200, [int]$maxDepth = 12, [int]$maxSiblingsPerNode = 100, [int]$maxSibCalls = 2000)
    if ($null -eq $root) { return 'rawtree: root binding failed (null root)' }
    $walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
    $count = 0; $sibCalls = 0; $truncated = $false; $depthCapped = $false; $readErrors = 0; $lines = @()
    $stack = New-Object System.Collections.Stack
    $stack.Push(@($root, 0, '0'))
    while ($stack.Count -gt 0) {
      if ($count -ge $maxNodes -or $sibCalls -ge $maxSibCalls) { $truncated = $true; break }
      $it = $stack.Pop(); $el = $it[0]; $depth = $it[1]; $path = $it[2]
      $ct = ''; $aid = ''; $nm = ''; $cls = ''; $hw = 0; $pidN = 0; $en = '?'; $off = '?'; $rect = '?'; $rtid = ''; $lb = 'none'; $pats = '?'
      try { $ct = $el.Current.ControlType.ProgrammaticName } catch { $ct = 'ERR'; $readErrors++ }
      try { $aid = [WinN]::Esc("$($el.Current.AutomationId)") } catch { $aid = 'ERR' }
      try { $nm = [WinN]::Esc("$($el.Current.Name)") } catch { $nm = 'ERR' }
      try { $cls = [WinN]::Esc("$($el.Current.ClassName)") } catch { $cls = 'ERR' }
      try { $hw = $el.Current.NativeWindowHandle } catch { }
      try { $pidN = $el.Current.ProcessId } catch { }
      try { $en = "$($el.Current.IsEnabled)" } catch { }
      try { $off = "$($el.Current.IsOffscreen)" } catch { }
      try { $br = $el.Current.BoundingRectangle; $rect = "{0},{1} {2}x{3}" -f [int]$br.Left, [int]$br.Top, [int]$br.Width, [int]$br.Height } catch { }
      try { $rtid = (($el.GetRuntimeId()) -join '-') } catch { }
      try { $lbe = $el.Current.LabeledBy; if ($null -ne $lbe) { $lb = "$($lbe.Current.ControlType.ProgrammaticName)/aid='$([WinN]::Esc("$($lbe.Current.AutomationId)"))'/name='$([WinN]::Esc("$($lbe.Current.Name)"))'" } } catch { $lb = 'ERR' }
      try { $sp = @($el.GetSupportedPatterns()); $pats = "value=$($sp -contains [System.Windows.Automation.ValuePattern]::Pattern) invoke=$($sp -contains [System.Windows.Automation.InvokePattern]::Pattern) window=$($sp -contains [System.Windows.Automation.WindowPattern]::Pattern)" } catch { $pats = 'ERR' }
      $nmLen = $nm.Length; if ($nmLen -gt 80) { $nm = $nm.Substring(0, 80) + "..(truncated from $nmLen)" }
      $lines += ("#{0} depth={1} path={2} ct={3} aid='{4}' name='{5}' cls='{6}' hwnd=0x{7:X} pid={8} en={9} off={10} rect={11} rtid={12} labelledby={13} pats[{14}]" -f $count, $depth, $path, $ct, $aid, $nm, $cls, $hw, $pidN, $en, $off, $rect, $rtid, $lb, $pats)
      $count++
      if ($depth -ge $maxDepth) { $depthCapped = $true; $truncated = $true; continue }
      $pushed = 0; $sibTrunc = $false; $childErr = ''
      try {
        $kid = $walker.GetFirstChild($el)
        while ($null -ne $kid) {
          if ($pushed -ge $maxSiblingsPerNode) { $sibTrunc = $true; break }
          if (($count + $stack.Count) -ge $maxNodes) { $sibTrunc = $true; break }
          if ($sibCalls -ge $maxSibCalls) { $sibTrunc = $true; break }
          $stack.Push(@($kid, ($depth + 1), "$path.$pushed")); $pushed++
          $kid = $walker.GetNextSibling($kid); $sibCalls++
        }
      } catch { $readErrors++; $childErr = "$($_.Exception.Message)" }
      if ($sibTrunc) { $truncated = $true; $lines += "#sibling-cap at path=$path pushed=$pushed maxSiblingsPerNode=$maxSiblingsPerNode" }
      if ($childErr) { $lines += "#children-read-error at path=$path : $([WinN]::Esc($childErr))" }
    }
    $unvisited = $stack.Count
    return "rawtree nodes=$count truncated=$truncated depthCapped=$depthCapped readErrors=$readErrors sibCalls=$sibCalls unvisited=$unvisited budgets[nodes=$maxNodes depth=$maxDepth sibPerNode=$maxSiblingsPerNode sibCalls=$maxSibCalls] | " + ($lines -join ' || ')
  }
  # RAWDUMP-FN-END
  function Shot-OwnedDialog { param([string]$state, [IntPtr]$hwnd)
    try {
      if (-not [WinN]::IsWindow($hwnd)) { return "scoped shot '$state' skipped: dialog gone" }
      if (@(FindPickers) -notcontains $hwnd) { return "scoped shot '$state' skipped: hwnd no longer an owned picker" }
      $r = New-Object W+R; [void][W]::GetWindowRect($hwnd, [ref]$r); $w = $r.Rt - $r.L; $h = $r.B - $r.T
      if ($w -le 0 -or $h -le 0) { return "scoped shot '$state' skipped: invalid rect" }
      $script:shot++; $f = "out-images/feat-{0:00}-$state.png" -f $script:shot
      $bmp = New-Object System.Drawing.Bitmap $w, $h; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size); $g.Dispose(); $bmp.Save("$PWD/$f"); $bmp.Dispose()
      return "scoped shot $f ${w}x${h}"
    } catch { return "scoped shot '$state' failed: $($_.Exception.Message)" }
  }
  function Format-AttemptSummary { param($attempt, $attemptErr)
    return (($attempt.Keys | ForEach-Object { $k = $_; "$k=$($attempt[$k])$(if ($attemptErr[$k]) { ' err=' + [WinN]::Esc("$($attemptErr[$k])") })" }) -join ' | ')
  }
  $c = ClickBtn 'Workspace actions' 900; Assert 'card menu opened for picker-accept upload' ($c -eq 'ok') $c
  $mi = MenuItemByName 'עצב כרטיס'; [void](InvokeEl $mi 'design menu entry for picker-accept'); Start-Sleep -Milliseconds 900
  Assert 'design popup reopened for picker-accept upload' (WaitText 'תמונת רקע' 10) ((Texts) -join ' | ')
  $colPre = ReadWorkspaceColor; $colPreOk = ($colPre -match '^#[0-9A-Fa-f]{6}$')
  Assert 'card color readback succeeded and shows the persisted color before accept' ($colPreOk -and $colPre -eq '#BFDBFE') ("read=$colPreOk value='$colPre'")
  $preAcc = @(FindPickers)
  if ($preAcc.Count -gt 0) { Assert 'no picker already open before the accept click' $false (AppWindowDump); Close-OwnedPickers 'pre-existing picker before accept click'; Shot 'picker-failure'; throw 'a picker dialog was already open before the accept click' }
  $upBtnAcc = Btn 'Upload card image'; Assert 'upload image button present for the accept flow' ($null -ne $upBtnAcc) ''
  $invokedAcc = @(InvokeEl $upBtnAcc 'upload image button (accept flow)')[-1]
  if (-not $invokedAcc) { Close-OwnedPickers 'upload button invocation failed'; Shot 'picker-failure'; throw 'upload image button invocation failed (accept flow)' }
  $dlgAcc = [IntPtr]::Zero; $openedAcc = $false; $multiAcc = $false
  for ($t = 0; $t -lt 20 -and -not $openedAcc -and -not $multiAcc; $t++) { Start-Sleep -Milliseconds 200; $hitsAcc = @(FindPickers); if ($hitsAcc.Count -gt 1) { $multiAcc = $true } elseif ($hitsAcc.Count -eq 1) { $dlgAcc = $hitsAcc[0]; $openedAcc = $true } }
  Assert 'exactly one native picker opened for the accept flow' ($openedAcc -and -not $multiAcc) (AppWindowDump)
  if ($multiAcc) { Close-OwnedPickers 'multiple pickers after one upload click'; Shot 'picker-failure'; throw 'more than one owned picker after a single upload click' }
  if (-not $openedAcc) { Close-OwnedPickers 'picker open detection timed out'; Shot 'picker-failure'; throw 'picker open detection failed (accept flow)' }
  # Drive the dialog with VERIFIED identity only. Observed topology (run 43525189834): on this runner UIA surfaces
  # the comdlg32 filename chain (ComboBoxEx32 1148 > ComboBox 1148 > Edit 1148) and the Open button (ctrlId 1) as
  # ControlType.Pane with NO Value/Invoke patterns. That is THESE observed controls only, not a global claim - the
  # dialog's SearchEditBox and the four UIProperty column values surface as ControlType.Edit WITH patterns; they are
  # a different surface this drive must never touch. So identity and input use an explicit NATIVE-HWND path:
  # enumerate ALL child windows of the verified owned dialog (all-matches or truncation FAIL, never first-match),
  # resolve exactly one filename Edit-leaf via direct parent links dialog > ComboBoxEx32(ctrlId 1148) >
  # ComboBox(ctrlId 1148) > Edit(ctrlId 1148) with ALL chain members same PID + visible + enabled (the invisible
  # address-band chain ctrlId 41477 is excluded; every OTHER visible Edit-class window - any ctrlId, including a
  # competing malformed 1148 - is a conflict), and exactly one DIRECT root child Button ctrlId 1 (id1Total must be
  # exactly 1 BEFORE its native title 'Open'/'פתיחה' corroborates; never ID 2 Cancel or 1136 filter). The owned
  # dialog root must be UNIQUE (exactly one eligible picker, not mere membership) and freshly alive/visible/
  # enabled/same-PID and exactly class #32770. Handles are matched dynamically and the ENTIRE chain identity (edit+combo+comboex+Open
  # handles plus the unique root) is revalidated immediately before WM_SETTEXT, again before the readback, and
  # again before the click. Input: bounded SendMessageTimeoutW WM_SETTEXT (transport AND LRESULT==1), bounded
  # WM_GETTEXTLENGTH+WM_GETTEXT readback on the SAME hwnd (transport distinct from valid empty; exact-case Unicode
  # value with declared length AND copied count AND value length all equal to the probe length - empty, truncated,
  # or mismatched reads withhold the click), foreground-window verification at the last moment after the final
  # revalidation, then exactly ONE BM_CLICK - never WM_COMMAND/IDOK, no code-behind/VM/store injection, and NO
  # retry on timeout or unknown result. After ANY click attempt, even with unknown transport, the COMPLETE
  # acceptance gate runs unconditionally and throws before any downstream save when incomplete: dialog gone, no
  # queued picker (3s bounded poll), store unchanged until the explicit Save (strict raw before/after compare),
  # probe; transport state is recorded separately in the claim. Every ambiguity, truncation, or exception is
  # fail-closed: withhold, log, clean up.
  $driveNote = ''; $rawDump = 'rawtree: not captured'; $nativeDump = 'native: not captured'; $totalsNote = 'totals: not read'
  $storeBeforeAccept = ''; $rv1 = 'not-run'; $setOk = $false; $rvMid = 'not-run'; $readbackOk = $false; $rv2 = 'not-run'; $fgOk = $false; $clickAttempted = $false; $clickTransportOk = $false
  $attempt = [ordered]@{ 'native-rows' = 'not-attempted'; 'native-chain-1148' = 'not-attempted'; 'open-button-ctrl1' = 'not-attempted' }
  $attemptErr = [ordered]@{ 'native-rows' = ''; 'native-chain-1148' = ''; 'open-button-ctrl1' = '' }
  $titleReader = {
    param($h)
    [string]$tv = $null; [long]$td = -1; [long]$tc = -1
    try {
      $tok = [DlgDrive]::TryGetText([IntPtr]$h, [ref]$tv, [ref]$td, [ref]$tc)
      [pscustomobject]@{ ok = [bool]$tok; value = $tv; declared = $td; copied = $tc; err = '' }
    } catch {
      # partial evidence preserved (value/declared/copied keep whatever the failed read left); the exception
      # message is sanitized (control/bidi marks) and capped - diagnostics only, no secret data.
      $em = "$($_.Exception.Message)" -replace '[\x00-\x1F\u202A-\u202E\u2066-\u2069]', '.'
      if ($em.Length -gt 120) { $em = $em.Substring(0, 120) + '..(truncated)' }
      [pscustomobject]@{ ok = $false; value = $tv; declared = $td; copied = $tc; err = $em }
    }
  }
  try {
    $dlgAlive = [WinN]::IsWindow($dlgAcc)
    $rootClassSeen = ''; $rootHitsSeen = -1
    $rootCheck = {
      if (-not [WinN]::IsWindow($dlgAcc)) { return (Test-RootUnique $false 0 $false $false $false $false '') }
      $hitsR = @(FindPickers); $rootHitsSeen = $hitsR.Count
      $h0 = ($hitsR.Count -ge 1) -and ($hitsR[0].ToInt64() -eq $dlgAcc.ToInt64())
      $rootClassSeen = [WinN]::ClassOf($dlgAcc)
      return (Test-RootUnique $true $hitsR.Count $h0 ([DlgDrive]::VisEn($dlgAcc)) ([DlgDrive]::PidOf($dlgAcc) -eq [uint32]$p.Id) ($rootClassSeen -eq '#32770') $rootClassSeen)
    }
    $rootState = & $rootCheck
    $stillOwned = ($rootState -eq 'ok')
    $dlgEl = $null
    if ($stillOwned) { try { $dlgEl = [System.Windows.Automation.AutomationElement]::FromHandle($dlgAcc) } catch { $driveNote = "fromHandle failed: $($_.Exception.Message)" } }
    Info 'owned picker revalidated before any drive' ("alive=$dlgAlive uniqueRoot='$rootState' rootClass='$rootClassSeen' eligibleHits=$rootHitsSeen ownerChain=fresh-via-FindPickers fromHandle=$(if ($null -ne $dlgEl) { 'ok' } else { 'failed' })")
    if ($null -eq $dlgEl) { throw "owned dialog unavailable for identity resolution (alive=$dlgAlive uniqueRoot=$rootState)" }
    try { $nativeDump = [DlgEnum]::Dump($dlgAcc, 120) } catch { $nativeDump = "native enum error: $($_.Exception.Message)" }
    Info 'owned picker dialog native child windows (bounded, before UIA walk)' $nativeDump
    try { $rawDump = Dialog-RawTreeDump $dlgEl 200 12 100 2000 } catch { $rawDump = "rawtree error: $($_.Exception.Message)" }
    Info 'owned picker dialog UIA raw tree (bounded, dialog-only)' $rawDump
    $nativeTrunc = $true; $nativeRows = @(); $editHwndL = [long]0; $openHwndL = [long]0; $openTitle = ''; $openVariant = ''
    $idConflicts = @()
    try {
      $rawRows = "$([DlgDrive]::Rows($dlgAcc, 400))"
      $seg = $rawRows -split ' ;; '
      $nativeTrunc = ($seg[0] -match 'truncated=True')
      $nativeRows = @($seg | Select-Object -Skip 1 | Where-Object { "$_" -ne '' } | ForEach-Object { $f = $_ -split '\|'; [pscustomobject]@{ hwnd = [long]$f[0]; parent = [long]$f[1]; ctrlId = [int]$f[2]; cls = $f[3]; pidN = [uint32]$f[4]; vis = ($f[5] -eq 'True'); en = ($f[6] -eq 'True') } })
      $attempt['native-rows'] = "count=$($nativeRows.Count) truncated=$nativeTrunc"
      if ($nativeTrunc) { $idConflicts += "native enumeration TRUNCATED at the cap: the all-matches guarantee is lost (fail-closed)" }
      if ($nativeRows.Count -eq 0) { $idConflicts += "native enumeration returned no rows for the verified dialog" }
    } catch { $attemptErr['native-rows'] = "$($_.Exception.Message)"; $idConflicts += "native enumeration raised (fail-closed): $($_.Exception.Message)"; $nativeTrunc = $true }
    if (-not $nativeTrunc -and $nativeRows.Count -gt 0) {
      $editSel = Select-NativeFilenameEdit $nativeRows ([uint32]$p.Id) ($dlgAcc.ToInt64())
      $openSel = Select-NativeOpenButton $nativeRows ([uint32]$p.Id) ($dlgAcc.ToInt64()) $titleReader
      $attempt['native-chain-1148'] = "editLeaves=$($editSel.candidates.Count) editsTotal=$($editSel.editsTotal) otherVisible=[$(($editSel.otherVisible | ForEach-Object { "ctrlId=$($_.ctrlId)" }) -join ',')]"
      $attempt['open-button-ctrl1'] = "titledOpen=$($openSel.candidates.Count) id1Direct=$($openSel.id1Total) id1Titles=[$($openSel.id1Titles -join ', ')] buttonsTotal=$($openSel.buttonsTotal)"
      if ($editSel.candidates.Count -ne 1) { $idConflicts += "native filename Edit-leaf count=$($editSel.candidates.Count) (need exactly 1; the Edit-leaf is counted once even though chain members share ctrlId 1148)" }
      if ($editSel.otherVisibleCount -gt 0) { $idConflicts += "other VISIBLE Edit-class windows present: $($editSel.otherVisibleCount) (any ctrlId - a competing or malformed Edit never matches silently)" }
      if ($openSel.id1Total -ne 1) { $idConflicts += "direct root child Button ctrlId 1 count=$($openSel.id1Total) (need exactly 1 before title corroboration - an ID collision is never discarded by the title filter)" }
      if ($openSel.candidates.Count -ne 1) { $idConflicts += "title-corroborated Open count=$($openSel.candidates.Count) (need exactly 1)" }
      if ($idConflicts.Count -eq 0) {
        $editHwndL = [long]$editSel.candidates[0].edit.hwnd; $comboHwndL = [long]$editSel.candidates[0].combo.hwnd; $comboexHwndL = [long]$editSel.candidates[0].comboex.hwnd
        $openHwndL = [long]$openSel.candidates[0].row.hwnd; $openTitle = $openSel.candidates[0].title; $openVariant = $openSel.candidates[0].variant
        # Optional UIA corroboration (scoped): sticky per-field conflicts via Invoke-UiaCrossCheck (NATIVEID-FN).
        $uiaFromHandle = { param($h) [System.Windows.Automation.AutomationElement]::FromHandle($h) }
        $uiaGetParent = { param($e) [System.Windows.Automation.TreeWalker]::RawViewWalker.GetParent($e) }
        $uiaEdit = Invoke-UiaCrossCheck $editHwndL ([uint32]$p.Id) '1148' 'Edit' @(
          [pscustomobject]@{ aid = '1148'; cls = 'ComboBox'; nwh = $comboHwndL },
          [pscustomobject]@{ aid = '1148'; cls = 'ComboBoxEx32'; nwh = $comboexHwndL },
          [pscustomobject]@{ aid = $null; cls = $null; nwh = $dlgAcc.ToInt64() }
        ) $uiaFromHandle $uiaGetParent
        $attempt['uia-crosscheck-edit'] = ("status=$($uiaEdit.status) read=[$($uiaEdit.read -join ',')]" + $(if ($uiaEdit.unavailable.Count -gt 0) { " unavailable=[$($uiaEdit.unavailable -join ',')]" } else { '' }))
        if ($uiaEdit.conflicts.Count -gt 0) { $idConflicts += $uiaEdit.conflicts }
        $uiaOpen = Invoke-UiaCrossCheck $openHwndL ([uint32]$p.Id) '1' 'Button' @(
          [pscustomobject]@{ aid = $null; cls = $null; nwh = $dlgAcc.ToInt64() }
        ) $uiaFromHandle $uiaGetParent
        $attempt['uia-crosscheck-open'] = ("status=$($uiaOpen.status) read=[$($uiaOpen.read -join ',')]" + $(if ($uiaOpen.unavailable.Count -gt 0) { " unavailable=[$($uiaOpen.unavailable -join ',')]" } else { '' }))
        if ($uiaOpen.conflicts.Count -gt 0) { $idConflicts += $uiaOpen.conflicts }
      }
    }
    try {
      $allEditsN = @($dlgEl.FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Edit)))).Count
      $allCombos = @($dlgEl.FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::ComboBox))))
      $allTexts = @($dlgEl.FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Text))))
      $comboNames = (($allCombos | ForEach-Object { $cn = [WinN]::Esc("$($_.Current.Name)"); if ($cn.Length -gt 40) { $cn.Substring(0, 40) + "..(truncated from $($cn.Length))" } else { $cn } }) -join ',')
      $labelNames = (($allTexts | ForEach-Object { $tn = [WinN]::Esc("$($_.Current.Name)"); if ($tn.Length -gt 40) { $tn.Substring(0, 40) + "..(truncated from $($tn.Length))" } else { $tn } } | Select-Object -First 25) -join ',')
      $totalsNote = "totals: edits=$allEditsN combos=$($allCombos.Count) texts=$($allTexts.Count) comboNames=[$comboNames] labels=[$labelNames]"
    } catch { $totalsNote = "totals read raised (diagnostic-only, drive unaffected): $($_.Exception.Message)" }
    if ($idConflicts.Count -gt 0) {
      Assert 'exactly one unambiguous filename edit identity in the picker' $false ("conflicts=[$($idConflicts -join '; ')] attempts=[$(Format-AttemptSummary $attempt $attemptErr)]")
      $driveNote = "native input WITHHELD: identity not uniquely verified (conflicts=[$($idConflicts -join '; ')] attempts=[$(Format-AttemptSummary $attempt $attemptErr)])"
    } else {
      Assert 'exactly one unambiguous filename edit identity in the picker' $true ("edit=0x$($editHwndL.ToString('X')) combo=0x$($comboHwndL.ToString('X')) comboex=0x$($comboexHwndL.ToString('X')) chain=dialog>ComboBoxEx32(1148)>ComboBox(1148)>Edit(1148) open=0x$($openHwndL.ToString('X')) title='$openTitle' variant='$openVariant' attempts=[$(Format-AttemptSummary $attempt $attemptErr)]")
      $storeBeforeAccept = if (Test-Path $store) { Get-Content $store -Raw -Encoding UTF8 } else { '' }
      $script:rvEvidence = 'not-run'
      $revalidate = {
        $rk = & $rootCheck
        if ($rk -ne 'ok') { $script:rvEvidence = "root-gate=$rk"; return $rk }
        $rr = "$([DlgDrive]::Rows($dlgAcc, 400))"; $rseg = $rr -split ' ;; '
        if ($rseg[0] -match 'truncated=True') { $script:rvEvidence = 'enumeration-truncated'; return 'revalidation enumeration truncated' }
        $rrows = @($rseg | Select-Object -Skip 1 | Where-Object { "$_" -ne '' } | ForEach-Object { $f = $_ -split '\|'; [pscustomobject]@{ hwnd = [long]$f[0]; parent = [long]$f[1]; ctrlId = [int]$f[2]; cls = $f[3]; pidN = [uint32]$f[4]; vis = ($f[5] -eq 'True'); en = ($f[6] -eq 'True') } })
        $reE = Select-NativeFilenameEdit $rrows ([uint32]$p.Id) ($dlgAcc.ToInt64())
        $reO = Select-NativeOpenButton $rrows ([uint32]$p.Id) ($dlgAcc.ToInt64()) $titleReader
        $script:rvEvidence = "openTitles=[$($reO.id1Titles -join ', ')] openId1=$($reO.id1Total) titled=$($reO.candidates.Count) editLeaves=$($reE.candidates.Count) otherVisibleEdits=$($reE.otherVisibleCount)"
        return (Test-NativeIdentityUnchanged $reE $reO $editHwndL $comboHwndL $comboexHwndL $openHwndL)
      }
      $rv1 = & $revalidate
      Assert 'native identity revalidated (full chain + unique fresh root) immediately before WM_SETTEXT' ($rv1 -eq 'ok') ("result=$rv1 evidence=[$script:rvEvidence]")
      $setTransport = $false; $setLr = [long]-1
      if ($rv1 -eq 'ok') { try { $setTransport = [DlgDrive]::TrySetText([IntPtr]$editHwndL, $probeImg, [ref]$setLr) } catch { $driveNote = "WM_SETTEXT raised: $($_.Exception.Message)" } }
      $setOk = ($setTransport -and $setLr -eq 1)
      if ($rv1 -eq 'ok') { Assert 'bounded WM_SETTEXT to the verified edit succeeded (transport AND LRESULT)' $setOk ("transport=$setTransport lresult=$setLr") }
      if ($setOk) { $rvMid = & $revalidate }
      if ($setOk) { Assert 'native identity unchanged after WM_SETTEXT, revalidated immediately before the readback' ($rvMid -eq 'ok') ("result=$rvMid evidence=[$script:rvEvidence]") }
      $rbVal = $null; $rbLen = [long]-1; $rbCopied = [long]-1; $getTransport = $false; $rbCheck = 'not-run'
      if ($rvMid -eq 'ok') { try { $getTransport = [DlgDrive]::TryGetText([IntPtr]$editHwndL, [ref]$rbVal, [ref]$rbLen, [ref]$rbCopied) } catch { $driveNote = "WM_GETTEXT raised: $($_.Exception.Message)" } }
      if ($rvMid -eq 'ok') { $rbCheck = Test-NativeReadback $getTransport $rbVal $rbLen $rbCopied $probeImg; $readbackOk = ($rbCheck -eq 'ok') }
      if ($rvMid -eq 'ok') { Assert 'picker filename readback succeeded and equals the probe path (declared length + copied count + value length, exact-case, no clip)' $readbackOk ("check=$rbCheck transport=$getTransport declaredLen=$rbLen copied=$rbCopied probeLen=$($probeImg.Length)") }
      if ($readbackOk) { $rv2 = & $revalidate }
      if ($readbackOk) { Assert 'native identity unchanged through the readback, revalidated immediately before the single Open click' ($rv2 -eq 'ok') ("result=$rv2 evidence=[$script:rvEvidence]") }
      $fgHwnd = [IntPtr]::Zero
      if ($rv2 -eq 'ok') { try { $fgHwnd = [DlgDrive]::Foreground(); $fgOk = ($fgHwnd.ToInt64() -eq $dlgAcc.ToInt64()) } catch { $driveNote = "foreground check raised: $($_.Exception.Message)" } }
      if ($rv2 -eq 'ok') { Assert 'picker dialog is the foreground window at the last moment before the Open click' $fgOk ("foreground=0x$($fgHwnd.ToInt64().ToString('X')) dialog=0x$($dlgAcc.ToInt64().ToString('X'))") }
      if ($readbackOk -and $rv2 -eq 'ok' -and $fgOk) {
        $clickAttempted = $true
        $clickLr = [long]-1
        try { $clickTransportOk = [DlgDrive]::TryClick([IntPtr]$openHwndL, [ref]$clickLr) } catch { $clickTransportOk = $false; $driveNote = "BM_CLICK raised: $($_.Exception.Message)" }
        if ([string]::IsNullOrEmpty($driveNote)) { $driveNote = "verified native chain edit=0x$($editHwndL.ToString('X')) + bounded WM_SETTEXT/GETTEXT readback + last-moment foreground + ONE BM_CLICK attempted (transport=$clickTransportOk lresult=$clickLr) on direct-child Button ctrlId 1 - unknown transport is never retried" }
      } elseif ($rv1 -ne 'ok') {
        $driveNote = "native input WITHHELD: pre-input revalidation failed: $rv1 evidence=[$script:rvEvidence]"
      } elseif (-not $setOk) {
        if ([string]::IsNullOrEmpty($driveNote)) { $driveNote = "native input WITHHELD: WM_SETTEXT failed (transport=$setTransport lresult=$setLr)" }
      } elseif ($rvMid -ne 'ok') {
        $driveNote = "readback WITHHELD: post-settext revalidation failed: $rvMid evidence=[$script:rvEvidence]"
      } elseif (-not $readbackOk) {
        $driveNote = "Open click WITHHELD: readback failed ($rbCheck transport=$getTransport declaredLen=$rbLen copied=$rbCopied)"
      } elseif ($rv2 -ne 'ok') {
        $driveNote = "Open click WITHHELD: pre-click revalidation failed: $rv2 evidence=[$script:rvEvidence]"
      } else {
        $driveNote = "Open click WITHHELD: dialog not foreground at the last moment (foreground=0x$($fgHwnd.ToInt64().ToString('X')))"
      }
    }
  } catch { $driveNote = "dialog drive exception: $($_.Exception.Message)" }
  $skippedStrats = @($attempt.Keys | Where-Object { $attempt[$_] -eq 'not-attempted' })
  Info 'picker identity strategy attempts (always logged)' ("$(Format-AttemptSummary $attempt $attemptErr) | $totalsNote$(if ($skippedStrats.Count -gt 0) { ' | not-attempted: ' + ($skippedStrats -join ',') + ' (drive aborted before them; fail-closed)' })")
  Info 'native picker accept drive path' $driveNote
  $closedAcc = $false; for ($t = 0; $t -lt 20 -and -not $closedAcc; $t++) { Start-Sleep -Milliseconds 200; $closedAcc = -not [WinN]::IsWindow($dlgAcc) }
  if (-not $closedAcc) {
    $preCleanupShot = Shot-OwnedDialog 'picker-identity-failure' $dlgAcc
    Close-OwnedPickers 'accept attempt did not close the dialog'
    Shot 'picker-failure'
    Assert 'native picker closed after the accept attempt' $false ("driveNote=$driveNote; preCleanup=[$preCleanupShot]; windows: $(AppWindowDump)")
    throw 'native picker did not close after the accept attempt'
  }
  $noDupOk = $false; $storeSameOk = $false
  if ($clickAttempted) {
    # A timed-out/unknown-transport BM_CLICK may still have executed: run ALL acceptance checks unconditionally.
    $dupAcc = [IntPtr]::Zero; for ($t = 0; $t -lt 15 -and $dupAcc -eq [IntPtr]::Zero; $t++) { Start-Sleep -Milliseconds 200; $againAcc = @(FindPickers); if ($againAcc.Count -gt 0) { $dupAcc = $againAcc[0] } }
    $noDupOk = ($dupAcc -eq [IntPtr]::Zero)
    Assert 'no picker remains open or queued behind the accepted one (3s bounded poll)' $noDupOk ("queued=0x$($dupAcc.ToInt64().ToString('X')) windows: $(AppWindowDump)")
    $storeAfterAccept = if (Test-Path $store) { Get-Content $store -Raw -Encoding UTF8 } else { '' }
    $storeSameOk = ($storeAfterAccept -ceq $storeBeforeAccept)
    Assert 'store.json unchanged by the picker accept alone (strict raw before/after compare; persist happens only at the explicit Save)' $storeSameOk ("beforeLen=$($storeBeforeAccept.Length) afterLen=$($storeAfterAccept.Length)")
  }
  $imgEditAcc = NamedEdit 'Card image path'; Assert 'card image path editor present for accept readback' ($null -ne $imgEditAcc) ''
  $accPath = ''; $accReadOk = (Read-EditValue $imgEditAcc ([ref]$accPath))
  Assert 'card image path readback succeeded after the accept (no fail-open empty)' $accReadOk ''
  Assert 'card image path filled by the ACCEPTED native picker (code-behind result, not typed)' ($accReadOk -and $accPath -eq $probeImg) ("edit='$accPath' probe='$probeImg' drive=$driveNote")
  $appPathOk = ($accReadOk -and $accPath -eq $probeImg)
  $gate = Test-NativeAcceptanceGate $clickAttempted $clickTransportOk $rv1 $setOk $rvMid $readbackOk $rv2 $fgOk $closedAcc $noDupOk $storeSameOk $appPathOk
  Assert 'complete native acceptance gate before any downstream save (all pregates + exactly one attempted click + dialog gone + no queued picker + store unchanged + app path readback; transport recorded separately)' $gate.ok ("failed=[$($gate.failed -join ',')] transport=$($gate.transport) drive=$driveNote")
  if (-not $gate.ok) { Close-OwnedPickers 'native acceptance gate incomplete'; Shot 'picker-failure'; throw "native acceptance gate incomplete: $($gate.failed -join ',')" }
  $okPrevAcc = $false; $seenPrevAcc = ''
  for ($i = 0; $i -lt 20 -and -not $okPrevAcc; $i++) {
    $prevAcc = AnyByName 'Card design preview'; if ($prevAcc) { $rAcc = $prevAcc.Current.BoundingRectangle
      if ($rAcc.Width -gt 0 -and $rAcc.Height -gt 0) {
        $bmp1 = New-Object System.Drawing.Bitmap 1, 1; $g1 = [System.Drawing.Graphics]::FromImage($bmp1); $g1.CopyFromScreen([int]($rAcc.Left + $rAcc.Width / 2), [int]($rAcc.Top + $rAcc.Height / 2), 0, 0, $bmp1.Size)
        $px1 = $bmp1.GetPixel(0, 0); $g1.Dispose(); $bmp1.Dispose()
        $seenPrevAcc = "rgb($($px1.R),$($px1.G),$($px1.B))"
        $okPrevAcc = ([math]::Abs($px1.R - 30) -le 25 -and [math]::Abs($px1.G - 60) -le 25 -and [math]::Abs($px1.B - 220) -le 25)
      } }
    if (-not $okPrevAcc) { Start-Sleep -Milliseconds 300 }
  }
  Assert 'preview shows the picker-accepted image before save' $okPrevAcc ("center=$seenPrevAcc expected~rgb(30,60,220)")
  $c = ClickBtn 'Save card design' 1500; Assert 'design saved after picker accept' ($c -eq 'ok') $c
  Assert 'design popup closed after accept-save' (-not (WaitText 'תמונת רקע' 2)) ''
  $oAcc = StoreObj; $wsAcc = @($oAcc.workspaces | Where-Object { $_.id -eq $wsDId })[0]
  Assert 'after accept-save: persisted design is exactly the picker-accepted image + kept color' ($wsAcc.imagePath -eq $probeImg -and $wsAcc.color -eq '#BFDBFE') ("color='$($wsAcc.color)' imagePath='$($wsAcc.imagePath)'")


  # SAVED card face (overview): the card Border is a plain Border with the same converters, NOT the popup's
  # PreviewBorder - this is the measurement the audit flagged as missing. Resolve the card's ListItem from its
  # named button, re-acquire FRESH rects right before the capture, validate (positive, inside the app window
  # and the virtual screen; an invalid rect THROWS before any CopyFromScreen), crop, measure painted-anchored.
  $tw2 = [System.Windows.Automation.TreeWalker]::ControlViewWalker
  $cardBtn2 = $null; $li2 = $null
  for ($t = 0; $t -lt 15 -and $null -eq $li2; $t++) {
    Start-Sleep -Milliseconds 300
    $cardBtn2 = Btn 'E2E ws renamed'
    if ($cardBtn2) { $li2 = $cardBtn2; while ($li2 -and $li2.Current.ControlType -ne $CT::ListItem) { $li2 = $tw2.GetParent($li2) } }
  }
  Assert 'saved card list item resolved from its named button' ($null -ne $li2) ((ListLines) -join ' || ')
  if ($null -eq $li2) { throw 'saved card list item not resolvable; refusing to crop' }
  $cr = $li2.Current.BoundingRectangle; $wr2 = $win.Current.BoundingRectangle
  $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $rectOk = ($cr.Width -gt 40 -and $cr.Height -gt 20 -and $cr.Left -ge $vs.Left -and $cr.Top -ge $vs.Top -and $cr.Right -le $vs.Right -and $cr.Bottom -le $vs.Bottom -and $cr.Left -ge ($wr2.Left - 2) -and $cr.Top -ge ($wr2.Top - 2) -and $cr.Right -le ($wr2.Right + 2) -and $cr.Bottom -le ($wr2.Bottom + 2))
  Assert 'saved card crop rect positive and contained in the app window and screen' $rectOk ("card=L$($cr.Left),T$($cr.Top),R$($cr.Right),B$($cr.Bottom) size=$($cr.Width)x$($cr.Height) win=$($wr2.Left),$($wr2.Top),$($wr2.Right),$($wr2.Bottom) screen=$($vs.Left),$($vs.Top),$($vs.Right),$($vs.Bottom)")
  if (-not $rectOk) { throw "saved card crop rect invalid; refusing CopyFromScreen (card=$($cr.Left),$($cr.Top),$($cr.Right),$($cr.Bottom))" }
  # The old frame-pixel measurement (and its LEGACY readings) was removed: it gated nothing since the Nov 11 frame design was dropped.
  # Kept: one simple check that the SAVED card shows its picture (picture colour present on the card).
  function Get-SavedCardShare($tw, [scriptblock]$isMatch) {
    $b = Btn 'E2E ws renamed'; $li = $b; while ($li -and $li.Current.ControlType -ne $CT::ListItem) { $li = $tw.GetParent($li) }
    if (-not $li) { return -1.0 }
    $r = $li.Current.BoundingRectangle; $w = $win.Current.BoundingRectangle; $v = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $ok = ($r.Width -gt 40 -and $r.Height -gt 20 -and $r.Left -ge $v.Left -and $r.Top -ge $v.Top -and $r.Right -le $v.Right -and $r.Bottom -le $v.Bottom -and $r.Left -ge ($w.Left - 2) -and $r.Top -ge ($w.Top - 2) -and $r.Right -le ($w.Right + 2) -and $r.Bottom -le ($w.Bottom + 2))
    if (-not $ok) { return -1.0 }
    $bm = New-Object System.Drawing.Bitmap ([int]$r.Width), ([int]$r.Height); $g = [System.Drawing.Graphics]::FromImage($bm); $g.CopyFromScreen([int]$r.Left, [int]$r.Top, 0, 0, $bm.Size); $g.Dispose()
    $hit = 0; $tot = 0
    for ($y = 0; $y -lt $bm.Height; $y += 3) { for ($x = 0; $x -lt $bm.Width; $x += 3) { $c = $bm.GetPixel($x, $y); $tot++; if (& $isMatch ([pscustomobject]@{ R = [int]$c.R; G = [int]$c.G; B = [int]$c.B })) { $hit++ } } }
    $bm.Dispose(); if ($tot -eq 0) { return -1.0 }; return ($hit / $tot)
  }
  $isImg2 = { param($px) ([math]::Abs($px.R - 30) -le 25 -and [math]::Abs($px.G - 60) -le 25 -and [math]::Abs($px.B - 220) -le 25) }
  $isCol2 = { param($px) ([math]::Abs($px.R - 191) -le 12 -and [math]::Abs($px.G - 219) -le 12 -and [math]::Abs($px.B - 254) -le 12) }
  $shareImg = -1.0; for ($i = 0; $i -lt 20 -and $shareImg -lt 0.01; $i++) { if ($i -gt 0) { Start-Sleep -Milliseconds 300 }; $shareImg = Get-SavedCardShare $tw2 $isImg2 }
  Assert 'saved card shows its picture (picture colour present on the card)' ($shareImg -ge 0.01) ("share of picture-coloured pixels on the card=$([math]::Round($shareImg, 4)) (needs >= 0.01)")
  Shot 'card-with-picker-image'
  # remove image (הסר תמונה) + explicit NO-IMAGE background on the saved card (image property cleared, not a
  # missing file): the audit gap was that only the missing-path fallback was ever exercised.
  $c = ClickBtn 'Workspace actions' 900; Assert 'card menu opened for remove image' ($c -eq 'ok') $c
  $mi = MenuItemByName 'עצב כרטיס'; [void](InvokeEl $mi 'design menu entry for remove image'); Start-Sleep -Milliseconds 900
  Assert 'design popup reopened for remove image' (WaitText 'תמונת רקע' 10) ((Texts) -join ' | ')
  $imgEditRm = NamedEdit 'Card image path'; Assert 'card image path editor present before remove' ($null -ne $imgEditRm) ''
  $rmPre = ''; $rmPreOk = (Read-EditValue $imgEditRm ([ref]$rmPre))
  Assert 'readback shows the picker-accepted image path before remove' ($rmPreOk -and $rmPre -eq $probeImg) ("read=$rmPreOk value='$rmPre'")
  $rmBtn = Btn 'Remove card image'; Assert 'remove card image button present' ($null -ne $rmBtn) ''
  $rmInvoked = @(InvokeEl $rmBtn 'remove card image')[-1]
  if (-not $rmInvoked) { Shot 'picker-failure'; throw 'remove card image invocation failed' }
  Start-Sleep -Milliseconds 500
  $rmPost = ''; $rmPostOk = (Read-EditValue (NamedEdit 'Card image path') ([ref]$rmPost))
  Assert 'remove image clears the unsaved design path (editor present, read succeeded, value empty)' ($rmPostOk -and $rmPost -eq '') ("read=$rmPostOk value='$rmPost'")
  $okNoImgPrev = $false; $seenNoImg = ''
  for ($i = 0; $i -lt 20 -and -not $okNoImgPrev; $i++) {
    $prevN = AnyByName 'Card design preview'; if ($prevN) { $rN = $prevN.Current.BoundingRectangle
      if ($rN.Width -gt 0 -and $rN.Height -gt 0) {
        $bmp2 = New-Object System.Drawing.Bitmap 1, 1; $g2 = [System.Drawing.Graphics]::FromImage($bmp2); $g2.CopyFromScreen([int]($rN.Left + $rN.Width / 2), [int]($rN.Top + $rN.Height / 2), 0, 0, $bmp2.Size)
        $px2 = $bmp2.GetPixel(0, 0); $g2.Dispose(); $bmp2.Dispose()
        $seenNoImg = "rgb($($px2.R),$($px2.G),$($px2.B))"
        $okNoImgPrev = ([math]::Abs($px2.R - 191) -le 8 -and [math]::Abs($px2.G - 219) -le 8 -and [math]::Abs($px2.B - 254) -le 8)
      } }
    if (-not $okNoImgPrev) { Start-Sleep -Milliseconds 300 }
  }
  Assert 'preview falls back to the color after remove image (before save)' $okNoImgPrev ("center=$seenNoImg expected~rgb(191,219,254)")
  $c = ClickBtn 'Save card design' 1500; Assert 'design saved after remove image' ($c -eq 'ok') $c
  $oRm = StoreObj; $wsRm = @($oRm.workspaces | Where-Object { $_.id -eq $wsDId })[0]
  $hasImgPropRm = ($null -ne $wsRm) -and ($wsRm.PSObject.Properties.Name -contains 'imagePath')
  $imgRm = if ($hasImgPropRm) { "$($wsRm.imagePath)" } else { '' }
  Assert 'after remove-save: persisted image cleared (explicit no-image), color kept' (($imgRm -eq '') -and $wsRm.color -eq '#BFDBFE') ("imagePathProp=$hasImgPropRm imagePath='$imgRm' color='$($wsRm.color)'")
  # no-image background on the SAVED card: one simple check that the card colour shows (re-acquires the card on every poll).
  $shareCol = -1.0; for ($i = 0; $i -lt 20 -and $shareCol -lt 0.01; $i++) { Start-Sleep -Milliseconds 300; $shareCol = Get-SavedCardShare $tw2 $isCol2 }
  Assert 'saved card shows its colour after the image was removed (card colour present on the card)' ($shareCol -ge 0.01) ("share of card-coloured pixels on the card=$([math]::Round($shareCol, 4)) (needs >= 0.01)")
  Shot 'card-no-image-background'
  $c = ClickBtn 'Workspace actions' 900; Assert 'card menu opened for category' ($c -eq 'ok') $c
  $mi = MenuItemByName 'Workspace category menu'; Assert 'card category menu entry found' ($null -ne $mi) ''
  if ($mi) { try { $mi.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand() } catch { [void](InvokeEl $mi 'category menu entry') } }; Start-Sleep -Milliseconds 900
  $mi2 = Btn 'Add category'; if ($null -eq $mi2) { Start-Sleep -Milliseconds 600; $mi2 = Btn 'Add category' }
  Assert 'card category submenu has the pinned plus row' ($null -ne $mi2) ''
  if ($mi2) { [void](InvokeEl $mi2 'plus category entry'); Start-Sleep -Milliseconds 900 }
  Assert 'add-category popup opened (add field only)' (WaitText 'קטגוריה חדשה' 10) ((Texts) -join ' | ')
  $newCat = NamedEdit 'New category name'; Assert 'new category box found' ($null -ne $newCat) ''
  if ($newCat) { SetText $newCat 'E2Ecat' }
  $c = ClickBtn 'Add category' 1200; Assert 'custom category added' ($c -eq 'ok') $c
  Assert 'popup closed right after the add' ($null -eq (Btn 'Close category popup')) ''
  Assert 'new category saved on the card at once' ((StoreJson) -like '*E2Ecat*') (StoreJson)
  Assert 'custom category persisted to the store' ((StoreJson) -like '*E2Ecat*') (StoreJson)
  # The existing-resource picker asserts were removed 2026-11-29 (redesign-bound: environments-first
  # picker approved). The navigation into details stays - later sections need it.
  $c = ClickBtn 'Workspace actions' 900; Assert 'card menu opened for details' ($c -eq 'ok') $c
  $mi = MenuItemByName 'הצג'; [void](InvokeEl $mi 'הצג menu entry'); Start-Sleep -Milliseconds 900
  Assert 'details opened' (DetailsShown) ''
  if ($env:E2E_STOP_BEFORE -eq '11') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 11. user feedback Nov 12: the item-row actions menu clipped off-screen. The LAST row is the worst case (window right edge, least room below).
  $miBtns = @($win.FindAll($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::AutomationIdProperty, 'DetailsItemOpen'))))))
  Assert 'item rows present for the menu placement check' ($miBtns.Count -gt 0) "count=$($miBtns.Count)"
  if ($miBtns.Count -gt 0) { [void](OpenContextEl $miBtns[$miBtns.Count - 1]); Start-Sleep -Milliseconds 900
    Assert 'last-row item menu opened' ($null -ne (MenuItemByName 'מחק')) ''
    MenuInsideWindow 'last-row item menu'
    $mEl = $A::RootElement.FindFirst($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Menu)))
    $wrM = $win.Current.BoundingRectangle
    $hidden = @($mEl.FindAll($TS::Children, (New-Object $PC($A::ControlTypeProperty, $CT::MenuItem))) | Where-Object { $it = $_.Current; $it.IsOffscreen -or $it.BoundingRectangle.Top -lt $wrM.Top -or $it.BoundingRectangle.Bottom -gt $wrM.Bottom -or $it.BoundingRectangle.Left -lt $wrM.Left -or $it.BoundingRectangle.Right -gt $wrM.Right })
    Assert 'every menu entry fully visible inside the window (all actions usable, none scroll-hidden or clipped)' ($hidden.Count -eq 0) ("clipped: " + (@($hidden | ForEach-Object { $_.Current.Name }) -join ', '))
    Shot 'item-actions-menu-bottom-row'
    [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 500 }
  
  if ($env:E2E_STOP_BEFORE -eq '12') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 12. four-group visual proof (Nov 12 feedback: files and programs shown separately, like sites and folders)
  $c = ClickBtn 'Back' 900; Assert 'back to overview for the four-group workspace' ($c -eq 'ok') $c
  OpenCreateScreen
  SetText (NamedEdit 'Workspace name') 'E2E four groups'; $c = ClickBtn 'Create workspace' 900; Assert 'create four-group workspace clicked' ($c -eq 'ok') $c
  $c = OpenNewCard 'E2E four groups'; Assert 'four-group workspace card opened in details' ($c -eq 'ok' -and (DetailsShown)) ("$c | " + ((Texts) -join ' | '))
  EnsureDetailsAddForm
  $targetBox4 = NamedEdit 'Item target'; $itemNameBox4 = NamedEdit 'Item name'
  Assert 'four-group add form boxes found' ($null -ne $targetBox4 -and $null -ne $itemNameBox4) ''
  [void](SetType 'Link'); SetText $targetBox4 'https://four.example/'; SetText $itemNameBox4 'Four link'; $c = ClickBtn 'Add item' 600; Assert 'add four link' ($c -eq 'ok') $c
  [void](SetType 'Folder'); SetText $targetBox4 "$root"; SetText $itemNameBox4 'Four folder'; $c = ClickBtn 'Add item' 600; Assert 'add four folder' ($c -eq 'ok') $c
  [void](SetType 'File'); SetText $targetBox4 "$root\ok.txt"; SetText $itemNameBox4 'Four file'; $c = ClickBtn 'Add item' 600; Assert 'add four file' ($c -eq 'ok') $c
  [void](SetType 'Program'); SetText $targetBox4 'C:\Windows\notepad.exe'; SetText $itemNameBox4 'Four program'; $c = ClickBtn 'Add item' 600; Assert 'add four program' ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 800
  $groups4 = @($win.FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Group))) | ForEach-Object { $_.Current.Name })
  Assert 'four type groups exposed by current UIA identity' ((@(@('Sites','Programs','Files','Folders') | Where-Object { $groups4 -notcontains $_ }).Count -eq 0)) ("groups: $($groups4 -join ', ')")
  Assert 'four rows listed, one per type' ((@(Texts) | Where-Object { $_ -eq 'https://four.example/' -or $_ -like '*ok.txt' -or $_ -like '*notepad.exe' -or $_ -eq "$root" }).Count -ge 4) ((Texts) -join ' | ')
  Shot 'four-groups'
  if ($env:E2E_STOP_BEFORE -eq '13') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 13. saved-item delete (מחיקה): removes exactly one membership by id; canonical full-field snapshots prove the rest untouched
  $snapWs = { param($o, $wsId) $w = @($o.workspaces | Where-Object { $_.id -eq $wsId })[0]; (@($w.items | ForEach-Object { $m = $_; $t = ($o.items.PSObject.Properties.Value | Where-Object { $_.id -eq $m.itemId } | Select-Object -First 1).target; "$($m.id)|$($m.itemId)|$t|$($m.name)|$($m.description)|$($m.launch.openWith)|$($m.launch.browser)" }) | Sort-Object) -join ';' }
  $o = StoreObj
  $okTargets = @($o.items.PSObject.Properties.Value | Where-Object { $_.target -eq "$root\ok.txt" })
  Assert 'shared fixture: exactly one catalog item for ok.txt' (@($okTargets).Count -eq 1) ("count=$(@($okTargets).Count)")
  $okItemId = $okTargets[0].id
  $catBefore = $okTargets[0]; $catSnapBefore = "$($catBefore.id)|$($catBefore.type)|$($catBefore.name)|$($catBefore.target)|$($catBefore.description)"
  $ws1Id = $o.workspaces[0].id; $ws4Id = (@($o.workspaces | Where-Object { $_.name -eq 'E2E four groups' })[0]).id
  $ws1m = @($o.workspaces[0].items | Where-Object { $_.itemId -eq $okItemId })
  $ws4m = @((@($o.workspaces | Where-Object { $_.id -eq $ws4Id })[0]).items | Where-Object { $_.itemId -eq $okItemId })
  Assert 'shared fixture: both workspaces hold a membership of the SAME itemId' ($ws1m.Count -ge 1 -and $ws4m.Count -eq 1) ("ws1=$($ws1m.Count) ws4=$($ws4m.Count) itemId=$okItemId")
  $delId = $ws4m[0].id
  $ws1SnapBefore = & $snapWs $o $ws1Id
  $ws4SnapBefore = & $snapWs $o $ws4Id
  $tw = [System.Windows.Automation.TreeWalker]::ControlViewWalker
  $okTexts = @($win.FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Text))) | Where-Object { try { $_.Current.Name -eq "$root\ok.txt" } catch { $false } })
  Assert 'exactly one ok.txt target text in the four-group view' ($okTexts.Count -eq 1) ("count=$($okTexts.Count)")
  $li = $okTexts[0]; while ($li -and $li.Current.ControlType -ne $CT::ListItem) { $li = $tw.GetParent($li) }
  $rowBtn = $null
  if ($li) { $rb = @($li.FindAll($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::AutomationIdProperty, 'DetailsItemOpen')))))); if ($rb.Count -eq 1) { $rowBtn = $rb[0] } }
  if (-not $rowBtn) {
    $rcy = $okTexts[0].Current.BoundingRectangle.Top + $okTexts[0].Current.BoundingRectangle.Height / 2
    $rb = @($win.FindAll($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::AutomationIdProperty, 'DetailsItemOpen'))))) | Where-Object { $b = $_.Current.BoundingRectangle; $rcy -ge $b.Top -and $rcy -le $b.Bottom })
    Assert 'unique same-row Item actions button by strict Y containment (fallback)' ($rb.Count -eq 1) ("count=$($rb.Count) rowCenterY=$rcy")
    if ($rb.Count -eq 1) { $rowBtn = $rb[0] }
  }
  Assert 'Item actions button resolved inside the ok.txt row' ($null -ne $rowBtn) ''
  [void](OpenContextEl $rowBtn); Start-Sleep -Milliseconds 900
  $delMi = MenuItemByName 'מחק'; Assert 'delete entry present in the ok.txt row menu' ($null -ne $delMi) ''
  [void](InvokeEl $delMi 'delete entry'); Start-Sleep -Milliseconds 600
  Assert 'delete opens an environment confirmation before mutating' ($null -ne (Btn 'Confirm item workspace choice') -and (StoreObj | ConvertTo-Json -Depth 30 -Compress) -ceq ($o | ConvertTo-Json -Depth 30 -Compress)) ''
  # The shared catalog item has different effective names in the two environments (ok.txt / Four file),
  # so only this environment matches the full effective identity. The plain confirmation hides the list.
  Assert 'single-identity delete confirmation names only the intended environment' ((WaitText 'למחוק את האייטם?' 5) -and (WaitText 'E2E four groups' 5) -and -not (WaitText 'מאילו סביבות למחוק?' 1)) ((Texts) -join ' | ')
  Assert 'single-environment delete confirmation is enabled without selecting hidden rows' ((Btn 'Confirm item workspace choice').Current.IsEnabled) ''
  $c = ClickBtn 'Confirm item workspace choice' 900; Assert 'delete confirmed for the intended environment only' ($c -eq 'ok') $c
  $gone = $false; $swD = [Diagnostics.Stopwatch]::StartNew(); while ($swD.Elapsed.TotalSeconds -lt 10) { if (-not (@(Texts) + @(ListLines) | Where-Object { $_ -like '*ok.txt*' })) { $gone = $true; break }; Start-Sleep -Milliseconds 300 }
  Assert 'deleted row gone from the list (bounded local disappear check)' $gone ((Texts) -join ' | ')
  Shot 'saved-item-deleted'
  $o = StoreObj
  $ws1SnapAfter = & $snapWs $o $ws1Id
  Assert 'store: other workspace canonical snapshot identical (ids, itemIds, targets, names, descriptions, launch prefs)' ($ws1SnapAfter -eq $ws1SnapBefore) ("before=$ws1SnapBefore after=$ws1SnapAfter")
  $ws4SnapAfter = & $snapWs $o $ws4Id
  $ws4Expected = (@(($ws4SnapBefore -split ';') | Where-Object { $_ -notlike "$delId|*" }) | Sort-Object) -join ';'
  Assert 'store: four-group workspace = before minus exactly the deleted membership, survivors field-identical' ($ws4SnapAfter -eq $ws4Expected) ("expected=$ws4Expected after=$ws4SnapAfter deleted=$delId")
  $catAfter = $o.items.PSObject.Properties.Value | Where-Object { $_.id -eq $okItemId } | Select-Object -First 1
  $catSnapAfter = "$($catAfter.id)|$($catAfter.type)|$($catAfter.name)|$($catAfter.target)|$($catAfter.description)"
  Assert 'store: shared catalog item survives with identical identity and target' ($null -ne $catAfter -and $catSnapAfter -eq $catSnapBefore) ("before=$catSnapBefore after=$catSnapAfter")
  if ($env:E2E_STOP_BEFORE -eq '14') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 14. create form optional design (spec Nov 12 morning: תמונה/צבע אופציונליים ביצירה): palette click, native picker
  # cancel, remove-image, invalid color/malformed image refused at the boundary with typed values kept, valid
  # color+image persist to the store, the form fully resets after a successful create
  $c = ClickBtn 'Back' 900; Assert 'back to overview for the create-design flow' ($c -eq 'ok') $c
  OpenCreateScreen
  $createImg = "$root\create-card.png"
  $ib = New-Object System.Drawing.Bitmap 40, 40; $ig = [System.Drawing.Graphics]::FromImage($ib); $ig.Clear([System.Drawing.Color]::FromArgb(30, 140, 70)); $ig.Dispose(); $ib.Save($createImg, [System.Drawing.Imaging.ImageFormat]::Png); $ib.Dispose()
  Shot 'create-form-design-controls'
  if ($env:GUIDE_SHOTS) { try { [void][W]::SetCursorPos(500, 420); for ($wi = 0; $wi -lt 4; $wi++) { [W]::mouse_event(0x0800, 0, 0, 4294966936, [UIntPtr]::Zero); Start-Sleep -Milliseconds 150 }; Start-Sleep -Milliseconds 500
    Shot 'create-form-design-controls-scrolled'
    $gsAnc = [System.Windows.Automation.TreeWalker]::ControlViewWalker.GetParent((NamedEdit 'Workspace name')); $gsScr = $null
    while ($null -ne $gsAnc) { try { $gsP = $gsAnc.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern); if ($gsP.Current.VerticallyScrollable) { $gsScr = $gsP; break } } catch { }; $gsAnc = [System.Windows.Automation.TreeWalker]::ControlViewWalker.GetParent($gsAnc) }
    if ($null -eq $gsScr) { Info 'guide create-form scroll viewer not found' '' } else {
      $gsScr.SetScrollPercent(-1, 0); Start-Sleep -Milliseconds 700
      Shot 'create-form-top'
      $gsScr.SetScrollPercent(-1, 100); Start-Sleep -Milliseconds 700
      Shot 'create-form-bottom'
      $gsScr.SetScrollPercent(-1, 0); Start-Sleep -Milliseconds 500 }
  } catch { Info 'guide create-form scroll failed' "$_" } }
  # bounded minimum-window evidence (declared MinWidth=720/MinHeight=400 in MainWindow.xaml): resize to the
  # minimum, one shot of the create form, restore the previous size immediately - no layout research cycle
  $rMin = New-Object W+R; [void][W]::GetWindowRect($p.MainWindowHandle, [ref]$rMin)
  [void][W]::SetWindowPos($p.MainWindowHandle, [IntPtr]::Zero, 0, 0, 720, 400, 0x0002 -bor 0x0010); Start-Sleep -Milliseconds 600
  Shot 'create-form-design-controls-minsize'
  [void][W]::SetWindowPos($p.MainWindowHandle, [IntPtr]::Zero, 0, 0, ($rMin.Rt - $rMin.L), ($rMin.B - $rMin.T), 0x0002 -bor 0x0010); Start-Sleep -Milliseconds 600
  SetText (NamedEdit 'Workspace name') 'E2E designed'
  # The new creation UI deliberately offers palette/native picker only, not raw color/path inputs.
  # Invalid raw values remain covered by CreateFormDesignTests, not simulated as unreachable UI actions.
  $storeBeforePalette = StoreJson
  CreateStepTo 2
  $sw = Btn '#E6CE9A'; Assert 'current create palette gold swatch exists' ($null -ne $sw) ''
  [void](InvokeEl $sw 'create palette gold'); Start-Sleep -Milliseconds 400
  Assert 'palette remains a draft until explicit creation' ((StoreJson) -eq $storeBeforePalette) ''
  # app-close guard: TRUE design-only input (palette color only, NO name) is unsaved and guarded; cancelling
  # the close keeps editing with the design values intact, then the name is restored for the rest of the flow
  CreateStepTo 1
  SetText (NamedEdit 'Workspace name') ''
  $null = $p.CloseMainWindow()
  Assert 'app-close guard shown for design-only create input (color only, no name)' (WaitText 'יש שינויים שלא נשמרו' 10) ((Texts) -join ' | ')
  Shot 'create-design-unsaved-guard'
  $c = ClickBtn 'Back to editing' 600; Assert 'guard cancelled, keep editing' ($c -eq 'ok') $c
  Assert 'cancelled close keeps create screen and empty name' ($null -ne (Btn 'Create next step') -and (ValOf (NamedEdit 'Workspace name')) -eq '') ''
  SetText (NamedEdit 'Workspace name') 'E2E designed'
  Assert 'name restored after the design-only guard cycle' ((ValOf (NamedEdit 'Workspace name')) -eq 'E2E designed') ''
  # native picker CANCEL from an empty path: nothing is set, the other typed values are kept
  CreateStepTo 2
  $preP = @(FindPickers); Assert 'no picker already open before the create-image picker' ($preP.Count -eq 0) (AppWindowDump)
  $upC = Btn 'Upload create image'; Assert 'upload create image button present' ($null -ne $upC) ''
  [void](InvokeEl $upC 'upload create image (empty cancel flow)')
  $openedP = $false; for ($t = 0; $t -lt 20 -and -not $openedP; $t++) { Start-Sleep -Milliseconds 200; if (@(FindPickers).Count -ge 1) { $openedP = $true } }
  Assert 'native picker opened from the create form' $openedP (AppWindowDump)
  Close-OwnedPickers 'create-image picker cancelled from an empty path'
  CreateStepTo 1
  Assert 'cancel preserves create draft and saved store' ((ValOf (NamedEdit 'Workspace name')) -eq 'E2E designed' -and (StoreJson) -eq $storeBeforePalette) ''
  CreateStepTo 2
  # The new create screen has no typed path or remove-image control. Picker cancellation
  # is checked above; existing-image cancellation/removal remains tested in the design popup.
  # native picker ACCEPT through the NEW shared creation handler: the SAME vetted native-drive protocol as the
  # design popup above (unique owned #32770 root + exact ComboBoxEx32>ComboBox>Edit ctrlId-1148 chain + exactly one
  # direct-child Button ctrlId 1 title-corroborated, full-chain revalidation before WM_SETTEXT / readback / click,
  # one bounded BM_CLICK - never WM_COMMAND/IDOK, no store injection, no retry on unknown transport - and the
  # complete acceptance gate). Reuses the vetted helpers (Select-NativeFilenameEdit, Select-NativeOpenButton,
  # Test-RootUnique, Test-NativeIdentityUnchanged, Test-NativeReadback, Test-NativeAcceptanceGate, $titleReader,
  # Close-OwnedPickers, Shot-OwnedDialog, Format-AttemptSummary, Read-EditValue) untouched. Here the code-behind
  # result fills the CREATE form image path; persistence happens only at the explicit Create below.
  $preA = @(FindPickers)
  if ($preA.Count -gt 0) { Assert 'no picker already open before the create-form accept' $false (AppWindowDump); Close-OwnedPickers 'pre-existing picker before create accept click'; Shot 'picker-failure'; throw 'a picker dialog was already open before the create-form accept click' }
  $upC2 = Btn 'Upload create image'; Assert 'upload create image button present for the accept flow' ($null -ne $upC2) ''
  $invA = @(InvokeEl $upC2 'upload create image (accept flow)')[-1]
  if (-not $invA) { Close-OwnedPickers 'create upload button invocation failed'; Shot 'picker-failure'; throw 'create upload button invocation failed (accept flow)' }
  $dlgA = [IntPtr]::Zero; $openedA = $false; $multiA = $false
  for ($t = 0; $t -lt 20 -and -not $openedA -and -not $multiA; $t++) { Start-Sleep -Milliseconds 200; $hitsA = @(FindPickers); if ($hitsA.Count -gt 1) { $multiA = $true } elseif ($hitsA.Count -eq 1) { $dlgA = $hitsA[0]; $openedA = $true } }
  Assert 'exactly one native picker opened for the create-form accept' ($openedA -and -not $multiA) (AppWindowDump)
  if ($multiA) { Close-OwnedPickers 'multiple pickers after one create upload click'; Shot 'picker-failure'; throw 'more than one owned picker after a single create upload click' }
  if (-not $openedA) { Close-OwnedPickers 'create picker open detection timed out'; Shot 'picker-failure'; throw 'picker open detection failed (create accept)' }
  $driveNoteA = ''; $storeBeforeA = ''; $rv1A = 'not-run'; $setOkA = $false; $rvMidA = 'not-run'; $readbackOkA = $false; $rv2A = 'not-run'; $fgOkA = $false; $clickA = $false; $clickTrA = $false
  $attemptA = [ordered]@{ 'native-rows' = 'not-attempted'; 'native-chain-1148' = 'not-attempted'; 'open-button-ctrl1' = 'not-attempted' }
  $attemptErrA = [ordered]@{ 'native-rows' = ''; 'native-chain-1148' = ''; 'open-button-ctrl1' = '' }
  try {
    $rootCheckA = {
      if (-not [WinN]::IsWindow($dlgA)) { return (Test-RootUnique $false 0 $false $false $false $false '') }
      $hitsR = @(FindPickers)
      $h0 = ($hitsR.Count -ge 1) -and ($hitsR[0].ToInt64() -eq $dlgA.ToInt64())
      $rc = [WinN]::ClassOf($dlgA)
      return (Test-RootUnique $true $hitsR.Count $h0 ([DlgDrive]::VisEn($dlgA)) ([DlgDrive]::PidOf($dlgA) -eq [uint32]$p.Id) ($rc -eq '#32770') $rc)
    }
    $rootStateA = & $rootCheckA
    Info 'create-form picker revalidated before any drive' ("uniqueRoot='$rootStateA' class='$([WinN]::ClassOf($dlgA))' ownerChain=fresh-via-FindPickers")
    if ($rootStateA -ne 'ok') { throw "owned dialog unavailable for the create accept (uniqueRoot=$rootStateA)" }
    try { Info 'create picker native child windows (bounded)' ([DlgEnum]::Dump($dlgA, 120)) } catch { Info 'create picker native enum error' "$($_.Exception.Message)" }
    $nativeTruncA = $true; $editHwndA = [long]0; $comboHwndA = [long]0; $comboexHwndA = [long]0; $openHwndA = [long]0; $openTitleA = ''; $openVariantA = ''
    $idConflictsA = @()
    try {
      $rawRowsA = "$([DlgDrive]::Rows($dlgA, 400))"
      $segA = $rawRowsA -split ' ;; '
      $nativeTruncA = ($segA[0] -match 'truncated=True')
      $rowsA = @($segA | Select-Object -Skip 1 | Where-Object { "$_" -ne '' } | ForEach-Object { $f = $_ -split '\|'; [pscustomobject]@{ hwnd = [long]$f[0]; parent = [long]$f[1]; ctrlId = [int]$f[2]; cls = $f[3]; pidN = [uint32]$f[4]; vis = ($f[5] -eq 'True'); en = ($f[6] -eq 'True') } })
      $attemptA['native-rows'] = "count=$($rowsA.Count) truncated=$nativeTruncA"
      if ($nativeTruncA) { $idConflictsA += 'native enumeration TRUNCATED at the cap: the all-matches guarantee is lost (fail-closed)' }
      if ($rowsA.Count -eq 0) { $idConflictsA += 'native enumeration returned no rows for the verified dialog' }
    } catch { $attemptErrA['native-rows'] = "$($_.Exception.Message)"; $idConflictsA += "native enumeration raised (fail-closed): $($_.Exception.Message)"; $nativeTruncA = $true }
    if (-not $nativeTruncA -and $rowsA.Count -gt 0) {
      $editSelA = Select-NativeFilenameEdit $rowsA ([uint32]$p.Id) ($dlgA.ToInt64())
      $openSelA = Select-NativeOpenButton $rowsA ([uint32]$p.Id) ($dlgA.ToInt64()) $titleReader
      $attemptA['native-chain-1148'] = "editLeaves=$($editSelA.candidates.Count) editsTotal=$($editSelA.editsTotal) otherVisible=[$(($editSelA.otherVisible | ForEach-Object { "ctrlId=$($_.ctrlId)" }) -join ',')]"
      $attemptA['open-button-ctrl1'] = "titledOpen=$($openSelA.candidates.Count) id1Direct=$($openSelA.id1Total) id1Titles=[$($openSelA.id1Titles -join ', ')] buttonsTotal=$($openSelA.buttonsTotal)"
      if ($editSelA.candidates.Count -ne 1) { $idConflictsA += "native filename Edit-leaf count=$($editSelA.candidates.Count) (need exactly 1; the Edit-leaf is counted once even though chain members share ctrlId 1148)" }
      if ($editSelA.otherVisibleCount -gt 0) { $idConflictsA += "other VISIBLE Edit-class windows present: $($editSelA.otherVisibleCount) (any ctrlId - a competing or malformed Edit never matches silently)" }
      if ($openSelA.id1Total -ne 1) { $idConflictsA += "direct root child Button ctrlId 1 count=$($openSelA.id1Total) (need exactly 1 before title corroboration - an ID collision is never discarded by the title filter)" }
      if ($openSelA.candidates.Count -ne 1) { $idConflictsA += "title-corroborated Open count=$($openSelA.candidates.Count) (need exactly 1)" }
      if ($idConflictsA.Count -eq 0) {
        $editHwndA = [long]$editSelA.candidates[0].edit.hwnd; $comboHwndA = [long]$editSelA.candidates[0].combo.hwnd; $comboexHwndA = [long]$editSelA.candidates[0].comboex.hwnd
        $openHwndA = [long]$openSelA.candidates[0].row.hwnd; $openTitleA = $openSelA.candidates[0].title; $openVariantA = $openSelA.candidates[0].variant
      }
    }
    if ($idConflictsA.Count -gt 0) {
      Assert 'exactly one unambiguous filename edit identity in the create picker' $false ("conflicts=[$($idConflictsA -join '; ')] attempts=[$(Format-AttemptSummary $attemptA $attemptErrA)]")
      $driveNoteA = "native input WITHHELD: identity not uniquely verified (conflicts=[$($idConflictsA -join '; ')] attempts=[$(Format-AttemptSummary $attemptA $attemptErrA)])"
    } else {
      Assert 'exactly one unambiguous filename edit identity in the create picker' $true ("edit=0x$($editHwndA.ToString('X')) combo=0x$($comboHwndA.ToString('X')) comboex=0x$($comboexHwndA.ToString('X')) chain=dialog>ComboBoxEx32(1148)>ComboBox(1148)>Edit(1148) open=0x$($openHwndA.ToString('X')) title='$openTitleA' variant='$openVariantA' attempts=[$(Format-AttemptSummary $attemptA $attemptErrA)]")
      $storeBeforeA = if (Test-Path $store) { Get-Content $store -Raw -Encoding UTF8 } else { '' }
      $script:rvEvidence = 'not-run'
      $revalidateA = {
        $rk = & $rootCheckA
        if ($rk -ne 'ok') { $script:rvEvidence = "root-gate=$rk"; return $rk }
        $rr = "$([DlgDrive]::Rows($dlgA, 400))"; $rseg = $rr -split ' ;; '
        if ($rseg[0] -match 'truncated=True') { $script:rvEvidence = 'enumeration-truncated'; return 'revalidation enumeration truncated' }
        $rrows = @($rseg | Select-Object -Skip 1 | Where-Object { "$_" -ne '' } | ForEach-Object { $f = $_ -split '\|'; [pscustomobject]@{ hwnd = [long]$f[0]; parent = [long]$f[1]; ctrlId = [int]$f[2]; cls = $f[3]; pidN = [uint32]$f[4]; vis = ($f[5] -eq 'True'); en = ($f[6] -eq 'True') } })
        $reE = Select-NativeFilenameEdit $rrows ([uint32]$p.Id) ($dlgA.ToInt64())
        $reO = Select-NativeOpenButton $rrows ([uint32]$p.Id) ($dlgA.ToInt64()) $titleReader
        $script:rvEvidence = "openTitles=[$($reO.id1Titles -join ', ')] openId1=$($reO.id1Total) titled=$($reO.candidates.Count) editLeaves=$($reE.candidates.Count) otherVisibleEdits=$($reE.otherVisibleCount)"
        return (Test-NativeIdentityUnchanged $reE $reO $editHwndA $comboHwndA $comboexHwndA $openHwndA)
      }
      $rv1A = & $revalidateA
      Assert 'create picker: native identity revalidated (full chain + unique fresh root) immediately before WM_SETTEXT' ($rv1A -eq 'ok') ("result=$rv1A evidence=[$script:rvEvidence]")
      $setTransportA = $false; $setLrA = [long]-1
      if ($rv1A -eq 'ok') { try { $setTransportA = [DlgDrive]::TrySetText([IntPtr]$editHwndA, $createImg, [ref]$setLrA) } catch { $driveNoteA = "WM_SETTEXT raised: $($_.Exception.Message)" } }
      $setOkA = ($setTransportA -and $setLrA -eq 1)
      if ($rv1A -eq 'ok') { Assert 'create picker: bounded WM_SETTEXT to the verified edit succeeded (transport AND LRESULT)' $setOkA ("transport=$setTransportA lresult=$setLrA") }
      if ($setOkA) { $rvMidA = & $revalidateA }
      if ($setOkA) { Assert 'create picker: native identity unchanged after WM_SETTEXT, revalidated immediately before the readback' ($rvMidA -eq 'ok') ("result=$rvMidA evidence=[$script:rvEvidence]") }
      $rbValA = $null; $rbLenA = [long]-1; $rbCopiedA = [long]-1; $getTransportA = $false; $rbCheckA = 'not-run'
      if ($rvMidA -eq 'ok') { try { $getTransportA = [DlgDrive]::TryGetText([IntPtr]$editHwndA, [ref]$rbValA, [ref]$rbLenA, [ref]$rbCopiedA) } catch { $driveNoteA = "WM_GETTEXT raised: $($_.Exception.Message)" } }
      if ($rvMidA -eq 'ok') { $rbCheckA = Test-NativeReadback $getTransportA $rbValA $rbLenA $rbCopiedA $createImg; $readbackOkA = ($rbCheckA -eq 'ok') }
      if ($rvMidA -eq 'ok') { Assert 'create picker: filename readback succeeded and equals the probe path (declared length + copied count + value length, exact-case, no clip)' $readbackOkA ("check=$rbCheckA transport=$getTransportA declaredLen=$rbLenA copied=$rbCopiedA probeLen=$($createImg.Length)") }
      if ($readbackOkA) { $rv2A = & $revalidateA }
      if ($readbackOkA) { Assert 'create picker: native identity unchanged through the readback, revalidated immediately before the single Open click' ($rv2A -eq 'ok') ("result=$rv2A evidence=[$script:rvEvidence]") }
      $fgHwndA = [IntPtr]::Zero
      if ($rv2A -eq 'ok') { try { $fgHwndA = [DlgDrive]::Foreground(); $fgOkA = ($fgHwndA.ToInt64() -eq $dlgA.ToInt64()) } catch { $driveNoteA = "foreground check raised: $($_.Exception.Message)" } }
      if ($rv2A -eq 'ok') { Assert 'create picker is the foreground window at the last moment before the Open click' $fgOkA ("foreground=0x$($fgHwndA.ToInt64().ToString('X')) dialog=0x$($dlgA.ToInt64().ToString('X'))") }
      if ($readbackOkA -and $rv2A -eq 'ok' -and $fgOkA) {
        $clickA = $true; $clickLrA = [long]-1
        try { $clickTrA = [DlgDrive]::TryClick([IntPtr]$openHwndA, [ref]$clickLrA) } catch { $clickTrA = $false; $driveNoteA = "BM_CLICK raised: $($_.Exception.Message)" }
        if ([string]::IsNullOrEmpty($driveNoteA)) { $driveNoteA = "verified native chain edit=0x$($editHwndA.ToString('X')) + bounded WM_SETTEXT/GETTEXT readback + last-moment foreground + ONE BM_CLICK attempted (transport=$clickTrA lresult=$clickLrA) on direct-child Button ctrlId 1 - unknown transport is never retried" }
      } elseif ($rv1A -ne 'ok') {
        $driveNoteA = "native input WITHHELD: pre-input revalidation failed: $rv1A evidence=[$script:rvEvidence]"
      } elseif (-not $setOkA) {
        if ([string]::IsNullOrEmpty($driveNoteA)) { $driveNoteA = "native input WITHHELD: WM_SETTEXT failed (transport=$setTransportA lresult=$setLrA)" }
      } elseif ($rvMidA -ne 'ok') {
        $driveNoteA = "readback WITHHELD: post-settext revalidation failed: $rvMidA evidence=[$script:rvEvidence]"
      } elseif (-not $readbackOkA) {
        $driveNoteA = "Open click WITHHELD: readback failed ($rbCheckA transport=$getTransportA declaredLen=$rbLenA copied=$rbCopiedA)"
      } elseif ($rv2A -ne 'ok') {
        $driveNoteA = "Open click WITHHELD: pre-click revalidation failed: $rv2A evidence=[$script:rvEvidence]"
      } else {
        $driveNoteA = "Open click WITHHELD: dialog not foreground at the last moment (foreground=0x$($fgHwndA.ToInt64().ToString('X')))"
      }
    }
  } catch { $driveNoteA = "create-accept dialog drive exception: $($_.Exception.Message)" }
  Info 'create picker identity strategy attempts (always logged)' (Format-AttemptSummary $attemptA $attemptErrA)
  Info 'create-form native picker accept drive path' $driveNoteA
  $closedA = $false; for ($t = 0; $t -lt 20 -and -not $closedA; $t++) { Start-Sleep -Milliseconds 200; $closedA = -not [WinN]::IsWindow($dlgA) }
  if (-not $closedA) {
    $preCleanupShotA = Shot-OwnedDialog 'picker-identity-failure' $dlgA
    Close-OwnedPickers 'create accept attempt did not close the dialog'
    Shot 'picker-failure'
    Assert 'create native picker closed after the accept attempt' $false ("driveNote=$driveNoteA; preCleanup=[$preCleanupShotA]; windows: $(AppWindowDump)")
    throw 'create native picker did not close after the accept attempt'
  }
  $noDupA = $false; $storeSameA = $false
  if ($clickA) {
    # A timed-out/unknown-transport BM_CLICK may still have executed: run ALL acceptance checks unconditionally.
    $dupA = [IntPtr]::Zero; for ($t = 0; $t -lt 15 -and $dupA -eq [IntPtr]::Zero; $t++) { Start-Sleep -Milliseconds 200; $againA = @(FindPickers); if ($againA.Count -gt 0) { $dupA = $againA[0] } }
    $noDupA = ($dupA -eq [IntPtr]::Zero)
    Assert 'no picker remains open or queued behind the create-accepted one (3s bounded poll)' $noDupA ("queued=0x$($dupA.ToInt64().ToString('X')) windows: $(AppWindowDump)")
    $storeAfterA = if (Test-Path $store) { Get-Content $store -Raw -Encoding UTF8 } else { '' }
    $storeSameA = ($storeAfterA -ceq $storeBeforeA)
    Assert 'store.json unchanged by the create picker accept alone (strict raw before/after compare; persist happens only at the explicit Create)' $storeSameA ("beforeLen=$($storeBeforeA.Length) afterLen=$($storeAfterA.Length)")
  }
  $imgEditA = AnyByName $createImg; Assert 'accepted create image path is displayed' ($null -ne $imgEditA) ''
  $accPathA = ''; $accReadA = $false
  if ($imgEditA) { $accPathA = $imgEditA.Current.Name; $accReadA = $true }
  Assert 'create image path readback succeeded after the accept (no fail-open empty)' $accReadA ''
  Assert 'create image path filled by the ACCEPTED native picker (code-behind result, not typed)' ($accReadA -and $accPathA -eq $createImg) ("edit='$accPathA' probe='$createImg' drive=$driveNoteA")
  $appPathOkA = ($accReadA -and $accPathA -eq $createImg)
  $gateA = Test-NativeAcceptanceGate $clickA $clickTrA $rv1A $setOkA $rvMidA $readbackOkA $rv2A $fgOkA $closedA $noDupA $storeSameA $appPathOkA
  Assert 'complete native acceptance gate before the Create (all pregates + exactly one attempted click + dialog gone + no queued picker + store unchanged + form path readback; transport recorded separately)' $gateA.ok ("failed=[$($gateA.failed -join ',')] transport=$($gateA.transport) drive=$driveNoteA")
  if (-not $gateA.ok) { Close-OwnedPickers 'create native acceptance gate incomplete'; Shot 'picker-failure'; throw "create native acceptance gate incomplete: $($gateA.failed -join ',')" }
  Shot 'create-form-picker-accepted'
  $c = ClickBtn 'Create workspace' 1200; Assert 'create with color and picker-accepted image clicked' ($c -eq 'ok') $c
  Assert 'after creating with a design the app returns to the main screen' (HomeShown) ((Texts) -join ' | ')
  $c = OpenNewCard 'E2E designed'; Assert 'designed workspace card opened in details' ($c -eq 'ok' -and (DetailsShown)) ("$c | " + ((Texts) -join ' | '))
  $o = StoreObj
  $wsD = @($o.workspaces | Where-Object { $_.name -eq 'E2E designed' })[0]
  Assert 'store: create-time color and picker-accepted image persisted on the new workspace' ($null -ne $wsD -and $wsD.color -eq '#E6CE9A' -and $wsD.imagePath -eq $createImg) ("color=$($wsD.color) image=$($wsD.imagePath)")
  $c = ClickBtn 'Back' 900; Assert 'back to overview with the designed card' ($c -eq 'ok') $c
  Shot 'created-with-design-card'
  OpenCreateScreen
  Assert 'create form name and description reset after creation' ($null -ne (NamedEdit 'Workspace name') -and (ValOf (NamedEdit 'Workspace name')) -eq '' -and (ValOf (NamedEdit 'Workspace description')) -eq '') ''
  Assert 'create image path reset after creation' ($null -eq (AnyByName $createImg)) ''
  # no cancel button on the create screen (agreed 2026-11-26): a clean screen is left through the home tab
  Assert 'create screen has no cancel button' ($null -eq (Btn 'ביטול וחזרה') -and $null -eq (Btn 'ביטול')) ''
  $c = ClickBtn 'Home' 600; Assert 'clean create screen returns home' ($c -eq 'ok' -and (HomeShown)) $c
  # items added while creating (agreed 2026-11-26): staged on the create screen, saved with the environment
  OpenCreateScreen
  SetText (NamedEdit 'Workspace name') 'E2E create items'
  CreateStepTo 3
  $ciTarget = NamedEdit 'Item target'; Assert 'create screen has the add-item form' ($null -ne $ciTarget) ''
  [void](SetType 'Link'); SetText $ciTarget 'ftp://example.com/x'; $c = ClickBtn 'Add item' 600; Assert 'add invalid site clicked' ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 400; Assert 'invalid site is refused on the create screen' ((HelpOf 'Item target error') -like '*כתובת אתר חייבת להתחיל*') (HelpOf 'Item target error')
  SetText $ciTarget 'https://example.com/'; $c = ClickBtn 'Add item' 600; Assert 'add site on create screen clicked' ($c -eq 'ok') $c
  Assert 'staged site row shown on the create screen' (WaitText 'example.com' 5) ((Texts) -join ' | ')
  Assert 'staged item is not in the store before creation' ((StoreJson) -notmatch 'E2E create items') ''
  [void](SetType 'File'); SetText $ciTarget "$root\ok.txt"; $c = ClickBtn 'Add item' 600; Assert 'add file on create screen clicked' ($c -eq 'ok') $c
  Assert 'staged file row shown' (WaitText 'ok.txt' 5) ((Texts) -join ' | ')
  $ciOw = NamedCombo 'Item open with'; Assert 'create screen add form has the open-with dropdown' ($null -ne $ciOw) ''
  ShowEl $ciOw; Start-Sleep -Milliseconds 500
  Shot 'create-open-with'
  # create screen picker (user 30.11): the existing-resources picker is available while creating and stages the picked item
  $c = ClickBtn 'Pick from existing resources' 700; Assert 'create screen picker opens' ($c -eq 'ok') $c
  Assert 'create screen picker lists environments' (WaitText 'סביבות' 5) ((Texts) -join ' | ')
  $c = ClickBtn 'Picker tab full list' 600; Assert 'create picker full list opens' ($c -eq 'ok') $c
  Shot 'create-picker-open'
  $c = ClickBtn 'Close resource picker' 600; Assert 'create picker closes' ($c -eq 'ok') $c
  $c = ClickBtn 'Remove create item' 600; Assert 'remove staged item clicked' ($c -eq 'ok') $c
  ShowEl (Btn 'Remove create item')
  Start-Sleep -Milliseconds 600
  Shot 'create-with-items'
  $c = ClickBtn 'Create workspace' 1200; Assert 'create with staged items clicked' ($c -eq 'ok') $c
  $o = StoreObj
  $wsCI = @($o.workspaces | Where-Object { $_.name -eq 'E2E create items' })[0]
  Assert 'store: staged items saved with the new environment' ($null -ne $wsCI -and @($wsCI.items).Count -eq 1) ("items=$(@($wsCI.items).Count)")
  Assert 'home after creating with items' (HomeShown) ((Texts) -join ' | ')
  if ($env:E2E_STOP_BEFORE -eq '31') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 31. תצוגה menu captures (approved 22.11 design): menu rows, active filter chip, list template, restore to cards.
  $c = ClickBtn 'View menu' 1200; Assert 'view menu button clicked' ($c -eq 'ok') $c
  Assert 'view menu shows the four approved rows' ($null -ne (MenuItemByName 'גודל כרטיסים') -and $null -ne (MenuItemByName 'מיון') -and $null -ne (MenuItemByName 'סינון') -and $null -ne (MenuItemByName 'תבנית תצוגה')) ''
  Shot 'view-menu-open'
  $mi = MenuItemByName 'סינון'; Assert 'filter submenu parent present' ($null -ne $mi) ''; try { $mi.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand() } catch { [void](InvokeEl $mi 'filter submenu') }; Start-Sleep -Milliseconds 700
  $cats = MenuItemByName 'לפי קטגוריה'; Assert 'category submenu parent present' ($null -ne $cats) ''; try { $cats.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand() } catch { [void](InvokeEl $cats 'category submenu') }; Start-Sleep -Milliseconds 700
  $catAll = @('כללי','עבודה','לימודים','בית') | Where-Object { $null -ne (MenuItemByName $_) } | Select-Object -First 1
  Assert 'a category filter option is offered' ($null -ne $catAll) ''
  [void](InvokeEl (MenuItemByName $catAll) 'category filter choice'); Start-Sleep -Milliseconds 900
  # Three nested submenu levels can remain open after a checkable filter choice.
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}{ESC}{ESC}'); Start-Sleep -Milliseconds 600
  $filterCount = AnyByName 'Filter count'
  Assert 'filtered counter is visible in the chips bar' ($null -ne $filterCount -and -not $filterCount.Current.IsOffscreen) ''
  # WPF TextBlock overrides its UIA Name and does not expose TextPattern. The visible counter
  # is inspected in view-chips-filter.png; filtering behavior is checked through the active chip.
  Assert 'chosen category appears with a clear-filters action' ((WaitText $catAll 5) -and $null -ne (Btn 'Clear all filters')) ((Texts) -join ' | ')
  Shot 'view-chips-filter'
  $c = ClickBtn 'Clear all filters' 400; Assert 'active filter can be cleared' ($c -eq 'ok') $c
  $filterBar = AnyByName 'Filter bar'
  Assert 'clearing filters hides the filter bar' ($null -eq $filterBar -or $filterBar.Current.IsOffscreen) ''
  $c = ClickBtn 'View menu' 1200; Assert 'view menu reopened for template' ($c -eq 'ok') $c
  $mi = MenuItemByName 'תבנית תצוגה'; Assert 'template submenu parent present' ($null -ne $mi) ''; try { $mi.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand() } catch { [void](InvokeEl $mi 'template submenu') }; Start-Sleep -Milliseconds 700
  $list = MenuItemByName 'רשימה'; [void](InvokeEl $list 'list template choice'); Start-Sleep -Milliseconds 900
  Shot 'view-template-list'
  $c = ClickBtn 'View menu' 1200; Assert 'view menu reopened for restore' ($c -eq 'ok') $c
  $mi = MenuItemByName 'תבנית תצוגה'; try { $mi.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand() } catch { [void](InvokeEl $mi 'template submenu restore') }; Start-Sleep -Milliseconds 700
  $cards = MenuItemByName 'כרטיסים'; [void](InvokeEl $cards 'cards template restore'); Start-Sleep -Milliseconds 900
  if ($env:E2E_STOP_BEFORE -eq '32') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; return }
  # 32. סביבה גלובלית tab captures: the three groups, whitelist add flow, row present, removed again.
  $c = ClickBtn 'Global environment' 1200; Assert 'global environment tab clicked' ($c -eq 'ok') $c
  Assert 'global environment page shows the three groups' ((WaitText 'פריטי הסביבה הגלובלית' 5) -and (WaitText 'רשימה לבנה ללכידה' 2) -and (WaitText 'רשימה שחורה ללכידה' 2)) ((Texts) -join ' | ')
  Shot 'global-env-page'
  $c = ClickBtn 'Add whitelist item' 900; Assert 'whitelist add form opened' ($c -eq 'ok' -and ($null -ne (NamedEdit 'Global entry name'))) $c
  SetText (NamedEdit 'Global entry name') 'E2E whitelist'
  SetText (NamedEdit 'Global entry target') 'https://example.com/wl'
  $c = ClickBtn 'Confirm global add' 900; Assert 'whitelist add confirmed' ($c -eq 'ok') $c
  Assert 'whitelist row shows the new entry' (WaitText 'E2E whitelist' 5) ((Texts) -join ' | ')
  Shot 'global-env-whitelist-row'
  $c = ClickBtn 'Remove global entry' 900; Assert 'whitelist entry removed' ($c -eq 'ok' -and -not (WaitText 'E2E whitelist' 3)) $c
  Shot 'global-env-removed'
  $c = ClickBtn 'Home' 900; Assert 'home tab leaves the global environment screen' ($c -eq 'ok') $c
  # Home tab (approved 2026-11-26/29): the title-bar בית tab replaces the step-back buttons on the main screens.
  Assert 'overview shown after the home tab from the global environment' (HomeShown) ''
  Assert 'home tab sits in the title bar' ($null -ne (Btn 'Home') -and (Btn 'Home').Current.Name -eq 'Home') ''
  Assert 'no back-to-workspaces button remains on the overview' ($null -eq (Btn 'Back to workspaces')) ''
  $c = ClickBtn 'Settings' 900; Assert 'settings opened for the home tab check' ($c -eq 'ok') $c
  Assert 'settings screen shown' (WaitText 'ניהול עדכונים והתנהגות החלון' 5) ((Texts) -join ' | ')
  Assert 'settings has no back-to-workspaces button' ($null -eq (Btn 'Back to workspaces')) ''
  if ($env:GUIDE_SHOTS) {
    try {
      Shot 'settings-top'
      [void][W]::SetCursorPos(500, 420); for ($wi = 0; $wi -lt 4; $wi++) { [W]::mouse_event(0x0800, 0, 0, 4294966936, [UIntPtr]::Zero); Start-Sleep -Milliseconds 150 }; Start-Sleep -Milliseconds 500
      Shot 'settings-scrolled'
      for ($wi = 0; $wi -lt 8; $wi++) { [W]::mouse_event(0x0800, 0, 0, 360, [UIntPtr]::Zero); Start-Sleep -Milliseconds 150 }; Start-Sleep -Milliseconds 500
      $c = ClickBtn 'Choose startup workspace' 1200; Info 'guide: startup workspace picker opened' $c
      Shot 'default-env-picker'
      [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 800
    } catch { Info 'guide extras failed' "$_" }
  }
  # View menu (agreed 2026-11-27): usable on the main screen only
  $viewBtnS = Btn 'View menu'; Assert 'view menu is disabled on the settings screen' ($null -ne $viewBtnS -and -not $viewBtnS.Current.IsEnabled) ''
  Shot 'view-menu-disabled-settings'
  $c = ClickBtn 'Home' 900; Assert 'home tab clicked on settings' ($c -eq 'ok') $c
  Assert 'home tab closes settings' (-not (WaitText 'ניהול עדכונים והתנהגות החלון' 2)) ((Texts) -join ' | ')
  $viewBtnH = Btn 'View menu'; Assert 'view menu is enabled again on the main screen' ($null -ne $viewBtnH -and $viewBtnH.Current.IsEnabled) ''
  Assert 'overview shown after the home tab from settings' (HomeShown) ''
  Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA
}
catch { $il = $_.InvocationInfo; "script error: $_ at line $($il.ScriptLineNumber): $($il.Line.Trim())" | Tee-Object -Append diag/errors.txt; [void]$results.Add([ordered]@{ name = 'script error'; ok = $false; detail = "$_ at line $($il.ScriptLineNumber)" }) }
finally {
  $results | ConvertTo-Json -Depth 4 | Out-File diag/assertions.json
  # crash evidence from the app's CrashLogger (diagnostic): present only when the app died this run
  $crashLog = Join-Path $storeDir 'crash.log'
  if (Test-Path $crashLog) { Copy-Item $crashLog diag/app-crash.log -Force; 'app crash log captured into diag/app-crash.log' | Out-File -Append diag/errors.txt }
  Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  if ($p -and -not $p.HasExited) { $null = $p.CloseMainWindow(); Start-Sleep 3; if (-not $p.HasExited) { $p.Kill() } }
}
if (@($results | Where-Object { $_.ok -eq $false }).Count -gt 0) { 'UI ASSERTIONS FAILED' | Out-File -Append diag/errors.txt; exit 1 }
}
catch { $il = $_.InvocationInfo; "harness setup error: $_ at line $($il.ScriptLineNumber): $($il.Line.Trim())" | Out-File -Append diag/errors.txt; @([ordered]@{ name = 'harness setup error'; ok = $false; detail = "$_ at line $($il.ScriptLineNumber)" }) | ConvertTo-Json -Depth 4 | Out-File diag/assertions.json; exit 1 }
