<#
    Slot guard: skip a scheduled slot that already completed successfully in
    the last few hours (Task Scheduler's StartWhenAvailable catch-up can run
    one twice after a reboot). Shared by run_refresh_slot.ps1 (slots B and C,
    and run_slot_a.ps1 through it). Defines functions only.

    A stamp is <workspace>\.slot-stamps\<key>.stamp: outside every repo, so it
    is never tracked and survives reboots. It is removed when a run starts and
    written only when that run succeeds.

    The guard fails open: a missing, unreadable or future-dated stamp, or any
    error in here, means "run".

    Tests: tools/test_slot_guard.ps1
#>

# Hours after a successful run during which the same slot is skipped. Each has
# to cover a catch-up shortly after a run and stay far below the 24 h to the
# next regular run, including one that follows a late or manual run.
$SLOT_GUARD_HOURS = @{ A = 3; B = 4; C = 4 }
$SLOT_GUARD_MAX_HOURS = 20

function Resolve-SlotGuardHours {
    # A negative value means "the slot's default"; 0 turns the guard off.
    param([string] $Slot, [double] $Hours)
    if ($Hours -lt 0) { return [double] $SLOT_GUARD_HOURS[$Slot] }
    return $Hours
}

function Get-SlotGuardPath {
    param([string] $Root, [string] $Key)
    $name = ($Key -replace '[^A-Za-z0-9._-]', '_') + '.stamp'
    return (Join-Path (Join-Path $Root '.slot-stamps') $name)
}

function Get-SlotGuardSkipReason {
    <# Why this run should be skipped, or $null to run it. #>
    param([string] $Root, [string] $Key, [double] $WindowHours)
    try {
        $hours = [Math]::Min($WindowHours, $SLOT_GUARD_MAX_HOURS)
        if ($hours -le 0) { return $null }
        $path = Get-SlotGuardPath -Root $Root -Key $Key
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
        $text = [System.IO.File]::ReadAllText($path)
        if ($text -notmatch '(?m)^completed_utc=(\S+)') { return $null }
        $done = [DateTime]::ParseExact($Matches[1], 'o', [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
        $age = ([DateTime]::UtcNow - $done).TotalHours
        if ($age -lt 0 -or $age -ge $hours) { return $null }
        $log = if ($text -match '(?m)^log=(\S.*?)\s*$') { ", log $($Matches[1])" } else { '' }
        return ('deferring to the successful run that finished {0:yyyy-MM-dd HH:mm} local ({1:N0} min ago{2}); window {3} h' -f `
                $done.ToLocalTime(), ($age * 60), $log, $hours)
    }
    catch { return $null }
}

function Clear-SlotGuardStamp {
    param([string] $Root, [string] $Key)
    try {
        $path = Get-SlotGuardPath -Root $Root -Key $Key
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force -ErrorAction Stop }
    }
    catch { Write-Host "slot guard: WARNING could not remove the old stamp for $Key ($($_.Exception.Message))" }
}

function Set-SlotGuardStamp {
    <# Records that $Key just completed successfully. Never throws: a stamp
       that cannot be written must not turn a good run into a failed one.
       $StartedUtc is when the run started, for callers that need it later. #>
    param([string] $Root, [string] $Key, [string] $LogName = '', [Nullable[DateTime]] $StartedUtc = $null)
    try {
        $path = Get-SlotGuardPath -Root $Root -Key $Key
        New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force -ErrorAction Stop | Out-Null
        $lines = @("completed_utc=$([DateTime]::UtcNow.ToString('o'))", "log=$LogName")
        if ($StartedUtc) { $lines += "started_utc=$($StartedUtc.ToString('o'))" }
        Set-Content -LiteralPath $path -Encoding utf8 -ErrorAction Stop -Value $lines
    }
    catch { Write-Host "slot guard: WARNING could not record the stamp for $Key ($($_.Exception.Message))" }
}

function Get-SlotGuardStarted {
    <# When the last successful run of $Key started (UTC), or $null when there
       is no stamp, it does not say, or it cannot be read. #>
    param([string] $Root, [string] $Key)
    try {
        $text = [System.IO.File]::ReadAllText((Get-SlotGuardPath -Root $Root -Key $Key))
        if ($text -notmatch '(?m)^started_utc=(\S+)') { return $null }
        return [DateTime]::ParseExact($Matches[1], 'o', [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
    }
    catch { return $null }
}

function Enter-SlotGuard {
    <# Call at the start of a full run. $true: skip it (one line is logged).
       $false: run it; the old stamp is removed so that a run which fails or
       is interrupted leaves none and the retry is not skipped. #>
    param([string] $Root, [string] $Key, [double] $WindowHours, [switch] $Force)
    if (-not $Force) {
        $why = Get-SlotGuardSkipReason -Root $Root -Key $Key -WindowHours $WindowHours
        if ($why) {
            Write-Host ('[{0:HH:mm:ss}] slot guard: SKIPPED {1}, {2}. Use -Force to run anyway.' -f (Get-Date), $Key, $why)
            return $true
        }
    }
    Clear-SlotGuardStamp -Root $Root -Key $Key
    return $false
}
