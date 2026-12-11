<#
.SYNOPSIS
    Fails if a scheduled entry point skips the non-interactive git helper
    (front-office#330), and tests the helper itself.

.DESCRIPTION
    Shared file: the same copy is in the aggregator and in all four sport
    repos, beside tools/git_noninteractive.ps1 and tools/git_noninteractive.cmd.

    1. Entry points. Every scheduled entry point in this repo must load the
       helper before it starts git or any child process that might (Rscript,
       powershell, node, gh, another .bat). Entry points are found by name,
       so a new one is covered without editing this file:
         - repo root:          *.bat, *.cmd, schedule_*.ps1
         - tools/, scripts/:   schedule_*.bat|cmd|ps1, run_*.ps1
       A .bat loads it with   call "%~dp0tools\git_noninteractive.cmd"
       A .ps1 loads it with   . (Join-Path $PSScriptRoot 'git_noninteractive.ps1')
       (adjust the relative path to where the entry point lives).
       Comment lines and .bat echo lines are ignored when finding the first
       child process.
    2. The check above, run against fixture files, so it is known to fail
       when an entry point skips the helper.
    3. Dot-sourcing git_noninteractive.ps1 sets GIT_ASK_YESNO and
       GIT_TERMINAL_PROMPT=0. On Windows, git_noninteractive.cmd sets the
       same values, and GIT_ASK_YESNO is a full path to an existing false.exe.

    Runs with Windows PowerShell 5.1 or PowerShell 7 (CI: pwsh on ubuntu).

    powershell -NoProfile -ExecutionPolicy Bypass -File tools\test_git_noninteractive.ps1
#>
[CmdletBinding()]
param(
    # Repo to check. Defaults to the repo this file is in.
    [string] $Root = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
$onWindows = [System.IO.Path]::DirectorySeparatorChar -eq '\'

$script:failures = 0
function Assert-That {
    param([string] $Label, [bool] $Condition)
    if ($Condition) { Write-Host "[PASS] $Label" }
    else { Write-Host "[FAIL] $Label"; $script:failures++ }
}

function Get-ScheduledEntryPoint {
    param([string] $RepoRoot)
    $found = @()
    $found += @(Get-ChildItem -LiteralPath $RepoRoot -File | Where-Object {
        $_.Name -match '(?i)^.+\.(bat|cmd)$' -or $_.Name -match '(?i)^schedule_.+\.ps1$' })
    foreach ($sub in @('tools', 'scripts')) {
        $dir = Join-Path $RepoRoot $sub
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) { continue }
        $found += @(Get-ChildItem -LiteralPath $dir -File | Where-Object {
            $_.Name -match '(?i)^schedule_.+\.(bat|cmd|ps1)$' -or $_.Name -match '(?i)^run_.+\.ps1$' })
    }
    return @($found | Sort-Object FullName)
}

function Test-EntryPointUsesHelper {
    <# Returns $null when the file loads the helper before any child process, else the reason. #>
    param([string] $Path)
    $isBat = $Path -match '(?i)\.(bat|cmd)$'
    $lines = @(Get-Content -LiteralPath $Path)
    $helperAt = -1
    $childAt = -1
    $inBlockComment = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = [string] $lines[$i]
        if ($isBat) {
            if ($line -match '(?i)^\s*@?(rem(\s|$)|::|echo(\s|\.|$))') { continue }
            if ($helperAt -lt 0 -and $line -match '(?i)^\s*@?call\s+"[^"]*git_noninteractive\.cmd"') { $helperAt = $i; continue }
            if ($childAt -lt 0 -and (
                    $line -match '(?i)(^|[\s(''"`&|\\/])(git|gh|rscript|node|npm|npx|powershell|pwsh)(\.exe)?(["''\s)]|$)' -or
                    $line -match '(?i)[%!]RSCRIPT[%!]' -or
                    $line -match '(?i)^\s*@?call\s')) { $childAt = $i }
        } else {
            if ($inBlockComment) { if ($line -match '#>') { $inBlockComment = $false }; continue }
            if ($line -match '^\s*<#') { if ($line -notmatch '#>') { $inBlockComment = $true }; continue }
            if ($line -match '^\s*#') { continue }
            if ($helperAt -lt 0 -and $line -match '(?i)^\s*\.\s+.*git_noninteractive\.ps1') { $helperAt = $i; continue }
            if ($childAt -lt 0 -and (
                    $line -match '(?i)(^|[&(|;{=]\s*)(git|gh|rscript|node|npm|npx|powershell|pwsh)(\.exe)?(\s|$|\))' -or
                    $line -match '(?i)Start-Process|&\s*["''$]')) { $childAt = $i }
        }
    }
    $how = if ($isBat) { 'call "...\git_noninteractive.cmd"' } else { ". ...git_noninteractive.ps1" }
    if ($helperAt -lt 0) { return "never loads the helper ($how)" }
    if ($childAt -ge 0 -and $childAt -lt $helperAt) {
        return "line $($childAt + 1) starts a child process before the helper is loaded on line $($helperAt + 1): $($lines[$childAt].Trim())"
    }
    return $null
}

