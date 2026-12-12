@echo off
setlocal EnableDelayedExpansion

REM Non-interactive git for this run and every child it starts (front-office#330):
REM without it, Git for Windows can stop an unattended run on "Deletion of
REM directory ... failed. Should I try again? (y/n)". First, before anything can
REM run git; tools\test_git_noninteractive.ps1 checks that.
call "%~dp0tools\git_noninteractive.cmd"
REM ==============================================================================
REM schedule_weekly_offseason.bat (WNBA Analytics)
REM Windows Task Scheduler target for the WNBA Offseason Dynamics Monitor.
REM Path: %~dp0schedule_weekly_offseason.bat
REM
REM Cadence: Weekly on Mondays at 09:00 local (Slot A).
REM Target task name: "WNBA Analytics Schedule Weekly Offseason"
REM
REM Rationale:
REM   In the offseason (Nov-Apr), there are no live games. What moves is roster,
REM   contract, and organizational state, arriving irregularly as text.
REM   This weekly script executes build_offseason_monitor.R and publishes web
REM   artifacts via tools/publish_web.R --publish --mode=offseason.
REM
REM Winter DST Direct Workflow Dispatch:
REM   sync-sports.yml runs at cron: '30 13 * * *' (13:30 UTC). Under Eastern
REM   Standard Time (EST), 09:00 local is 14:00 UTC, so the aggregator pull fires
REM   30 minutes BEFORE the local pipeline starts, causing a 24h deploy lag.
REM   To solve this across DST boundaries, this script directly dispatches:
REM     gh workflow run "Sync sport subtrees and deploy" --repo kailot-harris/front-office -f sports="mlb nfl nba wnba" -f deploy=true
REM   but only after a publish that pushed a new commit (publish_web.R exit 0 and
REM   HEAD moved). It asks for all four sports because GitHub keeps only one
REM   pending sync-sports run and drops the older request (see Step 3). A failed
REM   dispatch is a [WARN] line and never changes the exit code.
REM ==============================================================================

set PROJECT_DIR=%~dp0
if "%PROJECT_DIR:~-1%"=="\" set PROJECT_DIR=%PROJECT_DIR:~0,-1%

REM ------------------------------------------------------------------------------
REM Issue #176 startup-logging guard: log that the task actually fired to a
REM sink that is guaranteed to exist (PROJECT_DIR itself, which this script's
REM own path proves is reachable) BEFORE cd, mkdir, or anything else below that
REM could fail. Without this, a failure in "cd /d" or "mkdir logs" leaves the
REM run completely unlogged, which is indistinguishable from the task never
REM firing at all -- exactly what made #176 hard to triage.
REM ------------------------------------------------------------------------------
echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Task fired. PROJECT_DIR=%PROJECT_DIR% >> "%PROJECT_DIR%\wnba_weekly_offseason_startup.log"

cd /d "%PROJECT_DIR%"
if not "%ERRORLEVEL%"=="0" (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] "cd /d %PROJECT_DIR%" failed with exit code %ERRORLEVEL%. Aborting - nothing was run. >> "%PROJECT_DIR%\wnba_weekly_offseason_startup.log"
    exit /b 1
)

if not exist "logs" mkdir "logs"
if not exist "logs" (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] "logs" directory could not be created under %PROJECT_DIR%. Aborting - nothing was run. >> "%PROJECT_DIR%\wnba_weekly_offseason_startup.log"
    exit /b 1
)

