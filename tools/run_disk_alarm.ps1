<#
.SYNOPSIS
    Scheduled disk-space alarm: posts a Discord alert when the drive that holds
    the workspace runs low.

.DESCRIPTION
    On 2026-12-11 the drive fell from 61.5 GB to 3.3 GB free in about a day
    (about 130 new worktrees, most with their own node_modules). Nothing
    warned anyone; an NBA pipeline run then died with "No space left on
    device" and truncated four cache files.

    Every run reads the free space and sorts it into a level:
      ok        at or above -WarnGB (default 40)
      low       below -WarnGB
      critical  below -CriticalGB (default 15)
    It alerts when the level gets worse than it was on the last run (ok to
    low, low to critical, ok to critical), using the same Discord path as the
    slots (Send-SlotFailureAlert in run_refresh_slot.ps1, dot-sourced here).
    It does not repeat an alert while the level is unchanged. When space
    recovers the level drops back without an alert, so the next fall alerts
    again. A drive that cannot be read alerts once, as level "unknown".

    The last level is kept in <workspace>\.disk-alarm\level.txt, outside every
    repo. One line per run is appended to <LogDir>\disk-alarm.log.

    Owner registers it (this script never touches Task Scheduler):

      $a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -ExecutionPolicy Bypass -File "<aggregator checkout>\tools\run_disk_alarm.ps1" -LogDir "<aggregator checkout>\logs"'
      $t = New-ScheduledTaskTrigger -Once -At 00:05 -RepetitionInterval (New-TimeSpan -Minutes 30)
      Register-ScheduledTask -TaskName 'Front Office Disk Alarm' -Action $a -Trigger $t

    -DryRun prints the alert instead of posting it and does not save the
    level. -FreeGB stands in for the measured value, which is the forced
    check:
      powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_disk_alarm.ps1 -DryRun -FreeGB 10
#>
[CmdletBinding()]
param(
    [string] $LogDir = '',
    [switch] $DryRun,
    [double] $WarnGB = 40,
    [double] $CriticalGB = 15,
    # Drive letter to watch. Default: the drive the workspace is on.
    [string] $Drive = '',
    # Test hook: use this free-space figure instead of measuring.
    [double] $FreeGB = -1
)

# run_refresh_slot.ps1's param block binds in this scope when dot-sourced
# (its $DryRun, $LogDir); copy ours first.
$script:D = @{
    LogDir = $LogDir; DryRun = [bool] $DryRun; WarnGB = $WarnGB; CriticalGB = $CriticalGB
    Drive = $Drive; FreeGB = $FreeGB
}

. (Join-Path $PSScriptRoot 'run_refresh_slot.ps1')

$DISK_ALARM_TITLE = 'Front Office Disk Space Low'
$DISK_ALARM_RANK = @{ ok = 0; low = 1; critical = 2; unknown = 3 }

function Get-DiskAlarmLevel {
    <# 'ok', 'low' or 'critical' for a free-space figure in GB; 'unknown' when it could not be read (negative). Pure. #>
    param([double] $FreeGB, [double] $WarnGB, [double] $CriticalGB)
    if ($FreeGB -lt 0) { return 'unknown' }
    if ($FreeGB -lt $CriticalGB) { return 'critical' }
    if ($FreeGB -lt $WarnGB) { return 'low' }
    return 'ok'
}

function Test-DiskAlarmShouldAlert {
    <# True when the level is worse than the last one seen. An unreadable or missing last level counts as 'ok'. Pure. #>
    param([string] $Previous, [string] $Current)
    $prev = if ($DISK_ALARM_RANK.ContainsKey([string] $Previous)) { $DISK_ALARM_RANK[[string] $Previous] } else { 0 }
    return ($DISK_ALARM_RANK[$Current] -gt $prev)
}

function Get-DiskAlarmStatePath {
    param([string] $Root)
    return (Join-Path (Join-Path $Root '.disk-alarm') 'level.txt')
}

function Read-DiskAlarmLevel {
    param([string] $Root)
    $path = Get-DiskAlarmStatePath -Root $Root
    if (-not (Test-Path -LiteralPath $path)) { return 'ok' }
    try {
        $text = [string] (Get-Content -LiteralPath $path -TotalCount 1 -ErrorAction Stop)
        $text = $text.Trim()
        if ($DISK_ALARM_RANK.ContainsKey($text)) { return $text }
    }
    catch { }
    return 'ok'
}

function Save-DiskAlarmLevel {
    param([string] $Root, [string] $Level)
    $path = Get-DiskAlarmStatePath -Root $Root
    New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null
    Set-Content -LiteralPath $path -Value $Level -Encoding ascii
}

function Get-DiskFreeGB {
    <# Free space in GB on a drive letter, or -1 when it cannot be read. #>
    param([string] $DriveLetter)
    try {
        $info = New-Object System.IO.DriveInfo ($DriveLetter.TrimEnd(':', '\') + ':\')
        if (-not $info.IsReady) { return -1 }
        return [math]::Round($info.AvailableFreeSpace / 1GB, 1)
    }
    catch { return -1 }
}

function Get-DiskAlarmMessage {
    <# The one-line reason put in the alert. Pure. #>
    param([string] $Level, [double] $FreeGB, [string] $DriveLetter, [double] $WarnGB, [double] $CriticalGB)
    if ($Level -eq 'unknown') { return "could not read free space on ${DriveLetter}:" }
    $limit = if ($Level -eq 'critical') { $CriticalGB } else { $WarnGB }
    return ("{0}: has {1} GB free, below the {2} GB {3} level" -f $DriveLetter, $FreeGB, $limit, $Level)
}

function Invoke-DiskAlarm {
    $root = $WORKSPACE_ROOT
    $letter = if ($script:D.Drive) { $script:D.Drive.TrimEnd(':', '\') }
              else { ([System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($root))).TrimEnd(':', '\') }
    $free = if ($script:D.FreeGB -ge 0) { $script:D.FreeGB } else { Get-DiskFreeGB -DriveLetter $letter }
    $level = Get-DiskAlarmLevel -FreeGB $free -WarnGB $script:D.WarnGB -CriticalGB $script:D.CriticalGB
    $previous = Read-DiskAlarmLevel -Root $root
    $alert = Test-DiskAlarmShouldAlert -Previous $previous -Current $level

    $line = "{0} drive={1} free_gb={2} level={3} previous={4} alert={5}" -f `
        (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'), $letter, $free, $level, $previous, $alert
    Write-Host $line
    if ($script:D.LogDir) {
        if (-not (Test-Path $script:D.LogDir)) { New-Item -ItemType Directory -Path $script:D.LogDir -Force | Out-Null }
        Add-Content -LiteralPath (Join-Path $script:D.LogDir 'disk-alarm.log') -Value $line -Encoding ascii
    }

    if ($alert) {
        $reason = Get-DiskAlarmMessage -Level $level -FreeGB $free -DriveLetter $letter `
            -WarnGB $script:D.WarnGB -CriticalGB $script:D.CriticalGB
        Send-SlotFailureAlert -Slot 'disk' -Title $DISK_ALARM_TITLE -FailedSteps @($reason) `
            -LogFileName $(if ($script:D.LogDir) { 'disk-alarm.log' } else { '' }) -WhatIfOnly:$script:D.DryRun
    }
    if (-not $script:D.DryRun) { Save-DiskAlarmLevel -Root $root -Level $level }
    # Exit 0 unless the drive could not be read: a low disk is reported by the
    # alert, not by a failed task.
    if ($level -eq 'unknown') { return 1 }
    return 0
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-DiskAlarm)
}
