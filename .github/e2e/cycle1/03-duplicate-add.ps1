  if ($env:E2E_STOP_BEFORE -eq '3') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
  # 3. duplicate add: warn, cancel keeps one instance, confirm adds an independent second instance
  [void](SetType 'Link'); SetText $targetBox 'https://example.com/'; $c = ClickBtn 'Add item' 600; Assert "re-add link clicked" ($c -eq 'ok') $c
  Assert 'duplicate warning shown, nothing added yet' (WaitText 'הכתובת כבר קיימת בסביבה' 10) ((Texts) -join ' | ')
  Shot 'duplicate-warning'
  $c = ClickBtn 'ביטול' 800; Assert 'duplicate cancel clicked' ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 500
  $o = StoreObj; $wsItems = @($o.workspaces[0].items)
  $linkId = ($o.items.PSObject.Properties.Value | Where-Object { $_.target -eq 'https://example.com/' } | Select-Object -First 1).id
  $linkCount = @($wsItems | Where-Object { $_.itemId -eq $linkId }).Count
  Assert 'cancel kept a single instance' ($wsItems.Count -eq 3 -and $linkCount -eq 1) "items=$($wsItems.Count) linkInstances=$linkCount"
  SetText $targetBox 'https://example.com/'; $c = ClickBtn 'Add item' 600; Assert "re-add link clicked again" ($c -eq 'ok') $c
  Assert 'duplicate warning shown again' (WaitText 'הכתובת כבר קיימת בסביבה' 10) ''
  $c = ClickBtn 'הוסף בכל זאת' 800; Assert 'add anyway clicked' ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 500
  $o = StoreObj; $wsItems = @($o.workspaces[0].items); $linkCount = @($wsItems | Where-Object { $_.itemId -eq $linkId }).Count
  Assert 'confirm added a second independent instance' ($wsItems.Count -eq 4 -and $linkCount -eq 2) "items=$($wsItems.Count) linkInstances=$linkCount"
  Shot 'duplicate-added'
  Start-Sleep -Milliseconds 800
  $json = StoreJson
  $inst = @($o.workspaces[0].items | Where-Object { $_.itemId -eq $linkId })
  Assert 'store.json: two separate instances of the link, instance name persisted' ($inst.Count -eq 2 -and $inst[0].id -ne $inst[1].id -and $inst[0].name -eq 'My link') $json
  Assert 'store.json: workspace description and creation date persisted' ($json -match 'first workspace' -and $json -match 'createdAt') $json
