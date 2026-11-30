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
function OpenCreateScreen() {
  if (Btn 'Create workspace') { return }
  $b = Btn 'New workspace button'
  if (-not $b) { throw 'New workspace button missing from home' }
  $b.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
  $deadline = [Diagnostics.Stopwatch]::StartNew()
  while ($deadline.Elapsed.TotalSeconds -lt 10 -and -not (Btn 'Create workspace')) { Start-Sleep -Milliseconds 100 }
  if (-not (Btn 'Create workspace')) { throw 'Dedicated create screen did not open' }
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
  if ($name -eq 'Item actions') { return @($hostWindow.FindAll($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, 'Edit item')))))) }
  if ($name -eq 'Staged item actions') { return @($hostWindow.FindAll($TS::Descendants, (New-Object $PC($A::NameProperty, 'Added item name')))) }
  return @()
}
function ClickBtn($name, $settle = 900) {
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
