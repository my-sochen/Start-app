  # needs: 07,08
  if ($env:E2E_STOP_BEFORE -eq '6') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
  # 6. Nov17 two-stage open: initial all-selected choice before any checks; cancel sends nothing.
  $card = BtnLike 'E2E ws renamed'; Assert 'workspace card found in overview' ($null -ne $card) ((ListLines) -join ' || ')
  [void](InvokeEl $card 'workspace card'); Start-Sleep -Milliseconds 900
  Assert 'details reopened from card' (DetailsShown) ''
  $npBefore = NotepadCount
  $c = ClickBtn 'שגר' 800; Assert 'open clicked' ($c -eq 'ok') $c
  Assert 'initial item selection is shown before checks' (WaitText 'מה לפתוח בסביבה' 10) ((Texts) -join ' | ')
  Shot 'decision-panel'
  $c = ClickBtn 'Close opening selection' 800; Assert 'selection X cancels before checks' ($c -eq 'ok') $c
  Start-Sleep -Seconds 1
  Assert 'no notepad started after preconfirmation cancel' ((NotepadCount) -eq $npBefore) "before=$npBefore after=$(NotepadCount)"
  $c = ClickBtn 'שגר' 800; Assert 'open clicked again' ($c -eq 'ok') $c
  $c = ClickBtn 'Confirm opening selection' 900; Assert 'selected-only check confirmed' ($c -eq 'ok') $c
  # Existing targets may already be open. Only a confirmed duplicate panel, never an Unknown panel, asks again.
  $dupUntil = [Diagnostics.Stopwatch]::StartNew()
  while ($dupUntil.Elapsed.TotalSeconds -lt 25 -and -not (Btn 'Confirm duplicate choices') -and -not (Btn 'Last opening results')) { Start-Sleep -Milliseconds 200 }
  if (Btn 'Confirm duplicate choices') {
    foreach ($check in @(UiaAll $CT::CheckBox)) { [void](EnsureToggle $check 'explicit duplicate reopen choice' $true) }
    $c = ClickBtn 'Confirm duplicate choices' 900; Assert 'confirmed duplicate choices accepted' ($c -eq 'ok') $c
  }
  $c = ClickBtn 'Last opening results' 1000; Assert 'results explicitly opened' ($c -eq 'ok') $c
  Assert 'report honestly says request sent' (WaitText 'בקשת הפתיחה נשלחה' 30) ((Texts) -join ' | ')
  Assert 'report includes missing target and skip reason' ((WaitText 'missing.txt' 10) -and (WaitText 'לא נמצא בכתובת השמורה' 10)) ((Texts) -join ' | ')
  $npAfter = 0; $sw2 = [Diagnostics.Stopwatch]::StartNew(); while ($sw2.Elapsed.TotalSeconds -lt 20) { $npAfter = NotepadCount; if ($npAfter -gt $npBefore) { break }; Start-Sleep -Milliseconds 500 }
  Assert 'notepad really started for ok.txt' ($npAfter -gt $npBefore) "before=$npBefore after=$npAfter"
  Shot 'after-open-anyway'
  $c = ClickBtn 'Close last opening results' 500; Assert 'results closed explicitly' ($c -eq 'ok') $c
  Assert 'last opened recorded after a real open' ((StoreJson) -match 'lastOpenedAt') (StoreJson)
