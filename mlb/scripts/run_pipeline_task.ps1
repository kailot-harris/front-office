# ==============================================================================
# run_pipeline_task.ps1 -- Automated Execution Wrapper for the MLB Pipeline
# Used for Windows Task Scheduler, Cron/Automation, or standalone daemon runs.
#
# Three things were added on 2026-10-26, as step 3b/3c of the four-sport
# publish-cadence work. Each is explained where it appears:
#   1. a SEASONAL GUARD, ported from WNBA's schedule_daily.bat;
#   2. a PUBLISH GATE call, so the pipeline's output can reach the live site
#      without a human in the path; and
#   3. a MODE argument, taking the same words as the three sibling wrappers.
#
# Before this, the file ran run_full_pipeline.R, logged the exit code, and
# stopped. Nothing it produced ever reached git, which is why the four-repo
# audit found MLB's published projections reading 2026-10-23 on 2026-10-26.
#
# The audit attributed that to this missing git step. That turned out to be
# only half the story, and the other half is why the gate is here rather than a
# bare `git add`: the 2026-10-25 20:47 run DID regenerate every artifact, and a
# branch merge later the same evening (4c5306e at 21:15, eddc10d at 23:19)
# checked the committed versions back over the fresh output. The run's work was
# discarded, the working tree was left clean, and the file mtimes were left
# looking current because a checkout rewrites them. A git step alone would have
# found nothing to commit and reported success. tools/publish_web.R's assertion
# F -- which reads the generated_at stamp INSIDE each payload rather than its
# mtime -- is what catches that, and it is the reason this wrapper calls a gate
# instead of calling git.
#
# Sync dispatch (2026-11-21). In the publish modes, after a publish gate that
# exited 0 AND pushed a new commit (refs/remotes/origin/main moved), this
# wrapper dispatches the aggregator's workflow so the site deploys now instead
# of whenever the late-running sync-sports.yml cron starts:
#   gh workflow run "Sync sport subtrees and deploy" --repo kailot-harris/front-office -f sports="mlb nfl nba wnba" -f deploy=true
# All four sports, for the reason given at Invoke-SyncSportsDispatch. A failed
# dispatch is a [WARN] line and never changes this script's exit code.
# ==============================================================================

[CmdletBinding()]
param(
    # MODE, matching NFL's schedule_publish.bat and the NBA/WNBA
    # schedule_daily.bat wrappers so all four sports take the same words:
    #   dryrun          every assertion runs, NOTHING is published  [DEFAULT]
    #   publish         live: commit + push MLB-Analytics main only
    #   strict          dry run, exporter [WARN] lines fatal
    #   publish-strict  live publish, exporter [WARN] lines fatal
    #
    # Dry run is the DEFAULT ON PURPOSE. The unattended push is UNPROVEN on this
    # machine: credentials work in an interactive terminal (gh keyring plus
    # credential.helper=manager), but Task Scheduler's non-interactive session
    # may not reach Git Credential Manager, which would make a scheduled publish
    # hang on an auth prompt or fail obscurely at a time nobody is watching.
    # That is NFL Analytics issue #42, still open, and it applies verbatim here.
    #
    #   >>> Leave the registered task on dryrun until the unattended push is <<<
    #   >>> proven. Read the dry-run reports for a few days first.           <<<
    [ValidateSet('dryrun', 'publish', 'strict', 'publish-strict')]
    [string]$Mode = 'dryrun',

    # Escape hatch for running the pipeline out of season deliberately (a
    # backfill, a one-off re-export). The scheduled task does NOT pass it.
    [switch]$IgnoreSeasonGuard
)

$ErrorActionPreference = 'Continue'

# Non-interactive git for this run and every child it starts (front-office#330):
# without it, Git for Windows can stop an unattended run on "Deletion of
# directory ... failed. Should I try again? (y/n)". First, before anything can
# run git; tools/test_git_noninteractive.ps1 checks that.
. (Join-Path $PSScriptRoot '../tools/git_noninteractive.ps1')

