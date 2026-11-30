  if ($env:E2E_STOP_BEFORE -eq '2') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
  # 2. manual adds in the details screen: https link (with instance name), existing file, missing file
  EnsureDetailsAddForm
  $targetBox = NamedEdit 'Item target'; $itemNameBox = NamedEdit 'Item name'; $descBox = NamedEdit 'Item description'
  Assert 'add form boxes found' ($null -ne $targetBox -and $null -ne $itemNameBox -and $null -ne $descBox) ''
  [void](SetType 'Link'); SetText $targetBox 'https://example.com/'; SetText $itemNameBox 'My link'; $c = ClickBtn 'Add item' 600; Assert "add link" ($c -eq 'ok') $c
  Assert 'instance name shown instead of derived name' (WaitText 'My link' 10) ((Texts) -join ' | ')
  Assert 'empty message gone after first add' (-not (WaitText 'עדיין אין אייטמים בסביבה' 2)) ''
  # path rule (user, 29.11): a file needs a full Windows path; the add is refused with a clear message
  [void](SetType 'File'); SetText $targetBox 'relative.txt'; $c = ClickBtn 'Add item' 600; Assert 'add relative file path clicked' ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 400; Assert 'relative file path is refused with the path message' ((HelpOf 'Item target error') -like '*נתיב חייב להיות מלא*') (HelpOf 'Item target error')
  ShowEl ((ActiveAppWindow).FindFirst($TS::Descendants, (New-Object $PC($A::NameProperty, 'Item target error'))))
  Start-Sleep -Milliseconds 600
  Shot 'path-rejected'
  SetText $targetBox ''
  # add-form browse (29.11): file type shows the file-kind box, the path label and an עיון button; a link has no עיון
  [void](SetType 'File'); Start-Sleep -Milliseconds 400
  $browseBtn = (ActiveAppWindow).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, 'Browse')))))
  Assert 'file add form has an עיון button' ($null -ne $browseBtn -and -not $browseBtn.Current.IsOffscreen) ''
  Assert 'file add form labels the field נתיב קובץ' (WaitText 'נתיב קובץ' 5) ((Texts) -join ' | ')
  Assert 'file add form has the file-kind box' ($null -ne (NamedCombo 'Browse file kind')) ''
  try { $targetBox.SetFocus() } catch { }
  try { $browseBtn.GetCurrentPattern([System.Windows.Automation.ScrollItemPattern]::Pattern).ScrollIntoView() } catch { }
  Start-Sleep -Milliseconds 600
  Shot 'add-form-browse-file'
  [void](SetType 'Folder'); Start-Sleep -Milliseconds 300
  Assert 'folder add form labels the field נתיב תיקייה' (WaitText 'נתיב תיקייה' 5) ((Texts) -join ' | ')
  [void](SetType 'Link'); Start-Sleep -Milliseconds 300
  $browseLink = (ActiveAppWindow).FindFirst($TS::Descendants, (New-Object System.Windows.Automation.AndCondition((New-Object $PC($A::ControlTypeProperty, $CT::Button)), (New-Object $PC($A::NameProperty, 'Browse')))))
  Assert 'website add form has no עיון button' ($null -eq $browseLink -or $browseLink.Current.IsOffscreen) ''
  # open-with in the add form (user 29.11): the same option as everywhere else an item is edited
  [void](SetType 'File'); Start-Sleep -Milliseconds 400
  Assert 'file add form has the open-with dropdown' ($null -ne (NamedCombo 'Item open with')) ''
  $owCombo = NamedCombo 'Item open with'
  try { $tc = NamedCombo 'Item type'; $tc.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Collapse() } catch { }
  Start-Sleep -Milliseconds 300
  try { $owCombo.SetFocus() } catch { }
  ShowEl $owCombo
  Start-Sleep -Milliseconds 700
  Shot 'add-form-open-with'
  [void](SetType 'Link'); Start-Sleep -Milliseconds 300
  Assert 'site add form has the open-with dropdown' ($null -ne (NamedCombo 'Item open with')) ''
  [void](SetType 'Program'); Start-Sleep -Milliseconds 300
  Assert 'program add form has no open-with dropdown' ($null -eq (NamedCombo 'Item open with')) ''
  [void](SetType 'File'); SetText $targetBox "$root\ok.txt"; $c = ClickBtn 'Add item' 600; Assert "add existing file" ($c -eq 'ok') $c
  [void](SetType 'File'); SetText $targetBox $missing; $c = ClickBtn 'Add item' 600; Assert "add missing file" ($c -eq 'ok') $c
  Start-Sleep -Milliseconds 600
  Assert 'three rows listed (targets visible)' ((@(Texts) | Where-Object { $_ -eq 'https://example.com/' -or $_ -like '*ok.txt' -or $_ -like '*missing.txt' }).Count -ge 3) ((Texts) -join ' | ')
  $groups = @($win.FindAll($TS::Descendants, (New-Object $PC($A::ControlTypeProperty, $CT::Group))) | ForEach-Object { $_.Current.Name })
  Assert 'sites and files groups exposed by current UIA identity' (($groups -contains 'Sites') -and ($groups -contains 'Files')) ("groups: $($groups -join ', ')")
  Assert 'details category combo still shows כללי after adds' ((ComboValue (NamedCombo 'Workspace category')) -eq 'כללי') (ComboValue (NamedCombo 'Workspace category'))
  Shot 'details-items-added'
  # existing-resource picker (design ledger): two tabs; the full list splits items and marks the ones this environment already has
  $pickRes = ClickBtn 'Pick from existing resources' 600; Assert 'picker opens from the add form' ($pickRes -eq 'ok') $pickRes
  Assert 'picker shows the environments tab' (WaitText 'סביבות' 5) ((Texts) -join ' | ')
  Assert 'picker shows the full list tab' (WaitText 'הרשימה המלאה' 5) ((Texts) -join ' | ')
  $pickRes = ClickBtn 'Picker tab full list' 600; Assert 'full list tab opens' ($pickRes -eq 'ok') $pickRes
  Assert 'full list marks items already in the environment' (WaitText 'נוסף ✓' 5) ((Texts) -join ' | ')
  Shot 'resource-picker-full-list'
  $pickRes = ClickBtn 'Close resource picker' 600; Assert 'picker closes' ($pickRes -eq 'ok') $pickRes
