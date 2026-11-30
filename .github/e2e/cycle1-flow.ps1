. "$PSScriptRoot/workspace-colors.ps1"
try {
  # The flow is split into small files under cycle1/ (harness, setup, then one file per behavior area, in order.txt order).
  # They are dot-sourced into this one process so they share the same window, store and variables, exactly like the former single file.
  . "$PSScriptRoot/cycle1/harness.ps1"
try {
  $script:stopFlow = $false
  . "$PSScriptRoot/cycle1/00-setup.ps1"
  foreach ($__seg in (Get-Content "$PSScriptRoot/cycle1/order.txt" | Where-Object { $_ })) {
    if ($script:stopFlow) { break }   # E2E_STOP_BEFORE: a file asked to end the flow early
    . "$PSScriptRoot/cycle1/$__seg"
  }
}
catch { $il = $_.InvocationInfo; "script error: $_ at $(Split-Path -Leaf $il.ScriptName) line $($il.ScriptLineNumber): $($il.Line.Trim())" | Tee-Object -Append diag/errors.txt; [void]$results.Add([ordered]@{ name = 'script error'; ok = $false; detail = "$_ at line $($il.ScriptLineNumber)" }) }
finally {
  $results | ConvertTo-Json -Depth 4 | Out-File diag/assertions.json
  # crash evidence from the app's CrashLogger (diagnostic): present only when the app died this run
  $crashLog = Join-Path $storeDir 'crash.log'
  if (Test-Path $crashLog) { Copy-Item $crashLog diag/app-crash.log -Force; 'app crash log captured into diag/app-crash.log' | Out-File -Append diag/errors.txt }
  Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  if ($p -and -not $p.HasExited) { $null = $p.CloseMainWindow(); Start-Sleep 3; if (-not $p.HasExited) { $p.Kill() } }
}
if (@($results | Where-Object { $_.ok -eq $false }).Count -gt 0) { 'UI ASSERTIONS FAILED' | Out-File -Append diag/errors.txt; exit 1 }
}
catch { $il = $_.InvocationInfo; "harness setup error: $_ at line $($il.ScriptLineNumber): $($il.Line.Trim())" | Out-File -Append diag/errors.txt; @([ordered]@{ name = 'harness setup error'; ok = $false; detail = "$_ at line $($il.ScriptLineNumber)" }) | ConvertTo-Json -Depth 4 | Out-File diag/assertions.json; exit 1 }
