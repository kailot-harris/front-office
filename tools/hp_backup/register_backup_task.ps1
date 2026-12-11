<#
.SYNOPSIS
    Registers (or updates) the Windows scheduled task that runs the nightly
    HP-laptop backup job, tools/hp_backup/hp_backup.mjs (front-office#399).

.DESCRIPTION
    Idempotent, in the style of tools/register_refresh_tasks.ps1: the task is
    described by Get-BackupTaskPlan and then registered fresh or updated in
    place, so running this twice leaves the machine as running it once.

    WHEN: 03:15 local every day. That is after slot C (02:00) and the
    Game Flow Archive task (every 30 min until 03:00) have normally
    finished, and well before slot A (09:00). The job itself also refuses to
    start between 08:45 and 10:30 or while a refresh-slot task is running, so
    a late StartWhenAvailable run cannot collide with slot A.

    DRY RUN UNLESS -Push: without -Push the registered task runs the job in
    its default dry-run mode (it writes the nightly report and pushes
    nothing). Register with -Push only after reading a few dry-run reports;
    the task then passes --push, which pushes refs/backup/hp-laptop/* and
    runs the real Drive copy.

    LOGON TYPE IS INTERACTIVE for the same reason as the refresh tasks: git
    pushes authenticate through Git Credential Manager, whose GitHub token is
    in the logged-on user's Windows credential store. rclone's Drive token is
    in the owner's own rclone config. Neither is reachable from S4U or SYSTEM.

    NOTHING RUNS AT IMPORT TIME: functions plus one guarded entry point.

.PARAMETER DryRun
    Print the task configuration and apply nothing. Use this first, always.

.PARAMETER Push
    Register the task with --push (real backups). Without it the task runs
    the job in dry-run mode.

.PARAMETER Unregister
    Remove the task.

.EXAMPLE
    powershell -NoProfile -File tools\hp_backup\register_backup_task.ps1 -DryRun
    powershell -NoProfile -File tools\hp_backup\register_backup_task.ps1 -DryRun -Push
#>

[CmdletBinding()]
param(
    [switch] $DryRun,
    [switch] $Push,
    [switch] $Unregister
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Resolved from this script's own location so a relocated checkout still works.
$HERE       = Split-Path -Parent $MyInvocation.MyCommand.Path
$TOOLS_DIR  = Split-Path -Parent $HERE
$REPO_DIR   = Split-Path -Parent $TOOLS_DIR
$JOB_SCRIPT = Join-Path $HERE 'hp_backup.mjs'
$TASK_NAME  = 'Front Office HP Backup'

function Get-BackupTaskPlan {
    [pscustomobject]@{
        Name = $TASK_NAME
        At   = '03:15'
        Why  = 'back up local-only git work to refs/backup/hp-laptop/* and manifest data to Drive'
    }
}

function Register-BackupTask {
    param([pscustomobject] $Plan, [switch] $DryRun, [switch] $Push)

    $node = (Get-Command node -ErrorAction Stop).Source
    $argLine = '"{0}"' -f $JOB_SCRIPT
    if ($Push) { $argLine += ' --push' }

    if ($DryRun) {
        Write-Output "  $($Plan.Name)"
        Write-Output "    trigger: daily $($Plan.At) local  ($($Plan.Why))"
        Write-Output "    action:  $node $argLine"
        Write-Output "    workdir: $REPO_DIR"
        Write-Output "    mode:    $(if ($Push) { 'PUSH (real backups)' } else { 'dry run (report only)' })"
        Write-Output "    principal: $env:USERNAME, Interactive, Limited"
        return
    }

    $action = New-ScheduledTaskAction -Execute $node -Argument $argLine -WorkingDirectory $REPO_DIR
    $trigger = New-ScheduledTaskTrigger -Daily -At $Plan.At
    # Limited, not Highest: the job needs git, node and rclone, none of which
    # need administrator rights.
    $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME `
        -LogonType Interactive -RunLevel Limited
    # A full dry run over all five repos took about a minute on 2026-12-10;
    # an hour covers a slow first push of every stash.
    $settings = New-ScheduledTaskSettingsSet `
        -StartWhenAvailable `
        -MultipleInstances IgnoreNew `
        -ExecutionTimeLimit (New-TimeSpan -Hours 1)

    $existing = Get-ScheduledTask -TaskName $Plan.Name -ErrorAction SilentlyContinue
    if ($null -ne $existing) {
        Set-ScheduledTask -TaskName $Plan.Name -Action $action -Trigger $trigger `
            -Principal $principal -Settings $settings | Out-Null
        Write-Output "  updated: $($Plan.Name)"
    }
    else {
        Register-ScheduledTask -TaskName $Plan.Name -Action $action -Trigger $trigger `
            -Principal $principal -Settings $settings `
            -Description "Nightly HP-laptop backup (front-office#399): $($Plan.Why). See tools/hp_backup/README.md." | Out-Null
        Write-Output "  registered: $($Plan.Name)"
    }
}

function Invoke-Registration {
    param([switch] $DryRun, [switch] $Push, [switch] $Unregister)

    if (-not (Test-Path $JOB_SCRIPT)) {
        throw "Cannot find $JOB_SCRIPT -- run this from the aggregator checkout."
    }
    $plan = Get-BackupTaskPlan

    if ($Unregister) {
        if ($DryRun) { Write-Output "  would unregister: $($plan.Name)"; return }
        Unregister-ScheduledTask -TaskName $plan.Name -Confirm:$false -ErrorAction SilentlyContinue
        Write-Output "  unregistered: $($plan.Name)"
        return
    }

    Write-Output "=== HP backup task$(if ($DryRun) { ' (DRY RUN, nothing applied)' })"
    Register-BackupTask -Plan $plan -DryRun:$DryRun -Push:$Push
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Registration -DryRun:$DryRun -Push:$Push -Unregister:$Unregister
}
