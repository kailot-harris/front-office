<#
.SYNOPSIS
    Runs one sport's slot A script (the daily model run and its publish gate)
    and raises the same Discord alert slots B and C raise when that run fails
    or its publish gate blocks.

.DESCRIPTION
    Why this exists. NBA's 09:00 run was blocked by publish gate assertion G
    from 2026-12-08 and nobody noticed for two days. Three things hid it:
      - schedule_daily.bat exits with the PIPELINE's exit code, not the gate's,
        so a blocked publish is a green "Last Run Result" (NBA's own comment
        explains why; that choice is kept here).
      - publish_web.R's Discord post reads NBA_DISCORD_WEBHOOK or
        DISCORD_WEBHOOK_URL, which the scheduled run did not see, so it logged
        "not set; skipping Discord notification".
      - The GitHub `publish-blocked` issue it opens instead is easy to miss.
    Slots B and C already alert through Send-SlotFailureAlert in
    run_refresh_slot.ps1 (FRONT_OFFICE_DISCORD_WEBHOOK, DISCORD_WEBHOOK or
    DISCORD_WEBHOOK_URL, from the environment or ~/.Renviron). This wrapper
    dot-sources that script and calls the same function, so there is one alert
    path, not two.

    What it does:
      1. Remembers how long the sport's log is.
      2. Runs the sport's script (schedule_daily.bat etc.) unchanged, in the
         sport's folder, with the arguments given.
      3. Reads only what this run appended to the log and looks for:
           - publish_web.R assertion failures:  "  [FAIL] G. <name> - <summary>"
           - a blocked/failed gate: "WEB PUBLISH GATE BLOCKED",
             "Publish gate FAILED with exit code", "publish_web.R failed with
             exit code"
           - a non-zero exit code, with the first [ERROR] line as the reason.
      4. If any is found, posts "Front Office Slot A Daily Run Failed: <sport>"
         naming the sport, each failing assertion, and the log path.
      5. NBA only: if the run says games today have no logged forecast, posts
         "Front Office Slot A Forecasts Not Logged: nba" with the count and the
         reason (NBA_analytics#600; owner decision 2026-12-21). If the step
         that logs forecasts stopped with an error, the title is "Front Office
         Slot A Forecast Logging Step Failed: nba"; that one does not depend on
         NBA's daily-forecast switch. It is a separate alert because the run
         itself is healthy: exit code and slot guard are as for a good run.
         When the run also failed, the lines go into the one failure alert.
         A run that never starts prints nothing, so it raises nothing here.
      6. Exits with the script's own exit code, so Task Scheduler's Last Run
         Result means what it meant before.

    Slot marker. The script it starts sees FRONT_OFFICE_SLOT=A, for that child
    process only. Slots B and C run the same schedule_daily.bat and set their
    own letter. NBA logs game-day forecasts only when it reads A
    (NBA_analytics#600).

    An off-season "[SKIPPED]" run exits 0 with no [FAIL] line and raises
    nothing.

    Slot guard (tools/slot_guard.ps1). A healthy run records a stamp for this
    sport, script and arguments; a second start within -GuardHours (default 3,
    0 for no guard) is skipped with exit 0 and no alert. -Force runs anyway. A
    failed run records nothing. -DryRun is never skipped and records nothing.

    Owed model refresh (NFL_analytics#547). Slots B and C leave a marker,
    <workspace>\.model-refresh-owed-<sport>, while a model refresh is due. A
    healthy run here clears it when it did that same work: it was the last of
    the sport's $MODEL_REFRESH steps, its log says the publish gate completed,
    and it and every earlier step (NFL's 04:15 daily run) succeeded and started
    after the marker was written. In any doubt the marker stays and the next
    slot B or C refreshes.

    -DryRun still runs the sport script (pass the script's own dry-run mode in
    -ScriptArgs if you want that too) but only prints the alert it would post.
    For a forced-failure check, point -Script at a stand-in .bat that writes a
    [FAIL] line to the log; see tools/test_run_slot_a.ps1.

    Owner registers it (not done by this script). Example for NBA, replacing
    the current action of "NBA Analytics Daily Pipeline":
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<aggregator>\tools\run_slot_a.ps1" -Sport nba -LogDir "<aggregator>\logs"

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_slot_a.ps1 -Sport nfl -Script schedule_publish.bat -ScriptArgs publish -LogDir logs
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('mlb', 'nba', 'nfl', 'wnba')]
    [string] $Sport,

    # Script to run, relative to the sport's folder (or absolute). Defaults to
    # the sport's scheduled slot A script.
    [string] $Script = '',

    # Arguments passed to the script verbatim, e.g. 'publish'.
    [string[]] $ScriptArgs = @(),

    # Log(s) the script appends to, relative to the sport's folder (or
    # absolute). Defaults per sport.
    [string[]] $SportLog = @(),

    # Folder for this wrapper's own transcript. Empty: no transcript.
    [string] $LogDir = '',

    [switch] $DryRun,

    # Run even if this already succeeded within the guard window.
    [switch] $Force,

    # Slot guard window in hours. Negative: the slot A default. 0: no guard.
    [double] $GuardHours = -1
)

# run_refresh_slot.ps1 has its own param block, and dot-sourcing it binds that
# block in THIS scope (its $DryRun, $LogDir, $Force, ...). Copy ours first.
$script:A = @{
    Sport = $Sport; Script = $Script; ScriptArgs = $ScriptArgs
    SportLog = $SportLog; LogDir = $LogDir; DryRun = [bool] $DryRun
    Force = [bool] $Force; GuardHours = $GuardHours
}

# Send-SlotFailureAlert, Resolve-DiscordWebhook, the log readers (Get-LogLength,
# Read-LogSince, Get-PublishGateFailures) and $WORKSPACE_ROOT. Its main block
# does not run when dot-sourced.
. (Join-Path $PSScriptRoot 'run_refresh_slot.ps1')

# Non-interactive git for everything this starts (front-office#330). Uses the
# shared helper once it is on main; until then, the slot script's own copy.
$gitHelper = Join-Path $PSScriptRoot 'git_noninteractive.ps1'
if (Test-Path -LiteralPath $gitHelper) {
    . (Join-Path $PSScriptRoot 'git_noninteractive.ps1')
}
elseif (Get-Command Set-NonInteractiveGit -ErrorAction SilentlyContinue) {
    Set-NonInteractiveGit
}

# Sport -> folder, slot A script, and the log(s) it appends to. Mirrors the
# registered tasks on 2026-12-10. NFL has two slot A tasks: schedule_daily.bat
# (04:15, model run) and schedule_publish.bat publish (08:00, gate); both write
# logs\pipeline_execution.log, so pass -Script for the one being wrapped.
$SLOT_A = [ordered]@{
    mlb  = @{ Dir = 'MLB Analytics';  Script = 'schedule_weekly_offseason.bat'; Logs = @('logs\mlb_pipeline.log', 'logs\scheduled_runs.log') }
    nba  = @{ Dir = 'NBA Analytics';  Script = 'schedule_daily.bat';            Logs = @('pipeline_execution.log') }
    nfl  = @{ Dir = 'NFL Analytics';  Script = 'schedule_daily.bat';            Logs = @('logs\pipeline_execution.log') }
    wnba = @{ Dir = 'WNBA Analytics'; Script = 'schedule_daily.bat';            Logs = @('pipeline_execution.log') }
}

function Resolve-SportPath {
    param([string] $SportDir, [string] $Path)
    if ([System.IO.Path]::IsPathRooted($Path)) { return $Path }
    return (Join-Path $SportDir $Path)
}

function Get-SlotAFailures {
    <#
        Failure descriptions for one slot A run, from the log text it appended
        and its exit code. Empty when the run is healthy. Pure: no I/O, so the
        test can feed it real log excerpts.
    #>
    param(
        [string] $Sport,
        [AllowEmptyString()] [string] $LogText,
        [int] $ExitCode
    )
    $out = New-Object System.Collections.Generic.List[string]
    $lines = @($LogText -split "`r?`n")

    foreach ($g in @(Get-PublishGateFailures -Sport $Sport -LogText $LogText)) { $out.Add($g) }

    if ($ExitCode -ne 0) {
        $reason = ''
        foreach ($l in $lines) {
            if ($l -match '\[ERROR\]\s*(.+)$') { $reason = $Matches[1].Trim(); break }
        }
        if ($reason.Length -gt 140) { $reason = $reason.Substring(0, 137) + '...' }
        $out.Add("$Sport slot A run exited $ExitCode$(if ($reason) { ": $reason" })")
    }
    return $out.ToArray()
}

function Get-MissedForecasts {
    <#
        What NBA's morning run says about games it logged no forecast for, from
        the log text it appended. Empty for a day with nothing missed. Matches
        only the lines about forecasts from prediction_accuracy_logger.R
        (NBA_analytics#600):
          >>> [WARN] prediction_accuracy_logger.R: 2 game(s) today without a logged forecast: <reason>
          >>> [FAILED] prediction_accuracy_logger.R: <error>
        The publish gate prints the first line again in its own report, so
        repeats are dropped. Pure: no I/O.
    #>
    param([AllowEmptyString()] [string] $LogText)
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($l in @($LogText -split "`r?`n")) {
        $text = ''
        if ($l -match '>>> \[WARN\] prediction_accuracy_logger\.R: (.+ without a logged forecast: .+?)\s*$') {
            $text = "nba $($Matches[1])"
        }
        elseif ($l -match '>>> \[FAILED\] prediction_accuracy_logger\.R: (.+?)\s*$') {
            $text = "nba the step that logs forecasts failed: $($Matches[1])"
        }
        if ($text.Length -gt 240) { $text = $text.Substring(0, 237) + '...' }
        if ($text -and -not $out.Contains($text)) { $out.Add($text) }
    }
    return $out.ToArray()
}

function Get-SlotAGuardKey {
    # Script and arguments are part of the key: NFL has two slot A tasks.
    param([string] $Sport, [string] $ScriptName, [string[]] $ScriptArgs = @())
    return ((@('A', $Sport, $ScriptName) + @($ScriptArgs) | Where-Object { $_ }) -join '-')
}

function Clear-OwedAfterSlotA {
    <#
        Clears the sport's owed marker when this healthy run did the work it
        stands for; see "Owed model refresh" in the header. The log line is
        needed because an off-season run also exits 0, having done nothing.
    #>
    param([string] $Sport, [string] $ScriptName, [string[]] $ScriptArgs = @(), [string] $LogText, [DateTime] $StartedUtc)
    if (-not $MODEL_REFRESH.Contains($Sport)) { return }
    $marker = Get-OwedMarkerPath -Sport $Sport
    if (-not [System.IO.File]::Exists($marker)) { return }
    $owedSince = [System.IO.File]::GetLastWriteTimeUtc($marker)

    $steps = @($MODEL_REFRESH[$Sport].Steps)
    if ((@($ScriptName) + @($ScriptArgs) -join ' ') -ne ($steps[-1] -join ' ')) { return }
    if ($LogText -notmatch "(?m)^$Sport WEB PUBLISH GATE COMPLETED:") { return }
    if ($StartedUtc -le $owedSince) { return }
    foreach ($step in @($steps | Select-Object -SkipLast 1)) {
        $key = Get-SlotAGuardKey -Sport $Sport -ScriptName $step[0] -ScriptArgs @($step | Select-Object -Skip 1)
        $started = Get-SlotGuardStarted -Root $WORKSPACE_ROOT -Key $key
        if (-not $started -or $started -le $owedSince) { return }
    }
    Write-Step "  ${Sport}: this run covers the model refresh that was still owed; clearing its marker"
    Clear-OwedModelRefresh -Sport $Sport
}

function Invoke-SlotA {
    $cfg = $SLOT_A[$script:A.Sport]
    $sportDir = Join-Path $WORKSPACE_ROOT $cfg.Dir
    $scriptName = if ($script:A.Script) { $script:A.Script } else { $cfg.Script }
    $scriptPath = Resolve-SportPath $sportDir $scriptName
    $logRel = if ($script:A.SportLog.Count -gt 0) { $script:A.SportLog } else { $cfg.Logs }
    $logs = @($logRel | ForEach-Object { Resolve-SportPath $sportDir $_ })

    $guardKey = Get-SlotAGuardKey -Sport $script:A.Sport -ScriptName $scriptName -ScriptArgs $script:A.ScriptArgs
    if (-not $script:A.DryRun) {
        $hours = Resolve-SlotGuardHours -Slot 'A' -Hours $script:A.GuardHours
        if (Enter-SlotGuard -Root $WORKSPACE_ROOT -Key $guardKey -WindowHours $hours -Force:$script:A.Force) { return 0 }
    }

    Write-Step "slot A $($script:A.Sport): $scriptPath $($script:A.ScriptArgs -join ' ')"
    if (-not (Test-Path -LiteralPath $scriptPath)) {
        $failures = @("$($script:A.Sport) slot A script not found: $scriptPath")
        Send-SlotFailureAlert -Slot 'A' -Title "Front Office Slot A Daily Run Failed: $($script:A.Sport)" `
            -FailedSteps $failures -LogFileName $script:CurrentLogFileName -WhatIfOnly:$script:A.DryRun
        return 1
    }

    $offsets = @{}
    foreach ($l in $logs) { $offsets[$l] = Get-LogLength $l }

    # cmd /c ""<path with spaces>" args": the outer quotes are cmd's.
    $argLine = ($script:A.ScriptArgs | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' '
    $cmdLine = "/d /c `"`"$scriptPath`" $argLine`""
    $startedUtc = [DateTime]::UtcNow
    $slotBefore = $env:FRONT_OFFICE_SLOT
    $env:FRONT_OFFICE_SLOT = 'A'
    try {
        $proc = Start-Process -FilePath $env:ComSpec -ArgumentList $cmdLine -WorkingDirectory $sportDir `
            -NoNewWindow -Wait -PassThru
    }
    finally { $env:FRONT_OFFICE_SLOT = $slotBefore }
    $rc = $proc.ExitCode
    Write-Step "  exit code $rc"

    $text = ''
    foreach ($l in $logs) { $text += (Read-LogSince $l $offsets[$l]) + "`n" }
    $failures = @(Get-SlotAFailures -Sport $script:A.Sport -LogText $text -ExitCode $rc)
    $missed = @()
    if ($script:A.Sport -eq 'nba') { $missed = @(Get-MissedForecasts -LogText $text) }
    $logNote = ($logs -join '; ')
    if ($script:CurrentLogFileName) { $logNote += "; wrapper: $script:CurrentLogFileName" }

    if ($failures.Count -gt 0) {
        $failures += $missed
        foreach ($f in $failures) { Write-Step "  FAILED: $f" }
        Send-SlotFailureAlert -Slot 'A' -Title "Front Office Slot A Daily Run Failed: $($script:A.Sport)" `
            -FailedSteps $failures -LogFileName $logNote -WhatIfOnly:$script:A.DryRun
    }
    else {
        Write-Step "  slot A $($script:A.Sport) healthy: no failed assertion, exit 0"
        if ($missed.Count -gt 0) {
            # A crashed step is a failure whether or not forecasts were due.
            $crashed = @($missed | Where-Object { $_ -like 'nba the step that logs forecasts failed:*' }).Count -gt 0
            $what, $label = if ($crashed) { 'Forecast Logging Step Failed', 'Failed' } else { 'Forecasts Not Logged', 'Not logged' }
            foreach ($m in $missed) { Write-Step "  ${label}: $m" }
            Send-SlotFailureAlert -Slot 'A' -Title "Front Office Slot A ${what}: $($script:A.Sport)" -Label $label `
                -FailedSteps $missed -LogFileName $logNote -WhatIfOnly:$script:A.DryRun
        }
        if (-not $script:A.DryRun -and $rc -eq 0) {
            Set-SlotGuardStamp -Root $WORKSPACE_ROOT -Key $guardKey -LogName $script:CurrentLogFileName -StartedUtc $startedUtc
            Clear-OwedAfterSlotA -Sport $script:A.Sport -ScriptName $scriptName -ScriptArgs $script:A.ScriptArgs `
                -LogText $text -StartedUtc $startedUtc
        }
    }
    return $rc
}

$script:CurrentLogFileName = ''

if ($MyInvocation.InvocationName -ne '.') {
    $transcribing = $false
    if ($script:A.LogDir) {
        if (-not (Test-Path $script:A.LogDir)) { New-Item -ItemType Directory -Path $script:A.LogDir -Force | Out-Null }
        $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss')
        $script:CurrentLogFileName = "slot-A-$($script:A.Sport)-$stamp.log"
        Start-Transcript -Path (Join-Path $script:A.LogDir $script:CurrentLogFileName) | Out-Null
        $transcribing = $true
    }
    $exitCode = 1
    try {
        $exitCode = Invoke-SlotA
    }
    catch {
        Write-Step "  slot A wrapper error: $($_.Exception.Message)"
        Send-SlotFailureAlert -Slot 'A' -Title "Front Office Slot A Daily Run Failed: $($script:A.Sport)" `
            -FailedSteps @("$($script:A.Sport) slot A wrapper error: $($_.Exception.Message)") `
            -LogFileName $script:CurrentLogFileName -WhatIfOnly:$script:A.DryRun
        $exitCode = 1
    }
    finally {
        if ($transcribing) { Stop-Transcript | Out-Null }
    }
    exit $exitCode
}
