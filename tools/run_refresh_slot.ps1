<#
.SYNOPSIS
    Drives one score-refresh slot (B or C) end to end from this workstation:
    run each sport's tools/refresh_live_results.R locally and push what it
    wrote, then dispatch the aggregator's subtree sync, which publishes.

.DESCRIPTION
    WHY THIS EXISTS -- READ THIS BEFORE "SIMPLIFYING" IT BACK INTO CRON.

    GitHub's scheduled triggers are best-effort: delayed under load and dropped
    outright during peak periods, with no notification either way. Measured in
    this workspace on 2026-10-28, across every scheduled run that has ever
    fired here (4 of 4):

        MLB        `0 11 * * *`  ->  17:09:37Z, 16:15:19Z   (~5h15m late)
        aggregator `30 13 * * *` ->  19:27:10Z, 18:47:05Z   (~5h17m late)

    Windows Task Scheduler on this box, same day, across all five registered
    pipeline tasks: fired at :00:02. Two seconds.

    That gap is the whole argument. The old design had each sport refresh on a
    GitHub cron and the aggregator sync 30 minutes behind it, with correct
    ordering depending on both crons being punctual. They are not, and they are
    not even late by the SAME amount -- so the 30-minute lag was never a
    guarantee, just a bet that happened to keep winning. Worse, slot B (22:00
    UTC) delayed 5-6 hours lands on top of slot C (05:00 UTC): the two slots
    collapse into one overnight cluster and the afternoon refresh silently
    stops existing.

    So the trigger moves here, where it fires in seconds, and ordering becomes
    sequential rather than hoped-for. Measured end-to-end on 2026-10-28:
    refresh 1m00s, sync 13s, Pages deploy ~2m, so a slot completes in about
    3.5 minutes. The 30-minute lag it replaces was absorbing scheduler jitter,
    badly, around work that takes minutes.

    THE SCORE REFRESH RUNS ON THIS BOX, NOT ON A HOSTED RUNNER. The sport
    repos are private, so every hosted "Refresh live results" run drew on the
    account's Actions minutes: four sports, two slots a day, about 300 minutes
    a month for a script that needs R, jsonlite and a public scoreboard. This
    box already has all three. Each sport is refreshed in a dedicated detached
    worktree under <workspace>\.refresh-worktrees\<sport>, reset to
    origin/main at the start of every run, so the refresh sees exactly what a
    hosted runner's fresh clone would see and never touches the sport's
    primary checkout, whatever branch or state that is in. The sport repos
    keep their refresh-results.yml as a manual fallback; -HostedRefresh makes
    this script dispatch those instead. The aggregator is public, so its sync
    and Pages deploy still run hosted at no cost.

    MODEL REFRESH ON NEW RESULTS. Each sport's tools/refresh_live_results.R
    patches finished scores plus the grading and slate counts that follow
    mechanically from them, into already-committed JSON. It cannot refresh
    standings, ratings, projections or playoff probabilities: those need the pipeline
    caches, which live on this box. Left alone, a Thursday-night final showed
    its score on the site for hours while standings and playoff probabilities still
    described the world before the game.

    So when a sport's refresh run reports NEWLY FINAL GAMES, and that sport is
    listed in $MODEL_REFRESH below, this script then runs that sport's own
    daily pipeline and publish wrappers locally, the same ones Task Scheduler
    runs for slot A, before dispatching the sync. A slot with new NFL finals
    takes roughly 10-15 minutes longer.

    Changed files alone do not start it (NFL_analytics#547). They are still
    committed, pushed and synced, but league leaders catching up or the
    landing digest rolling to a new date used to start a full model refresh in
    nights without a single new final. The number of new finals is read from
    the "Newly completed games written: N" line every sport's refresh prints.
    If that line is missing or unreadable, any changed file starts the model
    refresh, as before, and the log says so. See Get-ModelRefreshReason.

    STILL OWED. A model refresh that is due leaves a marker file,
    <workspace>\.model-refresh-owed-<sport>, which is removed only after a
    model refresh that succeeded, here or in a good morning run
    (run_slot_a.ps1). While it is there, every slot B or C runs that
    sport's model refresh even with no new final. Without it a failed refresh
    would not be retried: its finals are already pushed, so the next slot
    counts none. The marker sits beside .slot-running, outside every repo, so
    it is never tracked, never dirties a checkout and survives a reboot. If it
    cannot be read or written, the model refresh runs. To drop an owed refresh
    by hand, delete the file.

    RE-APPLY AFTER THE MODEL REFRESH. The model refresh rebuilds the matchups
    JSON from scratch, and its rebuild only counts a game as completed once
    the prediction log has graded it against a box score. Box scores for last
    night's games arrive the next morning (hoopR around 12:20 UTC for NBA), so
    at slot time the rebuild set every just-finished game back to not
    completed and the sync published that: on 11/18 Slot C, three NBA 11/17
    finals vanished from the site until the morning pipeline. So right after
    a sport's model refresh, whether it succeeded or not, this script runs
    that sport's live-results refresh once more to patch the finals back in.
    It never re-runs the model refresh. A failed re-apply is reported as
    "<sport>-reapply" and fails the slot's exit code, but still syncs.

    A failed model refresh is reported and fails the slot's exit code, but
    does not withhold the sync: the publish gate inside each sport's wrapper
    refuses to push a bad payload, so the worst case is the site keeps the
    patched scores with yesterday's playoff probabilities, which is what it did before.

    WHY IT ALWAYS SYNCS, even when a refresh changed nothing: the aggregator's
    sync-sports.yml only dispatches deploy.yml when a subtree pull produced a
    new commit, so a quiet night publishes nothing. Detecting "did anything
    change" here as well would duplicate a guard that already exists one layer
    down, and get it subtly wrong the first time a sport is added.

    NOTHING RUNS AT IMPORT TIME. This file defines functions plus one guarded
    entry point, so dot-sourcing it for inspection is side-effect-free.

.PARAMETER Slot
    'B' (afternoon, 18:00 local) or 'C' (overnight, 02:00 local). This is a
    LABEL ONLY: it names the slot in the log so an unattended run can be told
    apart from its sibling. The work the two slots do is identical, and
    deliberately so -- re-patching an already-final score is idempotent, while
    missing one is not, so there is no reason to narrow the overnight sweep.

.PARAMETER DryRun
    Print every command that would be issued and change nothing. Use this
    first, always.

.PARAMETER Sports
    Override which sports to refresh. Defaults to all four sports (mlb, nfl,
    nba, wnba).

.PARAMETER LogDir
    Write a transcript of the run to this directory as slot-<Slot>-<stamp>.log.
    Unattended runs should always set this -- Task Scheduler records only an
    exit code, which tells you a slot failed but never why. Start-Transcript
    captures Write-Host, which is why progress goes through Write-Step.

.PARAMETER SkipModelRefresh
    Do not run any local model pipeline, even when a refresh wrote new
    results. Restores the old scores-only behaviour for one run.

.PARAMETER HostedRefresh
    Dispatch each sport's hosted "Refresh live results" workflow instead of
    running the refresh locally. The pre-2026-11-14 behaviour; uses Actions
    minutes on the private sport repos.

.PARAMETER SkipSync
    Refresh the sport repos but do not dispatch the aggregator sync, so nothing
    is published. For debugging a single sport's refresh in isolation.

.PARAMETER Force
    Run even though this slot already completed successfully within the guard
    window. For manual re-runs.

.PARAMETER GuardHours
    The slot guard window in hours (tools/slot_guard.ps1). A full run is
    skipped, exit 0, when the same slot last succeeded less than this long
    ago. Negative (default): the slot's own window. 0: no guard. Dry runs and
    partial runs (-Sports, -SkipSync, -SkipModelRefresh) are never skipped and
    record nothing.

.EXAMPLE
    # Always do this first -- shows the full plan, changes nothing:
    powershell -NoProfile -File tools\run_refresh_slot.ps1 -Slot C -DryRun

.EXAMPLE
    # One sport, no publish, for debugging:
    powershell -NoProfile -File tools\run_refresh_slot.ps1 -Slot B -Sports nba -SkipSync
#>

[CmdletBinding()]
param(
    [ValidateSet('B', 'C')]
    [string] $Slot = 'C',

    [switch] $DryRun,

    [string[]] $Sports,

    [string] $LogDir = '',

    [switch] $SkipSync,

    [switch] $SkipModelRefresh,

    [switch] $HostedRefresh,

    [switch] $Force,

    [double] $GuardHours = -1
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Non-interactive git for this run and every child it starts (#330). First,
# before anything can run git; tools/test_git_noninteractive.ps1 checks that.
. (Join-Path $PSScriptRoot 'git_noninteractive.ps1')

# Skips a slot that already succeeded recently (see that file).
. (Join-Path $PSScriptRoot 'slot_guard.ps1')

# --- Configuration -------------------------------------------------------

# Sport -> GitHub repo slug. These are NOT uniformly named (MLB uses a hyphen
# and title case, the other three use an underscore and lowercase 'analytics');
# do not try to derive them from the sport name.
#
# WNBA is formally included now (addressing WNBA_analytics Issue #103 and
# front-office Issue #38). WNBA has its refresh-results.yml workflow and slate
# patching in place, so it is dispatched and synchronized along with MLB, NFL,
# and NBA.
$SPORT_REPOS = [ordered]@{
    mlb  = 'kailot-harris/MLB-Analytics'
    nfl  = 'kailot-harris/NFL_analytics'
    nba  = 'kailot-harris/NBA_analytics'
    wnba = 'kailot-harris/WNBA_analytics'
}

$AGGREGATOR_REPO   = 'kailot-harris/front-office'
$REFRESH_WORKFLOW  = 'Refresh live results'
$SYNC_WORKFLOW     = 'Sync sport subtrees and deploy'

# Resolved from this script's own location, same as register_refresh_tasks.ps1
# does for $REPO_DIR -- this is the checkout the scheduled task's
# WorkingDirectory points at, and the one Assert-ScheduledCheckoutSafety (below)
# has to land on `main`.
$SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Path
$REPO_DIR   = Split-Path -Parent $SCRIPT_DIR

# NO DISPATCH INPUTS ARE SENT, and that is a decision, not an omission.
#
# The three refresh workflows do NOT share an input name -- MLB and NFL take
# `season` (default '2026'), NBA takes `lookback_days` (default '3'). An
# earlier version of this script passed lookback_days to all three and got
# HTTP 422 "Unexpected inputs provided" from MLB on the first real run.
#
# Every one of those inputs is `required: false` with a default declared in
# the workflow itself, so sending nothing makes each workflow use its own
# default. That keeps the default in ONE place -- the workflow -- instead of
# duplicating it here, where it would drift the first time a season rolls
# over. If a slot ever genuinely needs a non-default input, add a per-sport
# input map; do not add a single slot-wide one, because the names differ.

# How long to wait for a dispatched run to appear in the API before giving up.
# A dispatch returns no run id, so the run has to be found by polling; this is
# normally satisfied on the first or second attempt.
$RUN_DISCOVERY_ATTEMPTS = 10
$RUN_DISCOVERY_DELAY_S  = 3

# Sports whose model outputs (standings, ratings, projections, playoff probabilities)
# are rebuilt locally when the score refresh wrote new results. Each step is a
# wrapper in that sport's checkout plus its arguments, run in order; the first
# failing step stops that sport. These are the SAME wrappers Task Scheduler
# runs for slot A, so there is one definition of "run the pipeline" per sport.
#
#   nfl: schedule_daily.bat runs the DAG; publishing is a separate wrapper.
#   nba: schedule_daily.bat runs the DAG and then its own publish gate.
#
# Log is the file those wrappers append to. It is read after each step because
# NBA's exits 0 when only its publish gate blocked.
#
# MLB and WNBA are not listed: both are out of season and their daily wrappers
# skip or do offseason work. Add a sport here when its season starts.
$MODEL_REFRESH = [ordered]@{
    nfl = @{
        Dir   = 'NFL Analytics'
        Log   = 'logs\pipeline_execution.log'
        Steps = @(
            , @('schedule_daily.bat')
            , @('schedule_publish.bat', 'publish')
        )
    }
    nba = @{
        Dir   = 'NBA Analytics'
        Log   = 'pipeline_execution.log'
        Steps = @(
            , @('schedule_daily.bat')
        )
    }
}

# How each sport's score refresh is run locally. Dir is the sport's primary
# checkout (only used to reach its git object store); Paths are the files the
# refresh may rewrite, and the only ones ever staged. These mirror the "Commit
# any changes" step of each sport's refresh-results.yml; keep the two in step.
# tools/check_refresh_paths_sync.mjs fails CI when they drift. NBA and WNBA
# list landing_digest.json because their refresh re-grades the landing
# digest's yesterday from the same patched rows (NBA#211); leaving it out
# wrote the patched digest and never committed it, so the landing page showed
# finished games as not final. NFL lists it for the same reason: its refresh
# patches the digest's yesterday from the re-graded rows, and its
# refresh-results.yml stages the digest too. NFL also lists postseason.json,
# where its refresh records playoff finals. MLB stages the whole data
# directory, which already covers its digest.
# Args mirror what each workflow passes by default: NBA and WNBA get an
# explicit 3-day lookback, as their workflows send. MLB and NFL default to
# the current season inside the script, so nothing is passed.
$SPORT_REFRESH = [ordered]@{
    mlb  = @{ Dir = 'MLB Analytics';  Args = @();    Paths = @('web/public/data') }
    nfl  = @{ Dir = 'NFL Analytics';  Args = @();    Paths = @('web/public/data/matchups_current_week.json', 'web/public/data/model_diagnostics.json', 'web/public/data/landing_digest.json', 'web/public/data/player_leaders.json', 'web/public/data/postseason.json', 'web/public/data/games') }
    nba  = @{ Dir = 'NBA Analytics';  Args = @('3'); Paths = @('web/public/data/matchups_slates.json', 'web/public/data/landing_digest.json', 'web/public/data/player_leaders.json', 'web/public/data/games', 'web/public/data/explainability') }
    wnba = @{ Dir = 'WNBA Analytics'; Args = @('3'); Paths = @('web/public/data/matchups_slates.json', 'web/public/data/landing_digest.json', 'web/public/data/player_leaders.json') }
}

# The sport checkouts sit beside the aggregator checkout this script lives in:
#   <workspace>\front-office-aggregator\tools\run_refresh_slot.ps1
#   <workspace>\NFL Analytics\...
# Override with FRONT_OFFICE_ROOT when running from a worktree.
$WORKSPACE_ROOT = if ($env:FRONT_OFFICE_ROOT) { $env:FRONT_OFFICE_ROOT } else { Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }

# Scratch worktrees owned by this script, one per sport. Outside every repo so
# they never show up as untracked files in a checkout guard's `git status`.
$REFRESH_WORKTREE_ROOT = Join-Path $WORKSPACE_ROOT '.refresh-worktrees'

# Run markers shared with run_archive_flow.ps1 (front-office#418). Slot C runs
# inside the archive task's 30-minute window, and both push to the sport
# repos' main. An archive pass pushing new WPA files while this slot's model
# refresh has regenerated them in the primary checkout blocks the
# fast-forward before publish. So this slot waits for a running archive pass
# to finish, and holds .slot-running while it works; the archive pass skips
# itself while that marker is live.
$SLOT_MARKER    = Join-Path $WORKSPACE_ROOT '.slot-running'
$ARCHIVE_MARKER = Join-Path $WORKSPACE_ROOT '.archive-running'
$ARCHIVE_WAIT_MINUTES = 20

# Finals a sport's refresh records but leaves out of its "Newly completed games
# written: N" line: the file whose name in its "Files rewritten:" line means
# one of them is new. Delete an entry once that sport's count covers them.
#
#   nfl: N counts the regular-season rows of matchups_current_week.json only.
#        Playoff finals go to postseason.json, which the refresh rewrites only
#        when a playoff game newly became final. See apply_results() and
#        .rlr_refresh_postseason() in NFL_analytics tools/refresh_live_results.R.
$UNCOUNTED_FINALS_FILE = @{ nfl = 'postseason.json' }

# --- Helpers -------------------------------------------------------------

function Get-LiveRunMarker {
    <# The PID in a run marker if that process is still alive, else $null.
       A marker left by a killed run (stale PID) reads as not running. #>
    param([string] $Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    try { $markerPid = [int] (((Get-Content -LiteralPath $Path -Raw).Trim() -split '\s+')[0]) } catch { return $null }
    $proc = Get-Process -Id $markerPid -ErrorAction SilentlyContinue
    if ($null -ne $proc -and $proc.ProcessName -match '^(powershell|pwsh)$') { return $markerPid }
    return $null
}

function Wait-ArchivePass {
    <# Waits up to $ARCHIVE_WAIT_MINUTES for a running archive pass to finish.
       Proceeds anyway after that (logged): a late slot beats a skipped one. #>
    $deadline = (Get-Date).AddMinutes($ARCHIVE_WAIT_MINUTES)
    $archivePid = Get-LiveRunMarker -Path $ARCHIVE_MARKER
    if ($null -eq $archivePid) { return }
    Write-Step "archive pass running (pid $archivePid); waiting up to $ARCHIVE_WAIT_MINUTES min for it to finish"
    while ($null -ne (Get-LiveRunMarker -Path $ARCHIVE_MARKER)) {
        if ((Get-Date) -ge $deadline) { Write-Step "archive pass still running after $ARCHIVE_WAIT_MINUTES min; proceeding"; return }
        Start-Sleep -Seconds 15
    }
    Write-Step 'archive pass finished; proceeding'
}

function Write-Step {
    <#
        Write-Host, not Write-Output, and this is load-bearing. These messages
        are emitted from inside functions whose return value the caller
        assigns ($ok = Invoke-WorkflowAndWait ...). Anything written to the
        success stream there becomes part of that return value: the caller
        gets an array instead of a boolean, every progress line vanishes from
        the console, and the truthiness check silently starts passing. Caught
        on the first dry run of this script.
    #>
    param([string] $Message)
    Write-Host ("[{0:HH:mm:ss}] {1}" -f (Get-Date), $Message)
}

function Invoke-Gh {
    <#
        Runs gh and returns stdout. Native stderr is deliberately NOT
        redirected: in Windows PowerShell 5.1 redirecting a native command's
        stderr wraps each line in an ErrorRecord and sets $? to $false even on
        exit code 0, which would make every successful gh call look like a
        failure. Exit code is the only thing trusted here.
    #>
    param([string[]] $GhArgs)

    $output = & gh @GhArgs
    if ($LASTEXITCODE -ne 0) {
        throw "gh $($GhArgs -join ' ') failed with exit code $LASTEXITCODE"
    }
    return $output
}

function Get-LatestDispatchedRunId {
    <#
        Finds the run id for a workflow_dispatch just issued. `gh workflow run`
        prints a URL but exits without the id in a machine-readable form, so
        the run is located by taking the newest workflow_dispatch run created
        at or after the moment of dispatch.

        $Since is compared as an ISO-8601 string against createdAt, which is
        safe because GitHub always returns UTC with a trailing Z and the
        comparison is lexicographic over a fixed-width format.
    #>
    param(
        [string] $Repo,
        [string] $Workflow,
        [string] $Since
    )

    for ($attempt = 1; $attempt -le $RUN_DISCOVERY_ATTEMPTS; $attempt++) {
        $json = Invoke-Gh @(
            'run', 'list', '-R', $Repo, '-w', $Workflow, '-L', '10',
            '--json', 'databaseId,createdAt,event'
        )
        $runs = $json | ConvertFrom-Json

        $match = $runs |
            Where-Object { $_.event -eq 'workflow_dispatch' -and $_.createdAt -ge $Since } |
            Sort-Object createdAt -Descending |
            Select-Object -First 1

        if ($null -ne $match) { return $match.databaseId }

        Start-Sleep -Seconds $RUN_DISCOVERY_DELAY_S
    }

    throw "Dispatched a run of '$Workflow' in $Repo but it never appeared in the API"
}

function Invoke-WorkflowAndWait {
    <#
        Dispatches a workflow, waits for it to finish, and returns $true only
        if it concluded successfully. Does not throw on a failed run -- the
        caller decides whether one sport failing should stop the slot.
    #>
    param(
        [string]   $Repo,
        [string]   $Workflow,
        [string[]] $Inputs = @(),
        [switch]   $WhatIfOnly
    )

    $dispatch = @('workflow', 'run', $Workflow, '-R', $Repo)
    foreach ($i in $Inputs) { $dispatch += @('-f', $i) }

    if ($WhatIfOnly) {
        Write-Host  "  would run: gh $($dispatch -join ' ')"
        Write-Host  "  would then wait for completion with: gh run watch <id> -R $Repo --exit-status"
        return $true
    }

    # Stamped BEFORE the dispatch so the run cannot be created in the gap
    # between stamping and dispatching and then be missed by the >= filter.
    $since = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

    Write-Step "dispatching '$Workflow' in $Repo"
    Invoke-Gh $dispatch | Out-Null

    $runId = Get-LatestDispatchedRunId -Repo $Repo -Workflow $Workflow -Since $since
    Write-Step "  run $runId started; waiting"

    & gh run watch $runId -R $Repo --exit-status --interval 15 | Out-Null
    $ok = ($LASTEXITCODE -eq 0)

    if ($ok) { Write-Step "  run $runId succeeded" }
    else      { Write-Step "  run $runId FAILED (see: gh run view $runId -R $Repo --log-failed)" }

    return $ok
}

# --- Local score refresh -------------------------------------------------

function Get-RscriptPath {
    <#
        Rscript from PATH, else the newest R under Program Files. Task
        Scheduler does not always inherit the interactive PATH.
    #>
    $cmd = Get-Command Rscript -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $found = Get-ChildItem 'C:\Program Files\R\R-*\bin\Rscript.exe' -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending |
        Select-Object -First 1
    if ($found) { return $found.FullName }
    return ''
}

function Get-ModelRefreshReason {
    <#
        Why a sport's finished score refresh calls for a model refresh, or ''
        when it does not. Output is what the refresh printed; FilesChanged
        says whether it changed any listed file.

        Anything this cannot read counts as a reason once files changed, so a
        wording change in a sport repo costs an extra model refresh and never
        silently stops them.

        A corrected score is not a new final: every sport's refresh skips a
        game that is already completed. The morning pipeline picks it up.
    #>
    param([string] $Sport, [string[]] $Output, [bool] $FilesChanged)

    $counts = @($Output | Where-Object { $_ -match '^\s*Newly completed games written:' })
    if ($counts.Count -ne 1 -or $counts[0] -notmatch ':\s*(\d{1,6})\s*$') {
        if ($FilesChanged) { return 'count line of newly completed games missing or unreadable, and files changed' }
        return ''
    }
    $n = [int] $Matches[1]
    if ($n -gt 0) { return "$n newly final game(s)" }

    $file = $UNCOUNTED_FINALS_FILE[$Sport]
    if (-not $file -or -not $FilesChanged) { return '' }
    $rewritten = @($Output | Where-Object { $_ -match '^\s*Files rewritten:\s*\S' })
    if ($rewritten.Count -ne 1) {
        return "`"Files rewritten`" line of the refresh missing or unreadable, and files changed"
    }
    $names = @(($rewritten[0] -replace '^\s*Files rewritten:', '') -split ',' | ForEach-Object { $_.Trim() })
    if ($names -contains $file) { return "a final recorded in $file" }
    return ''
}

function Get-OwedMarkerPath {
    param([string] $Sport)
    return (Join-Path $WORKSPACE_ROOT ".model-refresh-owed-$Sport")
}

function Get-OwedModelRefresh {
    <#
        Why this sport's model refresh is still owed, or '' when it is not.
        Only "no such file" in a folder that can be written to means not owed:
        if the marker cannot be looked up, or could not have been written by
        an earlier slot, the answer is unknown and the refresh runs.
    #>
    param([string] $Sport)
    $path = Get-OwedMarkerPath -Sport $Sport
    try {
        [void] [System.IO.File]::GetAttributes($path)
        return 'an earlier model refresh is still owed'
    }
    catch {
        $e = $_.Exception
        if ($e.InnerException) { $e = $e.InnerException }
        if ($e -isnot [System.IO.FileNotFoundException]) {
            return "the owed marker cannot be read ($($e.Message))"
        }
    }
    try {
        [System.IO.File]::WriteAllText("$path.probe", '')
        [System.IO.File]::Delete("$path.probe")
    }
    catch {
        return "an owed marker could not have been written ($($_.Exception.Message))"
    }
    return ''
}

function Set-OwedModelRefresh {
    <# The text is for people only; that the file exists is what counts. #>
    param([string] $Sport, [string] $SlotName, [string] $Reason)
    try {
        $stamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        [System.IO.File]::WriteAllText((Get-OwedMarkerPath -Sport $Sport), "$stamp slot-${SlotName}: $Reason")
    }
    catch {
        Write-Step "  WARNING: could not write the $Sport owed marker: $($_.Exception.Message)"
    }
}

function Clear-OwedModelRefresh {
    param([string] $Sport)
    try { [System.IO.File]::Delete((Get-OwedMarkerPath -Sport $Sport)) }
    catch {
        Write-Step "  WARNING: could not clear the $Sport owed marker, so the next slot refreshes again: $($_.Exception.Message)"
    }
}

function Invoke-LocalRefresh {
    <#
        Runs one sport's tools/refresh_live_results.R in that sport's scratch
        worktree and pushes a commit if it wrote new results. Returns an object
        with Ok (the refresh ran and anything it wrote is on origin/main),
        Committed (changed files were pushed) and ModelReason (why the sport's
        model refresh is due, '' when it is not; see Get-ModelRefreshReason).
        ModelReason is also set when the push failed. Never throws for a
        sport-level failure -- the caller decides whether one sport failing
        stops the slot.

        The worktree is reset hard to origin/main first. That is safe here and
        nowhere else: it is this script's own scratch space, nothing else
        writes to it, and anything left in it is a failed earlier run's
        half-written output.

        Native output is piped to Out-Host for the reason given in Write-Step:
        anything left on the success stream would become part of the return
        value.
    #>
    param(
        [string] $Sport,
        [switch] $WhatIfOnly
    )

    $cfg     = $SPORT_REFRESH[$Sport]
    $repoDir = Join-Path $WORKSPACE_ROOT $cfg.Dir
    $wt      = Join-Path $REFRESH_WORKTREE_ROOT $Sport
    $result  = [pscustomobject]@{ Ok = $false; Committed = $false; ModelReason = '' }

    if ($WhatIfOnly) {
        Write-Host "  would reset worktree '$wt' to origin/main of '$repoDir'"
        Write-Host "  would run: Rscript tools/refresh_live_results.R $($cfg.Args -join ' ')"
        Write-Host "  would commit and push to main if any of these changed: $($cfg.Paths -join ', ')"
        $result.Ok = $true
        return $result
    }

    Write-Step "refreshing $Sport results locally"

    if (-not (Test-Path (Join-Path $repoDir '.git'))) {
        Write-Step "  $Sport refresh FAILED: no checkout at '$repoDir'"
        return $result
    }
    $rscript = Get-RscriptPath
    if (-not $rscript) {
        Write-Step "  $Sport refresh FAILED: Rscript not found on PATH or under C:\Program Files\R"
        return $result
    }

    & git -C $repoDir fetch --quiet origin main | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Write-Step "  $Sport refresh FAILED: could not fetch origin/main"
        return $result
    }

    if (-not (Test-Path (Join-Path $wt '.git'))) {
        & git -C $repoDir worktree add --quiet --detach $wt origin/main | Out-Host
    }
    else {
        & git -C $wt reset --quiet --hard | Out-Host
        & git -C $wt clean -fdq | Out-Host
        & git -C $wt checkout --quiet --detach origin/main | Out-Host
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Step "  $Sport refresh FAILED: could not prepare worktree '$wt'"
        return $result
    }

    # renv's autoloader is switched off for this call, as the sport repos' CI
    # does: in a fresh worktree it would activate an empty project library and
    # hide the jsonlite installed in the user library.
    $refreshArgs = @($cfg.Args)
    $renvBefore  = $env:RENV_CONFIG_AUTOLOADER_ENABLED
    $env:RENV_CONFIG_AUTOLOADER_ENABLED = 'FALSE'
    $printed = New-Object System.Collections.Generic.List[string]
    Push-Location $wt
    try {
        # Kept and still shown line by line, so the log reads as before.
        & $rscript 'tools/refresh_live_results.R' @refreshArgs |
            ForEach-Object { $printed.Add([string] $_); $_ } | Out-Host
        $rc = $LASTEXITCODE
    }
    finally {
        Pop-Location
        $env:RENV_CONFIG_AUTOLOADER_ENABLED = $renvBefore
    }
    if ($rc -ne 0) {
        Write-Step "  $Sport refresh FAILED: refresh_live_results.R exited $rc"
        return $result
    }

    # NFL leaves a final in a week after its active week to its next full run.
    foreach ($line in $printed) {
        if ($line -match '^\s*Finals deferred\b.*:\s*(\d+)\s*$' -and $Matches[1] -notmatch '^0+$') {
            Write-Step "  ${Sport}: $($Matches[1]) final(s) deferred to the morning run"
        }
    }

    $changed = & git -C $wt status --porcelain -- @($cfg.Paths)
    $filesChanged = -not [string]::IsNullOrWhiteSpace(($changed -join ''))
    $result.ModelReason = Get-ModelRefreshReason -Sport $Sport -Output $printed.ToArray() -FilesChanged $filesChanged
    if (-not $filesChanged) {
        Write-Step "  ${Sport}: no changed files; nothing to commit"
        $result.Ok = $true
        return $result
    }

    & git -C $wt add -- @($cfg.Paths) | Out-Host
    & git -C $wt commit --quiet `
        -m 'chore(data): refresh finished game results' `
        -m 'Written by the aggregator''s tools/run_refresh_slot.ps1 running tools/refresh_live_results.R on the scheduling workstation. Scores, plus the grading and counts that follow mechanically from them - no prediction was recomputed and no model was re-fit.' | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Write-Step "  $Sport refresh FAILED: could not commit the refreshed results"
        return $result
    }

    & git -C $wt push --quiet origin HEAD:main | Out-Host
    if ($LASTEXITCODE -ne 0) {
        # Something else landed on main while the refresh ran. Replay the one
        # commit on top of it and try once more.
        Write-Step "  ${Sport}: push rejected; rebasing onto the new origin/main and retrying once"
        & git -C $wt fetch --quiet origin main | Out-Host
        & git -C $wt rebase --quiet origin/main | Out-Host
        if ($LASTEXITCODE -ne 0) {
            & git -C $wt rebase --abort | Out-Host
            Write-Step "  $Sport refresh FAILED: refreshed results conflict with a newer commit on main"
            return $result
        }
        & git -C $wt push --quiet origin HEAD:main | Out-Host
        if ($LASTEXITCODE -ne 0) {
            Write-Step "  $Sport refresh FAILED: could not push the refreshed results"
            return $result
        }
    }

    $sha = ([string] (& git -C $wt rev-parse --short HEAD)).Trim()
    Write-Step "  ${Sport}: pushed refreshed results ($sha)"
    $result.Ok = $true
    $result.Committed = $true
    return $result
}

# --- Checkout safety ------------------------------------------------------

function Assert-ScheduledCheckoutSafety {
    <#
        GUARDS AGAINST THE SHARED-CHECKOUT COLLISION IN front-office issue #105.

        This script's WorkingDirectory IS the same checkout that interactive
        sessions and agents use for feature work (see register_refresh_tasks.ps1,
        which sets -WorkingDirectory $REPO_DIR). On 2026-11-10, a scheduled
        pipeline in a sibling repo ran successfully while a subagent had left
        that same checkout on a feature branch with uncommitted changes. The
        downstream publish gate correctly refused
        ("assertion E FAILED ... HEAD=<branch> expected=main"), but a later
        cleanup pass discarded 8 regenerated JSON files and a cache file by
        running `git checkout -- .` without stashing first, instead of landing
        on main the safe way. Published data stayed stale for ~30 hours.

        So before this script dispatches anything, it forces THIS checkout
        back onto `main`, stashing (never discarding) whatever a feature
        branch left behind, and refuses to proceed -- loudly, non-zero exit --
        if it cannot land cleanly on `main`. Feature work belongs in its own
        `git worktree`; this checkout is for the scheduled pipeline only and
        must stay on `main` and clean. See CLAUDE.md, "Scheduled checkouts
        stay on main".

        Invoke-ModelRefresh also calls this on each sport's PRIMARY checkout
        before pulling it, with its own -StashMessage tag, and catches the
        throw so one sport's bad checkout skips only that sport's model
        refresh. Before that, the pull relied on `git pull --autostash`; when
        the checkout was dirty with pipeline output the autostash could not be
        re-applied and left model_diagnostics.json conflicted ("needs merge"),
        which then failed the sport's own checkout guard and had to be
        untangled by hand.

        `-u` is passed to `git stash push` ONLY when there are untracked,
        non-ignored files. On Windows, `git stash -u` has been seen to create
        the stash and then fail with "Permission denied" while cleaning an
        ignored-but-present directory (renv/cache), leaving a half-cleaned
        tree. Tracked-only changes need no `-u`.
    #>
    param(
        [Parameter(Mandatory)] [string] $RepoDir,
        [string] $StashMessage = 'issue-105 scheduled-checkout-guard',
        [switch] $WhatIfOnly
    )

    function Invoke-CheckoutGit {
        <#
            Native stderr is deliberately NOT redirected -- same reasoning as
            Invoke-Gh above: in Windows PowerShell 5.1, redirecting a native
            command's stderr wraps each line in an ErrorRecord and sets $? to
            $false even on exit code 0 (e.g. git's routine "LF will be
            replaced by CRLF" notice on stash/checkout). Only $LASTEXITCODE is
            trusted for success/failure here.
        #>
        param([string[]] $GitArgs)
        $output = & git -C $RepoDir @GitArgs
        return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($output -join "`n") }
    }

    if (-not (Test-Path (Join-Path $RepoDir '.git'))) {
        throw "CHECKOUT GUARD FAILED: $RepoDir does not look like a git checkout (no .git). Refusing to run a scheduled pipeline here."
    }

    $branch = Invoke-CheckoutGit @('rev-parse', '--abbrev-ref', 'HEAD')
    if ($branch.ExitCode -ne 0) {
        throw "CHECKOUT GUARD FAILED: could not determine current branch in $RepoDir -- $($branch.Output)"
    }
    $currentBranch = $branch.Output.Trim()

    $status = Invoke-CheckoutGit @('status', '--porcelain')
    if ($status.ExitCode -ne 0) {
        throw "CHECKOUT GUARD FAILED: 'git status' failed in $RepoDir -- $($status.Output)"
    }
    $isDirty = -not [string]::IsNullOrWhiteSpace($status.Output)

    if ($currentBranch -eq 'main' -and -not $isDirty) {
        Write-Step "checkout guard: already on main and clean -- proceeding"
        return
    }

    Write-Step "checkout guard: HEAD=$currentBranch dirty=$isDirty -- stashing (if needed) and landing on main"

    # Untracked files that are NOT ignored are the only reason to pass -u; see
    # the note above on `git stash -u` and ignored directories on Windows.
    $stashArgs = @('stash', 'push')
    if ($isDirty) {
        $untracked = Invoke-CheckoutGit @('ls-files', '--others', '--exclude-standard')
        if ($untracked.ExitCode -ne 0) {
            throw "CHECKOUT GUARD FAILED: 'git ls-files --others' failed in $RepoDir -- $($untracked.Output)"
        }
        if (-not [string]::IsNullOrWhiteSpace($untracked.Output)) { $stashArgs += '-u' }
    }
    $stashCmd = $stashArgs -join ' '
    $stashArgs += @('-m', $StashMessage)

    if ($WhatIfOnly) {
        if ($isDirty) { Write-Host "  would run: git -C $RepoDir $stashCmd -m '$StashMessage'" }
        if ($isDirty) { Write-Host "  dirty paths now:"; $status.Output -split "`n" | ForEach-Object { Write-Host "    $_" } }
        Write-Host "  would run: git -C $RepoDir checkout main"
        return
    }

    if ($isDirty) {
        $stashBefore = (Invoke-CheckoutGit @('rev-parse', '--verify', '--quiet', 'refs/stash')).Output.Trim()
        $stash = Invoke-CheckoutGit $stashArgs
        $stashAfter  = (Invoke-CheckoutGit @('rev-parse', '--verify', '--quiet', 'refs/stash')).Output.Trim()
        if ($stash.ExitCode -ne 0) {
            # The stash may have been created before the failure (the -u clean
            # step runs last); name it so it can be found and re-applied.
            $created = if ($stashAfter -and $stashAfter -ne $stashBefore) { " A stash WAS created before the failure: $stashAfter ('$StashMessage')." } else { '' }
            throw "CHECKOUT GUARD FAILED: '$stashCmd' failed in $RepoDir -- $(if ($stash.Output) { $stash.Output } else { 'see the git error printed above' }).$created Refusing to touch a dirty checkout it could not safely preserve."
        }
        if (-not $stashAfter -or $stashAfter -eq $stashBefore) {
            throw "CHECKOUT GUARD FAILED: 'git stash push' exited 0 in $RepoDir but created no stash. Refusing to proceed on a tree it could not preserve."
        }
        Write-Step "  stashed dirty tree with '$stashCmd' as $stashAfter ('$StashMessage')"
    }

    $checkout = Invoke-CheckoutGit @('checkout', 'main')
    if ($checkout.ExitCode -ne 0) {
        throw "CHECKOUT GUARD FAILED: 'git checkout main' failed in $RepoDir -- $($checkout.Output). Refusing to run a scheduled pipeline from a non-main checkout. (Work was stashed, not lost -- see 'git stash list'.)"
    }

    # Do not trust exit codes alone -- re-verify the landing spot, since this
    # is exactly the assertion that failed to stop issue #105's bad cleanup.
    $verifyBranch = (Invoke-CheckoutGit @('rev-parse', '--abbrev-ref', 'HEAD')).Output.Trim()
    $verifyStatus = (Invoke-CheckoutGit @('status', '--porcelain')).Output

    if ($verifyBranch -ne 'main') {
        throw "CHECKOUT GUARD FAILED: expected HEAD=main after checkout, got HEAD=$verifyBranch in $RepoDir. Refusing to run."
    }
    if (-not [string]::IsNullOrWhiteSpace($verifyStatus)) {
        throw "CHECKOUT GUARD FAILED: $RepoDir is still dirty after stash+checkout in $RepoDir. Refusing to run. Status:`n$verifyStatus"
    }

    Write-Step "checkout guard: landed cleanly on main"
}

# --- Plan ----------------------------------------------------------------

function Get-RemoteHead {
    <#
        The sha at the tip of a repo's main branch, or '' if it cannot be read.
        Compared before and after a refresh run to learn whether that run
        committed new results. An unreadable sha is treated as "unknown" and
        never triggers a model refresh.
    #>
    param([string] $Repo)

    $sha = & gh api "repos/$Repo/commits/main" --jq '.sha'
    if ($LASTEXITCODE -ne 0 -or -not $sha) { return '' }
    return ([string] $sha).Trim()
}

function Get-LogLength {
    param([string] $Path)
    if (Test-Path -LiteralPath $Path) { return (Get-Item -LiteralPath $Path).Length }
    return [long] 0
}

function Read-LogSince {
    <#
        Text appended to $Path since it was $Offset bytes long. If the file is
        now shorter (the script rotated it to .old), the whole new file is
        read: the run's lines are in it.
    #>
    param([string] $Path, [long] $Offset)
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $len = (Get-Item -LiteralPath $Path).Length
    if ($len -lt $Offset) { $Offset = 0 }
    if ($len -eq $Offset) { return '' }
    $fs = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        [void] $fs.Seek($Offset, 'Begin')
        $buf = New-Object byte[] ($len - $Offset)
        $read = 0
        while ($read -lt $buf.Length) {
            $n = $fs.Read($buf, $read, $buf.Length - $read)
            if ($n -le 0) { break }
            $read += $n
        }
        return [System.Text.Encoding]::UTF8.GetString($buf, 0, $read)
    }
    finally { $fs.Dispose() }
}

function Get-PublishGateFailures {
    <#
        What a sport's publish gate says it refused, from the log text one run
        appended. Empty when the gate passed or did not run. Shared by slot A
        (run_slot_a.ps1) and slots B/C (Invoke-ModelRefresh). Needed because
        NBA's schedule_daily.bat exits with the pipeline's code, so a blocked
        publish exits 0. Pure: no I/O.
    #>
    param(
        [string] $Sport,
        [AllowEmptyString()] [string] $LogText
    )
    $out = New-Object System.Collections.Generic.List[string]
    $lines = @($LogText -split "`r?`n")

    # publish_web.R's assertion table, the same format in all four sports:
    #   "  [FAIL] G. web dataset contracts & components (vitest ...) - payload FAILS ... - 531/532 passed"
    # Stage [FAIL] lines from the pipeline have no "<letter>. " id and are not
    # gate assertions, so they are not matched.
    $assertions = @()
    foreach ($l in $lines) {
        if ($l -match '^\s*\[FAIL\]\s+([A-Z])\.\s+(.+?)\s*$') {
            $id = $Matches[1]
            $rest = $Matches[2]
            $name = ($rest -split '\s+-\s+', 2)[0].Trim()
            if ($name.Length -gt 90) { $name = $name.Substring(0, 87) + '...' }
            $key = "$id|$name"
            if ($assertions -notcontains $key) { $assertions += $key }
        }
    }
    foreach ($a in $assertions) {
        $id, $name = $a -split '\|', 2
        $out.Add("$Sport publish gate assertion $id failed ($name)")
    }

    $blocked = $false
    foreach ($l in $lines) {
        if ($l -match 'WEB PUBLISH GATE BLOCKED' -or
            $l -match 'Publish gate FAILED with exit code' -or
            $l -match 'publish_web\.R failed with exit code') { $blocked = $true; break }
    }
    if ($blocked -and $assertions.Count -eq 0) {
        $out.Add("$Sport publish gate blocked (no [FAIL] assertion line; the commit or push step failed)")
    }
    return $out.ToArray()
}

function Invoke-ModelRefresh {
    <#
        Runs one sport's local pipeline wrappers so standings, ratings and
        playoff probabilities reflect the results the refresh just committed. Returns
        $true only if every step exited 0 and no publish gate blocked. When a
        gate blocked, $script:PublishBlocked is set too, so the caller can say so.

        This runs in the sport's PRIMARY checkout, which pipeline runs often
        leave dirty with regenerated output. It used to be brought up to date
        with `git pull --rebase --autostash`; when the autostash could not be
        re-applied on top of the results the slot had just pushed, the pull
        left web/public/data/model_diagnostics.json conflicted, the sport's
        own schedule_daily.bat guard refused to run, and the checkout had to
        be repaired by hand. So the checkout is first brought to a clean
        `main` by Assert-ScheduledCheckoutSafety, which stashes (never
        discards) anything dirty under a tag unique to this run, and only
        then pulled, with no autostash. Any guard failure skips this sport's
        model refresh and lets the rest of the slot continue.

        The wrappers see FRONT_OFFICE_SLOT set to this slot's letter, so they
        never inherit an "A" from the shell (NBA_analytics#600). Without
        -SlotName they see "refresh".
    #>
    param(
        [string] $Sport,
        [string] $SlotName = 'refresh',
        [switch] $WhatIfOnly
    )

    $script:PublishBlocked = $false
    $cfg = $MODEL_REFRESH[$Sport]
    $dir = Join-Path $WORKSPACE_ROOT $cfg.Dir
    $sportLog = Join-Path $dir $cfg.Log

    # Unique per sport and run, so a stash left behind can be traced to the
    # slot run that made it ('git stash list' shows the message).
    $stashTag = "slot-refresh $Sport $((Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ'))"

    if ($WhatIfOnly) {
        Write-Host "  would bring '$dir' to a clean main (stash tag '$stashTag'). As of now:"
        try {
            Assert-ScheduledCheckoutSafety -RepoDir $dir -StashMessage $stashTag -WhatIfOnly
        }
        catch {
            Write-Host "  $Sport model refresh would be SKIPPED: $($_.Exception.Message)"
        }
        Write-Host "  would run: git -C $dir pull --quiet --rebase origin main"
        Write-Host "  then run:"
        foreach ($step in $cfg.Steps) { Write-Host "    $($step -join ' ')" }
        return $true
    }

    if (-not (Test-Path (Join-Path $dir '.git'))) {
        Write-Step "  $Sport model refresh SKIPPED: no checkout at '$dir'"
        return $false
    }

    # The publish gate only pushes from main, and the pipeline must start from
    # the results the refresh just committed, or its push is rejected. Land on
    # a clean main first; the guard throws on anything it cannot do safely.
    Write-Step "  ${Sport}: checking its checkout before the model refresh"
    try {
        Assert-ScheduledCheckoutSafety -RepoDir $dir -StashMessage $stashTag
    }
    catch {
        Write-Step "  $Sport model refresh SKIPPED: $($_.Exception.Message)"
        return $false
    }

    # No --autostash: the tree is clean now, so there is nothing to re-apply.
    # --rebase stays (not --ff-only) because the sport's publish wrapper
    # commits in this checkout, and a commit whose push failed would make a
    # fast-forward impossible. Output goes to Out-Host so it cannot leak into
    # this function's return value.
    & git -C $dir pull --quiet --rebase origin main | Out-Host
    if ($LASTEXITCODE -ne 0) {
        # Never leave a rebase half-done in a checkout a scheduled task uses.
        $rebaseDirs = @('rebase-merge', 'rebase-apply') | ForEach-Object {
            $p = ([string] (& git -C $dir rev-parse --git-path $_)).Trim()
            if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $dir $p }
            $p
        }
        if (@($rebaseDirs | Where-Object { Test-Path $_ }).Count -gt 0) {
            & git -C $dir rebase --abort | Out-Host
            Write-Step "  ${Sport}: pull stopped mid-rebase; aborted it (exit $LASTEXITCODE)"
        }
        Write-Step "  $Sport model refresh SKIPPED: could not bring the checkout up to date with origin/main"
        return $false
    }

    foreach ($step in $cfg.Steps) {
        $bat = Join-Path $dir $step[0]
        if (-not (Test-Path $bat)) {
            Write-Step "  $Sport model refresh FAILED: missing $bat"
            return $false
        }
        # PowerShell 5.1 unwraps a 1-element array returned from an `if` expression into a
        # scalar [string], causing `@stepArgs` splatting to pass "publish" as "p u b l i s h".
        [string[]] $stepArgs = @()
        if ($step.Count -gt 1) {
            $stepArgs = @($step[1..($step.Count - 1)])
        }
        Write-Step "  $Sport model refresh: $($step -join ' ')"
        $logOffset = Get-LogLength $sportLog
        Push-Location $dir
        $slotBefore = $env:FRONT_OFFICE_SLOT
        $env:FRONT_OFFICE_SLOT = $SlotName
        try {
            # Out-Host, so the wrapper's printed lines stay visible but never
            # join this function's return value: an array holding them plus
            # $false is truthy, and the caller would miss the failure.
            # $LASTEXITCODE still holds cmd.exe's exit code after the pipe.
            & cmd.exe /c $bat @stepArgs | Out-Host
            $rc = $LASTEXITCODE
        }
        finally {
            $env:FRONT_OFFICE_SLOT = $slotBefore
            Pop-Location
        }
        $gate = @(Get-PublishGateFailures -Sport $Sport -LogText (Read-LogSince $sportLog $logOffset))
        if ($gate.Count -gt 0) {
            $script:PublishBlocked = $true
            foreach ($g in $gate) { Write-Step "  FAILED: $g" }
            Write-Step "  $Sport publish BLOCKED: $($step[0]) exited $rc, but its new numbers were not published (see $sportLog)"
            return $false
        }
        if ($rc -ne 0) {
            Write-Step "  $Sport model refresh FAILED: $($step[0]) exited $rc (see that sport's logs)"
            return $false
        }
    }

    Write-Step "  $Sport model refresh completed"
    return $true
}

function Get-SlotPlan {
    param(
        [string]   $Slot,
        [string[]] $Sports
    )

    $explicitOverride = ($null -ne $Sports -and $Sports.Count -gt 0)
    $selected = if ($explicitOverride) { $Sports } else { @($SPORT_REPOS.Keys) }

    foreach ($s in $selected) {
        if (-not $SPORT_REPOS.Contains($s)) {
            throw "Unknown sport '$s'. Known: $($SPORT_REPOS.Keys -join ', ')."
        }
    }

    # Step 1 (refresh) dispatches each sport in $selected. Step 2 (subtree sync)
    # syncs all 4 sports on a default full-slot run.
    # When -Sports is passed explicitly for single-sport debugging, narrow the
    # sync to match.
    $syncList = $selected

    return [pscustomobject]@{
        Slot       = $Slot
        Sports     = $selected
        SyncSports = ($syncList -join ' ')
    }
}

# --- Entry point ---------------------------------------------------------

function Invoke-RefreshSlot {
    param(
        [string]   $Slot,
        [switch]   $DryRun,
        [string[]] $Sports,
        [switch]   $SkipSync,
        [switch]   $SkipModelRefresh,
        [switch]   $HostedRefresh
    )

    Assert-ScheduledCheckoutSafety -RepoDir $REPO_DIR -WhatIfOnly:$DryRun

    $plan = Get-SlotPlan -Slot $Slot -Sports $Sports

    Write-Output "=== Refresh slot $($plan.Slot)"
    Write-Output "    sports:        $($plan.Sports -join ', ')"
    Write-Output "    refresh:       $(if ($HostedRefresh) { 'hosted workflow (-HostedRefresh)' } else { 'local, in ' + $REFRESH_WORKTREE_ROOT })"
    Write-Output "    publish:     $(if ($SkipSync) { 'NO (-SkipSync)' } else { 'yes, via ' + $SYNC_WORKFLOW })"
    Write-Output "    model refresh: $(if ($SkipModelRefresh) { 'NO (-SkipModelRefresh)' } else { 'on newly final games or when still owed, for ' + (@($MODEL_REFRESH.Keys) -join ', ') })"
    Write-Output "    git prompts:   off (#330): GIT_ASK_YESNO=$env:GIT_ASK_YESNO GIT_TERMINAL_PROMPT=$env:GIT_TERMINAL_PROMPT"
    if ($DryRun) { Write-Output "    MODE:          DRY RUN, nothing will be dispatched" }
    Write-Output ""

    $failed = @()

    foreach ($sport in $plan.Sports) {
        $repo = $SPORT_REPOS[$sport]
        $wantsModel = (-not $SkipModelRefresh) -and $MODEL_REFRESH.Contains($sport)
        $reason = ''

        if ($HostedRefresh) {
            $headBefore = if ($wantsModel -and -not $DryRun) { Get-RemoteHead -Repo $repo } else { '' }

            $ok = Invoke-WorkflowAndWait `
                -Repo $repo `
                -Workflow $REFRESH_WORKFLOW `
                -WhatIfOnly:$DryRun

            # The hosted run's output is not read here, so there is no count
            # of new finals: a moved tip is the signal. Any changed file or
            # another push landing in the same minute also moves it; the cost
            # of that false positive is one extra pipeline run.
            if ($ok -and $headBefore) {
                $headAfter = Get-RemoteHead -Repo $repo
                if ($headAfter -and $headBefore -ne $headAfter) { $reason = 'the hosted refresh moved main' }
            }
        }
        else {
            $refresh = Invoke-LocalRefresh -Sport $sport -WhatIfOnly:$DryRun
            $ok      = $refresh.Ok
            $reason  = $refresh.ModelReason
        }

        # Written before the model refresh starts, so a run that is killed
        # half-way is owed too, and also when it cannot start in this slot
        # (push failed, -SkipModelRefresh).
        if ($reason -and $MODEL_REFRESH.Contains($sport)) {
            Set-OwedModelRefresh -Sport $sport -SlotName $Slot -Reason $reason
        }

        if (-not $ok) { $failed += $sport; continue }
        if (-not $wantsModel) { continue }

        if ($DryRun) {
            $owed = Get-OwedModelRefresh -Sport $sport
            if ($owed) { Write-Host "  whatever that refresh finds ($owed):" }
            else { Write-Host "  if that refresh finds newly final games:" }
            [void] (Invoke-ModelRefresh -Sport $sport -WhatIfOnly)
            Write-Host "  then re-apply $sport live results after the model refresh (refresh_live_results.R again)"
            continue
        }

        if (-not $reason) { $reason = Get-OwedModelRefresh -Sport $sport }
        if ($reason) {
            Write-Step "  ${sport}: $reason; refreshing standings and playoff probabilities"
            $modelOk = Invoke-ModelRefresh -Sport $sport -SlotName $Slot
            if ($modelOk) { Clear-OwedModelRefresh -Sport $sport }
            else {
                $failed += if ($script:PublishBlocked) { "$sport-publish-blocked" } else { "$sport-model-refresh" }
            }

            # The model refresh rebuilds the matchups JSON from scratch and
            # drops the finals patched in above (see MODEL REFRESH ON NEW
            # RESULTS in the header), so patch them back in. Runs whether or
            # not the model refresh succeeded; never re-runs the model refresh
            # and never marks one as owed.
            Write-Step "  $sport re-applying live results after the model refresh"
            $reapply = Invoke-LocalRefresh -Sport $sport
            if (-not $reapply.Ok) { $failed += "$sport-reapply" }
        }
        else {
            Write-Step "  ${sport}: no newly final games; model refresh skipped"
        }
    }

    # The sync still runs when a sport failed. A failed refresh leaves that
    # repo's JSON untouched, so syncing cannot publish bad data -- and
    # withholding the sync would also withhold the sports that DID succeed.
    if (-not $SkipSync) {
        Write-Output ""
        $syncOk = Invoke-WorkflowAndWait `
            -Repo $AGGREGATOR_REPO `
            -Workflow $SYNC_WORKFLOW `
            -Inputs @("sports=$($plan.SyncSports)", 'deploy=true') `
            -WhatIfOnly:$DryRun

        if (-not $syncOk) { $failed += 'aggregator-sync' }
    }

    Write-Output ""
    if ($failed.Count -gt 0) {
        Write-Output "=== slot $($plan.Slot) finished WITH FAILURES: $($failed -join ', ')"
        Send-SlotFailureAlert `
            -Slot $plan.Slot `
            -FailedSteps $failed `
            -LogFileName $script:CurrentLogFileName `
            -WhatIfOnly:$DryRun
        # Flag rather than `exit` here: `exit` inside a function unwinds the
        # whole script WITHOUT running the caller's finally block, which would
        # leave Start-Transcript open and the log truncated. The exit code is
        # set at the bottom, after the transcript is closed.
        $script:SlotFailed = $true
        return
    }

    Write-Output "=== slot $($plan.Slot) completed cleanly"
}

function Resolve-DiscordWebhook {
    $candidates = @('FRONT_OFFICE_DISCORD_WEBHOOK', 'DISCORD_WEBHOOK', 'DISCORD_WEBHOOK_URL')
    foreach ($name in $candidates) {
        $val = [Environment]::GetEnvironmentVariable($name)
        if ($val -and $val.Trim()) { return $val.Trim() }
    }

    $homeDir = if ($env:HOME) { $env:HOME } elseif ($env:USERPROFILE) { $env:USERPROFILE } else { '' }
    if ($homeDir) {
        $renv = Join-Path $homeDir '.Renviron'
        if (Test-Path $renv) {
            $lines = Get-Content -Path $renv -ErrorAction SilentlyContinue
            foreach ($name in $candidates) {
                $prefix = "$name="
                foreach ($line in $lines) {
                    $trimmed = $line.Trim()
                    if (-not $trimmed -or $trimmed.StartsWith('#')) { continue }
                    if ($trimmed.StartsWith($prefix)) {
                        $raw = $trimmed.Substring($prefix.Length).Trim()
                        if (($raw.StartsWith('"') -and $raw.EndsWith('"')) -or ($raw.StartsWith("'") -and $raw.EndsWith("'"))) {
                            $raw = $raw.Substring(1, $raw.Length - 2).Trim()
                        }
                        if ($raw) { return $raw }
                    }
                }
            }
        }
    }
    return ''
}

function Send-SlotFailureAlert {
    param(
        [string]   $Slot,
        [string[]] $FailedSteps,
        [string]   $LogFileName = '',
        [switch]   $WhatIfOnly,
        # Heading of the alert. Defaults to the slot B/C wording; the slot A
        # wrapper (run_slot_a.ps1) and the live freshness check
        # (run_freshness_check.ps1) pass their own so one alert path serves all.
        [string]   $Title = '',
        # Word in front of the listed items. Slot A passes another one when the
        # run itself was fine (NBA forecasts not logged).
        [string]   $Label = 'Failed'
    )

    if (-not $Title) { $Title = "Front Office Slot $Slot Refresh Failed" }
    $summary = ($FailedSteps -join ', ')
    $logNote = if ($LogFileName) { " (log: $LogFileName)" } else { '' }
    if ($WhatIfOnly) {
        Write-Host "  would post Discord failure alert: $Title`: $summary$logNote"
        return
    }

    $webhook = Resolve-DiscordWebhook
    if (-not $webhook) {
        Write-Step "  no Discord webhook configured; skipping failure alert"
        return
    }

    $stampUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss UTC')
    $bodyText = "**$Title**`n- **$Label**: ``$summary```n- **Time**: $stampUtc"
    if ($LogFileName) {
        $bodyText += "`n- **Log**: ``$LogFileName``"
    }
    $payload = (@{ content = $bodyText } | ConvertTo-Json -Depth 4 -Compress)

    try {
        [void] (Invoke-RestMethod -Uri $webhook -Method Post -ContentType 'application/json' -Body $payload -TimeoutSec 10)
        Write-Step "  posted Discord failure alert: $Title"
    }
    catch {
        $msg = $_.Exception.Message -replace 'https://discord(?:app)?\.com/api/webhooks/\S+', '[REDACTED_WEBHOOK]'
        Write-Step "  Discord failure alert failed: $msg"
    }
}

# Get-GitFalsePath and Set-NonInteractiveGit (#330) live in the shared helper
# tools/git_noninteractive.ps1, dot-sourced at the top of this script.

function Get-LeftoverDirStatePath {
    param([string] $RepoDir)
    # Inside .git: never tracked, never seen by the checkout guard.
    $rel = (& git -C $RepoDir rev-parse --git-path fo-refresh-leftover-dirs.txt 2>$null | Out-String).Trim()
    if (-not $rel) { return $null }
    if ([System.IO.Path]::IsPathRooted($rel)) { return $rel }
    return (Join-Path $RepoDir $rel)
}

function Remove-EmptyLeftoverDir {
    <#
        Removes $Path only if no file at all is left under it (empty folders
        only). Never deletes a file and never runs git clean (CLAUDE.md).
        Returns 'removed', 'gone', 'not-empty' or 'failed'.
    #>
    param([string] $Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return 'gone' }
    $anyFile = Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($anyFile) { return 'not-empty' }
    try {
        Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
        return 'removed'
    }
    catch {
        return 'failed'
    }
}

function Get-UndeletedDirs {
    <#
        Folders a merge from $Before to $After should have removed (every
        tracked file under them was deleted) that are still on disk. Returns
        repo-relative paths, outermost only.
    #>
    param([string] $RepoDir, [string] $Before, [string] $After)
    $deleted = @(& git -C $RepoDir diff --name-only --diff-filter=D $Before $After 2>$null)
    $dirs = New-Object System.Collections.Generic.HashSet[string]
    foreach ($f in $deleted) {
        $d = ($f -replace '\\', '/')
        while ($d.Contains('/')) {
            $d = $d.Substring(0, $d.LastIndexOf('/'))
            [void] $dirs.Add($d)
        }
    }
    $left = @()
    foreach ($d in ($dirs | Sort-Object)) {
        if (-not (Test-Path -LiteralPath (Join-Path $RepoDir $d) -PathType Container)) { continue }
        $tracked = (& git -C $RepoDir ls-files -- $d 2>$null | Select-Object -First 1)
        if ($tracked) { continue }
        if ($left | Where-Object { $d.StartsWith("$_/") }) { continue }
        $left += $d
    }
    return , $left
}

function Invoke-LeftoverDirCleanup {
    <#
        Folders git could not delete during an earlier self-update (#330),
        listed in the state file. Removes each one that is now empty, keeps
        the ones still held open for the next run, and drops (with a warning)
        any that now hold files: those are left alone for a person to check.
    #>
    param([string] $RepoDir)
    $state = Get-LeftoverDirStatePath -RepoDir $RepoDir
    if (-not $state -or -not (Test-Path -LiteralPath $state -PathType Leaf)) { return }
    $keep = @()
    foreach ($d in @(Get-Content -LiteralPath $state | Where-Object { $_.Trim() })) {
        $result = Remove-EmptyLeftoverDir -Path (Join-Path $RepoDir $d)
        switch ($result) {
            'removed'   { Write-Step "  leftover folder from an earlier self-update removed: $d" }
            'failed'    { Write-Step "  WARNING: leftover folder $d is still held open; will try again next run"; $keep += $d }
            'not-empty' { Write-Step "  WARNING: leftover folder $d now contains files; left alone, not retried" }
        }
    }
    if ($keep.Count -gt 0) { Set-Content -LiteralPath $state -Value $keep -Encoding utf8 }
    else { Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue }
}

function Register-UndeletedDirs {
    <#
        After the self-update merge: tries once more to remove each folder
        git could not delete, then logs and records the ones still there.
    #>
    param([string] $RepoDir, [string] $Before, [string] $After)
    $left = Get-UndeletedDirs -RepoDir $RepoDir -Before $Before -After $After
    if ($left.Count -eq 0) { return }
    $stuck = @()
    foreach ($d in $left) {
        $result = Remove-EmptyLeftoverDir -Path (Join-Path $RepoDir $d)
        if ($result -eq 'removed' -or $result -eq 'gone') { continue }
        $why = if ($result -eq 'not-empty') { 'it still holds untracked files' } else { 'another process has it open' }
        Write-Step "  WARNING: self-update: git could not delete folder $d ($why); left on disk"
        if ($result -eq 'failed') { $stuck += $d }
    }
    if ($stuck.Count -gt 0) {
        $state = Get-LeftoverDirStatePath -RepoDir $RepoDir
        if ($state) {
            $existing = @()
            if (Test-Path -LiteralPath $state -PathType Leaf) { $existing = @(Get-Content -LiteralPath $state | Where-Object { $_.Trim() }) }
            Set-Content -LiteralPath $state -Value (@($existing + $stuck) | Sort-Object -Unique) -Encoding utf8
            Write-Step "  self-update: will remove the empty leftover folder(s) on the next run"
        }
    }
}

function Sync-SlotRepoAndCheckReexec {
    param(
        [string] $RepoDir,
        [switch] $WhatIfOnly
    )

    if ($env:FRONT_OFFICE_SLOT_REEXEC -eq '1') { return $false }

    $beforeHead = (& git -C $RepoDir rev-parse HEAD 2>$null | Out-String).Trim()
    if ($WhatIfOnly) {
        Write-Host "  would run: git -C $RepoDir fetch --quiet origin main && git -C $RepoDir merge --ff-only --quiet origin/main"
        return $false
    }

    Invoke-LeftoverDirCleanup -RepoDir $RepoDir

    & git -C $RepoDir fetch --quiet origin main
    if ($LASTEXITCODE -ne 0) {
        Write-Step "  self-update: git fetch origin main failed (exit $LASTEXITCODE); continuing on current HEAD"
        return $false
    }
    & git -C $RepoDir merge --ff-only --quiet origin/main
    if ($LASTEXITCODE -ne 0) {
        Write-Step "  self-update: fast-forward merge failed (exit $LASTEXITCODE); continuing on current HEAD"
        return $false
    }

    $afterHead = (& git -C $RepoDir rev-parse HEAD 2>$null | Out-String).Trim()
    if (-not $beforeHead -or -not $afterHead -or $beforeHead -eq $afterHead) { return $false }

    Write-Step "  self-update: fast-forwarded main ($($beforeHead.Substring(0, 7)) -> $($afterHead.Substring(0, 7)))"
    Register-UndeletedDirs -RepoDir $RepoDir -Before $beforeHead -After $afterHead
    $changedSelf = (& git -C $RepoDir diff --name-only $beforeHead $afterHead -- 'tools/run_refresh_slot.ps1' 'tools/slot_guard.ps1' 2>$null | Out-String).Trim()
    if ($changedSelf) {
        Write-Step "  self-update: tools/run_refresh_slot.ps1 changed on origin/main; re-executing updated script"
        return $true
    }
    return $false
}

$script:CurrentLogFileName = ''

if ($MyInvocation.InvocationName -ne '.') {
    # Transcript is started here rather than inside Invoke-RefreshSlot so that
    # a parameter-validation throw (an unknown sport, say) is still captured.
    Set-NonInteractiveGit
    $script:SlotFailed = $false
    $reexecExitCode = $null
    $transcribing = $false
    if ($LogDir) {
        if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
        $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss')
        $reexecSuffix = if ($env:FRONT_OFFICE_SLOT_REEXEC -eq '1') { '-reexec' } else { '' }
        $script:CurrentLogFileName = "slot-$Slot-$stamp$reexecSuffix.log"
        Start-Transcript -Path (Join-Path $LogDir $script:CurrentLogFileName) | Out-Null
        $transcribing = $true
    }

    # Only a full, real run is guarded and recorded. The re-exec'd child does
    # not check again: its parent already decided to run.
    $fullRun = (-not $DryRun) -and (-not $SkipSync) -and (-not $SkipModelRefresh) -and (-not $Sports)
    if ($fullRun -and $env:FRONT_OFFICE_SLOT_REEXEC -ne '1') {
        $hours = Resolve-SlotGuardHours -Slot $Slot -Hours $GuardHours
        if (Enter-SlotGuard -Root $WORKSPACE_ROOT -Key $Slot -WindowHours $hours -Force:$Force) {
            if ($transcribing) { Stop-Transcript | Out-Null }
            exit 0
        }
    }

    # The re-exec'd child runs under its parent, which already holds the marker.
    $holdsMarker = (-not $DryRun) -and ($env:FRONT_OFFICE_SLOT_REEXEC -ne '1')
    $wroteMarker = $false
    try {
        if ($holdsMarker) {
            Set-Content -LiteralPath $SLOT_MARKER -Value "$PID $((Get-Date).ToUniversalTime().ToString('o')) slot-$Slot" -Encoding ascii
            $wroteMarker = $true
            Wait-ArchivePass
        }
        Assert-ScheduledCheckoutSafety -RepoDir $REPO_DIR -WhatIfOnly:$DryRun
        $needsReexec = Sync-SlotRepoAndCheckReexec -RepoDir $REPO_DIR -WhatIfOnly:$DryRun

        if ($needsReexec) {
            if ($transcribing) { Stop-Transcript | Out-Null; $transcribing = $false }
            [string[]] $reexecArgs = @('-Slot', $Slot)
            if ($LogDir) { $reexecArgs += @('-LogDir', $LogDir) }
            if ($Sports -and $Sports.Count -gt 0) { $reexecArgs += @('-Sports') + $Sports }
            if ($SkipSync) { $reexecArgs += '-SkipSync' }
            if ($SkipModelRefresh) { $reexecArgs += '-SkipModelRefresh' }
            if ($HostedRefresh) { $reexecArgs += '-HostedRefresh' }
            if ($DryRun) { $reexecArgs += '-DryRun' }

            $prevReexec = $env:FRONT_OFFICE_SLOT_REEXEC
            $env:FRONT_OFFICE_SLOT_REEXEC = '1'
            try {
                & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @reexecArgs
                $reexecExitCode = $LASTEXITCODE
            }
            finally {
                $env:FRONT_OFFICE_SLOT_REEXEC = $prevReexec
            }
        }
        else {
            Invoke-RefreshSlot `
                -Slot $Slot `
                -DryRun:$DryRun `
                -Sports $Sports `
                -SkipSync:$SkipSync `
                -SkipModelRefresh:$SkipModelRefresh `
                -HostedRefresh:$HostedRefresh

            if ($fullRun -and -not $script:SlotFailed) {
                Set-SlotGuardStamp -Root $WORKSPACE_ROOT -Key $Slot -LogName $script:CurrentLogFileName
            }
        }
    }
    finally {
        if ($wroteMarker) { Remove-Item -LiteralPath $SLOT_MARKER -Force -ErrorAction SilentlyContinue }
        if ($transcribing) { Stop-Transcript | Out-Null }
    }

    if ($null -ne $reexecExitCode) { exit $reexecExitCode }

    # Non-zero so Task Scheduler records a failing LastTaskResult; a silently
    # green run is the exact failure mode this whole design exists to remove.
    if ($script:SlotFailed) { exit 1 }
}
