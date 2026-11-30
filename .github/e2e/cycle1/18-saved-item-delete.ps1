  # needs: all-earlier
  if ($env:E2E_STOP_BEFORE -eq '13') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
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
  if ($li) { $rb = @($li.FindAll($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, 'Edit item')))))); if ($rb.Count -eq 1) { $rowBtn = $rb[0] } }
  if (-not $rowBtn) {
    $rcy = $okTexts[0].Current.BoundingRectangle.Top + $okTexts[0].Current.BoundingRectangle.Height / 2
    $rb = @($win.FindAll($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, 'Edit item'))))) | Where-Object { $b = $_.Current.BoundingRectangle; $rcy -ge $b.Top -and $rcy -le $b.Bottom })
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