$savedAsk = $env:GIT_ASK_YESNO
$savedPrompt = $env:GIT_TERMINAL_PROMPT
$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ('fo330-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
try {
    # --- 1. every scheduled entry point in this repo -----------------------
    $entryPoints = @(Get-ScheduledEntryPoint -RepoRoot $Root)
    Assert-That "found scheduled entry points under $Root ($($entryPoints.Count))" ($entryPoints.Count -gt 0)
    foreach ($ep in $entryPoints) {
        $rel = $ep.FullName.Substring($Root.TrimEnd('\', '/').Length + 1)
        $why = Test-EntryPointUsesHelper -Path $ep.FullName
        Assert-That "$rel loads the non-interactive git helper first$(if ($why) { ": $why" })" (-not $why)
    }

    # --- 2. the check fails when it should ----------------------------------
    New-Item -ItemType Directory -Path $scratch -Force | Out-Null
    $fixtures = [ordered]@{
        'good.bat'          = @('@echo off', 'setlocal', 'rem git status in a comment is fine', 'echo git is fine in an echo', 'call "%~dp0tools\git_noninteractive.cmd"', 'git fetch origin main')
        'missing.bat'       = @('@echo off', 'setlocal', 'cd /d "%~dp0"', '%RSCRIPT% run.R')
        'late.bat'          = @('@echo off', 'for /f "delims=" %%B in (''git rev-parse HEAD'') do set H=%%B', 'call "%~dp0tools\git_noninteractive.cmd"')
        'late_rscript.bat'  = @('@echo off', '"C:\R\bin\Rscript.exe" run.R', 'call "%~dp0tools\git_noninteractive.cmd"')
        'good.ps1'          = @('<#', '  git fetch in help text is fine', '#>', 'param([switch] $DryRun)', '# & git status in a comment is fine', ". (Join-Path `$PSScriptRoot 'git_noninteractive.ps1')", '& git -C $dir fetch')
        'missing.ps1'       = @('param()', 'Write-Host hi')
        'late.ps1'          = @('param()', '$b = (& git rev-parse HEAD)', ". (Join-Path `$PSScriptRoot 'git_noninteractive.ps1')")
        'late_process.ps1'  = @('param()', 'Start-Process -FilePath $Rscript -Wait', ". (Join-Path `$PSScriptRoot 'git_noninteractive.ps1')")
    }
    foreach ($name in $fixtures.Keys) {
        $p = Join-Path $scratch $name
        Set-Content -LiteralPath $p -Value $fixtures[$name]
        $why = Test-EntryPointUsesHelper -Path $p
        if ($name -like 'good*') { Assert-That "fixture $name passes the check" (-not $why) }
        else { Assert-That "fixture $name fails the check ($why)" ([bool] $why) }
    }
    $fixtureRoot = Join-Path $scratch 'repo'
    foreach ($f in @('schedule_daily.bat', 'other.cmd', 'schedule_weekly.ps1', 'notes.ps1', 'tools/schedule_slot_c.bat', 'tools/run_refresh_slot.ps1', 'tools/ff_main.bat', 'scripts/run_pipeline_task.ps1', 'web/run_x.ps1')) {
        $p = Join-Path $fixtureRoot $f
        New-Item -ItemType Directory -Path (Split-Path -Parent $p) -Force | Out-Null
        Set-Content -LiteralPath $p -Value 'x'
    }
    $names = @(Get-ScheduledEntryPoint -RepoRoot $fixtureRoot | ForEach-Object { $_.Name }) -join ','
    Assert-That "entry points are found by name ($names)" (
        $names -eq 'other.cmd,schedule_daily.bat,schedule_weekly.ps1,run_pipeline_task.ps1,run_refresh_slot.ps1,schedule_slot_c.bat')

    # --- 3. the helpers set the variables ------------------------------------
    Remove-Item Env:GIT_ASK_YESNO -ErrorAction SilentlyContinue
    Remove-Item Env:GIT_TERMINAL_PROMPT -ErrorAction SilentlyContinue
    . (Join-Path $PSScriptRoot 'git_noninteractive.ps1')
    Assert-That 'dot-sourcing git_noninteractive.ps1 sets GIT_TERMINAL_PROMPT=0' ($env:GIT_TERMINAL_PROMPT -eq '0')
    Assert-That 'dot-sourcing git_noninteractive.ps1 sets GIT_ASK_YESNO' ([bool] $env:GIT_ASK_YESNO)
    if ($onWindows) {
        $psAsk = $env:GIT_ASK_YESNO
        Assert-That "GIT_ASK_YESNO is a full path to an existing false.exe ($psAsk)" (
            [System.IO.Path]::IsPathRooted($psAsk) -and (Test-Path -LiteralPath $psAsk -PathType Leaf))
        $cmdHelper = Join-Path $PSScriptRoot 'git_noninteractive.cmd'
        Remove-Item Env:GIT_ASK_YESNO -ErrorAction SilentlyContinue
        Remove-Item Env:GIT_TERMINAL_PROMPT -ErrorAction SilentlyContinue
        $out = @(& cmd.exe /d /c "@echo off & call `"$cmdHelper`" & set GIT_ASK_YESNO & set GIT_TERMINAL_PROMPT")
        $cmdAsk = ($out | Where-Object { $_ -like 'GIT_ASK_YESNO=*' } | Select-Object -First 1) -replace '^GIT_ASK_YESNO=', ''
        Assert-That 'git_noninteractive.cmd sets GIT_TERMINAL_PROMPT=0' (@($out) -contains 'GIT_TERMINAL_PROMPT=0')
        Assert-That "git_noninteractive.cmd sets the same GIT_ASK_YESNO ($cmdAsk)" ($cmdAsk -eq $psAsk)
    } else {
        Write-Host '[SKIP] git_noninteractive.cmd and the false.exe path need Windows'
    }
} finally {
    $env:GIT_ASK_YESNO = $savedAsk
    $env:GIT_TERMINAL_PROMPT = $savedPrompt
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}

if ($script:failures -gt 0) { Write-Host "$($script:failures) check(s) failed"; exit 1 }
Write-Host 'all checks passed'