# Project root = the parent of this script's own folder (scripts), so the
# wrapper runs against whichever checkout it lives in.
$ProjectDir = Split-Path -Path $PSScriptRoot -Parent
Set-Location -Path $ProjectDir

# Defense-in-depth for git commit identity resolution under Task Scheduler
# (cf. NFL_analytics#53): Windows PowerShell / Task Scheduler sessions do not
# set HOME by default, so git invoked from R's system2() can fail to locate
# ~/.gitconfig unless HOME is populated or publish_web.R passes -c user.name/email.
if (-not $env:HOME -and $env:USERPROFILE) {
    $env:HOME = $env:USERPROFILE
}

$LogFile = Join-Path $ProjectDir "logs\scheduled_runs.log"
function Write-Log([string]$Message) {
    Add-Content -Path $LogFile -Value ("[{0}] {1}" -f (Get-Date).ToString("yyyy-MM-dd HH:mm:ss"), $Message) -Encoding utf8
}

# Append a native command's own console output to the same log.
#
# NOT `& $exe args *>> $LogFile`, which is what this file used to do and what
# produced the interleaved "R s c r i p t . e x e" garbage in logs\scheduled_runs.log:
# PowerShell 5.1's redirection operators write UTF-16LE, while Add-Content above
# writes UTF-8, so the two halves of one log file ended up in two different
# encodings and the Rscript half was unreadable in any viewer that honoured the
# first. Capturing the output and re-writing it with an explicit -Encoding utf8
# keeps one encoding throughout.
#
# $LASTEXITCODE is read by the CALLER immediately after invoking this, not
# inside it -- a function call resets it, so capturing the code here and
# returning it would be the more obvious design and the wrong one.
function Add-NativeOutputToLog($OutputLines) {
    if ($null -eq $OutputLines) { return }
    foreach ($line in $OutputLines) {
        if ($null -eq $line) { continue }
        Add-Content -Path $LogFile -Value $line.ToString() -Encoding utf8
    }
}

