  if ($env:E2E_STOP_BEFORE -eq '3e') { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA; $script:stopFlow = $true; return }
  # 3e. פופאפ פתח באמצעות: per-instance הגדר כברירת מחדל, then the open uses the chosen program
  $c = ClickBtn 'Item actions' 900; Assert 'item actions menu opened for open-with' ($c -eq 'ok') $c
  $mi = AnyByName 'פתח באמצעות'; Assert 'open-with entry exists' ($null -ne $mi) ''
  [void](InvokeEl $mi 'open-with entry'); Start-Sleep -Milliseconds 800
  $prog = NamedCombo 'Open with program'; Assert 'open-with popup uses shared dropdown' ($null -ne $prog) ''
  Assert 'free program-path entry removed' ($null -eq (NamedEdit 'Program path')) ''
  $prog.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep -Milliseconds 300
  Assert 'shared dropdown offers deferred Other action' ($null -ne (AnyByName 'אחר...')) ''
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}');Start-Sleep -Milliseconds 200
  Assert 'ESC collapses list without dismissing context dialog' ($null -ne (NamedCombo 'Open with program') -and $prog.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Current.ExpandCollapseState -eq [System.Windows.Automation.ExpandCollapseState]::Collapsed) ''
  Shot 'open-with-dropdown'
  $beforeCancel=StoreJson
  $c = ClickBtn 'Close open with' 500;Assert 'cancel closes dropdown editor without saving' ($c -eq 'ok' -and (StoreJson) -eq $beforeCancel) ''