REM ------------------------------------------------------------------------------
REM Issue #176 root cause: logging_utils.R hardcodes its OWN internal R-side
REM log sink to logs\wnba_pipeline.log (see logging_utils.R:15,
REM `LOG_FILE <- file.path(LOG_DIR, "wnba_pipeline.log")`), which every sourced
REM pipeline script (including build_offseason_monitor.R) writes to directly
REM via log_info()/log_error() -> .log_write() -> file(..., "a"). This script
REM used to ALSO redirect Rscript's own stdout/stderr into that exact same path
REM with `>>`. On Windows, cmd's append-redirect handle and R's independent
REM file() open of the identical path collide: R's very first log_info() call
REM inside build_offseason_monitor_dag() failed with "Permission denied" /
REM "cannot open the connection", halting the whole script with exit code 1
REM before it did any real work. Confirmed in logs/wnba_pipeline.log for both
REM the 2026-11-06 and 2026-11-09 runs (identical stack trace:
REM `Calls: build_offseason_monitor_dag -> log_info -> .log_write -> cat -> file`,
REM `cannot open file '...\logs\wnba_pipeline.log': Permission denied`).
REM Fix: give this script's own stdout/stderr capture a DISTINCT path so the
REM two writers never target the same file -- the same pattern schedule_daily.bat
REM already uses (its own redirect target, pipeline_execution.log, is already
REM distinct from logging_utils.R's wnba_pipeline.log). Do not repoint this at
REM logs\wnba_pipeline.log again without also changing logging_utils.R's LOG_FILE.
REM ------------------------------------------------------------------------------
set LOG_FILE=%PROJECT_DIR%\logs\wnba_weekly_offseason.log

echo ================================================================== >> "%LOG_FILE%"
echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Starting weekly offseason monitor pipeline run. >> "%LOG_FILE%"
echo ================================================================== >> "%LOG_FILE%"

REM ------------------------------------------------------------------------------
REM Issue #105 checkout-safety guard (same logic/rationale as schedule_daily.bat --
REM see that file's comment block and CLAUDE.md's "Shared-checkout safety (issue
REM #105)" section). This directory is shared with interactive sessions and agents
REM doing feature work, so it may be sitting on a dirty feature branch when this
REM job fires. Stash (never discard) whatever is there, land on main, verify it,
REM and abort loudly with no pipeline step run if any of that fails.
REM ------------------------------------------------------------------------------
git rev-parse --is-inside-work-tree >nul 2>&1
if not "%ERRORLEVEL%"=="0" (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] Checkout-safety guard: "%PROJECT_DIR%" is not a usable git work tree ^(git not found or not a repo^). Aborting - nothing was run. >> "%LOG_FILE%"
    exit /b 1
)

REM Record exactly which untracked, not-ignored files `git stash push -u` is about
REM to take off disk, so a sweep is visible in this log. Logging only; the guard's
REM stash-then-check behaviour is unchanged. Ignored files are not listed (and are
REM not stashed).
echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Checkout-safety guard: untracked, not-ignored files the stash below will sweep ^(git status --porcelain --untracked-files=all, ?? lines^): >> "%LOG_FILE%"
git status --porcelain --untracked-files=all 2>&1 | findstr /b /c:"??" >> "%LOG_FILE%"
echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Checkout-safety guard: end of untracked file list. >> "%LOG_FILE%"

REM Capture the top stash SHA before running `git stash push -u` so a failed
REM stash push can tell whether git created a partial stash before failing
REM (e.g. saved the stash, then failed to clean an untracked folder and skipped
REM its reset, leaving the same changes both in the working tree and in stash).
REM Nothing here ever drops, pops, or discards a stash.
set "GUARD_PREV_STASH=none"
for /f "delims=" %%s in ('git stash list --format^=%%H -1 2^>nul') do set "GUARD_PREV_STASH=%%s"

echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Checkout-safety guard: stashing any uncommitted work ^(tracked + untracked^) before touching branches... >> "%LOG_FILE%"
git stash push -u -m "schedule_weekly_offseason.bat auto-stash %DATE% %TIME%" >> "%LOG_FILE%" 2>&1
set "STASH_RC=!ERRORLEVEL!"
echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Checkout-safety guard: git stash push -u exit code !STASH_RC! ^(0 = stashed or nothing to stash, both fine^). >> "%LOG_FILE%"
if not "!STASH_RC!"=="0" (
    set "GUARD_NEW_STASH=none"
    for /f "delims=" %%s in ('git stash list --format^=%%H -1 2^>nul') do set "GUARD_NEW_STASH=%%s"
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] Checkout-safety guard: "git stash push -u" FAILED with exit code !STASH_RC!. Aborting before touching main - nothing was run, nothing was discarded. Newest stash is now !GUARD_NEW_STASH! ^(before this run: !GUARD_PREV_STASH!; if they differ, a stash was created before the failure^). >> "%LOG_FILE%"
    if not "!GUARD_NEW_STASH!"=="!GUARD_PREV_STASH!" (
        echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] Checkout-safety guard: Partial stash: "git stash push -u" exited !STASH_RC! but DID create stash !GUARD_NEW_STASH! ^(stash@{0}^). The working tree may still be dirty ^(git skips its reset after such a failure^), so the same changes may exist both in the tree and in that stash. The stash was left in place for the owner to inspect. Refusing to run. >> "%LOG_FILE%"
    )
    exit /b 1
)

git checkout main >> "%LOG_FILE%" 2>&1
set CHECKOUT_RC=%ERRORLEVEL%
if not "%CHECKOUT_RC%"=="0" (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] Checkout-safety guard: "git checkout main" FAILED with exit code %CHECKOUT_RC%. Aborting - nothing was run, nothing was discarded; any stashed work is still in `git stash list`. >> "%LOG_FILE%"
    exit /b 1
)

