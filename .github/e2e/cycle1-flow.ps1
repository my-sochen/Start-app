. "$PSScriptRoot/workspace-colors.ps1"
try {
  # The flow is split into small files under cycle1/ (harness, setup, then one file per behavior area, in order.txt order).
  # They are dot-sourced into this one process so they share the same window, store and variables, exactly like the former single file.
  . "$PSScriptRoot/cycle1/harness.ps1"
try {
  $script:stopFlow = $false
  . "$PSScriptRoot/cycle1/00-setup.ps1"
  $__all = @(Get-Content "$PSScriptRoot/cycle1/order.txt" | Where-Object { $_ })
  # E2E_ONLY="05,07" runs just those areas (matched by file-number prefix) after the shared preparation (the first two files:
  # create the workspace and add the sample items). Default (empty) runs everything.
  if ($env:E2E_ONLY) {
    $__want = @($env:E2E_ONLY -split '[,\s]+' | Where-Object { $_ })
    $__prep = @($__all | Select-Object -First 2)
    # A file can declare "# needs: 07,08" on its first lines: those areas run first (kept in the normal order).
    $__pick = @($__want); $__grew = $true
    while ($__grew) {
      $__grew = $false
      foreach ($__n in @($__all | Where-Object { $f = $_; $__pick | Where-Object { $f.StartsWith($_) } })) {
        foreach ($__line in (Get-Content "$PSScriptRoot/cycle1/$__n" -TotalCount 3)) {
          $__m = [regex]::Match($__line, '^\s*#\s*needs:\s*(.+)$')
          if (-not $__m.Success) { continue }
          if ($__m.Groups[1].Value.Trim() -eq 'all-earlier') { foreach ($__e in @($__all | Where-Object { $_ -lt $__n })) { $__d2 = $__e.Substring(0,2); if ($__pick -notcontains $__d2) { $__pick += $__d2; $__grew = $true } }; continue }
          foreach ($__d in ($__m.Groups[1].Value -split '[,\s]+' | Where-Object { $_ })) { if ($__pick -notcontains $__d) { $__pick += $__d; $__grew = $true } }
        }
      }
    }
    $__all = @($__prep + @($__all | Where-Object { $f = $_; ($__prep -notcontains $f) -and ($__pick | Where-Object { $f.StartsWith($_) }) }))
    Info 'partial run: preparation plus selected areas' ($__all -join ', ')
  }
  foreach ($__seg in $__all) {
    if ($script:stopFlow) { break }   # E2E_STOP_BEFORE: a file asked to end the flow early
    . "$PSScriptRoot/cycle1/$__seg"
  }
  if ($env:E2E_ONLY -and -not $script:stopFlow) { Assert 'FLOW-COMPLETE' $true $env:GITHUB_SHA }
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