# ------------------------------------------------------------------------------
# CHECKOUT-SAFETY GUARD (front-office issue #105).
#
# This machine's working directories are shared between this scheduled task
# and interactive/agent sessions. The 2026-11-10 incident (front-office#105):
# an agent left this same checkout on a feature branch with dirty, regenerated
# output; a later 08:00 publish gate correctly refused ("HEAD=<branch>
# expected=main"), and a THIRD session then ran `git checkout -- .` to clear
# the dirty tree before merging -- discarding 8 regenerated JSON files and a
# cache file rather than stashing them first. Published data stayed ~30 hours
# stale. The fix is not "add a nicer check" -- it is "never let this wrapper
# see a dirty or non-main tree without stashing it, and never proceed past
# that without verifying -- not assuming -- that HEAD actually landed on main
# with nothing left dirty."
#
# Rule of thumb this wrapper enforces, and that should also be read as the
# repo-wide rule (see CLAUDE.md "Shared-checkout discipline"): feature work
# happens in a worktree; THIS primary checkout stays on main and clean for
# every unattended run; a dirty tree is always `git stash -u`'d, never
# `git checkout -- .`'d away.
# ------------------------------------------------------------------------------
function Invoke-CheckoutSafetyGuard {
    $gitCmd = Get-Command git.exe -ErrorAction SilentlyContinue
    if ($null -eq $gitCmd) {
        Write-Log "[ERROR] [Checkout Guard] git.exe not found on PATH. Refusing to run against an unverified checkout. Nothing was run or published."
        return $false
    }

    $currentBranch = ((& git rev-parse --abbrev-ref HEAD) 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        Write-Log "[ERROR] [Checkout Guard] 'git rev-parse --abbrev-ref HEAD' failed: $currentBranch"
        return $false
    }
    Write-Log "[Checkout Guard] HEAD is currently on branch '$currentBranch'."

    # -uall: untracked files count as "dirty" too, same as `git stash -u` below
    # -- the 2026-11-10 incident's discarded artifacts were regenerated JSON
    # files that may not have been tracked yet.
    $porcelain = ((& git status --porcelain -uall) 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        Write-Log "[ERROR] [Checkout Guard] 'git status --porcelain -uall' failed: $porcelain"
        return $false
    }

    if ($porcelain) {
        Write-Log "[Checkout Guard] Working tree is dirty (tracked and/or untracked changes present). Stashing with 'git stash -u' before touching HEAD -- never discarding with 'git checkout -- .'."
        $stashMsg = "auto-stash by run_pipeline_task.ps1 checkout guard $((Get-Date).ToString('o'))"
        $stashOut = ((& git stash push -u -m $stashMsg) 2>&1 | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) {
            Write-Log "[ERROR] [Checkout Guard] 'git stash -u' failed, so this wrapper is NOT touching HEAD: $stashOut"
            return $false
        }
        Write-Log "[Checkout Guard] Stash created ('$stashMsg'): $stashOut"
    } else {
        Write-Log "[Checkout Guard] Working tree is already clean."
    }

    if ($currentBranch -ne "main") {
        Write-Log "[Checkout Guard] HEAD is on '$currentBranch', not 'main'. Checking out main."
        $checkoutOut = ((& git checkout main) 2>&1 | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) {
            Write-Log "[ERROR] [Checkout Guard] 'git checkout main' failed: $checkoutOut"
            return $false
        }
        Write-Log "[Checkout Guard] $checkoutOut"
    }

    # Final verification -- do not trust the steps above succeeded just
    # because they reported exit 0; re-read the actual landed state, which is
    # what the 2026-11-10 incident's own publish gate (assertion E) did right.
    $finalBranch = ((& git rev-parse --abbrev-ref HEAD) 2>&1 | Out-String).Trim()
    $finalPorcelain = ((& git status --porcelain -uall) 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $finalBranch -ne "main" -or $finalPorcelain) {
        Write-Log "[ERROR] [Checkout Guard] Failed to land cleanly on main. HEAD='$finalBranch' dirty='$([bool]$finalPorcelain)'. Refusing to run the pipeline. Nothing was run or published."
        return $false
    }

    Write-Log "[Checkout Guard] Verified: HEAD is on 'main' and the working tree is clean. Proceeding."
    return $true
}

if (-not (Invoke-CheckoutSafetyGuard)) {
    Write-Log "[ERROR] [Checkout Guard] Scheduled run ABORTED before starting R. The shared checkout could not be verified clean on main."
    Write-Log "================================================================"
    exit 97
}

