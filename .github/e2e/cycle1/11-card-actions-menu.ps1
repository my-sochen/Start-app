  if ($env:E2E_STOP_BEFORE -eq '8') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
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
  Assert 'help menu no longer offers About' ($null -eq (MenuItemByName 'אודות Start-app')) ''
  Shot 'help-menu'
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); Start-Sleep -Milliseconds 500
  Assert 'help menu closed' ($null -eq (MenuItemByName 'מדריך מקוון')) ''
  $c = ClickBtn 'Workspace actions' 900; Assert 'card actions menu opened' ($c -eq 'ok') $c
  $found = @('הצג','שגר','הוסף אייטם','עצב כרטיס','ערוך קטגוריה','מחק סביבה') | Where-Object { $null -ne (MenuItemByName $_) }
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
