<#
.SYNOPSIS
    Registers (or updates) the Windows scheduled tasks that drive score
    refresh slots B and C via tools/run_refresh_slot.ps1, and the game-flow
    archive pass via tools/run_archive_flow.ps1.

.DESCRIPTION
    Idempotent: each task is described declaratively by Get-RefreshTaskPlan and
    then either registered fresh or updated in place, so running this twice
    leaves the machine as running it once. Safe to re-run after editing a time.

    WHY THESE TASKS EXIST AT ALL: GitHub's cron fired 5-6 hours late on 4 of 4
    observed runs in this workspace, while Task Scheduler on this box fired
    within 2 seconds on 5 of 5 tasks. The full rationale is in the header of
    run_refresh_slot.ps1 -- read that first.

    LOGON TYPE IS INTERACTIVE, AND THAT IS A HARD REQUIREMENT, not a copy of
    what the slot A tasks happen to do. run_refresh_slot.ps1 shells out to
    `gh`, whose OAuth token for this account is stored in the Windows keyring
    ("Logged in to github.com account kailot-harris (keyring)"). The keyring is
    only reachable from the logged-on user's session, so a task registered with
    S4U or as SYSTEM would run, fail every gh call with an auth error, and
    report a failing slot every night. The box therefore has to be logged on,
    not merely powered on.

    StartWhenAvailable is set for the same reason the slot A tasks set it: if
    the box is asleep or off at the trigger time, the slot runs as soon as it
    comes back rather than being skipped. That is what makes "on almost 24/7"
    sufficient here -- a missed 02:00 run is late, not lost.

    WakeToRun is left FALSE to match the existing slot A tasks. If slot C turns
    out to be skipped regularly because the box sleeps overnight, flipping this
    to $true on the slot C task is the fix; it is deliberately not enabled
    pre-emptively, since the existing tasks prove the current setup works.

    NOTHING RUNS AT IMPORT TIME: functions plus one guarded entry point.

.PARAMETER DryRun
    Print the resulting configuration for every task and apply nothing. Use
    this first, always.

.PARAMETER Unregister
    Remove all three tasks. Does not touch the slot A pipeline tasks.

.EXAMPLE
    powershell -NoProfile -File tools\register_refresh_tasks.ps1 -DryRun
#>