# ------------------------------------------------------------------------------
# FAST-FORWARD main TO origin/main (MLB-Analytics#101, ported from NBA #162).
#
# The same steps and rules as tools\ff_main.bat, run natively so every line goes
# through Write-Log (one UTF-8 log, see Add-NativeOutputToLog above):
#   1. git fetch origin main      fails -> [WARN], the run continues on local main.
#   2. git merge --ff-only origin/main
#                                 fails -> [ERROR], exit 4, NOTHING below runs.
#                                 Never reset, never discard a commit.
#   3. main's SHA is logged before and after.
#
# PowerShell parses the whole script before running it, so a fast-forward that
# rewrites THIS file cannot corrupt the running copy the way it can a .bat. But
# the run would still be the OLD code. So if this file changed, it relaunches the
# updated script once with the same parameters and MLB_FF_DONE=1 (which skips
# this step in the child) and exits with the child's exit code.
# ------------------------------------------------------------------------------
function Invoke-FastForwardMain {
    # Returns 'ok' or 'error'.
    Write-Log "[FF] Fast-forward main to origin/main."
    $before = ((& git rev-parse HEAD) 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $before) {
        Write-Log "[ERROR] [FF] 'git rev-parse HEAD' failed: $before"
        return 'error'
    }
    Write-Log "[FF] Before: main=$before"

    $fetchOut = ((& git fetch origin main) 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        Write-Log "[WARN] [FF] 'git fetch origin main' failed. Continuing on local main=$before. $fetchOut"
        return 'ok'
    }
    $remote = ((& git rev-parse origin/main) 2>&1 | Out-String).Trim()
    Write-Log "[FF] Fetched: origin/main=$remote"

    $mergeOut = ((& git merge --ff-only origin/main) 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        $counts = ((& git rev-list --left-right --count HEAD...origin/main) 2>&1 | Out-String).Trim()
        Write-Log "[ERROR] [FF] main cannot fast-forward to origin/main (main-only/origin-only commits: $counts). $mergeOut"
        Write-Log "[ERROR] [FF] Local main has diverged or the merge was blocked. Nothing was reset or discarded."
        Write-Log "[ERROR] [FF] main=$before origin/main=$remote. Pipeline must not run until a human reconciles main."
        return 'error'
    }
    $after = ((& git rev-parse HEAD) 2>&1 | Out-String).Trim()
    if ($after -eq $before) {
        Write-Log "[FF] Already up to date: main=$after"
    } else {
        Write-Log "[FF] Fast-forwarded main $before -> $after"
    }
    return 'ok'
}

if ($env:MLB_FF_DONE) {
    $ffHead = ((& git rev-parse HEAD) 2>&1 | Out-String).Trim()
    Write-Log "[FF] MLB_FF_DONE=$($env:MLB_FF_DONE): fast-forward already done by the instance that relaunched this one. Skipped. main=$ffHead"
} else {
    $ffBefore = ((& git rev-parse HEAD) 2>&1 | Out-String).Trim()
    if ((Invoke-FastForwardMain) -ne 'ok') {
        Write-Log "[ERROR] [FF] main could not be fast-forwarded to origin/main. Nothing was run or published."
        Write-Log "================================================================"
        exit 4
    }
    $ffAfter = ((& git rev-parse HEAD) 2>&1 | Out-String).Trim()
    & git diff --quiet $ffBefore $ffAfter -- scripts/run_pipeline_task.ps1 2>$null
    if ($LASTEXITCODE -ne 0) {
        $relaunchArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-Mode', $Mode)
        if ($IgnoreSeasonGuard) { $relaunchArgs += '-IgnoreSeasonGuard' }
        Write-Log "[FF] scripts/run_pipeline_task.ps1 changed in the fast-forward $ffBefore -> $ffAfter. Relaunching the updated script once, same parameters (-Mode $Mode$(if ($IgnoreSeasonGuard) { ' -IgnoreSeasonGuard' }))."
        $env:MLB_FF_DONE = '1'
        & powershell.exe @relaunchArgs
        $childExit = if ($null -eq $LASTEXITCODE) { -1 } else { $LASTEXITCODE }
        exit $childExit
    }
}

