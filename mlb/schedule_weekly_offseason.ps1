# ==============================================================================
# schedule_weekly_offseason.ps1 (MLB Analytics)
# PowerShell companion for the MLB Offseason Dynamics Monitor.
# Path: scripts/schedule_weekly_offseason.ps1 or repo root
#
# Cadence: Daily at 07:00 local (Slot A).
# Target task name: "MLB Analytics Schedule Weekly Offseason"
#   (Note: Task and file names are retained historically to preserve compatibility;
#   cadence is daily 07:00 local per issue #66, matching the 26h freshness gate).
#
# Flow:
#   1. Runs tools/offseason/test_dag_end_to_end.R (offline pre-build regression suite)
#   2. Runs build_offseason_monitor.R
#   3. Runs tools/publish_web.R --publish --mode=offseason
#   4. Direct aggregator workflow dispatch:
#      gh workflow run "Sync sport subtrees and deploy" --repo kailot-harris/front-office -f sports="mlb" -f deploy=true
#
# Conforms to blueprint §§ 9, 10 and zero-betting policy.
# ==============================================================================

[CmdletBinding()]
param(
    [ValidateSet('dryrun', 'publish')]
    [string]$Mode = 'publish',
    [switch]$AllowDegraded
)

$ErrorActionPreference = 'Stop'

# Non-interactive git for this run and every child it starts (front-office#330):
# without it, Git for Windows can stop an unattended run on "Deletion of
# directory ... failed. Should I try again? (y/n)". First, before anything can
# run git; tools/test_git_noninteractive.ps1 checks that.
. (Join-Path $PSScriptRoot 'tools/git_noninteractive.ps1')

$ProjectDir = $PSScriptRoot
if (-not (Test-Path (Join-Path $ProjectDir "config.R"))) {
    $ProjectDir = Split-Path -Parent $ProjectDir
}
Set-Location -Path $ProjectDir

# Defense-in-depth for git commit identity resolution under Task Scheduler
if (-not $env:HOME -and $env:USERPROFILE) {
    $env:HOME = $env:USERPROFILE
}

# Resolve MLB_DISCORD_WEBHOOK from ~/.Renviron for notifications under --vanilla
if (-not $env:MLB_DISCORD_WEBHOOK -and (Test-Path "$HOME\.Renviron")) {
    $whMatch = Get-Content "$HOME\.Renviron" | Select-String -Pattern '^MLB_DISCORD_WEBHOOK="?([^"\r\n]+)"?'
    if ($whMatch.Matches.Groups.Count -gt 1) {
        $env:MLB_DISCORD_WEBHOOK = $whMatch.Matches.Groups[1].Value
    }
}

$LogDir = Join-Path $ProjectDir "logs"
if (-not (Test-Path $LogDir)) {
    New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
}
$LogFile = Join-Path $LogDir "mlb_pipeline.log"

function Write-PipelineLog([string]$Level, [string]$Message) {
    $timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    $entry = "[$timestamp] [$Level] [schedule_weekly_offseason.ps1] $Message"
    Add-Content -Path $LogFile -Value $entry -Encoding utf8
    if ($Level -eq "ERROR") {
        Write-Error $Message
    } else {
        Write-Host $entry
    }
}

Write-PipelineLog "INFO" "=================================================================="
Write-PipelineLog "INFO" "Starting daily offseason monitor pipeline run (Mode=$Mode)..."
Write-PipelineLog "INFO" "=================================================================="

# Locate Rscript
$Rscript = "Rscript"
$rscriptCmd = Get-Command "Rscript" -ErrorAction SilentlyContinue
if (-not $rscriptCmd) {
    $knownR = "C:\Program Files\R\R-4.5.2\bin\Rscript.exe"
    if (Test-Path $knownR) {
        $Rscript = $knownR
    } else {
        $rDirs = Get-ChildItem -Path "C:\Program Files\R" -Filter "R-*" -ErrorAction SilentlyContinue
        if ($rDirs) {
            $latest = $rDirs | Sort-Object Name -Descending | Select-Object -First 1
            $candidate = Join-Path $latest.FullName "bin\Rscript.exe"
            if (Test-Path $candidate) {
                $Rscript = $candidate
            }
        }
    }
}

# Step 1: Run offline End-to-End DAG Regression Suite BEFORE building (GitHub issue #62)
Write-PipelineLog "INFO" "Step 1: Running tools/offseason/test_dag_end_to_end.R..."
$testArgs = @("--vanilla", "tools/offseason/test_dag_end_to_end.R")
$testProcess = Start-Process -FilePath $Rscript -ArgumentList $testArgs -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $LogDir "offseason_test_stdout.tmp") -RedirectStandardError (Join-Path $LogDir "offseason_test_stderr.tmp")

