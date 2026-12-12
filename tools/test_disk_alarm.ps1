<#
.SYNOPSIS
    Tests for the disk-space alarm (run_disk_alarm.ps1).

.DESCRIPTION
    1. The level and the alert rule (pure functions).
    2. The saved level: missing, corrupt, round trip.
    3. The script end to end with -FreeGB standing in for the drive: alerts
       once per worsening, stays quiet while unchanged, re-arms after recovery,
       and -DryRun saves nothing.

    No Discord post: the webhook variables are cleared and HOME points at an
    empty folder, so a real alert would log "no Discord webhook configured".

    powershell -NoProfile -ExecutionPolicy Bypass -File tools\test_disk_alarm.ps1
#>
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$script:failures = 0
$script:passes = 0
function Assert-That {
    param([string] $Label, [bool] $Condition, [string] $Detail = '')
    if ($Condition) { Write-Host "[PASS] $Label"; $script:passes++ }
    else { Write-Host "[FAIL] $Label$(if ($Detail) { "`n       $Detail" })"; $script:failures++ }
}

$psExe = (Get-Process -Id $PID).Path
$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ('fo-disk-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $scratch -Force | Out-Null

$envNames = @('FRONT_OFFICE_ROOT', 'FRONT_OFFICE_DISCORD_WEBHOOK', 'DISCORD_WEBHOOK', 'DISCORD_WEBHOOK_URL', 'HOME')
$saved = @{}
foreach ($n in $envNames) { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }

try {
    foreach ($n in 'FRONT_OFFICE_DISCORD_WEBHOOK', 'DISCORD_WEBHOOK', 'DISCORD_WEBHOOK_URL') {
        [Environment]::SetEnvironmentVariable($n, $null)
    }
    $env:HOME = $scratch
    $env:FRONT_OFFICE_ROOT = Join-Path $scratch 'unit'

    . (Join-Path $PSScriptRoot 'run_disk_alarm.ps1')

    # --- 1. Level and alert rule ---------------------------------------------
    $lvl = { param($free) Get-DiskAlarmLevel -FreeGB $free -WarnGB 40 -CriticalGB 15 }
    Assert-That 'level: 85 GB is ok' ((& $lvl 85) -eq 'ok')
    Assert-That 'level: exactly 40 GB is ok' ((& $lvl 40) -eq 'ok')
    Assert-That 'level: 39.9 GB is low' ((& $lvl 39.9) -eq 'low')
    Assert-That 'level: exactly 15 GB is low' ((& $lvl 15) -eq 'low')
    Assert-That 'level: 3.3 GB is critical' ((& $lvl 3.3) -eq 'critical')
    Assert-That 'level: 0 GB is critical' ((& $lvl 0) -eq 'critical')
    Assert-That 'level: unreadable (-1) is unknown' ((& $lvl -1) -eq 'unknown')

    Assert-That 'alert: ok to low' (Test-DiskAlarmShouldAlert -Previous 'ok' -Current 'low')
    Assert-That 'alert: low to critical' (Test-DiskAlarmShouldAlert -Previous 'low' -Current 'critical')
    Assert-That 'alert: ok to critical' (Test-DiskAlarmShouldAlert -Previous 'ok' -Current 'critical')
    Assert-That 'alert: ok to unknown' (Test-DiskAlarmShouldAlert -Previous 'ok' -Current 'unknown')
    Assert-That 'quiet: low stays low' (-not (Test-DiskAlarmShouldAlert -Previous 'low' -Current 'low'))
    Assert-That 'quiet: critical stays critical' (-not (Test-DiskAlarmShouldAlert -Previous 'critical' -Current 'critical'))
    Assert-That 'quiet: critical back to low' (-not (Test-DiskAlarmShouldAlert -Previous 'critical' -Current 'low'))
    Assert-That 'quiet: low back to ok' (-not (Test-DiskAlarmShouldAlert -Previous 'low' -Current 'ok'))
    Assert-That 'quiet: ok stays ok' (-not (Test-DiskAlarmShouldAlert -Previous 'ok' -Current 'ok'))
    Assert-That 'alert: unrecognised last level counts as ok' (Test-DiskAlarmShouldAlert -Previous 'garbage' -Current 'low')

    $msg = Get-DiskAlarmMessage -Level 'critical' -FreeGB 3.3 -DriveLetter 'C' -WarnGB 40 -CriticalGB 15
    Assert-That 'message names the drive, the figure and the level' ($msg -eq 'C: has 3.3 GB free, below the 15 GB critical level') $msg
    $msg = Get-DiskAlarmMessage -Level 'low' -FreeGB 31 -DriveLetter 'C' -WarnGB 40 -CriticalGB 15
    Assert-That 'low message uses the warn level' ($msg -eq 'C: has 31 GB free, below the 40 GB low level') $msg

    # --- 2. Saved level --------------------------------------------------------
    $root = Join-Path $scratch 'state'
    Assert-That 'state: missing file reads as ok' ((Read-DiskAlarmLevel -Root $root) -eq 'ok')
    Save-DiskAlarmLevel -Root $root -Level 'low'
    Assert-That 'state: round trip' ((Read-DiskAlarmLevel -Root $root) -eq 'low')
    Set-Content -LiteralPath (Get-DiskAlarmStatePath -Root $root) -Value 'not a level' -Encoding ascii
    Assert-That 'state: corrupt file reads as ok' ((Read-DiskAlarmLevel -Root $root) -eq 'ok')
    Assert-That 'state: file sits under .disk-alarm in the workspace' ((Get-DiskAlarmStatePath -Root $root) -eq (Join-Path (Join-Path $root '.disk-alarm') 'level.txt'))

    $here = ([System.IO.Path]::GetPathRoot($scratch)).TrimEnd(':', '\', '/')
    if ($here) {
        Assert-That 'free space: the scratch drive reads as a non-negative figure' ((Get-DiskFreeGB -DriveLetter $here) -ge 0)
    }
    Assert-That 'free space: a drive that does not exist reads as -1' ((Get-DiskFreeGB -DriveLetter '0') -eq -1)

    # --- 3. End to end -----------------------------------------------------------
    $e2e = Join-Path $scratch 'e2e'
    $logs = Join-Path $e2e 'logs'
    $env:FRONT_OFFICE_ROOT = $e2e
    $script = Join-Path $PSScriptRoot 'run_disk_alarm.ps1'
    $run = {
        param([double] $free, [switch] $dry)
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script, '-LogDir', $logs, '-Drive', 'C', '-FreeGB', $free)
        if ($dry) { $a += '-DryRun' }
        $out = (& $psExe @a | Out-String)
        [pscustomobject]@{ Exit = $LASTEXITCODE; Out = $out }
    }
    $state = Get-DiskAlarmStatePath -Root $e2e

    $r = & $run 85
    Assert-That 'e2e: plenty of space exits 0, no alert' ($r.Exit -eq 0 -and $r.Out -match 'level=ok' -and $r.Out -match 'alert=False') $r.Out
    Assert-That 'e2e: level saved as ok' ((Get-Content -LiteralPath $state -TotalCount 1) -eq 'ok')

    $r = & $run 31 -dry
    Assert-That 'e2e: dry run prints the alert it would post' ($r.Out -match 'would post Discord failure alert: Front Office Disk Space Low: C: has 31 GB free, below the 40 GB low level') $r.Out
    Assert-That 'e2e: dry run saves nothing' ((Get-Content -LiteralPath $state -TotalCount 1) -eq 'ok')

    $r = & $run 31
    Assert-That 'e2e: first fall below 40 alerts' ($r.Exit -eq 0 -and $r.Out -match 'level=low' -and $r.Out -match 'alert=True') $r.Out
    Assert-That 'e2e: with no webhook the alert is skipped, not fatal' ($r.Out -match 'no Discord webhook configured') $r.Out
    $r = & $run 30
    Assert-That 'e2e: still low is quiet' ($r.Out -match 'level=low' -and $r.Out -match 'alert=False') $r.Out
    $r = & $run 9
    Assert-That 'e2e: fall below 15 alerts again' ($r.Out -match 'level=critical' -and $r.Out -match 'alert=True') $r.Out
    $r = & $run 8
    Assert-That 'e2e: still critical is quiet' ($r.Out -match 'alert=False') $r.Out
    $r = & $run 85
    Assert-That 'e2e: recovery is quiet' ($r.Out -match 'level=ok' -and $r.Out -match 'alert=False') $r.Out
    $r = & $run 3.3
    Assert-That 'e2e: a new fall after recovery alerts' ($r.Out -match 'level=critical' -and $r.Out -match 'alert=True') $r.Out

    $logLines = @(Get-Content -LiteralPath (Join-Path $logs 'disk-alarm.log'))
    Assert-That 'e2e: one log line per run, dry run included' ($logLines.Count -eq 8) "lines: $($logLines.Count)"
    Assert-That 'e2e: no webhook address in the log' (-not (($logLines -join "`n") -match 'discord'))
}
finally {
    foreach ($n in $envNames) { [Environment]::SetEnvironmentVariable($n, $saved[$n]) }
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "disk alarm tests: $script:passes passed, $script:failures failed"
if ($script:failures -gt 0) { exit 1 }
exit 0