[CmdletBinding()]
param(
    [switch] $DryRun,
    [switch] $Unregister
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Resolved from this script's own location so a relocated checkout still works,
# rather than hardcoded. NFL issue #43 (config.R hardcoding PROJECT_DIR, so a
# task with an empty WorkingDirectory only worked by accident) is CLOSED, but
# deriving the path costs nothing and keeps this script checkout-agnostic.
$TOOLS_DIR   = Split-Path -Parent $MyInvocation.MyCommand.Path
$REPO_DIR    = Split-Path -Parent $TOOLS_DIR
$SLOT_SCRIPT = Join-Path $TOOLS_DIR 'run_refresh_slot.ps1'
$ARCHIVE_SCRIPT = Join-Path $TOOLS_DIR 'run_archive_flow.ps1'
$LOG_DIR     = Join-Path $REPO_DIR 'logs'

function Get-RefreshTaskPlan {
    # Local (Eastern) times that follow DST: Register-RefreshTask writes each
    # StartBoundary without a UTC offset (see Get-LocalStartBoundary).
    # Slot C moved from 01:00 to 02:00 (owner decision 2026-12-11,
    # front-office#418): a 10:30 PM ET tip-off ends around 1 AM, and the
    # landing rollover (#417) waits for published finals. A game still
    # running at 02:00 is published final by the next morning's run.
    @(
        [pscustomobject]@{
            Name = 'Front Office Refresh Slot B'
            Slot = 'B'
            At   = '18:00'
            Why  = 'afternoon finals, before the evening slate'
            # Slot B also runs model refreshes; its 2026-12-10 run ended with
            # 0x41306 (terminated), the 30-minute limit killing it.
            LimitMinutes = 120
        },
        [pscustomobject]@{
            Name = 'Front Office Refresh Slot C'
            Slot = 'C'
            At   = '02:00'
            Why  = 'overnight; after the latest West Coast finals'
            # A slot with a model refresh took 48 min on 2026-12-11 (NBA's
            # pipeline alone ~18 min), so the old 30-minute limit would kill it.
            LimitMinutes = 120
        },
        # Game-flow archive (NBA_analytics#371, NFL_analytics#288). Owner
        # decision 2026-12-05: every 30 minutes through the evening, from this
        # box rather than a GitHub cron. The window is a coverage choice, not a
        # game-length estimate (the producer's gate measures those): it opens
        # at 12:00 so midday kickoffs and early afternoon finals are caught and
        # runs 15 hours to 03:00, past the latest West Coast finals. A pass
        # skips itself while slot C (02:00) runs (#418); the 03:00 pass, or
        # the next noon pass, sweeps what it skipped. Passes with nothing due
        # cost two scoreboard fetches and push nothing.
        [pscustomobject]@{
            Name     = 'Front Office Game Flow Archive'
            Script   = 'archive'
            At       = '12:00'
            RepeatMinutes = 30
            RepeatHours   = 15
            Why      = 'archive finished games'' play-by-play and publish them'
        }
    )
}

function Get-TaskLimitMinutes {
    param([pscustomobject] $Plan)
    if ($Plan.PSObject.Properties.Name -contains 'LimitMinutes') { return [int] $Plan.LimitMinutes }
    return 30
}

function Get-LocalStartBoundary {
    <# Today's date at the given local HH:mm, formatted with NO UTC offset.
       New-ScheduledTaskTrigger -At stores an offset (for example
       2026-10-28T00:00:00-05:00), and Task Scheduler then fires at that fixed
       UTC instant, so a 01:00 EDT task ran at midnight after DST ended
       (front-office#418). Without an offset it fires at local wall time. #>
    param([string] $At)
    $t = [datetime]::ParseExact($At, 'HH:mm', [Globalization.CultureInfo]::InvariantCulture)
    return (Get-Date).Date.Add($t.TimeOfDay).ToString("yyyy-MM-dd'T'HH:mm:ss")
}

function Register-RefreshTask {
    param([pscustomobject] $Plan, [switch] $DryRun)

    $isArchive = ($Plan.PSObject.Properties.Name -contains 'Script') -and $Plan.Script -eq 'archive'
    if ($isArchive) {
        $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -LogDir "{1}"' -f `
            $ARCHIVE_SCRIPT, $LOG_DIR
        $triggerText = "daily $($Plan.At) local, every $($Plan.RepeatMinutes) min for $($Plan.RepeatHours) h"
    }
    else {
        $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Slot {1} -LogDir "{2}"' -f `
            $SLOT_SCRIPT, $Plan.Slot, $LOG_DIR
        $triggerText = "daily $($Plan.At) local"
    }

    if ($DryRun) {
        Write-Output "  $($Plan.Name)"
        Write-Output "    trigger: $triggerText  ($($Plan.Why))"
        Write-Output "    start:   $(Get-LocalStartBoundary -At $Plan.At) (local, no UTC offset)"
        Write-Output "    limit:   $(Get-TaskLimitMinutes -Plan $Plan) min"
        Write-Output "    action:  powershell.exe $argLine"
        Write-Output "    workdir: $REPO_DIR"
        Write-Output "    principal: $env:USERNAME, Interactive, Limited"
        return
    }

    $action = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument $argLine -WorkingDirectory $REPO_DIR

    $trigger = New-ScheduledTaskTrigger -Daily -At $Plan.At
    if ($isArchive) {
        # A daily trigger cannot take -RepetitionInterval directly; borrow the
        # repetition pattern from a one-time trigger and attach it.
        $rep = New-ScheduledTaskTrigger -Once -At $Plan.At `
            -RepetitionInterval (New-TimeSpan -Minutes $Plan.RepeatMinutes) `
            -RepetitionDuration (New-TimeSpan -Hours $Plan.RepeatHours)
        $trigger.Repetition = $rep.Repetition
    }
    $trigger.StartBoundary = Get-LocalStartBoundary -At $Plan.At

    # RunLevel Limited, deliberately NOT Highest. The slot A pipeline tasks use
    # Highest, but copying that here costs an elevation prompt to register
    # (Register-ScheduledTask returns "Access is denied" / 0x80070005 from a
    # non-elevated shell -- this is how that was found) and buys nothing: this
    # task only shells out to `gh`, which needs no administrator rights. Least
    # privilege also means registering it never requires an admin session.
    $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME `
        -LogonType Interactive -RunLevel Limited

    # ExecutionTimeLimit: 30 minutes by default (an archive pass, or a slot
    # with no model refresh, takes minutes; short enough that a wedged
    # `gh run watch` cannot sit there until the next run). A plan's
    # LimitMinutes overrides it; slot C needs room for model refreshes.
    $settings = New-ScheduledTaskSettingsSet `
        -StartWhenAvailable `
        -MultipleInstances IgnoreNew `
        -ExecutionTimeLimit (New-TimeSpan -Minutes (Get-TaskLimitMinutes -Plan $Plan))

    $existing = Get-ScheduledTask -TaskName $Plan.Name -ErrorAction SilentlyContinue

    if ($null -ne $existing) {
        Set-ScheduledTask -TaskName $Plan.Name -Action $action -Trigger $trigger `
            -Principal $principal -Settings $settings | Out-Null
        Write-Output "  updated: $($Plan.Name)"
    }
    else {
        Register-ScheduledTask -TaskName $Plan.Name -Action $action -Trigger $trigger `
            -Principal $principal -Settings $settings `
            -Description $(if ($isArchive) { "Game flow archive: $($Plan.Why). Replaces a GitHub cron, which fires hours late. See tools/run_archive_flow.ps1." } else { "Score refresh slot $($Plan.Slot): $($Plan.Why). Replaces the GitHub crons, which fired 5-6h late. See tools/run_refresh_slot.ps1." }) | Out-Null
        Write-Output "  registered: $($Plan.Name)"
    }
}

function Invoke-Registration {
    param([switch] $DryRun, [switch] $Unregister)

    if (-not (Test-Path $SLOT_SCRIPT)) {
        throw "Cannot find $SLOT_SCRIPT -- run this from the aggregator checkout."
    }
    if (-not (Test-Path $ARCHIVE_SCRIPT)) {
        throw "Cannot find $ARCHIVE_SCRIPT -- run this from the aggregator checkout."
    }

    $plans = Get-RefreshTaskPlan

    if ($Unregister) {
        foreach ($p in $plans) {
            if ($DryRun) { Write-Output "  would unregister: $($p.Name)"; continue }
            Unregister-ScheduledTask -TaskName $p.Name -Confirm:$false `
                -ErrorAction SilentlyContinue
            Write-Output "  unregistered: $($p.Name)"
        }
        return
    }

    Write-Output "=== Refresh slot tasks$(if ($DryRun) { ' (DRY RUN, nothing applied)' })"
    foreach ($p in $plans) { Register-RefreshTask -Plan $p -DryRun:$DryRun }
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Registration -DryRun:$DryRun -Unregister:$Unregister
}
