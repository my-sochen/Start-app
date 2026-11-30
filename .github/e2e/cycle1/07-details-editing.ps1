  if ($env:E2E_STOP_BEFORE -eq '4') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
  # 4. details editing: change shows Save; save persists
  $wsNameBox2 = NamedEdit 'Workspace name'
  SetText $wsNameBox2 'E2E ws renamed'
  $saveBtn = $null; for ($i = 0; $i -lt 20; $i++) { $saveBtn = Btn 'Save workspace details'; if ($saveBtn) { break }; Start-Sleep -Milliseconds 250 }
  Assert 'any change shows a Save button' ($null -ne $saveBtn) ''
  [void](InvokeEl $saveBtn 'Save button'); Start-Sleep -Milliseconds 900
  Assert 'saved name persisted to store.json' ((StoreJson) -match 'E2E ws renamed') (StoreJson)
  Shot 'details-after-save'
