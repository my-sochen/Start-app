  # needs: all-earlier
  if ($env:E2E_STOP_BEFORE -eq '31') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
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