# ------------------------------------------------------------------------------
# Seasonal guard. Ported from WNBA's schedule_daily.bat, which the four-repo
# audit flagged as the one sport that had one -- "add WNBA's seasonal guard to
# MLB while you are in there. MLB's dead window is Nov-Mar and it has no guard."
#
# Running the full pipeline daily through the dead months churns cache files
# against a league that is not playing, spends MLB Stats API budget for nothing,
# and -- the reason it actually matters -- keeps rewriting published artifacts
# with recomputed-but-unchanged content, which is the "silently serving stale
# data as if live" failure mode this whole body of work exists to stop.
#
# WINDOW: April through October inclusive. Derived from the 2026 calendar the
# repo already holds -- cache/ingest/mlb_schedule_2026.rds spans 2026-03-23 to
# 2026-11-01 including spring training, and the regular season plus postseason
# (the MATCHUP_GAME_TYPES set in config.R) runs 2026-03-26 to 2026-11-01. March
# is deliberately EXCLUDED even though spring training starts then: spring games
# are not part of MATCHUP_GAME_TYPES, so a March run has no publishable slate to
# build. November is excluded for the same reason at the other end -- a World
# Series ending 11-01 is covered by the final October run plus
# refresh-results.yml, which runs on a hosted runner year-round and patches
# finished results into the committed JSON without needing this machine awake.
#
# Like WNBA's, this window is a MANUAL constant in the wrapper rather than a
# config.R value, because a scheduler wrapper cannot source R before deciding
# whether to start R. Re-verify it at the turn of each season. Unlike WNBA's, it
# is in PowerShell, so it compares integers rather than zero-padded strings.
# ------------------------------------------------------------------------------
$SeasonActiveMonths = 4..10   # April (4) through October (10)
$CurrentMonth = (Get-Date).Month

Write-Log "================================================================"
Write-Log "MLB Analytics Pipeline scheduled run check (month=$CurrentMonth, mode=$Mode)"

if (-not $IgnoreSeasonGuard -and ($SeasonActiveMonths -notcontains $CurrentMonth)) {
    Write-Log "[SKIPPED] Month $CurrentMonth is outside the MLB season window (April-October)."
    Write-Log "[SKIPPED] Pipeline NOT run - avoiding dead-season cache churn and republished-but-unchanged artifacts."
    Write-Log "[SKIPPED] Finished results are still patched year-round by .github/workflows/refresh-results.yml."
    Write-Log "[SKIPPED] Pass -IgnoreSeasonGuard to run anyway (a backfill or a one-off re-export)."
    exit 0
}

# ------------------------------------------------------------------------------
# Resolve Rscript. The absolute path is tried first and PATH only as a fallback,
# which is the right order here: Task Scheduler's non-interactive session does
# not necessarily carry the same PATH as an interactive shell, and a bare
# `Rscript` that resolves to nothing fails later and more obscurely than a
# missing-file check does now.
# ------------------------------------------------------------------------------
$Rscript = "C:\Program Files\R\R-4.5.2\bin\Rscript.exe"
if (-not (Test-Path $Rscript)) {
    $FromPath = Get-Command Rscript.exe -ErrorAction SilentlyContinue
    if ($null -eq $FromPath) {
        Write-Log "[ERROR] Rscript.exe not found at the expected path and not on PATH. Nothing was run."
        exit 1
    }
    $Rscript = $FromPath.Source
}
Write-Log "Using Rscript: $Rscript"

# ------------------------------------------------------------------------------
# Back up the append-only files (MLB-Analytics#103, ported from NBA #164).
# cache/ and logs/ are gitignored and inside this checkout, so nothing else
# protects history a run builds up and cannot refetch. The script COPIES the
# files it names (never moves or links them) to a dated folder outside any git
# checkout, by default $env:USERPROFILE\front-office-backups\mlb\YYYY-MM-DD\
# (override: MLB_BACKUP_ROOT), keeps the 30 newest daily folders and prints one
# [BACKUP] line. It always exits 0, so it never changes this run's exit code.
# Called after the pipeline has run, on the success and the failure paths.
# ------------------------------------------------------------------------------
function Invoke-AccumulatedBackup {
    $backupScript = Join-Path $ProjectDir "tools\backup_accumulated_cache.ps1"
    $backupOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $backupScript -ProjectDir $ProjectDir 2>&1
    Add-NativeOutputToLog $backupOutput
}

