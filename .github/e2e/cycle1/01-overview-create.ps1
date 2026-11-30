  # 1. overview: create form + create -> details screen opens (spec: אחרי היצירה נפתחים פרטי סביבה)
  Assert 'overview shown at startup' (HomeShown) ((Texts) -join ' | ')
  OpenCreateScreen
  $wsNameBox = NamedEdit 'Workspace name'; $wsDescBox = NamedEdit 'Workspace description'
  Assert 'create form boxes found' ($null -ne $wsNameBox -and $null -ne $wsDescBox) ''
  SetText $wsNameBox 'E2E ws'; SetText $wsDescBox 'first workspace'
  $c = ClickBtn 'Create workspace'; Assert 'create workspace clicked' ($c -eq 'ok') $c
  Assert 'after create the app returns to the main screen' (HomeShown) ((Texts) -join ' | ')
  Assert 'main screen after create is not the details screen' (-not (DetailsShown)) ''
  Shot 'home-after-create'
  $c = OpenNewCard 'E2E ws'; Assert 'new card opens into details' ($c -eq 'ok' -and (DetailsShown)) ("$c | " + ((Texts) -join ' | '))
  Assert 'creation date persisted' ($null -ne (StoreObj).workspaces[0].createdAt) (StoreJson)
  Assert 'empty state message in Hebrew' (WaitText 'עדיין אין אייטמים בסביבה' 10) ((Texts) -join ' | ')
  Assert 'empty state has an add-item button' ($null -ne (Btn 'הוסף אייטם')) ''
  $catCombo = NamedCombo 'Workspace category'
  Assert 'category defaults to כללי' ($null -ne $catCombo -and (ComboValue $catCombo) -eq 'כללי') ($catCombo ? (ComboValue $catCombo) : 'combo not found')
  $o0 = StoreObj; $ws0 = @($o0.workspaces | Where-Object { $_.name -eq 'E2E ws' })[0]
  Assert 'create uses its displayed default blue and no image' ($null -ne $ws0 -and $ws0.color -eq '#315CC5' -and [string]::IsNullOrEmpty($ws0.imagePath)) ("color='$($ws0.color)' image='$($ws0.imagePath)'")
  Shot 'details-after-create-empty'
