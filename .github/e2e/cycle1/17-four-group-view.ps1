  # needs: all-earlier
  if ($env:E2E_STOP_BEFORE -eq '12') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
  # 12. four-group visual proof (Nov 12 feedback: files and programs shown separately, like sites and folders)
  $c = ClickBtn 'Back' 900; Assert 'back to overview for the four-group workspace' ($c -eq 'ok') $c
  OpenCreateScreen
  SetText (NamedEdit 'Workspace name') 'E2E four groups'; $c = ClickBtn 'Create workspace' 900; Assert 'create four-group workspace clicked' ($c -eq 'ok') $c
  $c = OpenNewCard 'E2E four groups'; Assert 'four-group workspace card opened in details' ($c -eq 'ok' -and (DetailsShown)) ("$c | " + ((Texts) -join ' | '))
  EnsureDetailsAddForm
  $targetBox4 = NamedEdit 'Item target'; $itemNameBox4 = NamedEdit 'Item name'
  Assert 'four-group add form boxes found' ($null -ne $targetBox4 -and $null -ne $itemNameBox4) ''
  [void](SetType 'Link'); SetText $targetBox4 'https://four.example/'; SetText $itemNameBox4 'Four link'; $c = ClickBtn 'Add item' 600; Assert 'add four link' ($c -eq 'ok') $c
  [void](SetType 'Folder'); SetText $targetBox4 "$root"; SetText $itemNameBox4 'Four folder'; $c = ClickBtn 'Add item' 600; Assert 'add four folder' ($c -eq 'ok') $c
  [void](SetType 'File'); SetText $targetBox4 "$root\ok.txt"; SetText $itemNameBox4 'Four file'; $c = ClickBtn 'Add item' 600; Assert 'add four file' ($c -eq 'ok') $c
  [void](SetType 'Program'); SetText $targetBox4 'C:\Windows\notepad.exe'; SetText $itemNameBox4 'Four program'; $c = ClickBtn 'Add item' 600; Assert 'add four program' ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 800
  $groups4 = @($win.FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Group))) | ForEach-Object { $_.Current.Name })
  Assert 'four type groups exposed by current UIA identity' ((@(@('Sites','Programs','Files','Folders') | Where-Object { $groups4 -notcontains $_ }).Count -eq 0)) ("groups: $($groups4 -join ', ')")
  Assert 'four rows listed, one per type' ((@(Texts) | Where-Object { $_ -eq 'https://four.example/' -or $_ -like '*ok.txt' -or $_ -like '*notepad.exe' -or $_ -eq "$root" }).Count -ge 4) ((Texts) -join ' | ')
  Shot 'four-groups'