set CUR_BRANCH=
for /f "usebackq delims=" %%B in (`git rev-parse --abbrev-ref HEAD`) do set CUR_BRANCH=%%B
if not "%CUR_BRANCH%"=="main" (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] Checkout-safety guard assertion FAILED: HEAD=%CUR_BRANCH% expected=main. Aborting - nothing was run. >> "%LOG_FILE%"
    exit /b 1
)

git diff --quiet
if not "%ERRORLEVEL%"=="0" (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] Checkout-safety guard assertion FAILED: main has uncommitted tracked changes after checkout. Aborting - nothing was run. >> "%LOG_FILE%"
    exit /b 1
)

git diff --cached --quiet
if not "%ERRORLEVEL%"=="0" (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] Checkout-safety guard assertion FAILED: main has staged uncommitted changes after checkout. Aborting - nothing was run. >> "%LOG_FILE%"
    exit /b 1
)

echo [%DATE% %TIME%] [OK] [schedule_weekly_offseason.bat] Checkout-safety guard: landed cleanly on main ^(HEAD=%CUR_BRANCH%^). Proceeding. >> "%LOG_FILE%"

REM ------------------------------------------------------------------------------
REM Fast-forward main to origin/main (issue #198; same block and rationale as
REM schedule_daily.bat). A failed fetch is a [WARN] and the run continues on the
REM local main; a main that cannot fast-forward is an [ERROR] and nothing runs.
REM It never resets. If the fast-forward rewrote THIS file, the block relaunches
REM the updated script once with the same arguments (WNBA_FF_DONE=1) and exits
REM with its exit code, so nothing more is read from the rewritten file. Each
REM "exit /b" is the last command of its block on purpose (see schedule_daily.bat).
REM ------------------------------------------------------------------------------
set FF_BEFORE=
for /f "delims=" %%S in ('git rev-parse HEAD 2^>nul') do set FF_BEFORE=%%S
if defined WNBA_FF_DONE (
    echo [%DATE% %TIME%] [FF] [schedule_weekly_offseason.bat] WNBA_FF_DONE=%WNBA_FF_DONE%: fast-forward already done by the instance that relaunched this one. Skipped. main=%FF_BEFORE% >> "%LOG_FILE%"
) else (
    call "%PROJECT_DIR%\tools\ff_main.bat" "%LOG_FILE%"
    if errorlevel 1 (
        echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] main could not be fast-forwarded to origin/main. Pipeline NOT run. >> "%LOG_FILE%"
        exit /b 4
    ) else (
        set FF_AFTER=
        for /f "delims=" %%S in ('git rev-parse HEAD 2^>nul') do set FF_AFTER=%%S
        git diff --quiet !FF_BEFORE! !FF_AFTER! -- schedule_weekly_offseason.bat >nul 2>&1
        if errorlevel 1 (
            echo [%DATE% %TIME%] [FF] [schedule_weekly_offseason.bat] changed in the fast-forward !FF_BEFORE! -^> !FF_AFTER!. Relaunched itself after a self-update, same arguments: %* >> "%LOG_FILE%"
            set WNBA_FF_DONE=1
            cmd /c ""%~f0" %*"
            exit /b !ERRORLEVEL!
        )
    )
)

REM Resolve Rscript executable
set RSCRIPT=
where Rscript >nul 2>&1
if %ERRORLEVEL% equ 0 (
    set "RSCRIPT=Rscript"
) else (
    if exist "C:\Program Files\R\R-4.5.2\bin\Rscript.exe" (
        set "RSCRIPT=C:\Program Files\R\R-4.5.2\bin\Rscript.exe"
    ) else (
        for /d %%i in ("C:\Program Files\R\R-*") do (
            if exist "%%i\bin\Rscript.exe" set "RSCRIPT=%%i\bin\Rscript.exe"
        )
    )
)

if not defined RSCRIPT (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] Rscript not found on PATH or in C:\Program Files\R. Aborting. >> "%LOG_FILE%"
    exit /b 1
)

REM Step 0: Package preflight. --vanilla skips .Rprofile, so renv never activates
REM and R sees only the user library. Fail loudly here if a required package is
REM missing there, rather than degrading mid-run (see tools/check_packages.R).
"%RSCRIPT%" --vanilla tools/check_packages.R >> "%LOG_FILE%" 2>&1
if %ERRORLEVEL% neq 0 (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] Package preflight failed - required R packages not visible under --vanilla. Aborting - nothing was run. >> "%LOG_FILE%"
    exit /b 1
)

