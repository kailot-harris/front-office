<#
.SYNOPSIS
    Tests for the disk-space alarm (run_disk_alarm.ps1).

.DESCRIPTION
    1. The level and the alert rule (pure functions).
    2. The saved level: missing, corrupt, round trip.
    3. The script end to end with -FreeGB standing in for the drive: alerts
       once per worsening, stays quiet while unchanged, re-arms after recovery,
       and -DryRun saves nothing.
    4. The failure modes: an unwritable log, no webhook or a failed post (level
       not advanced, retried, exit non-zero), a delivered alert followed by
       quiet runs, a state save failure, an unreadable drive mixed with real
       levels, and run_refresh_slot.ps1 failing to load.

    No real Discord post and no network: the webhook variables are cleared and
    HOME points at an empty folder. A "delivered" alert is simulated with the
    script's test hook, FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE: when set, the
    script appends the payload to that file instead of posting. A failed post
    uses http://127.0.0.1:9/, which refuses the connection at once. Everything
    is created under a scratch folder that is removed at the end.

    Runs under Windows PowerShell 5.1 and pwsh on Ubuntu (CI). The one case
    that needs a Windows drive letter is skipped on other systems and says so.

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

$onWindows = [System.IO.Path]::DirectorySeparatorChar -eq '\'

$envNames = @('FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE', 'FRONT_OFFICE_ROOT', 'FRONT_OFFICE_DISCORD_WEBHOOK', 'DISCORD_WEBHOOK', 'DISCORD_WEBHOOK_URL', 'HOME')
$saved = @{}
foreach ($n in $envNames) { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }

