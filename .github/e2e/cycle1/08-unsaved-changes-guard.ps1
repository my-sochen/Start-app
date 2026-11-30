  if ($env:E2E_STOP_BEFORE -eq '5') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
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
