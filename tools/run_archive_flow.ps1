<#
.SYNOPSIS
    One pass of the game-flow archive (NBA_analytics#371, NFL_analytics#288)
    from this workstation: run each sport's web/scripts/archive-flow producer,
    push any newly archived games, then dispatch the aggregator's subtree sync
    once so the site picks them up.

.DESCRIPTION
    WHY THIS RUNS HERE AND NOT ON A GITHUB CRON: the same reason as
    run_refresh_slot.ps1 (read its header). GitHub's scheduled triggers fired
    5-9 hours late in this account, which would turn "archived within about
    35 minutes of the final" into "archived tomorrow". Task Scheduler on this
    box fires within seconds. Registered by register_refresh_tasks.ps1 to
    repeat every 30 minutes through the evening.

    WHY THE PRODUCER RUNS LOCALLY: the sport repos are private, so a hosted
    run every 30 minutes would draw on the account's Actions minutes for a
    script that needs only Node and ESPN's public API. Each sport's
    archive-flow.yml stays as the manual fallback and the backfill path.

    The producer owns every scheduling decision (web/lib/flow/gate.ts plus
    web/public/data/flow/_state.json): which games are due, the measured
    game-length medians, overtime. This script only runs it and publishes.

    STATE IS PUSHED ONLY WITH A NEW GAME FILE. Each pass starts from a fresh
    origin/main, so an unpushed _state.json update (a back-off step) is lost.
    That is deliberate: at a 30-minute cadence the gate's sub-30-minute
    back-off steps are below this trigger's resolution anyway, and pushing a
    state-only commit every pass would put ~20 noise commits a night on main.
    The cost of a lost step is one extra ESPN summary fetch next pass.

    Each sport runs in a scratch worktree under
    <workspace>\.archive-worktrees\<sport>, detached at origin/main. It is
    reset hard at the start of every pass, which is safe here and nowhere
    else: it is this script's own scratch space and nothing else writes to
    it. It is separate from run_refresh_slot.ps1's .refresh-worktrees so a
    refresh slot and an archive pass can run at the same time.

.PARAMETER Sports
    Sports to archive. Defaults to nba nfl.

.PARAMETER DryRun
    Pass --dry-run to each producer and publish nothing.

.PARAMETER SkipSync
    Push new files but do not dispatch sync-sports.yml.

.PARAMETER LogDir
    Write a transcript to <LogDir>\archive_flow_<timestamp>.log.
#>

[CmdletBinding()]
param(
    [string[]] $Sports = @('nba', 'nfl'),
    [switch]   $DryRun,
    [switch]   $SkipSync,
    [string]   $LogDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Non-interactive git for this run and every child it starts (#330): a stale
# .git/worktrees record made git ask "Deletion of directory ... failed. Should
# I try again? (y/n)" and the 2026-12-10 pass waited 16 minutes for an answer.
# First, before anything can run git; tools/test_git_noninteractive.ps1 checks that.
. (Join-Path $PSScriptRoot 'git_noninteractive.ps1')

$AGGREGATOR_REPO = 'kailot-harris/front-office'
$WORKSPACE_ROOT  = if ($env:FRONT_OFFICE_ROOT) { $env:FRONT_OFFICE_ROOT } else { Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }
$ARCHIVE_WORKTREE_ROOT = Join-Path $WORKSPACE_ROOT '.archive-worktrees'

$SPORT_ARCHIVE = [ordered]@{
    nba = @{ Dir = 'NBA Analytics' }
    nfl = @{ Dir = 'NFL Analytics' }
}
$FLOW_PATH = 'web/public/data/flow'

$script:PassFailed = $false

function Write-Step {
    # Write-Host, not Write-Output: see run_refresh_slot.ps1's Write-Step.
    param([string] $Message)
    Write-Host ("[{0:HH:mm:ss}] {1}" -f (Get-Date), $Message)
}

function Get-ProducerCommand {
    # The producer is web/scripts/archive-flow.mjs, or an npm script named
    # archive-flow when the repo runs it through its TS runner.
    param([string] $Wt)
    if (Test-Path (Join-Path $Wt 'web/scripts/archive-flow.mjs')) {
        return @{ Exe = 'node'; Args = @('scripts/archive-flow.mjs') }
    }
    $pkg = Get-Content -Raw -Encoding utf8 (Join-Path $Wt 'web/package.json') | ConvertFrom-Json
    if ($pkg.scripts.PSObject.Properties.Name -contains 'archive-flow') {
        return @{ Exe = 'npm'; Args = @('run', '--silent', 'archive-flow', '--') }
    }
    return $null
}

function Get-NewFilesCount {
    # The producer prints a JSON summary; take the last line that parses and
    # carries newFiles. Anything else on stdout is progress output.
    param([string[]] $Lines)
    for ($i = $Lines.Count - 1; $i -ge 0; $i--) {
        $line = $Lines[$i].Trim()
        if (-not $line.StartsWith('{')) { continue }
        try { $obj = $line | ConvertFrom-Json } catch { continue }
        if ($obj.PSObject.Properties.Name -contains 'newFiles') { return [int] $obj.newFiles }
    }
    return -1
}

function Invoke-SportArchive {
    param([string] $Sport, [switch] $DryRun)

    $result  = [pscustomobject]@{ Ok = $false; NewFiles = 0 }
    $repoDir = Join-Path $WORKSPACE_ROOT $SPORT_ARCHIVE[$Sport].Dir
    $wt      = Join-Path $ARCHIVE_WORKTREE_ROOT $Sport

    Write-Step "archiving $Sport"
    & git -C $repoDir fetch --quiet origin main | Out-Host
    if ($LASTEXITCODE -ne 0) { Write-Step "  $Sport FAILED: could not fetch origin/main"; return $result }

    if (-not (Test-Path (Join-Path $wt '.git'))) {
        New-Item -ItemType Directory -Force $ARCHIVE_WORKTREE_ROOT | Out-Null
        & git -C $repoDir worktree add --quiet --detach $wt origin/main | Out-Host
    }
    else {
        & git -C $wt reset --quiet --hard | Out-Host
        & git -C $wt checkout --quiet --detach origin/main | Out-Host
    }
    if ($LASTEXITCODE -ne 0) { Write-Step "  $Sport FAILED: could not prepare worktree '$wt'"; return $result }

    $producer = Get-ProducerCommand -Wt $wt
    if ($null -eq $producer) {
        # Before the archive PR merges, origin/main has no producer. Not a failure.
        Write-Step "  ${Sport}: no archive-flow producer on origin/main yet; skipping"
        $result.Ok = $true
        return $result
    }

    # npm ci only when the lockfile changed since the last pass: node_modules is
    # gitignored, so the hard reset above leaves it in place.
    $web      = Join-Path $wt 'web'
    $lockHash = (Get-FileHash (Join-Path $web 'package-lock.json') -Algorithm SHA256).Hash
    $stamp    = Join-Path $ARCHIVE_WORKTREE_ROOT "$Sport.lockhash"
    $prevHash = if (Test-Path $stamp) { (Get-Content -Raw $stamp).Trim() } else { '' }
    if ($lockHash -ne $prevHash -or -not (Test-Path (Join-Path $web 'node_modules'))) {
        Write-Step "  ${Sport}: npm ci"
        Push-Location $web
        try { & npm ci --no-audit --no-fund | Out-Host; $rc = $LASTEXITCODE } finally { Pop-Location }
        if ($rc -ne 0) { Write-Step "  $Sport FAILED: npm ci exited $rc"; return $result }
        Set-Content -Path $stamp -Value $lockHash -Encoding ascii
    }

    $prodArgs = @($producer.Args)
    if ($DryRun) { $prodArgs += '--dry-run' }
    Push-Location $web
    try { $out = @(& $producer.Exe @prodArgs); $rc = $LASTEXITCODE } finally { Pop-Location }
    $out | Out-Host
    if ($rc -ne 0) { Write-Step "  $Sport FAILED: producer exited $rc"; return $result }

    $newFiles = Get-NewFilesCount -Lines $out
    if ($newFiles -lt 0) { Write-Step "  $Sport FAILED: producer printed no newFiles summary"; return $result }
    $result.NewFiles = $newFiles

    if ($DryRun -or $newFiles -eq 0) {
        Write-Step "  ${Sport}: $newFiles new game file(s)$(if ($DryRun) { ' (dry run)' }); nothing to push"
        $result.Ok = $true
        return $result
    }

    & git -C $wt add -- $FLOW_PATH | Out-Host
    & git -C $wt commit --quiet `
        -m "chore(data): archive game flow ($newFiles game(s))" `
        -m 'Written by the aggregator''s tools/run_archive_flow.ps1 running web/scripts/archive-flow on the scheduling workstation. Play-by-play copied from ESPN''s public feed in feed order; nothing was modelled.' | Out-Host
    if ($LASTEXITCODE -ne 0) { Write-Step "  $Sport FAILED: could not commit"; return $result }

    & git -C $wt push --quiet origin HEAD:main | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Write-Step "  ${Sport}: push rejected; rebasing onto the new origin/main and retrying once"
        & git -C $wt fetch --quiet origin main | Out-Host
        & git -C $wt rebase --quiet origin/main | Out-Host
        if ($LASTEXITCODE -ne 0) {
            & git -C $wt rebase --abort | Out-Host
            Write-Step "  $Sport FAILED: archive commit conflicts with a newer commit on main; next pass retries"
            return $result
        }
        & git -C $wt push --quiet origin HEAD:main | Out-Host
        if ($LASTEXITCODE -ne 0) { Write-Step "  $Sport FAILED: could not push"; return $result }
    }

    $sha = ([string] (& git -C $wt rev-parse --short HEAD)).Trim()
    Write-Step "  ${Sport}: pushed $newFiles archived game(s) ($sha)"
    $result.Ok = $true
    return $result
}

function Invoke-ArchivePass {
    param([string[]] $Sports, [switch] $DryRun, [switch] $SkipSync)

    $published = @()
    foreach ($s in $Sports) {
        if (-not $SPORT_ARCHIVE.Contains($s)) { Write-Step "unknown sport '$s'; skipping"; $script:PassFailed = $true; continue }
        $r = Invoke-SportArchive -Sport $s -DryRun:$DryRun
        if (-not $r.Ok) { $script:PassFailed = $true }
        if ($r.Ok -and $r.NewFiles -gt 0 -and -not $DryRun) { $published += $s }
    }

    if ($published.Count -eq 0) { Write-Step 'no new archives; no sync dispatched'; return }
    if ($SkipSync) { Write-Step "new archives for $($published -join ' '); sync skipped (-SkipSync)"; return }

    # No sports input: sync-sports.yml uses its default (all sports). Its
    # concurrency group queues behind a running sync rather than cancelling it.
    Write-Step "dispatching sync-sports.yml (new archives: $($published -join ' '))"
    & gh workflow run sync-sports.yml -R $AGGREGATOR_REPO -f deploy=true | Out-Host
    if ($LASTEXITCODE -ne 0) { Write-Step 'sync dispatch FAILED'; $script:PassFailed = $true }
}

if ($MyInvocation.InvocationName -ne '.') {
    $transcribing = $false
    if ($LogDir) {
        New-Item -ItemType Directory -Force $LogDir | Out-Null
        Start-Transcript -Path (Join-Path $LogDir ("archive_flow_{0:yyyyMMdd_HHmmss}.log" -f (Get-Date))) | Out-Null
        $transcribing = $true
    }
    try {
        Write-Step "git prompts off (#330): GIT_ASK_YESNO=$env:GIT_ASK_YESNO GIT_TERMINAL_PROMPT=$env:GIT_TERMINAL_PROMPT"
        Invoke-ArchivePass -Sports $Sports -DryRun:$DryRun -SkipSync:$SkipSync
    }
    finally { if ($transcribing) { Stop-Transcript | Out-Null } }

    # Non-zero so Task Scheduler records a failing LastTaskResult.
    if ($script:PassFailed) { exit 1 }
}