try {
    foreach ($n in 'FRONT_OFFICE_DISCORD_WEBHOOK', 'DISCORD_WEBHOOK', 'DISCORD_WEBHOOK_URL', 'FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE') {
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
    Assert-That 'alert: unknown is not in the ordering (never "worse")' (-not (Test-DiskAlarmShouldAlert -Previous 'ok' -Current 'unknown'))
    Assert-That 'alert: critical after an unreadable run still alerts from ok' (Test-DiskAlarmShouldAlert -Previous 'ok' -Current 'critical')
    Assert-That 'unknown: alerts when not yet alerted' (Test-DiskAlarmUnknownShouldAlert -UnknownAlerted $false)
    Assert-That 'unknown: quiet once alerted' (-not (Test-DiskAlarmUnknownShouldAlert -UnknownAlerted $true))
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
    Save-DiskAlarmLevel -Root $root -Level 'critical' -UnknownAlerted
    $st = Read-DiskAlarmState -Root $root
    Assert-That 'state: last readable level and the unknown flag round trip' ($st.Level -eq 'critical' -and $st.UnknownAlerted -and $st.Exists)
    Set-Content -LiteralPath (Get-DiskAlarmStatePath -Root $root) -Value 'unknown' -Encoding ascii
    Assert-That 'state: "unknown" saved as a level (old file) reads as ok' ((Read-DiskAlarmLevel -Root $root) -eq 'ok')
    Assert-That 'state: file sits under .disk-alarm in the workspace' ((Get-DiskAlarmStatePath -Root $root) -eq (Join-Path (Join-Path $root '.disk-alarm') 'level.txt'))

    if ($onWindows) {
        $here = ([System.IO.Path]::GetPathRoot($scratch)).TrimEnd(':', '\', '/')
        Assert-That 'free space: the scratch drive reads as a non-negative figure' ((Get-DiskFreeGB -DriveLetter $here) -ge 0)
        Assert-That 'free space: a drive that does not exist reads as -1' ((Get-DiskFreeGB -DriveLetter '0') -eq -1)
    }
    else {
        Write-Host '[SKIP] free space on a drive letter: Windows only'
    }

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
    Assert-That 'e2e: first fall below 40 alerts' ($r.Out -match 'level=low' -and $r.Out -match 'alert=True') $r.Out
    Assert-That 'e2e: with no webhook the alert is not delivered and the run exits non-zero' ($r.Exit -ne 0 -and $r.Out -match 'no Discord webhook configured' -and $r.Out -match 'ALERT NOT DELIVERED') "exit $($r.Exit): $($r.Out)"
    Assert-That 'e2e: with no webhook the saved level is not advanced' ((Get-Content -LiteralPath $state -TotalCount 1) -eq 'ok')
    $r = & $run 30
    Assert-That 'e2e: next run with the level still low alerts again (retry)' ($r.Out -match 'level=low' -and $r.Out -match 'alert=True') $r.Out
    # From here on alerts are "delivered" to a file.
    $payload = Join-Path $scratch 'payload.txt'
    $env:FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE = $payload
    $r = & $run 30
    Assert-That 'e2e: delivered alert exits 0 and saves low' ($r.Exit -eq 0 -and $r.Out -match 'alert delivered' -and (Get-Content -LiteralPath $state -TotalCount 1) -eq 'low') "exit $($r.Exit): $($r.Out)"
    $r = & $run 30
    Assert-That 'e2e: still low is quiet' ($r.Out -match 'level=low' -and $r.Out -match 'alert=False' -and $r.Exit -eq 0) $r.Out
    $r = & $run 9
    Assert-That 'e2e: fall below 15 alerts again' ($r.Out -match 'level=critical' -and $r.Out -match 'alert=True') $r.Out
    $r = & $run 8
    Assert-That 'e2e: still critical is quiet' ($r.Out -match 'alert=False') $r.Out
    $r = & $run 85
    Assert-That 'e2e: recovery is quiet' ($r.Out -match 'level=ok' -and $r.Out -match 'alert=False') $r.Out
    $r = & $run 3.3
    Assert-That 'e2e: a new fall after recovery alerts' ($r.Out -match 'level=critical' -and $r.Out -match 'alert=True') $r.Out
    $sent = @(Get-Content -LiteralPath $payload)
    Assert-That 'e2e: exactly three payloads were delivered, with the title and message' ($sent.Count -eq 3 -and $sent[0] -match 'Front Office Disk Space Low' -and $sent[0] -match 'below the 40 GB low level' -and $sent[1] -match 'critical level') "payload lines: $($sent.Count)"
    $env:FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE = $null

    $logLines = @(Get-Content -LiteralPath (Join-Path $logs 'disk-alarm.log'))
    Assert-That 'e2e: one log line per run, dry run included' ($logLines.Count -eq 10) "lines: $($logLines.Count)"
    Assert-That 'e2e: no webhook address in the log' (-not (($logLines -join "`n") -match 'discord\.com'))

    # --- 4. Failure modes --------------------------------------------------------
    $script:caseNo = 0
    $fresh = { $script:caseNo++; $r = Join-Path $scratch "case$($script:caseNo)"; $env:FRONT_OFFICE_ROOT = $r; $r }
    $runIn = {
        param([double] $free, [string] $logDir, [string] $scriptPath = $script)
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $scriptPath, '-LogDir', $logDir, '-Drive', 'C', '-FreeGB', $free)
        $out = (& $psExe @a | Out-String)
        [pscustomobject]@{ Exit = $LASTEXITCODE; Out = $out }
    }
    $firstLine = { param($p) if (Test-Path -LiteralPath $p) { [string] (Get-Content -LiteralPath $p -TotalCount 1) } else { '<missing>' } }
    $pf = Join-Path $scratch 'payload2.txt'

    # Unwritable log: the log "folder" sits under a regular file, so it cannot be created.
    $r1 = & $fresh
    $blocker = Join-Path $scratch 'blocker.txt'
    Set-Content -LiteralPath $blocker -Value 'x'
    $env:FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE = $pf
    $r = & $runIn 9 (Join-Path $blocker 'logs')
    $lines = @(if (Test-Path -LiteralPath $pf) { Get-Content -LiteralPath $pf })
    Assert-That 'log fails: the alert is still delivered' ($lines.Count -eq 1 -and $lines[0] -match 'critical level') "exit $($r.Exit): $($r.Out)"
    Assert-That 'log fails: the run does not crash, exits 0 and says the log failed' ($r.Exit -eq 0 -and $r.Out -match 'could not write the log') "exit $($r.Exit): $($r.Out)"
    Assert-That 'log fails: the level is still saved' ((& $firstLine (Get-DiskAlarmStatePath -Root $r1)) -eq 'critical')
    Remove-Item -LiteralPath $pf -Force -ErrorAction SilentlyContinue

    # No webhook is covered above. A failed post:
    $r1 = & $fresh
    $env:FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE = $null
    $env:DISCORD_WEBHOOK = 'http://127.0.0.1:9/'
    $r = & $runIn 9 (Join-Path $r1 'logs')
    Assert-That 'failed post: exits non-zero and says the alert was not delivered' ($r.Exit -ne 0 -and $r.Out -match 'ALERT NOT DELIVERED' -and $r.Out -match 'Discord post failed') "exit $($r.Exit): $($r.Out)"
    Assert-That 'failed post: the level is not advanced' ((& $firstLine (Get-DiskAlarmStatePath -Root $r1)) -eq 'ok')
    Assert-That 'failed post: the webhook address is not printed' (-not ($r.Out -match 'http://127\.0\.0\.1:9'))
    $r = & $runIn 9 (Join-Path $r1 'logs')
    Assert-That 'failed post: the next run alerts again' ($r.Out -match 'alert=True' -and $r.Exit -ne 0) $r.Out
    $env:FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE = $pf
    $r = & $runIn 9 (Join-Path $r1 'logs')
    Assert-That 'failed post: once delivered it is saved and the exit is 0' ($r.Exit -eq 0 -and (& $firstLine (Get-DiskAlarmStatePath -Root $r1)) -eq 'critical') "exit $($r.Exit): $($r.Out)"
    $r = & $runIn 9 (Join-Path $r1 'logs')
    Assert-That 'failed post: then quiet' ($r.Out -match 'alert=False' -and $r.Exit -eq 0) $r.Out
    $env:DISCORD_WEBHOOK = $null
    Remove-Item -LiteralPath $pf -Force -ErrorAction SilentlyContinue

    # State save failure: ".disk-alarm" is a regular file, so the folder cannot be created.
    $r1 = & $fresh
    New-Item -ItemType Directory -Path $r1 -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $r1 '.disk-alarm') -Value 'x'
    $r = & $runIn 9 (Join-Path $r1 'logs')
    $lines = @(Get-Content -LiteralPath $pf)
    Assert-That 'state save fails: the alert is delivered once, not skipped' ($lines.Count -eq 1) "payloads: $($lines.Count)"
    Assert-That 'state save fails: the alert text says the state was not saved' ($lines[0] -match 'state not saved') $lines[0]
    Assert-That 'state save fails: the run says so, exits 2 and does not crash' ($r.Exit -eq 2 -and $r.Out -match 'state not saved' -and $r.Out -match 'will repeat') "exit $($r.Exit): $($r.Out)"
    Assert-That 'state save fails: the log line records it' ((Get-Content -LiteralPath (Join-Path $r1 'logs/disk-alarm.log') -Raw) -match 'saved=False')
    Remove-Item -LiteralPath $pf -Force -ErrorAction SilentlyContinue

    # Unknown (unreadable drive) never masks a real level. Drive '0' does not
    # exist, so with no -FreeGB the script cannot read it.
    $unknownRun = {
        param($logDir)
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script, '-LogDir', $logDir, '-Drive', '0')
        $o = (& $psExe @a | Out-String)
        [pscustomobject]@{ Exit = $LASTEXITCODE; Out = $o }
    }
    $r1 = & $fresh
    $lg = Join-Path $r1 'logs'
    $env:FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE = $pf
    $r = & $unknownRun $lg
    Assert-That 'unknown: alerts once and exits 1' ($r.Exit -eq 1 -and $r.Out -match 'level=unknown' -and $r.Out -match 'alert=True' -and $r.Out -match 'alert delivered') "exit $($r.Exit): $($r.Out)"
    Assert-That 'unknown: the saved level stays the last readable one (ok)' ((& $firstLine (Get-DiskAlarmStatePath -Root $r1)) -eq 'ok')
    $r = & $unknownRun $lg
    Assert-That 'unknown: a second unreadable run is quiet (still exits 1)' ($r.Exit -eq 1 -and $r.Out -match 'alert=False') "exit $($r.Exit): $($r.Out)"
    $r = & $runIn 9 $lg
    Assert-That 'unknown then critical: the critical alerts' ($r.Exit -eq 0 -and $r.Out -match 'level=critical' -and $r.Out -match 'previous=ok' -and $r.Out -match 'alert=True') "exit $($r.Exit): $($r.Out)"
    $r = & $unknownRun $lg
    Assert-That 'critical then unknown: alerts once for the unreadable drive' ($r.Out -match 'previous=critical' -and $r.Out -match 'alert=True') $r.Out
    Assert-That 'critical then unknown: the saved level is still critical' ((& $firstLine (Get-DiskAlarmStatePath -Root $r1)) -eq 'critical')
    $r = & $runIn 9 $lg
    Assert-That 'critical, unknown, critical: the last one is quiet (it never stopped being critical)' ($r.Out -match 'previous=critical' -and $r.Out -match 'alert=False' -and $r.Exit -eq 0) $r.Out
    $r = & $unknownRun $lg
    Assert-That 'unknown flag was cleared by the readable run: unreadable alerts again' ($r.Out -match 'alert=True') $r.Out
    Remove-Item -LiteralPath $pf -Force -ErrorAction SilentlyContinue

    # run_refresh_slot.ps1 fails to load: copy the script next to a broken one.
    $r1 = & $fresh
    $broken = Join-Path $scratch 'broken'
    New-Item -ItemType Directory -Path $broken -Force | Out-Null
    Copy-Item -LiteralPath $script -Destination $broken
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'git_noninteractive.ps1') -Destination $broken
    Set-Content -LiteralPath (Join-Path $broken 'run_refresh_slot.ps1') -Value "throw 'simulated load failure'"
    $brokenScript = Join-Path $broken 'run_disk_alarm.ps1'
    $env:FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE = $pf
    $r = & $runIn 9 (Join-Path $r1 'logs') $brokenScript
    $lines = @(Get-Content -LiteralPath $pf)
    Assert-That 'load fails: still computes the level and exits non-zero with a clear message' ($r.Exit -eq 1 -and $r.Out -match 'level=critical' -and $r.Out -match 'run_refresh_slot.ps1 failed to load: simulated load failure') "exit $($r.Exit): $($r.Out)"
    Assert-That 'load fails: the fallback still delivers the alert' ($lines.Count -eq 1 -and $lines[0] -match 'critical level') "payloads: $($lines.Count)"
    Assert-That 'load fails: the level is saved' ((& $firstLine (Get-DiskAlarmStatePath -Root $r1)) -eq 'critical')
    $env:FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE = $null
    $env:DISCORD_WEBHOOK = 'http://127.0.0.1:9/'
    $r1 = & $fresh
    $r = & $runIn 9 (Join-Path $r1 'logs') $brokenScript
    Assert-That 'load fails, failed post: exits non-zero, level not advanced' ($r.Exit -ne 0 -and $r.Out -match 'ALERT NOT DELIVERED' -and (& $firstLine (Get-DiskAlarmStatePath -Root $r1)) -eq 'ok') "exit $($r.Exit): $($r.Out)"
    $env:DISCORD_WEBHOOK = $null
}
finally {
    foreach ($n in $envNames) { [Environment]::SetEnvironmentVariable($n, $saved[$n]) }
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "disk alarm tests: $script:passes passed, $script:failures failed"
if ($script:failures -gt 0) { exit 1 }
exit 0
