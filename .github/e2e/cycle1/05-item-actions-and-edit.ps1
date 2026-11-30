  if ($env:E2E_STOP_BEFORE -eq '3c') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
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
  Assert 'full edit action is offered directly and in the item menu' ($null -ne (Btn 'Edit item') -and $null -ne (MenuItemByName 'ערוך')) ''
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
  $c = ClickBtn 'Edit item' 900; Assert 'direct row edit button clicked' ($c -eq 'ok') $c
  $eName = $null; for ($t=0; $t -lt 40 -and -not $eName; $t++) { $eName = NamedEdit 'Edit item name'; if (-not $eName) { Start-Sleep -Milliseconds 100 } }; Assert 'item edit form opened' ($null -ne $eName) ''
  Assert 'edit form shows the address too' ($null -ne (NamedEdit 'Edit item target')) ''
  SetText $eName 'My link edited'
  $c = ClickBtn 'Save item edit' 900; Assert 'item edit saved' ($c -eq 'ok') $c
  Assert 'edited instance name shown' (WaitText 'My link edited' 10) ((Texts) -join ' | ')
  Assert 'store.json: that instance renamed, target untouched' ((StoreJson) -match 'My link edited' -and (StoreJson) -match 'example\.com') (StoreJson)
