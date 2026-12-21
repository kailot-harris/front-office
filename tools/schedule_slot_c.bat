@echo off
setlocal EnableDelayedExpansion

REM Non-interactive git for this run and every child it starts (front-office#330):
REM without it, Git for Windows can stop an unattended run on "Deletion of
REM directory ... failed. Should I try again? (y/n)". First, before anything can
REM run git; tools\test_git_noninteractive.ps1 checks that.
call "%~dp0git_noninteractive.cmd"
REM ==============================================================================
REM tools\schedule_slot_c.bat -- Windows Task Scheduler target for NBA Slot C
REM (01:00 local).
REM
REM Regenerates nba_predictions_<date>.png/.gif and nba_predictions_today.png/.gif
REM for the new calendar day (with a clean no-games fallback card when zero
REM games are scheduled) via tools\refresh_slot_c.R, and runs tools\publish_web.R
REM so media-only diffs publish cleanly through Assertion C (NBA_analytics#130).
REM
REM MODE (argument 1), matching schedule_daily.bat:
REM   (none) / publish  -> render + live publish (commit + push main)  [DEFAULT]
REM   dryrun            -> render + publish gate dry run
REM   strict            -> render + dry run (stage warnings fatal)
REM   publish-strict    -> render + live publish (stage warnings fatal)
REM ==============================================================================

set PROJECT_DIR=%~dp0..
for %%I in ("%PROJECT_DIR%") do set PROJECT_DIR=%%~fI
if defined NBA_PROJECT_DIR set PROJECT_DIR=%NBA_PROJECT_DIR%
set LOG_FILE=%PROJECT_DIR%\pipeline_execution.log

for /f "usebackq" %%I in (`powershell -NoProfile -Command "(Get-Date).ToString('MM')"`) do set CUR_MM=%%I

echo ================================================================== >> "%LOG_FILE%"
echo NBA SLOT C REFRESH: %DATE% %TIME% (month=%CUR_MM%) >> "%LOG_FILE%"
echo ================================================================== >> "%LOG_FILE%"

if defined NBA_IGNORE_SEASON_GUARD goto :inseason
if "%CUR_MM%"=="07" goto :offseason
if "%CUR_MM%"=="08" goto :offseason
if "%CUR_MM%"=="09" goto :offseason
goto :inseason

:offseason
echo [SKIPPED] Current month %CUR_MM% is outside the NBA season window (October-June). >> "%LOG_FILE%"
exit /b 0

:inseason
if not defined HOME set HOME=%USERPROFILE%
cd /d "%PROJECT_DIR%"

set MODE=%~1
if "%MODE%"=="" set MODE=publish

set SC_ARGS=
set MODE_LABEL=
if /i "%MODE%"=="dryrun" set MODE_LABEL=DRY RUN
if /i "%MODE%"=="dryrun" set SC_ARGS=--dry-run
if /i "%MODE%"=="strict" set MODE_LABEL=DRY RUN (strict warnings)
if /i "%MODE%"=="strict" set SC_ARGS=--dry-run --strict-warnings
if /i "%MODE%"=="publish" set MODE_LABEL=LIVE PUBLISH
if /i "%MODE%"=="publish" set SC_ARGS=--publish
if /i "%MODE%"=="publish-strict" set MODE_LABEL=LIVE PUBLISH (strict warnings)
if /i "%MODE%"=="publish-strict" set SC_ARGS=--publish --strict-warnings

if "%MODE_LABEL%"=="" (
    echo [ERROR] schedule_slot_c.bat: unknown mode "%MODE%". >> "%LOG_FILE%"
    exit /b 2
)

REM Rscript is resolved before the checkout guard: its stash step runs
REM tools\guard_stash.R (NBA_analytics#582). Without Rscript the run stops here
REM even on a clean tree: every later step needs it.
where Rscript >nul 2>&1
if %ERRORLEVEL% equ 0 (
    set RSCRIPT=Rscript
) else (
    for /d %%i in ("C:\Program Files\R\R-*") do set RSCRIPT="%%i\bin\x64\Rscript.exe"
)
if not defined RSCRIPT (
    echo [ERROR] schedule_slot_c.bat: no Rscript found on PATH or under "C:\Program Files\R". The checkout guard needs it. Slot C NOT run. >> "%LOG_FILE%"
    exit /b 3
)

REM Checkout-safety guard (front-office#105): ensure clean main before writing.
set GUARD_TMP=%PROJECT_DIR%\.slotc_guard.tmp
for /f "delims=" %%B in ('git rev-parse --abbrev-ref HEAD 2^>^&1') do set PRE_BRANCH=%%B
git status --porcelain -u > "%GUARD_TMP%" 2>&1
set DIRTY=0
for %%A in ("%GUARD_TMP%") do if %%~zA GTR 0 set DIRTY=1
del "%GUARD_TMP%" >nul 2>&1

REM Kept out of the block below: cmd /c returns 0 for an "exit /b 3" that has more
REM commands after it in an enclosing block.
if "%DIRTY%"=="1" if not exist "%PROJECT_DIR%\tools\guard_stash.R" (
    echo [ERROR] schedule_slot_c.bat: "%PROJECT_DIR%\tools\guard_stash.R" does not exist, so the dirty tree cannot be stashed. Nothing was changed. Slot C NOT run. >> "%LOG_FILE%"
    exit /b 3
)

if "%DIRTY%"=="1" (
    echo [GUARD] Working tree is dirty on "%PRE_BRANCH%" - stashing before checkout. The guard_stash lines below say what the stash did. >> "%LOG_FILE%"
    REM NBA_analytics#582: wraps `git stash push -u`; see schedule_daily.bat.
    %RSCRIPT% --vanilla "%PROJECT_DIR%\tools\guard_stash.R" "schedule_slot_c.bat auto-stash %DATE% %TIME%" >> "%LOG_FILE%" 2>&1
    set STASH_RC=!ERRORLEVEL!
    if not "!STASH_RC!"=="0" (
        echo [ERROR] schedule_slot_c.bat: the stash step FAILED with exit code !STASH_RC!. Any guard_stash lines above say what git changed and what was put back; with no "Running git stash push" line, git stash was not run. Slot C NOT run. >> "%LOG_FILE%"
        exit /b 3
    )
)

git checkout main >> "%LOG_FILE%" 2>&1
if errorlevel 1 (
    echo [ERROR] schedule_slot_c.bat: git checkout main failed. Slot C NOT run. >> "%LOG_FILE%"
    exit /b 3
)

REM Re-check, as schedule_daily.bat does: git stash can exit 0 and still leave
REM something behind, for example an untracked folder that is its own git repo.
for /f "delims=" %%B in ('git rev-parse --abbrev-ref HEAD 2^>^&1') do set POST_BRANCH=%%B
git status --porcelain -u > "%GUARD_TMP%" 2>&1
set POST_DIRTY=0
for %%A in ("%GUARD_TMP%") do if %%~zA GTR 0 set POST_DIRTY=1
del "%GUARD_TMP%" >nul 2>&1

if not "%POST_BRANCH%"=="main" (
    echo [ERROR] schedule_slot_c.bat: checkout-safety guard FAILED. HEAD=%POST_BRANCH% expected=main after "git checkout main". Slot C NOT run. >> "%LOG_FILE%"
    exit /b 3
)
if "%POST_DIRTY%"=="1" (
    echo [ERROR] schedule_slot_c.bat: checkout-safety guard FAILED. Branch is main but the tree is still dirty after stash+checkout. Slot C NOT run. >> "%LOG_FILE%"
    exit /b 3
)

call "%PROJECT_DIR%\tools\ff_main.bat" "%LOG_FILE%"
if errorlevel 1 (
    echo [ERROR] schedule_slot_c.bat: main could not be fast-forwarded. Slot C NOT run. >> "%LOG_FILE%"
    exit /b 4
)

set PUB_HEAD_BEFORE=
for /f "delims=" %%S in ('git rev-parse HEAD 2^>nul') do set PUB_HEAD_BEFORE=%%S

%RSCRIPT% --vanilla "%PROJECT_DIR%\tools\refresh_slot_c.R" %SC_ARGS% >> "%LOG_FILE%" 2>&1
set SLOTC_RC=%ERRORLEVEL%

set PUB_HEAD_AFTER=
for /f "delims=" %%S in ('git rev-parse HEAD 2^>nul') do set PUB_HEAD_AFTER=%%S

if not "%SLOTC_RC%"=="0" (
    echo [ERROR] Slot C refresh FAILED with exit code %SLOTC_RC% in mode %MODE_LABEL%. >> "%LOG_FILE%"
    exit /b %SLOTC_RC%
)

echo [OK] Slot C refresh completed in mode %MODE_LABEL%. >> "%LOG_FILE%"

set SYNC_DISPATCH=0
if defined PUB_HEAD_BEFORE if defined PUB_HEAD_AFTER if not "%PUB_HEAD_AFTER%"=="%PUB_HEAD_BEFORE%" set SYNC_DISPATCH=1
set GH_BIN=
if "%SYNC_DISPATCH%"=="1" where gh >nul 2>&1
if "%SYNC_DISPATCH%"=="1" if not errorlevel 1 set "GH_BIN=gh"
if "%SYNC_DISPATCH%"=="1" if not defined GH_BIN if exist "%ProgramFiles%\GitHub CLI\gh.exe" set "GH_BIN=%ProgramFiles%\GitHub CLI\gh.exe"
if "%SYNC_DISPATCH%"=="1" if defined GH_BIN (
    echo [INFO] Dispatching aggregator sync after Slot C publish: HEAD %PUB_HEAD_BEFORE% -^> %PUB_HEAD_AFTER%. >> "%LOG_FILE%"
    call "!GH_BIN!" workflow run "Sync sport subtrees and deploy" --repo kailot-harris/front-office -f sports="mlb nfl nba wnba" -f deploy=true >> "%LOG_FILE%" 2>&1
)

exit /b 0