# ------------------------------------------------------------------------------
# Dispatch the aggregator's "Sync sport subtrees and deploy" workflow after a
# live publish that pushed a new commit (same as schedule_weekly_offseason.bat
# Step 4). sync-sports.yml's cron is only a backstop: GitHub has been starting
# it hours late (21:21-22:57 UTC observed in November 2026), so an 08:00
# publish could sit unpublished most of the day without this.
#
# Gate: publish_web.R exited 0 AND refs/remotes/origin/main moved during the
# gate (publish_web.R's `git push origin HEAD` moves it). Nothing pushed means
# no dispatch.
#
# Why all four sports, not just MLB: sync-sports.yml uses
# `concurrency: group: sync-sports, cancel-in-progress: false`, and GitHub
# keeps only ONE pending run per concurrency group, replacing an older pending
# run with a newer one. A sport-specific request can therefore be silently
# dropped when another sport dispatches while a sync is running. A sync that
# always pulls all four makes any surviving run correct for every sport.
#
# A failed dispatch (gh missing, not signed in, network) is a [WARN] line and
# never changes this script's exit code: the publish already succeeded and the
# cron is the backstop. gh is found the way schedule_weekly_offseason.bat finds
# it: PATH first, then $env:ProgramFiles\GitHub CLI\gh.exe.
# ------------------------------------------------------------------------------
function Get-OriginMainSha {
    # Returns the SHA, or '' when the ref cannot be read.
    $sha = & git rev-parse --verify --quiet refs/remotes/origin/main
    if ($LASTEXITCODE -ne 0 -or $null -eq $sha) { return '' }
    return ($sha | Out-String).Trim()
}

function Invoke-SyncSportsDispatch([int]$PublishExit, [string]$OriginBefore, [string]$OriginAfter) {
    if ($PublishExit -ne 0) {
        Write-Log "[Sync Dispatch] Publish gate exited $PublishExit, so nothing was published. Skipping the sync-sports dispatch."
        return
    }
    if (-not $OriginAfter) {
        Write-Log "[WARN] [Sync Dispatch] Could not read refs/remotes/origin/main after the publish, so whether a new commit was pushed is unknown. Not dispatching; the sync-sports.yml cron will pick up any push."
        return
    }
    if ($OriginAfter -eq $OriginBefore) {
        Write-Log "[Sync Dispatch] Nothing new was pushed (origin/main still $OriginAfter). Skipping the sync-sports dispatch."
        return
    }
    Write-Log "[Sync Dispatch] Publish pushed origin/main $OriginBefore -> $OriginAfter. Dispatching aggregator sync-sports workflow for mlb nfl nba wnba."

    $ghExe = $null
    $ghCmd = Get-Command gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $ghCmd) {
        $ghExe = $ghCmd.Source
    } elseif ($env:ProgramFiles -and (Test-Path (Join-Path $env:ProgramFiles 'GitHub CLI\gh.exe'))) {
        $ghExe = Join-Path $env:ProgramFiles 'GitHub CLI\gh.exe'
    }
    if ($null -eq $ghExe) {
        Write-Log "[WARN] [Sync Dispatch] gh not found on PATH or in `$env:ProgramFiles\GitHub CLI. Sync-sports dispatch NOT sent; the publish stands and the sync-sports.yml cron is the backstop."
        return
    }

    # stdout is captured into the log; gh's stderr is not redirected (see the
    # PowerShell 5.1 note on native stderr), so the exit code is the verdict.
    $ghExit = -1
    try {
        $ghOutput = & $ghExe workflow run 'Sync sport subtrees and deploy' --repo kailot-harris/front-office -f 'sports=mlb nfl nba wnba' -f 'deploy=true'
        $ghExit = if ($null -eq $LASTEXITCODE) { -1 } else { $LASTEXITCODE }
        Add-NativeOutputToLog $ghOutput
    } catch {
        Write-Log "[WARN] [Sync Dispatch] Running gh failed: $($_.Exception.Message)"
    }
    if ($ghExit -eq 0) {
        Write-Log "[Sync Dispatch] Sync-sports dispatch sent for mlb nfl nba wnba."
    } else {
        Write-Log "[WARN] [Sync Dispatch] Sync-sports dispatch failed (gh exit $($ghExit): not signed in, network, or workflow not found). The publish stands; the sync-sports.yml cron is the backstop."
    }
}

