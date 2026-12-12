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
    It alerts when the level gets worse than the last readable level (ok to
    low, low to critical, ok to critical). It does not repeat an alert while
    the level is unchanged. When space recovers the level drops back without
    an alert, so the next fall alerts again.

    UNREADABLE DRIVE. "unknown" is not a level and is not in the ordering. It
    alerts once (and exits 1), then stays quiet until a readable value
    returns. The saved level is NOT changed by it, so critical, unknown,
    critical stays quiet at the end (it never stopped being critical), while
    ok, unknown, critical alerts for the critical. A later low or critical can
    never be masked by an earlier unreadable run.

    THE ALARM MUST WORK WHEN THE DISK IS FULL. So, in this order:
      1. Compute the level. Nothing here writes to disk.
      2. Post the alert. It is posted directly from this script (same wording
         and webhook redaction as Send-SlotFailureAlert in run_refresh_slot.ps1,
         whose Resolve-DiscordWebhook finds the address) so the script learns
         whether it was delivered; Send-SlotFailureAlert returns nothing.
      3. Only after a delivered alert, save the new level. A missing webhook
         or a failed post leaves the saved level as it was, so the next run
         tries again, and the run exits 1 so Task Scheduler history shows it.
      4. Append one line to the log, best effort: a failed log write is
         reported on the console and never stops the run or changes its exit.
    State-save order: the save comes after the post because an alert that
    cannot be posted must not be recorded. The cost is that a save failure
    after a delivered alert would repeat that alert every 30 minutes. To make
    that visible instead of silent: before posting, the script test-writes the
    state file, and if that fails the alert text says "state not saved, this
    alert will repeat every run"; if the save after the post fails the run says
    so on the console and in the log and exits 2. The main function never
    throws; an unexpected error exits 3.

    If run_refresh_slot.ps1 fails to load, the script still computes the level,
    posts through its own copy of the post code (webhook read from the
    environment only), says so, and exits 1.

    The last readable level is kept in <workspace>\.disk-alarm\level.txt
    (line 1: ok, low or critical; optional line 2: "unknown-alerted"), outside
    every repo. One line per run is appended to <LogDir>\disk-alarm.log.

    Exit codes: 0 fine; 1 drive unreadable, alert not delivered, or the helper
    file failed to load; 2 state could not be saved; 3 unexpected error.

    Known limit: two runs at the same moment (a slow run overlapping the next
    30-minute start) are not locked against each other and could both alert.
    The log is not rotated.

    TEST HOOK: if FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE names a file, the alert
    payload is appended to it instead of being posted, and counts as delivered.
    tools/test_disk_alarm.ps1 uses it to test success without the network.
    Leave it unset in production.

    Owner registers it (this script never touches Task Scheduler). The owner
    also chooses the principal (the account must be able to read the webhook,
    from the environment or its .Renviron, and write the workspace); pass it
    with -Principal. -RepetitionDuration is there because older PowerShell
    needs it to keep repeating (about ten years here; re-register before then):

      $a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "<aggregator checkout>\tools\run_disk_alarm.ps1" -LogDir "<aggregator checkout>\logs"'
      $t = New-ScheduledTaskTrigger -Once -At 00:05 -RepetitionInterval (New-TimeSpan -Minutes 30) -RepetitionDuration (New-TimeSpan -Days 3650)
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

# Non-interactive git for anything this starts (front-office#330);
# tools/test_git_noninteractive.ps1 requires it before anything else.
. (Join-Path $PSScriptRoot 'git_noninteractive.ps1')

# Alert helpers. If this fails the alarm must still run (see .DESCRIPTION), so
# the failure is kept, not thrown. Dot-sourcing leaves strict mode and
# $ErrorActionPreference = 'Stop' on; everything below copes with that.
$script:LoadError = ''
try { . (Join-Path $PSScriptRoot 'run_refresh_slot.ps1') }
catch { $script:LoadError = $_.Exception.Message }

