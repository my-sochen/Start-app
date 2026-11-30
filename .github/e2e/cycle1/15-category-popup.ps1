  $c = ClickBtn 'Workspace actions' 900; Assert 'card menu opened for category' ($c -eq 'ok') $c
  $mi = MenuItemByName 'ערוך קטגוריה'; [void](InvokeEl $mi 'category menu entry'); Start-Sleep -Milliseconds 900
  Assert 'category popup opened with כללי current' (WaitText 'קטגוריה נוכחית: כללי' 10) ((Texts) -join ' | ')
  $newCat = NamedEdit 'New category name'; Assert 'new category box found' ($null -ne $newCat) ''
  if ($newCat) { SetText $newCat 'E2Ecat' }
  $c = ClickBtn 'Add category' 900; Assert 'custom category added' ($c -eq 'ok') $c
  # 21 built-in rows + the new one overflow the popup's MaxHeight=180; the virtualized list only
  # realizes the visible rows in UIA, so scroll to the end before reading (product XAML unchanged).
  $catList = $win.FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::List)), (New-Object $PC($A::NameProperty, 'Category list')))))
  if ($null -ne $catList) { try { $csp = $catList.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern); if ($null -ne $csp -and $csp.Current.VerticallyScrollable) { $csp.SetScrollPercent(-1, 100); Start-Sleep -Milliseconds 500 } } catch { } }
  Assert 'custom category listed' (WaitText 'E2Ecat' 5) ((Texts) -join ' | ')
  Shot 'category-popup-custom-added'
  $c = ClickBtn 'Close category popup' 900; Assert 'category popup closed' ($c -eq 'ok') $c
  Assert 'custom category persisted to the store' ((StoreJson) -like '*E2Ecat*') (StoreJson)
  # The existing-resource picker asserts were removed 2026-11-29 (redesign-bound: environments-first
  # picker approved). The navigation into details stays - later sections need it.
  $c = ClickBtn 'Workspace actions' 900; Assert 'card menu opened for details' ($c -eq 'ok') $c
  $mi = MenuItemByName 'הצג'; [void](InvokeEl $mi 'הצג menu entry'); Start-Sleep -Milliseconds 900
  Assert 'details opened' (DetailsShown) ''