REM Step 1: Build Offseason Monitor dataset and reconcile state
echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Step 1: Running build_offseason_monitor.R... >> "%LOG_FILE%"
"%RSCRIPT%" --vanilla build_offseason_monitor.R >> "%LOG_FILE%" 2>&1
if %ERRORLEVEL% neq 0 (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] build_offseason_monitor.R failed with exit code %ERRORLEVEL%. >> "%LOG_FILE%"
    REM #200: back up the append-only files even when this step failed. %ERRORLEVEL%
    REM below was expanded when this block was parsed, so the step's exit code is kept.
    powershell -NoProfile -ExecutionPolicy Bypass -File "%PROJECT_DIR%\tools\backup_accumulated_cache.ps1" -CacheDir "%PROJECT_DIR%\cache" -LogsDir "%PROJECT_DIR%\logs" >> "%LOG_FILE%" 2>&1
    exit /b %ERRORLEVEL%
)

REM Step 1b: Refresh the append-only forecast ledger. It is live all year
REM (config.R WEB_DATA_FILES_OFFSEASON), so the off-season gate needs a fresh
REM generated_at on it every week. Off-season it only fills results and restamps.
echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Step 1b: Running build_forecast_ledger.R... >> "%LOG_FILE%"
"%RSCRIPT%" --vanilla build_forecast_ledger.R >> "%LOG_FILE%" 2>&1
if %ERRORLEVEL% neq 0 (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] build_forecast_ledger.R failed with exit code %ERRORLEVEL%. >> "%LOG_FILE%"
    REM #200: back up the append-only files even when this step failed. %ERRORLEVEL%
    REM below was expanded when this block was parsed, so the step's exit code is kept.
    powershell -NoProfile -ExecutionPolicy Bypass -File "%PROJECT_DIR%\tools\backup_accumulated_cache.ps1" -CacheDir "%PROJECT_DIR%\cache" -LogsDir "%PROJECT_DIR%\logs" >> "%LOG_FILE%" 2>&1
    exit /b %ERRORLEVEL%
)

REM Step 1c: Rewrite the team crosswalk (front-office#315). It is live all year
REM (config.R WEB_DATA_FILES_OFFSEASON), so the off-season gate needs a fresh
REM generated_at on it every week.
echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Step 1c: Running tools/build_teams_index.R... >> "%LOG_FILE%"
"%RSCRIPT%" --vanilla tools/build_teams_index.R >> "%LOG_FILE%" 2>&1
if %ERRORLEVEL% neq 0 (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] tools/build_teams_index.R failed with exit code %ERRORLEVEL%. >> "%LOG_FILE%"
    REM #200: back up the append-only files even when this step failed. %ERRORLEVEL%
    REM below was expanded when this block was parsed, so the step's exit code is kept.
    powershell -NoProfile -ExecutionPolicy Bypass -File "%PROJECT_DIR%\tools\backup_accumulated_cache.ps1" -CacheDir "%PROJECT_DIR%\cache" -LogsDir "%PROJECT_DIR%\logs" >> "%LOG_FILE%" 2>&1
    exit /b %ERRORLEVEL%
)

REM Step 2: Publish web artifacts and promote staged baseline
echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Step 2: Running tools/publish_web.R --publish --mode=offseason... >> "%LOG_FILE%"
REM PUB_HEAD_BEFORE feeds the Step 3 new-commit check. It is captured here, not
REM between Rscript and the `if` below, so that `if` still sees Rscript's exit code.
set PUB_HEAD_BEFORE=
for /f "delims=" %%S in ('git rev-parse HEAD 2^>nul') do set PUB_HEAD_BEFORE=%%S
"%RSCRIPT%" --vanilla tools/publish_web.R --publish --mode=offseason >> "%LOG_FILE%" 2>&1
if %ERRORLEVEL% neq 0 (
    echo [%DATE% %TIME%] [ERROR] [schedule_weekly_offseason.bat] tools/publish_web.R failed with exit code %ERRORLEVEL%. >> "%LOG_FILE%"
    REM #200: back up the append-only files even when this step failed. %ERRORLEVEL%
    REM below was expanded when this block was parsed, so the step's exit code is kept.
    powershell -NoProfile -ExecutionPolicy Bypass -File "%PROJECT_DIR%\tools\backup_accumulated_cache.ps1" -CacheDir "%PROJECT_DIR%\cache" -LogsDir "%PROJECT_DIR%\logs" >> "%LOG_FILE%" 2>&1
    exit /b %ERRORLEVEL%
)