$DISK_ALARM_TITLE = 'Front Office Disk Space Low'
# Readable levels only. "unknown" is deliberately not here.
$DISK_ALARM_RANK = @{ ok = 0; low = 1; critical = 2 }
$DISK_ALARM_PAYLOAD_ENV = 'FRONT_OFFICE_DISK_ALARM_PAYLOAD_FILE'

function Write-DiskAlarmLine {
    param([string] $Message)
    Write-Host ("[{0:HH:mm:ss}] {1}" -f (Get-Date), $Message)
}

function Get-DiskAlarmLevel {
    <# 'ok', 'low' or 'critical' for a free-space figure in GB; 'unknown' when it could not be read (negative). Pure. #>
    param([double] $FreeGB, [double] $WarnGB, [double] $CriticalGB)
    if ($FreeGB -lt 0) { return 'unknown' }
    if ($FreeGB -lt $CriticalGB) { return 'critical' }
    if ($FreeGB -lt $WarnGB) { return 'low' }
    return 'ok'
}

function Test-DiskAlarmShouldAlert {
    <# True when the readable level is worse than the last readable one. An unrecognised last level counts as 'ok'.
       'unknown' is never worse than anything here (see Test-DiskAlarmUnknownShouldAlert). Pure. #>
    param([string] $Previous, [string] $Current)
    if (-not $DISK_ALARM_RANK.ContainsKey([string] $Current)) { return $false }
    $prev = if ($DISK_ALARM_RANK.ContainsKey([string] $Previous)) { $DISK_ALARM_RANK[[string] $Previous] } else { 0 }
    return ($DISK_ALARM_RANK[[string] $Current] -gt $prev)
}

function Test-DiskAlarmUnknownShouldAlert {
    <# An unreadable drive alerts once until a readable value returns. Pure. #>
    param([bool] $UnknownAlerted)
    return (-not $UnknownAlerted)
}

function Get-DiskAlarmStatePath {
    param([string] $Root)
    return (Join-Path (Join-Path $Root '.disk-alarm') 'level.txt')
}

function Read-DiskAlarmState {
    <# @{ Level = last readable level; UnknownAlerted = bool; Exists = bool }. Missing or corrupt reads as ok. #>
    param([string] $Root)
    $state = @{ Level = 'ok'; UnknownAlerted = $false; Exists = $false }
    $path = Get-DiskAlarmStatePath -Root $Root
    try {
        if (-not (Test-Path -LiteralPath $path)) { return $state }
        $lines = @(Get-Content -LiteralPath $path -TotalCount 2 -ErrorAction Stop)
        $state.Exists = $true
        if ($lines.Count -ge 1) {
            $first = ([string] $lines[0]).Trim()
            if ($DISK_ALARM_RANK.ContainsKey($first)) { $state.Level = $first }
        }
        if ($lines.Count -ge 2 -and ([string] $lines[1]).Trim() -eq 'unknown-alerted') { $state.UnknownAlerted = $true }
    }
    catch { }
    return $state
}

function Read-DiskAlarmLevel {
    param([string] $Root)
    return (Read-DiskAlarmState -Root $Root).Level
}