# ------------------------------------------------------------------------------
# 1. The pipeline.
# ------------------------------------------------------------------------------
Write-Log "[Step 1/2] Starting MLB Analytics pipeline (run_full_pipeline.R)"
$PipelineOutput = & $Rscript "run_full_pipeline.R" 2>&1
# $LASTEXITCODE is read on the very next line, before anything else can reset
# it, and coerced through a null guard: it is $null until a native command has
# run in this session, and an un-guarded $null formats as an empty string, which
# would log the uninformative "failed with Exit Code ." instead of a number.
$PipelineExit = if ($null -eq $LASTEXITCODE) { -1 } else { $LASTEXITCODE }
Add-NativeOutputToLog $PipelineOutput

if ($PipelineExit -eq 0) {
    Write-Log "[Step 1/2] Pipeline executed successfully (Exit Code 0)."
} else {
    Write-Log "[ERROR] [Step 1/2] Pipeline failed with Exit Code $PipelineExit."
}

# ------------------------------------------------------------------------------
# 2. The publish gate.
#
# It runs even when the pipeline reported a non-zero exit, and that is
# deliberate. run_stage() swallows a stage failure and the pipeline continues,
# so the exit code and the artifacts' state are only loosely related in both
# directions: a green run can leave stale output (proven on 2026-10-25) and a
# red run can leave perfectly publishable web payloads if the stage that failed
# was downstream of them. tools/publish_web.R decides on the artifacts, which is
# the only evidence that answers the question. A pipeline failure still shows up
# in the gate's own assertion A or D, which is where it belongs.
# ------------------------------------------------------------------------------
#Explicitly typed [string[]] and wrapped in @(...). Without both, PowerShell
# 5.1's `switch` unrolls a single-element array block (`{ @('--publish') }`)
# into a scalar System.String, and splatting `@PublishArgs` onto a native
# executable then iterates System.String as IEnumerable<char> -- passing
# `'-' '-' 'p' 'u' 'b' 'l' 'i' 's' 'h'` as nine separate argv tokens.
# publish_web.R saw `"--publish" %in% opts == FALSE`, ran in DRY RUN mode, and
# exited 0 while this wrapper logged "Publish gate passed in mode LIVE PUBLISH"
# (root cause of the 2026-10-27 15:50 silent no-op).
[string[]]$PublishArgs = @(switch ($Mode) {
    'dryrun'         { @() }
    'strict'         { '--strict-warnings' }
    'publish'        { '--publish' }
    'publish-strict' { '--publish'; '--strict-warnings' }
})
$ModeLabel = switch ($Mode) {
    'dryrun'         { 'DRY RUN' }
    'strict'         { 'DRY RUN (strict warnings)' }
    'publish'        { 'LIVE PUBLISH' }
    'publish-strict' { 'LIVE PUBLISH (strict warnings)' }
}

# Absolute path, not "tools\publish_web.R": Rscript on this machine SEGFAULTS
# (exit 139 / 0xC0000005) rather than erroring cleanly when handed a relative
# path that does not resolve against the current directory, so a Set-Location
# that silently did not take would surface as an unexplained crash in the log
# rather than as a missing file. This was reproduced while writing the sibling
# .bat wrappers, not assumed.
$PublishScript = Join-Path $ProjectDir "tools\publish_web.R"

Write-Log "----------------------------------------------------------------"
Write-Log "[Step 2/2] MLB web publish gate ($ModeLabel)"

if (-not (Test-Path $PublishScript)) {
    Write-Log "[ERROR] [Step 2/2] $PublishScript is missing. Nothing was published."
    Invoke-AccumulatedBackup
    exit $PipelineExit
}

