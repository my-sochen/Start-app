  $root = Join-Path $env:RUNNER_TEMP 'open-flow'; New-Item -ItemType Directory -Force $root | Out-Null
  Set-Content "$root\ok.txt" 'synthetic'
  $missing = "$root\missing.txt"   # deliberately NOT created: preflight must flag it
  $storeDir = Join-Path $env:LOCALAPPDATA 'StartApp'; if (Test-Path $storeDir) { Remove-Item -Recurse -Force $storeDir }
  $store = Join-Path $storeDir 'store.json'
  $exe = Get-ChildItem -Recurse src/StartApp.App/bin/Release -Filter StartApp.App.exe | Select-Object -First 1
  $env:STARTAPP_CRASHLOG = '1' # opt the app into crash.log evidence for this harness run
  $p = Start-Process -FilePath $exe.FullName -PassThru
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.Elapsed.TotalSeconds -lt 60) { $p.Refresh(); if ($p.HasExited -or $p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 500 }
  Start-Sleep -Seconds 2
  Assert 'app window opened with no store' (-not $p.HasExited -and $p.MainWindowHandle -ne 0) ''
  $win = $A::RootElement.FindFirst($TS::Children, (New-Object $PC($A::ProcessIdProperty, $p.Id)))
  Assert 'automation window found' ($null -ne $win) ''
  $script:mainHwnd = $p.MainWindowHandle
  # Prior synthetic owned-window captures can change Windows' cascade position.
  # Move only this known app HWND into the runner screen before pixel probes.
  # Keep size/Z-order/activation and retain every existing crop-containment gate.
  if (-not [W]::SetWindowPos($script:mainHwnd, [IntPtr]::Zero, 0, 0, 0, 0, 0x0015)) { throw 'cannot position the test app inside the runner screen' }
  Start-Sleep -Milliseconds 400
  $positioned = New-Object W+R
  if (-not [W]::GetWindowRect($script:mainHwnd, [ref]$positioned)) { throw 'cannot verify positioned test app rectangle' }
  $screenBounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $insideScreen = $positioned.L -ge $screenBounds.Left -and $positioned.T -ge $screenBounds.Top -and $positioned.Rt -le $screenBounds.Right -and $positioned.B -le $screenBounds.Bottom
  Assert 'test app positioned fully inside runner screen before pixel probes' $insideScreen ("window=$($positioned.L),$($positioned.T),$($positioned.Rt),$($positioned.B) screen=$screenBounds")
  if (-not $insideScreen) { throw 'test app does not fit runner screen' }

  Info 'main window handle captured for owner-aware dialog discovery' ("mainHwnd=0x{0:X}" -f $script:mainHwnd.ToInt64())