if (Test-Path (Join-Path $LogDir "offseason_test_stdout.tmp")) {
    Get-Content (Join-Path $LogDir "offseason_test_stdout.tmp") | Add-Content -Path $LogFile -Encoding utf8
    Remove-Item (Join-Path $LogDir "offseason_test_stdout.tmp") -Force
}
if (Test-Path (Join-Path $LogDir "offseason_test_stderr.tmp")) {
    Get-Content (Join-Path $LogDir "offseason_test_stderr.tmp") | Add-Content -Path $LogFile -Encoding utf8
    Remove-Item (Join-Path $LogDir "offseason_test_stderr.tmp") -Force
}

if ($testProcess.ExitCode -ne 0) {
    Write-PipelineLog "ERROR" "tools/offseason/test_dag_end_to_end.R failed with exit code $($testProcess.ExitCode). Halting build and publication."
    exit $testProcess.ExitCode
}

# Step 2: Execute build_offseason_monitor.R
Write-PipelineLog "INFO" "Step 2: Running build_offseason_monitor.R..."
$buildArgs = @("--vanilla", "build_offseason_monitor.R")
if ($AllowDegraded) {
    $buildArgs += "--allow-degraded"
}

$buildProcess = Start-Process -FilePath $Rscript -ArgumentList $buildArgs -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $LogDir "offseason_build_stdout.tmp") -RedirectStandardError (Join-Path $LogDir "offseason_build_stderr.tmp")

if (Test-Path (Join-Path $LogDir "offseason_build_stdout.tmp")) {
    Get-Content (Join-Path $LogDir "offseason_build_stdout.tmp") | Add-Content -Path $LogFile -Encoding utf8
    Remove-Item (Join-Path $LogDir "offseason_build_stdout.tmp") -Force
}
if (Test-Path (Join-Path $LogDir "offseason_build_stderr.tmp")) {
    Get-Content (Join-Path $LogDir "offseason_build_stderr.tmp") | Add-Content -Path $LogFile -Encoding utf8
    Remove-Item (Join-Path $LogDir "offseason_build_stderr.tmp") -Force
}

if ($buildProcess.ExitCode -ne 0) {
    Write-PipelineLog "ERROR" "build_offseason_monitor.R failed with exit code $($buildProcess.ExitCode)."
    exit $buildProcess.ExitCode
}

# Step 2b: Forecast ledger (MLB-Analytics#217): fill in results and restamp the
# live forecast_ledger.json so Step 3's freshness gates see it as current.
Write-PipelineLog "INFO" "Step 2b: Running tools/build_forecast_ledger.R..."
$ledgerProcess = Start-Process -FilePath $Rscript -ArgumentList @("--vanilla", "tools/build_forecast_ledger.R") -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $LogDir "offseason_ledger_stdout.tmp") -RedirectStandardError (Join-Path $LogDir "offseason_ledger_stderr.tmp")
foreach ($tmp in @("offseason_ledger_stdout.tmp", "offseason_ledger_stderr.tmp")) {
    if (Test-Path (Join-Path $LogDir $tmp)) {
        Get-Content (Join-Path $LogDir $tmp) | Add-Content -Path $LogFile -Encoding utf8
        Remove-Item (Join-Path $LogDir $tmp) -Force
    }
}
if ($ledgerProcess.ExitCode -ne 0) {
    Write-PipelineLog "ERROR" "tools/build_forecast_ledger.R failed with exit code $($ledgerProcess.ExitCode)."
    exit $ledgerProcess.ExitCode
}

# Step 2c: My Teams team list (front-office#316): rebuild teams_index.json, a live
# file off-season too (WEB_DATA_FILES_OFFSEASON), so Step 3's freshness gates see it
# as current. Offline: it reads tools/export_web_data.R and the published data only.
Write-PipelineLog "INFO" "Step 2c: Running tools/build_teams_index.R..."
$teamsIndexProcess = Start-Process -FilePath $Rscript -ArgumentList @("--vanilla", "tools/build_teams_index.R") -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $LogDir "offseason_teams_index_stdout.tmp") -RedirectStandardError (Join-Path $LogDir "offseason_teams_index_stderr.tmp")
foreach ($tmp in @("offseason_teams_index_stdout.tmp", "offseason_teams_index_stderr.tmp")) {
    if (Test-Path (Join-Path $LogDir $tmp)) {
        Get-Content (Join-Path $LogDir $tmp) | Add-Content -Path $LogFile -Encoding utf8
        Remove-Item (Join-Path $LogDir $tmp) -Force
    }
}
if ($teamsIndexProcess.ExitCode -ne 0) {
    Write-PipelineLog "ERROR" "tools/build_teams_index.R failed with exit code $($teamsIndexProcess.ExitCode)."
    exit $teamsIndexProcess.ExitCode
}

