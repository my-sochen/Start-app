  if ($env:E2E_STOP_BEFORE -eq '9') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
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
