  if ($env:E2E_STOP_BEFORE -eq '7') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
  # 7. empty workspace: created into details, launch disabled, no dialog
  $c = ClickBtn 'Back' 900; Assert 'back to overview clicked' ($c -eq 'ok') $c
  OpenCreateScreen
  SetText (NamedEdit 'Workspace name') 'E2E empty'; $c = ClickBtn 'Create workspace' 900; Assert 'create empty workspace clicked' ($c -eq 'ok') $c
  $c = OpenNewCard 'E2E empty'; Assert 'empty workspace card opens into details' ($c -eq 'ok' -and (DetailsShown)) ("$c | " + ((Texts) -join ' | '))
  Assert 'empty workspace details show the Hebrew empty message' (WaitText 'עדיין אין אייטמים בסביבה' 15) ((Texts) -join ' | ')
  # Empty details keep launch disabled, without opening a launch decision or changing the store.
  $emptyBeforeLaunch = StoreJson
  $emptyLaunch = Btn 'שגר'
  Assert 'empty workspace launch is present and disabled' ($null -ne $emptyLaunch -and -not $emptyLaunch.Current.IsEnabled) ''
  Assert 'empty workspace has no launch-selection dialog' (-not (Btn 'Confirm opening selection')) ''
  Assert 'empty workspace disabled launch leaves the store unchanged' ((StoreJson) -ceq $emptyBeforeLaunch) ''
  Shot 'empty-workspace-launch-disabled'