function Save-DiskAlarmLevel {
    <# Throws when the file cannot be written; the caller decides what that means. #>
    param([string] $Root, [string] $Level, [switch] $UnknownAlerted)
    $path = Get-DiskAlarmStatePath -Root $Root
    New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force -ErrorAction Stop | Out-Null
    $content = @($Level)
    if ($UnknownAlerted) { $content += 'unknown-alerted' }
    Set-Content -LiteralPath $path -Value $content -Encoding ascii -ErrorAction Stop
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

function Get-DiskAlarmWebhook {
    <# The Discord address, or ''. Uses Resolve-DiscordWebhook from run_refresh_slot.ps1 when it loaded;
       otherwise (or if it fails) reads the same environment variables itself. #>
    if (Get-Command Resolve-DiscordWebhook -ErrorAction SilentlyContinue) {
        try { return [string] (Resolve-DiscordWebhook) } catch { }
    }
    foreach ($name in 'FRONT_OFFICE_DISCORD_WEBHOOK', 'DISCORD_WEBHOOK', 'DISCORD_WEBHOOK_URL') {
        $val = [Environment]::GetEnvironmentVariable($name)
        if ($val -and $val.Trim()) { return $val.Trim() }
    }
    return ''
}

function Send-DiskAlarmPost {
    <# Posts the alert and says whether it was delivered: @{ Delivered = bool; Detail = string }. Never throws.
       Same body as Send-SlotFailureAlert; error text has the webhook address redacted. #>
    param([string] $Title, [string] $Summary, [string] $LogFileName = '')
    $webhook = ''
    try {
        $stampUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss UTC')
        $bodyText = "**$Title**`n- **Failed**: ``$Summary```n- **Time**: $stampUtc"
        if ($LogFileName) { $bodyText += "`n- **Log**: ``$LogFileName``" }
        $payload = (@{ content = $bodyText } | ConvertTo-Json -Depth 4 -Compress)

        $hook = [Environment]::GetEnvironmentVariable($DISK_ALARM_PAYLOAD_ENV)
        if ($hook) {
            Add-Content -LiteralPath $hook -Value $payload -Encoding ascii -ErrorAction Stop
            return @{ Delivered = $true; Detail = 'payload written to the test file' }
        }
        $webhook = Get-DiskAlarmWebhook
        if (-not $webhook) { return @{ Delivered = $false; Detail = 'no Discord webhook configured' } }
        [void] (Invoke-RestMethod -Uri $webhook -Method Post -ContentType 'application/json' -Body $payload -TimeoutSec 10 -ErrorAction Stop)
        return @{ Delivered = $true; Detail = 'posted' }
    }
    catch {
        $msg = [string] $_.Exception.Message
        if ($webhook) { $msg = $msg.Replace($webhook, '[REDACTED_WEBHOOK]') }
        # The token is in the URL path; an error may quote the path alone.
        try {
            $path = ([uri] $webhook).AbsolutePath
            if ($path -and $path.Length -gt 1) { $msg = $msg.Replace($path, '[REDACTED_PATH]') }
        } catch { }
        $msg = $msg -replace 'https://discord(?:app)?\.com/api/webhooks/\S+', '[REDACTED_WEBHOOK]'
        return @{ Delivered = $false; Detail = "Discord post failed: $msg" }
    }
}

function Write-DiskAlarmLog {
    <# Best effort: a log that cannot be written never stops the alarm. Returns $true when written. #>
    param([string] $Line)
    if (-not $script:D.LogDir) { return $true }
    try {
        if (-not (Test-Path -LiteralPath $script:D.LogDir)) {
            New-Item -ItemType Directory -Path $script:D.LogDir -Force -ErrorAction Stop | Out-Null
        }
        Add-Content -LiteralPath (Join-Path $script:D.LogDir 'disk-alarm.log') -Value $Line -Encoding ascii -ErrorAction Stop
        return $true
    }
    catch {
        Write-DiskAlarmLine "  could not write the log (continuing): $($_.Exception.Message)"
        return $false
    }
}

function Get-DiskAlarmRoot {
    if ((Get-Variable -Name WORKSPACE_ROOT -Scope Script -ErrorAction SilentlyContinue) -and $script:WORKSPACE_ROOT) { return $script:WORKSPACE_ROOT }
    if ($env:FRONT_OFFICE_ROOT) { return $env:FRONT_OFFICE_ROOT }
    return (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
}

function Invoke-DiskAlarmCore {
    $exitCode = 0
    $root = Get-DiskAlarmRoot
    $letter = if ($script:D.Drive) { $script:D.Drive.TrimEnd(':', '\') }
              else { ([System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($root))).TrimEnd(':', '\', '/') }
    $free = if ($script:D.FreeGB -ge 0) { $script:D.FreeGB } else { Get-DiskFreeGB -DriveLetter $letter }
    $level = Get-DiskAlarmLevel -FreeGB $free -WarnGB $script:D.WarnGB -CriticalGB $script:D.CriticalGB
    $state = Read-DiskAlarmState -Root $root
    $previous = $state.Level

    if ($level -eq 'unknown') {
        $alert = Test-DiskAlarmUnknownShouldAlert -UnknownAlerted $state.UnknownAlerted
        $exitCode = 1   # an unreadable drive is a fault the task history should show
    }
    else {
        $alert = Test-DiskAlarmShouldAlert -Previous $previous -Current $level
    }

    $line = "{0} drive={1} free_gb={2} level={3} previous={4} alert={5}" -f `
        (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'), $letter, $free, $level, $previous, $alert
    Write-Host $line
    if ($script:LoadError) {
        Write-DiskAlarmLine "  run_refresh_slot.ps1 failed to load: $($script:LoadError). Continuing with the built-in alert code."
        $exitCode = 1
    }

    $delivered = $null
    $saved = $true
    $note = ''
    if ($alert) {
        $reason = Get-DiskAlarmMessage -Level $level -FreeGB $free -DriveLetter $letter `
            -WarnGB $script:D.WarnGB -CriticalGB $script:D.CriticalGB
        if ($script:D.DryRun) {
            Write-Host "  would post Discord failure alert: ${DISK_ALARM_TITLE}: $reason"
        }
        else {
            # Probe the state file first: if it cannot be written, say so in the
            # alert, because it will repeat every run until that is fixed.
            try { Save-DiskAlarmLevel -Root $root -Level $previous -UnknownAlerted:$state.UnknownAlerted }
            catch { $reason += ' (state not saved: this alert will repeat every run until the disk is fixed)' }
            $result = Send-DiskAlarmPost -Title $DISK_ALARM_TITLE -Summary $reason `
                -LogFileName $(if ($script:D.LogDir) { 'disk-alarm.log' } else { '' })
            $delivered = [bool] $result.Delivered
            $note = [string] $result.Detail
            if ($delivered) { Write-DiskAlarmLine "  alert delivered ($note)" }
            else {
                Write-DiskAlarmLine "  ALERT NOT DELIVERED: $note. The saved level is unchanged, so the next run tries again."
                $exitCode = 1
            }
        }
    }

    if (-not $script:D.DryRun) {
        # Decide what to record. A worse level or the unknown flag is recorded
        # only once its alert was delivered; everything else is recorded freely.
        $newLevel = $previous; $newUnknown = $state.UnknownAlerted; $mustSave = -not $state.Exists
        if ($level -eq 'unknown') {
            if ($alert -and $delivered) { $newUnknown = $true; $mustSave = $true }
        }
        else {
            if (-not $alert -or $delivered) { $newLevel = $level; $newUnknown = $false }
            if ($newLevel -ne $previous -or $newUnknown -ne $state.UnknownAlerted) { $mustSave = $true }
        }
        if ($mustSave) {
            try { Save-DiskAlarmLevel -Root $root -Level $newLevel -UnknownAlerted:$newUnknown }
            catch {
                $saved = $false
                $detail = "state not saved ($($_.Exception.Message))"
                if ($alert -and $delivered) { $detail += '; the alert was delivered and will repeat on the next run' }
                Write-DiskAlarmLine "  $detail"
                $note = ($note + ' ' + $detail).Trim()
                $exitCode = 2
            }
        }
    }

    $logLine = "$line delivered=$delivered saved=$saved exit=$exitCode"
    if ($note) { $logLine += " note=$note" }
    [void] (Write-DiskAlarmLog -Line $logLine)
    return $exitCode
}

function Invoke-DiskAlarm {
    <# Never throws. Returns the exit code (see .DESCRIPTION). #>
    try { return [int] (Invoke-DiskAlarmCore) }
    catch {
        try { Write-DiskAlarmLine "disk alarm failed unexpectedly: $($_.Exception.Message)" } catch { }
        return 3
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-DiskAlarm)
}