# The sync-dispatch gate's "before" value (see Invoke-SyncSportsDispatch below):
# publish_web.R pushes with `git push origin HEAD`, which also moves
# refs/remotes/origin/main, so a different value after the gate means this run
# pushed a new commit.
$OriginBefore = Get-OriginMainSha

$PublishOutput = & $Rscript $PublishScript @PublishArgs 2>&1
$PublishExit = if ($null -eq $LASTEXITCODE) { -1 } else { $LASTEXITCODE }
Add-NativeOutputToLog $PublishOutput

# Belt-and-braces check against the 2026-10-27 silent dry-run defect: if the
# caller asked for a live publish and the gate exited 0, the gate's own banner
# MUST confirm LIVE PUBLISH rather than DRY RUN.
if ($PublishExit -eq 0 -and ($Mode -eq 'publish' -or $Mode -eq 'publish-strict')) {
    $JoinedOut = ($PublishOutput | ForEach-Object { $_.ToString() }) -join "`n"
    if ($JoinedOut -match 'DRY RUN - nothing will be published' -or $JoinedOut -notmatch 'proceeding to commit and push') {
        $PublishExit = 2
        Write-Log "[ERROR] [Step 2/2] Mode '$Mode' requested LIVE PUBLISH, but publish_web.R ran in DRY RUN mode (argument passing failure)."
    }
}

# publish_web.R exits 0 only when nothing fatal failed and 1 on any fatal
# failure, "so a scheduled caller can branch on it". This is that caller.
if ($PublishExit -eq 0) {
    Write-Log "[OK] [Step 2/2] Publish gate passed in mode $ModeLabel."
} else {
    Write-Log "[ERROR] [Step 2/2] Publish gate exited $PublishExit in mode $ModeLabel."
    Write-Log "[ERROR] At least one fatal assertion failed - NOTHING WAS PUBLISHED."
    Write-Log "[ERROR] Yesterday's correct site stays up rather than a half-updated one."
    Write-Log "[ERROR] Read the '-- Assertions --' block in logs\mlb_pipeline.log: every"
    Write-Log "[ERROR] failing assertion is on a '[FAIL]' line with its id, name, summary"
    Write-Log "[ERROR] and the offending file or value in its detail lines."
}

if ($Mode -eq 'publish' -or $Mode -eq 'publish-strict') {
    Invoke-SyncSportsDispatch -PublishExit $PublishExit -OriginBefore $OriginBefore -OriginAfter (Get-OriginMainSha)
}

# ------------------------------------------------------------------------------
# Commit data/history apart from the publish (after NBA_analytics#472).
# publish_web.R stages ratings_history.csv in its all-or-nothing commit, so a
# blocked gate or a failed push used to leave a day's rows uncommitted until a
# guard stashed them, and the writer cannot write a past date again.
# tools/commit_history.R commits only data/history on top of origin/main and
# pushes it, after checking that no row already on main was changed. After a
# publish that went through there is nothing left and it says so. It never
# touches the working tree and always exits 0. It runs after the sync dispatch
# read origin/main, so a history-only commit does not dispatch a sync. Live
# modes only.
# ------------------------------------------------------------------------------
if ($Mode -eq 'publish' -or $Mode -eq 'publish-strict') {
    $HistoryScript = Join-Path $ProjectDir "tools\commit_history.R"
    $HistoryOutput = & $Rscript $HistoryScript 2>&1
    Add-NativeOutputToLog $HistoryOutput
}

Invoke-AccumulatedBackup
Write-Log "MLB scheduled run finished (pipeline=$PipelineExit, publish=$PublishExit)."
Write-Log "================================================================"

# The PIPELINE's exit code is what Task Scheduler's "Last Run Result" reflects.
# A blocked publish on good-but-unchanged data is not a pipeline failure, and
# conflating the two would train whoever reads that column to ignore it. The
# gate's verdict is in the log above.
exit $PipelineExit