REM Step 3: Direct aggregator workflow dispatch to overcome Winter DST inversion
REM
REM New-commit signal: publish_web.R exited 0 (the block above exits otherwise)
REM AND HEAD moved. publish_web.R commits and pushes only when every fatal
REM assertion passed; a failed commit or push stops it with exit 1. A gate with
REM nothing to publish leaves HEAD where it was, so there is nothing to sync.
REM
REM All four sports, not just wnba: sync-sports.yml runs in concurrency group
REM sync-sports with cancel-in-progress false, and GitHub keeps only ONE pending
REM run per group, replacing an older pending run with the newer one. If WNBA
REM asked for sports=wnba and another sport asked for its own sport a minute
REM later while a sync was running, WNBA's request would be dropped. A sync that
REM always pulls all four makes any surviving run correct.
REM
REM A failed dispatch (gh missing, not signed in, network) is a [WARN] line and
REM never changes this script's exit code: the publish already succeeded and the
REM cron is the backstop. gh is found on PATH or under %ProgramFiles%\GitHub CLI,
REM and run with `call` so a gh.cmd/gh.bat shim returns here. GH_BIN is stored
REM WITHOUT embedded quotes (set "VAR=value") and quoted at each use; embedded
REM quotes made `if not "%GH_BIN%"==""` parse as `""C:\...""` and cmd aborted
REM with "not was unexpected at this time".
set PUB_HEAD_AFTER=
for /f "delims=" %%S in ('git rev-parse HEAD 2^>nul') do set PUB_HEAD_AFTER=%%S
set SYNC_DISPATCH=0
if defined PUB_HEAD_BEFORE if defined PUB_HEAD_AFTER if not "%PUB_HEAD_AFTER%"=="%PUB_HEAD_BEFORE%" set SYNC_DISPATCH=1
if not "%SYNC_DISPATCH%"=="1" echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Step 3: aggregator sync not dispatched: no new commit was pushed ^(HEAD %PUB_HEAD_BEFORE% -^> %PUB_HEAD_AFTER%^). >> "%LOG_FILE%"
set GH_BIN=
if "%SYNC_DISPATCH%"=="1" where gh >nul 2>&1
if "%SYNC_DISPATCH%"=="1" if not errorlevel 1 set "GH_BIN=gh"
if "%SYNC_DISPATCH%"=="1" if not defined GH_BIN if exist "%ProgramFiles%\GitHub CLI\gh.exe" set "GH_BIN=%ProgramFiles%\GitHub CLI\gh.exe"
if "%SYNC_DISPATCH%"=="1" if not defined GH_BIN echo [%DATE% %TIME%] [WARN] [schedule_weekly_offseason.bat] Step 3: GitHub CLI ^(gh^) not found on PATH or in "%ProgramFiles%\GitHub CLI"; aggregator sync NOT dispatched. The sync-sports.yml cron will pick this publish up later. >> "%LOG_FILE%"
if "%SYNC_DISPATCH%"=="1" if defined GH_BIN (
    echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Step 3: Dispatching aggregator sync-sports workflow: HEAD %PUB_HEAD_BEFORE% -^> %PUB_HEAD_AFTER%, sports="mlb nfl nba wnba". >> "%LOG_FILE%"
    call "!GH_BIN!" workflow run "Sync sport subtrees and deploy" --repo kailot-harris/front-office -f sports="mlb nfl nba wnba" -f deploy=true >> "%LOG_FILE%" 2>&1
    if errorlevel 1 (
        echo [%DATE% %TIME%] [WARN] [schedule_weekly_offseason.bat] Workflow dispatch FAILED with exit code !ERRORLEVEL!. Publish is unaffected; the sync-sports.yml cron will pick it up later. >> "%LOG_FILE%"
    ) else (
        echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Workflow dispatch successfully triggered. >> "%LOG_FILE%"
    )
)

REM ------------------------------------------------------------------------------
REM Back up the append-only files (issue #200; same script and rationale as
REM schedule_daily.bat). In the off-season schedule_daily.bat exits before its
REM pipeline, so this weekly run is what takes the dated copy Nov-Apr. Always
REM exits 0: a failed copy is a [WARN] line and never changes this run's result.
REM ------------------------------------------------------------------------------
powershell -NoProfile -ExecutionPolicy Bypass -File "%PROJECT_DIR%\tools\backup_accumulated_cache.ps1" -CacheDir "%PROJECT_DIR%\cache" -LogsDir "%PROJECT_DIR%\logs" >> "%LOG_FILE%" 2>&1
echo [%DATE% %TIME%] [INFO] [schedule_weekly_offseason.bat] Weekly offseason monitor run completed successfully. >> "%LOG_FILE%"
exit /b 0
