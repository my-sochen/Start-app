  # needs: all-earlier
  if ($env:E2E_STOP_BEFORE -eq '14') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
  # 14. create form optional design (spec Nov 12 morning: תמונה/צבע אופציונליים ביצירה): palette click, native picker
  # cancel, remove-image, invalid color/malformed image refused at the boundary with typed values kept, valid
  # color+image persist to the store, the form fully resets after a successful create
  $c = ClickBtn 'Back' 900; Assert 'back to overview for the create-design flow' ($c -eq 'ok') $c
  OpenCreateScreen
  $createImg = "$root\create-card.png"
  $ib = New-Object System.Drawing.Bitmap 40, 40; $ig = [System.Drawing.Graphics]::FromImage($ib); $ig.Clear([System.Drawing.Color]::FromArgb(30, 140, 70)); $ig.Dispose(); $ib.Save($createImg, [System.Drawing.Imaging.ImageFormat]::Png); $ib.Dispose()
  Shot 'create-form-design-controls'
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
  $sw = Btn '#E6CE9A'; Assert 'current create palette gold swatch exists' ($null -ne $sw) ''
  [void](InvokeEl $sw 'create palette gold'); Start-Sleep -Milliseconds 400
  Assert 'palette remains a draft until explicit creation' ((StoreJson) -eq $storeBeforePalette) ''
  # app-close guard: TRUE design-only input (palette color only, NO name) is unsaved and guarded; cancelling
  # the close keeps editing with the design values intact, then the name is restored for the rest of the flow
  SetText (NamedEdit 'Workspace name') ''
  $null = $p.CloseMainWindow()
  Assert 'app-close guard shown for design-only create input (color only, no name)' (WaitText 'יש שינויים שלא נשמרו' 10) ((Texts) -join ' | ')
  Shot 'create-design-unsaved-guard'
  $c = ClickBtn 'Back to editing' 600; Assert 'guard cancelled, keep editing' ($c -eq 'ok') $c
  Assert 'cancelled close keeps create screen and empty name' ($null -ne (Btn 'Create workspace') -and (ValOf (NamedEdit 'Workspace name')) -eq '') ''
  SetText (NamedEdit 'Workspace name') 'E2E designed'
  Assert 'name restored after the design-only guard cycle' ((ValOf (NamedEdit 'Workspace name')) -eq 'E2E designed') ''
  # native picker CANCEL from an empty path: nothing is set, the other typed values are kept
  $preP = @(FindPickers); Assert 'no picker already open before the create-image picker' ($preP.Count -eq 0) (AppWindowDump)
  $upC = Btn 'Upload create image'; Assert 'upload create image button present' ($null -ne $upC) ''
  [void](InvokeEl $upC 'upload create image (empty cancel flow)')
  $openedP = $false; for ($t = 0; $t -lt 20 -and -not $openedP; $t++) { Start-Sleep -Milliseconds 200; if (@(FindPickers).Count -ge 1) { $openedP = $true } }
  Assert 'native picker opened from the create form' $openedP (AppWindowDump)
  Close-OwnedPickers 'create-image picker cancelled from an empty path'
  Assert 'cancel preserves create draft and saved store' ((ValOf (NamedEdit 'Workspace name')) -eq 'E2E designed' -and (StoreJson) -eq $storeBeforePalette) ''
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
