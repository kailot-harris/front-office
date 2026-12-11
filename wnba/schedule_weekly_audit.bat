@echo off

REM Non-interactive git for this run and every child it starts (front-office#330):
REM without it, Git for Windows can stop an unattended run on "Deletion of
REM directory ... failed. Should I try again? (y/n)". First, before anything can
REM run git; tools\test_git_noninteractive.ps1 checks that.
call "%~dp0tools\git_noninteractive.cmd"
REM ==============================================================================
REM schedule_weekly_audit.bat
REM Windows Task Scheduler target for this repo's two repo-health audit skills.
REM Path: schedule_weekly_audit.bat
REM
REM Runs orphaned-cache-audit and config-constant-drift-audit and appends their
REM output to logs/weekly_audit.log. Both scripts are advisory only (exit 0
REM regardless of findings) -- this job does not gate anything or send alerts;
REM it exists so findings like the 3-remediation-wave-old orphaned
REM cache/features_cache.rds gap (docs/HANDOFF.md, 2026-09-17) get surfaced on a
REM regular cadence instead of only when someone happens to run the skill by
REM hand. Read logs/weekly_audit.log periodically (or grep it for "ORPHANED",
REM "DEAD", "UNUSED", or "[review]") -- this script does not fail the job or
REM email anyone.
REM
REM NOT wired into schedule_daily.bat / run_full_pipeline.R on purpose: these are
REM static-analysis / repo-hygiene checks against source files and config.R, not
REM part of the daily data pipeline's DAG, and don't need to run more than weekly.
REM
REM One-time setup (not run automatically by anything in this repo -- register by
REM hand once, matching how schedule_daily.bat is registered):
REM   schtasks /create /tn "WNBA Weekly Audit" /tr "\"<repo root>\schedule_weekly_audit.bat\"" /sc weekly /d SUN /st 08:00
REM ==============================================================================

REM Derive the project root from this file's own location rather than a hardcoded
REM absolute path (same fix as schedule_daily.bat): the old literal pointed at the
REM repo's pre-move location, which still exists as a logs-only stub, so every stage
REM script would be missing while the run still reported success.
set PROJECT_DIR=%~dp0
if "%PROJECT_DIR:~-1%"=="\" set PROJECT_DIR=%PROJECT_DIR:~0,-1%
set LOG_FILE=%PROJECT_DIR%\logs\weekly_audit.log

cd /d "%PROJECT_DIR%"
if not exist "logs" mkdir "logs"

where Rscript >nul 2>&1
if %ERRORLEVEL% equ 0 (
    set RSCRIPT=Rscript
) else (
    for /d %%i in ("C:\Program Files\R\R-*") do set RSCRIPT="%%i\bin\Rscript.exe"
)

echo ================================================================== >> "%LOG_FILE%"
echo WNBA WEEKLY AUDIT RUN: %DATE% %TIME% >> "%LOG_FILE%"
echo ================================================================== >> "%LOG_FILE%"

echo [1/2] orphaned-cache-audit... >> "%LOG_FILE%"
%RSCRIPT% ".claude\skills\orphaned-cache-audit\scripts\audit_caches.R" >> "%LOG_FILE%" 2>&1

echo [2/2] config-constant-drift-audit... >> "%LOG_FILE%"
%RSCRIPT% ".claude\skills\config-constant-drift-audit\scripts\audit_constants.R" >> "%LOG_FILE%" 2>&1

echo WNBA WEEKLY AUDIT RUN COMPLETE: %DATE% %TIME% >> "%LOG_FILE%"
echo. >> "%LOG_FILE%"

exit /b 0