# Step 2d: Coaching staffs (front-office#291): rebuild coaching_staffs.json, a live
# file off-season too (WEB_DATA_FILES_OFFSEASON), so Step 3's freshness gates see it
# as current. Online: MLB Stats API staff listings; past seasons come from cache/coaching.
Write-PipelineLog "INFO" "Step 2d: Running build_coaching_dataset.R..."
$coachingProcess = Start-Process -FilePath $Rscript -ArgumentList @("--vanilla", "build_coaching_dataset.R") -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $LogDir "offseason_coaching_stdout.tmp") -RedirectStandardError (Join-Path $LogDir "offseason_coaching_stderr.tmp")
foreach ($tmp in @("offseason_coaching_stdout.tmp", "offseason_coaching_stderr.tmp")) {
    if (Test-Path (Join-Path $LogDir $tmp)) {
        Get-Content (Join-Path $LogDir $tmp) | Add-Content -Path $LogFile -Encoding utf8
        Remove-Item (Join-Path $LogDir $tmp) -Force
    }
}
if ($coachingProcess.ExitCode -ne 0) {
    Write-PipelineLog "ERROR" "build_coaching_dataset.R failed with exit code $($coachingProcess.ExitCode)."
    exit $coachingProcess.ExitCode
}

# Step 3: Publish web artifacts and promote staged baseline
$publishModeFlag = if ($Mode -eq 'publish') { "--publish" } else { "--dry-run" }
Write-PipelineLog "INFO" "Step 3: Running tools/publish_web.R $publishModeFlag --mode=offseason..."
$publishArgs = @("--vanilla", "tools/publish_web.R", $publishModeFlag, "--mode=offseason")
if ($AllowDegraded) {
    $publishArgs += "--allow-degraded"
}

$publishProcess = Start-Process -FilePath $Rscript -ArgumentList $publishArgs -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $LogDir "offseason_publish_stdout.tmp") -RedirectStandardError (Join-Path $LogDir "offseason_publish_stderr.tmp")

if (Test-Path (Join-Path $LogDir "offseason_publish_stdout.tmp")) {
    Get-Content (Join-Path $LogDir "offseason_publish_stdout.tmp") | Add-Content -Path $LogFile -Encoding utf8
    Remove-Item (Join-Path $LogDir "offseason_publish_stdout.tmp") -Force
}
if (Test-Path (Join-Path $LogDir "offseason_publish_stderr.tmp")) {
    Get-Content (Join-Path $LogDir "offseason_publish_stderr.tmp") | Add-Content -Path $LogFile -Encoding utf8
    Remove-Item (Join-Path $LogDir "offseason_publish_stderr.tmp") -Force
}

if ($publishProcess.ExitCode -ne 0) {
    Write-PipelineLog "ERROR" "tools/publish_web.R failed with exit code $($publishProcess.ExitCode)."
    exit $publishProcess.ExitCode
}

# Step 4: Direct aggregator workflow dispatch to overcome Winter DST inversion
if ($Mode -eq 'publish') {
    Write-PipelineLog "INFO" "Step 4: Dispatching aggregator sync-sports workflow via GitHub CLI..."
    $ghCmd = Get-Command "gh" -ErrorAction SilentlyContinue
    $ghPath = if ($ghCmd) { "gh" } elseif (Test-Path "C:\Program Files\GitHub CLI\gh.exe") { "C:\Program Files\GitHub CLI\gh.exe" } else { $null }

    if ($ghPath) {
        $dispatchArgs = @(
            "workflow", "run", "Sync sport subtrees and deploy",
            "--repo", "kailot-harris/front-office",
            "-f", "sports=mlb",
            "-f", "deploy=true"
        )
        $dispatchProcess = Start-Process -FilePath $ghPath -ArgumentList $dispatchArgs -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $LogDir "dispatch_stdout.tmp") -RedirectStandardError (Join-Path $LogDir "dispatch_stderr.tmp")
        
        if (Test-Path (Join-Path $LogDir "dispatch_stdout.tmp")) {
            Get-Content (Join-Path $LogDir "dispatch_stdout.tmp") | Add-Content -Path $LogFile -Encoding utf8
            Remove-Item (Join-Path $LogDir "dispatch_stdout.tmp") -Force
        }
        if (Test-Path (Join-Path $LogDir "dispatch_stderr.tmp")) {
            Get-Content (Join-Path $LogDir "dispatch_stderr.tmp") | Add-Content -Path $LogFile -Encoding utf8
            Remove-Item (Join-Path $LogDir "dispatch_stderr.tmp") -Force
        }

        if ($dispatchProcess.ExitCode -eq 0) {
            Write-PipelineLog "INFO" "Aggregator sync-sports workflow successfully triggered."
        } else {
            Write-PipelineLog "WARN" "Aggregator workflow dispatch exited with code $($dispatchProcess.ExitCode)."
        }
    } else {
        Write-PipelineLog "WARN" "GitHub CLI (gh) not found on PATH; skipping direct workflow dispatch."
    }
}

Write-PipelineLog "INFO" "Daily offseason monitor pipeline run completed successfully."
exit 0
