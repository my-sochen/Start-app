  if ($env:E2E_STOP_BEFORE -eq '11') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
  # 11. user feedback Nov 12: the item-row actions menu clipped off-screen. The LAST row is the worst case (window right edge, least room below).
  $miBtns = @($win.FindAll($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, 'Edit item'))))))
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
  
