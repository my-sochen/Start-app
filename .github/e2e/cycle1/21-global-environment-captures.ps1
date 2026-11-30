  # needs: all-earlier
  if ($env:E2E_STOP_BEFORE -eq '32') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
  # 32. סביבה גלובלית tab captures: the three groups, whitelist add flow, row present, removed again.
  $c = ClickBtn 'Global environment' 1200; Assert 'global environment tab clicked' ($c -eq 'ok') $c
  Assert 'global environment page shows the three groups' ((WaitText 'פריטי הסביבה הגלובלית' 5) -and (WaitText 'רשימה לבנה ללכידה' 2) -and (WaitText 'רשימה שחורה ללכידה' 2)) ((Texts) -join ' | ')
  Shot 'global-env-page'
  $c = ClickBtn 'Add whitelist item' 900; Assert 'whitelist add form opened' ($c -eq 'ok' -and ($null -ne (NamedEdit 'Global entry name'))) $c
  SetText (NamedEdit 'Global entry name') 'E2E whitelist'
  SetText (NamedEdit 'Global entry target') 'https://example.com/wl'
  $c = ClickBtn 'Confirm global add' 900; Assert 'whitelist add confirmed' ($c -eq 'ok') $c
  Assert 'whitelist row shows the new entry' (WaitText 'E2E whitelist' 5) ((Texts) -join ' | ')
  Shot 'global-env-whitelist-row'
  $c = ClickBtn 'Remove global entry' 900; Assert 'whitelist entry removed' ($c -eq 'ok' -and -not (WaitText 'E2E whitelist' 3)) $c
  Shot 'global-env-removed'
  $c = ClickBtn 'Home' 900; Assert 'home tab leaves the global environment screen' ($c -eq 'ok') $c
  # Home tab (approved 2026-11-26/29): the title-bar בית tab replaces the step-back buttons on the main screens.
  Assert 'overview shown after the home tab from the global environment' (HomeShown) ''
  Assert 'home tab sits in the title bar' ($null -ne (Btn 'Home') -and (Btn 'Home').Current.Name -eq 'Home') ''
  Assert 'no back-to-workspaces button remains on the overview' ($null -eq (Btn 'Back to workspaces')) ''
  $c = ClickBtn 'Settings' 900; Assert 'settings opened for the home tab check' ($c -eq 'ok') $c
  Assert 'settings screen shown' (WaitText 'ניהול עדכונים והתנהגות החלון' 5) ((Texts) -join ' | ')
  Assert 'settings has no back-to-workspaces button' ($null -eq (Btn 'Back to workspaces')) ''
  # View menu (agreed 2026-11-27): usable on the main screen only
  $viewBtnS = Btn 'View menu'; Assert 'view menu is disabled on the settings screen' ($null -ne $viewBtnS -and -not $viewBtnS.Current.IsEnabled) ''
  Shot 'view-menu-disabled-settings'
  $c = ClickBtn 'Home' 900; Assert 'home tab clicked on settings' ($c -eq 'ok') $c
  Assert 'home tab closes settings' (-not (WaitText 'ניהול עדכונים והתנהגות החלון' 2)) ((Texts) -join ' | ')
  $viewBtnH = Btn 'View menu'; Assert 'view menu is enabled again on the main screen' ($null -ne $viewBtnH -and $viewBtnH.Current.IsEnabled) ''
  Assert 'overview shown after the home tab from settings' (HomeShown) ''
  Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA
