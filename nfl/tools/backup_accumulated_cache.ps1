<#
.SYNOPSIS
  Copy the NFL pipeline's append-only files to a dated folder OUTSIDE any git
  checkout (NFL_analytics issue #152; ported from NBA_analytics #164).

.DESCRIPTION
  cache/ and logs/ are gitignored and live inside the checkout, so nothing
  backs them up. On 2026-11-16 a `git worktree remove` that followed a cache/
  junction (NBA_analytics #163) emptied the NBA primary checkout's cache/. This
  script, run by schedule_daily.bat after the pipeline, copies only the files a
  run builds up and cannot refetch into:

      <BackupRoot>\nfl\YYYY-MM-DD\

  - <BackupRoot> is -BackupRoot, else $env:NFL_BACKUP_ROOT, else
    $env:USERPROFILE\front-office-backups.
  - Files are COPIED (Copy-Item), never moved and never linked, and each copy
    is checked against its source by SHA-256.
  - A second run on the same day refreshes that day's folder, but never with
    a worse file (NFL_analytics#416, see SOURCE CHECKS below).
  - Retention: keeps the $Keep newest daily folders. It deletes only folders
    under its own <BackupRoot>\nfl\ whose name is exactly YYYY-MM-DD AND that
    hold the marker file this script writes, and never one with a link inside.
  - Refuses (logs [WARN], copies nothing) when the destination is inside a git
    checkout or worktree.
  - Prints one [BACKUP] line with the path and file count. A named file that is
    missing, or any failure, prints [WARN] and the script still exits 0, so the
    scheduled run always finishes.

  APPEND-ONLY FILES (everything else in cache/ is rebuilt from fetched data,
  or is tracked in git, and is skipped):
    cache/prediction_accuracy_log.rds
        prediction_accuracy_logger.R reads the existing log, adds new pre-game
        forecasts, grades finished games and writes the whole log back.
        Pre-kickoff forecasts are frozen at kickoff (#149) and cannot be
        recomputed later, so earlier rows exist nowhere else.
    cache/accuracy_history.rds
        accuracy_tracker.R calls tools/backtest_common.R's
        append_accuracy_history(), which loads the existing history, binds one
        new row per run and saves it. Each row is a dated snapshot of that
        run's season-to-date figures.
    logs/logs.duckdb (and logs/logs.duckdb.wal when present)
        logging_utils.R INSERTs every log row into this database; it is never
        rebuilt. Named in issue #152.
  Skipped on purpose:
    the weekly playoff probability history (config.R)  its backfill tool
        in tools/ rebuilds any missing week from completed games (a full
        backfill when the file is absent), and the file is tracked in git.
    turnover_margin_history.rds  tools/turnover_margin_history.R rebuilds it
        from CACHE_PBP on every call without reading the old copy, and the file
        is tracked in git.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\backup_accumulated_cache.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\backup_accumulated_cache.ps1 -CacheDir .\cache -LogsDir .\logs -BackupRoot $env:TEMP\nfl-bk

  ALSO COPIED: data/history/*.csv, to <day>\history\ (after NBA_analytics#472).
  They are tracked in git, but a day's rows reach git only in the publish
  commit, so a blocked publish leaves them uncommitted until the next guard
  stashes them. Copied before the cache checks, so they are saved even when
  no cache file is found. -HistoryDir overrides the source folder (tests).

  SOURCE CHECKS (NFL_analytics#416, after NBA_analytics#514). In the NBA repo
  on 2026-12-11 a full disk left the prediction log at 0 bytes and the backup
  copied it over that day's good copy. Now:
    - a source is skipped when it is 0 bytes; an .rds whose gzip stream does
      not start with R's "X\n" header (saveRDS() compresses with gzip);
      logs.duckdb without "DUCK" at bytes 8-11; a data/history .csv whose
      first line is empty, or differs from the first line of the copy already
      in today's folder. logs.duckdb.wal has no fixed header and gets only
      the 0-byte rule (and no size rule: it shrinks at every checkpoint).
    - logs.duckdb and the data/history .csv files: a source smaller than the
      copy already in today's folder is skipped and that copy is kept. Only
      today's copy counts (ratings_history.csv is pruned by date).
    - prediction_accuracy_log.rds and accuracy_history.rds are judged by
      readability and row count, not bytes (gzip can shrink without losing
      rows). Each is read back with Rscript (readRDS, warnings as errors) and
      compared with a baseline: the copy already in today's folder, else the
      copy in the newest earlier day folder (YYYY-MM-DD, holding this
      script's marker) that has one. A source is refused when R cannot read
      it, or it has fewer rows than its baseline. For the prediction log it
      is also refused when it has fewer LOGGED_PREGAME rows than its baseline:
      a log refilled with backtest rows after its LOGGED_PREGAME rows were
      lost can keep about the same row count. When the row count cannot be
      determined (no Rscript, or R cannot read the baseline), the file is
      copied into today's folder anyway with a [WARN] line (an earlier day's
      copy is never touched); if today's folder already holds a copy, the byte
      rule above decides instead.
      Rscript is found as schedule_daily.bat finds it (PATH, else
      C:\Program Files\R\R-*\bin\x64\Rscript.exe); -RscriptPath overrides it
      (tests pass a missing path to simulate "no Rscript").
  Each header is read inside its own try/catch, so a locked or unreadable
  source is skipped with a [WARN] instead of stopping the whole backup. Each
  skipped file prints one [WARN] line naming it and the reason. Skipped files
  are not counted as copied, and the exit code stays 0.
  A corrupt prediction log is restored from these folders, never deleted:
  a missing log is refilled with rows made after the games.
#>
[CmdletBinding()]
param(
    [string]$CacheDir,
    [string]$LogsDir,
    [string]$BackupRoot,
    [int]$Keep = 30,
    # Source of the data/history copy. Default: <repo>\data\history.
    [string]$HistoryDir,
    # Rscript used to count rows of the two .rds files. Default: found as
    # schedule_daily.bat finds it. A path that does not run means "no Rscript".
    [string]$RscriptPath
)

# Named append-only files (see the header for the reasoning behind each).
# 'Required' files give a [WARN] when missing; optional ones are copied only if present.
$CacheFiles    = @('prediction_accuracy_log.rds', 'accuracy_history.rds')
$LogFiles      = @('logs.duckdb')
$OptionalLogs  = @('logs.duckdb.wal')
$DayFolderRegex = '^\d{4}-\d{2}-\d{2}$'
$MarkerName     = '.created-by-backup_accumulated_cache'
# Judged by row count rather than bytes (NFL_analytics#416).
$RowJudged      = @('prediction_accuracy_log.rds', 'accuracy_history.rds')
$PredictionLog  = 'prediction_accuracy_log.rds'

function Write-BackupLine([string]$Text) { Write-Output $Text }

function Read-HeadBytes([string]$Path, [int]$Count) {
    # First $Count bytes of a file (fewer if it is shorter). Shared read, so a
    # file another process has open for writing can still be read.
    $buf = New-Object byte[] $Count
    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $n = 0
        while ($n -lt $Count) {
            $r = $fs.Read($buf, $n, $Count - $n)
            if ($r -le 0) { break }
            $n += $r
        }
    } finally { $fs.Dispose() }
    if ($n -lt $Count) { $short = New-Object byte[] $n; [Array]::Copy($buf, $short, $n); return ,$short }
    return ,$buf
}

function Read-GzipHead([string]$Path, [int]$Count) {
    # First $Count bytes of the gzip stream's decompressed content.
    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $gz = New-Object System.IO.Compression.GZipStream($fs, [System.IO.Compression.CompressionMode]::Decompress)
        try {
            $buf = New-Object byte[] $Count
            $n = 0
            while ($n -lt $Count) {
                $r = $gz.Read($buf, $n, $Count - $n)
                if ($r -le 0) { break }
                $n += $r
            }
            if ($n -lt $Count) { $short = New-Object byte[] $n; [Array]::Copy($buf, $short, $n); return ,$short }
            return ,$buf
        } finally { $gz.Dispose() }
    } finally { $fs.Dispose() }
}

function Read-FirstLine([string]$Path) {
    $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $sr = New-Object System.IO.StreamReader($fs)
        try { return $sr.ReadLine() } finally { $sr.Dispose() }
    } finally { $fs.Dispose() }
}

function Get-BadSourceReason([System.IO.FileInfo]$File) {
    # Returns why $File must not be backed up, or $null when it looks sound.
    # Read errors are returned as a reason, never thrown.
    if ($File.Length -eq 0) { return 'it is empty (0 bytes)' }
    try {
        $name = $File.Name.ToLowerInvariant()
        $ext = $File.Extension.ToLowerInvariant()
        if ($ext -eq '.rds') {
            $head = Read-HeadBytes $File.FullName 2
            if ($head.Length -lt 2 -or $head[0] -ne 0x1F -or $head[1] -ne 0x8B) {
                return 'it does not start with the gzip header 1F 8B, so it cannot be read'
            }
            $inner = $null
            try { $inner = Read-GzipHead $File.FullName 2 } catch { return "its gzip stream cannot be read ($($_.Exception.Message.TrimEnd('.')))" }
            if ($inner.Length -lt 2 -or $inner[0] -ne 0x58 -or $inner[1] -ne 0x0A) {
                return 'its gzip stream does not start with the R serialization header X\n, so it cannot be read'
            }
            return $null
        }
        if ($name -eq 'logs.duckdb') {
            $head = Read-HeadBytes $File.FullName 12
            if ($head.Length -lt 12) { return 'it is too short to hold the DuckDB header' }
            $magic = [System.Text.Encoding]::ASCII.GetString($head, 8, 4)
            if ($magic -ne 'DUCK') { return 'it does not hold the DuckDB header (DUCK at bytes 8-11), so it cannot be read' }
            return $null
        }
        if ($ext -eq '.csv') {
            $first = Read-FirstLine $File.FullName
            if ($null -eq $first -or $first.Trim() -eq '') { return 'its first line (the header) is empty' }
            if ($first.IndexOf([char]0) -ge 0) { return 'its first line holds NUL bytes' }
            return $null
        }
        return $null
    }
    catch {
        return "it could not be read ($($_.Exception.Message.TrimEnd('.')))"
    }
}

function Get-ShrinkReason([System.IO.FileInfo]$File, [string]$Target) {
    # Byte rule: why copying $File to $Target (today's copy) would replace a
    # better backup, or $null.
    if (Test-Path -LiteralPath $Target -PathType Leaf) {
        $existing = Get-Item -LiteralPath $Target -Force
        if ($File.Length -lt $existing.Length) {
            return ("it is smaller than the copy already in today's folder ({0} < {1} bytes); kept the existing copy" -f $File.Length, $existing.Length)
        }
    }
    return $null
}

function Get-CsvHeaderReason([System.IO.FileInfo]$File, [string]$Target) {
    # A data/history .csv whose header differs from today's copy is not the same file.
    if (-not (Test-Path -LiteralPath $Target -PathType Leaf)) { return $null }
    try {
        $a = Read-FirstLine $File.FullName
        $b = Read-FirstLine $Target
    } catch {
        return "its header could not be compared with today's copy ($($_.Exception.Message.TrimEnd('.')))"
    }
    if ($a -ne $b) { return "its first line differs from the copy already in today's folder; kept the existing copy" }
    return $null
}

function Invoke-Rscript([string]$Rscript, [string[]]$ArgList, [int]$TimeoutMs = 120000) {
    # Runs Rscript without a shell. Every argument is passed as its own quoted
    # argument (paths are never put into R code). Returns ExitCode/Out/Err.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Rscript
    $psi.Arguments = (@($ArgList | ForEach-Object { '"' + $_ + '"' }) -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    try {
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($TimeoutMs)) {
            try { $proc.Kill() } catch { }
            return [pscustomobject]@{ ExitCode = -1; Out = ''; Err = 'Rscript timed out' }
        }
        $proc.WaitForExit()
        return [pscustomobject]@{ ExitCode = $proc.ExitCode; Out = $outTask.Result; Err = $errTask.Result }
    }
    finally { $proc.Dispose() }
}

# R code that prints "<rows> <LOGGED_PREGAME rows>" for the .rds in argument 1.
# Argument 2 is 'log' for the prediction log (must be a data frame; the second
# number counts log_source == LOGGED_PREGAME) or 'rows' (second number is 0).
# Warnings are errors. No double quotes inside: Windows PowerShell 5.1 would
# mangle them on the way out.
$RowCountCode = "options(warn = 2); a <- commandArgs(TRUE); x <- readRDS(a[1]); if (a[2] == 'log' && !is.data.frame(x)) stop('not a data frame'); p <- if (a[2] == 'log' && 'log_source' %in% names(x)) sum(x[['log_source']] %in% 'LOGGED_PREGAME') else 0L; cat(NROW(x), p)"

function Find-Rscript([string]$Override) {
    # Returns a working Rscript path, or $null. Lookup as in schedule_daily.bat.
    $candidates = @()
    if ($Override) { $candidates = @($Override) }
    else {
        $onPath = Get-Command Rscript -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($onPath) { $candidates += $onPath.Source }
        $candidates += @(Get-ChildItem -Path 'C:\Program Files\R\R-*\bin\x64\Rscript.exe' -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending | ForEach-Object { $_.FullName })
    }
    foreach ($c in $candidates) {
        try {
            $r = Invoke-Rscript $c @('--vanilla', '-e', 'cat(1)') 60000
            if ($r.ExitCode -eq 0 -and $r.Out.Trim() -eq '1') { return $c }
        } catch { }
    }
    return $null
}

function Get-RdsCounts([string]$Rscript, [string]$Path, [string]$Kind) {
    # Returns [pscustomobject]@{ Rows; Pregame; Error } (Rows $null on failure).
    try {
        $r = Invoke-Rscript $Rscript @('--vanilla', '-e', $RowCountCode, $Path, $Kind)
    } catch {
        return [pscustomobject]@{ Rows = $null; Pregame = $null; Error = $_.Exception.Message }
    }
    $out = "$($r.Out)".Trim()
    if ($r.ExitCode -eq 0 -and $out -match '^(\d+) (\d+)$') {
        return [pscustomobject]@{ Rows = [int64]$Matches[1]; Pregame = [int64]$Matches[2]; Error = $null }
    }
    $err = (("$($r.Err)" -split "`r?`n") | Where-Object { $_.Trim() } | Select-Object -First 2) -join ' '
    if (-not $err) { $err = "Rscript exit code $($r.ExitCode)" }
    return [pscustomobject]@{ Rows = $null; Pregame = $null; Error = $err.Trim() }
}

function Get-RowJudgement([System.IO.FileInfo]$File, [string]$Target, [string]$SportRoot, [string]$TodayName, $Rscript) {
    # Judges prediction_accuracy_log.rds or accuracy_history.rds by readability
    # and row count. Returns [pscustomobject]@{ Refuse = <reason or $null>; Note = <line or $null> }.
    $isLog = ($File.Name -eq $PredictionLog)
    $kind = if ($isLog) { 'log' } else { 'rows' }
    $inToday = Test-Path -LiteralPath $Target -PathType Leaf
    $baseline = $null; $where = $null
    if ($inToday) { $baseline = $Target; $where = "today's folder" }
    elseif (Test-Path -LiteralPath $SportRoot -PathType Container) {
        # Same filter as the retention list (name and marker), and the folder must hold this file.
        $earlier = @(Get-ChildItem -LiteralPath $SportRoot -Directory -Force | Where-Object {
            $_.Name -match $DayFolderRegex -and $_.Name -lt $TodayName -and
            -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName $MarkerName)) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName $File.Name) -PathType Leaf)
        } | Sort-Object Name -Descending)
        if ($earlier.Count -gt 0) { $baseline = Join-Path $earlier[0].FullName $File.Name; $where = "$($earlier[0].Name)" }
    }

    $why = $null
    if ($Rscript) {
        $src = Get-RdsCounts $Rscript $File.FullName $kind
        if ($null -eq $src.Rows) {
            return [pscustomobject]@{ Refuse = "R cannot read it back ($($src.Error))"; Note = $null }
        }
        if (-not $baseline) { return [pscustomobject]@{ Refuse = $null; Note = $null } }
        $base = Get-RdsCounts $Rscript $baseline $kind
        if ($null -ne $base.Rows) {
            if ($src.Rows -lt $base.Rows) {
                return [pscustomobject]@{ Refuse = ("it has fewer rows than the copy in the {0} backup ({1} < {2} rows)" -f $where, $src.Rows, $base.Rows); Note = $null }
            }
            if ($isLog -and $src.Pregame -lt $base.Pregame) {
                return [pscustomobject]@{ Refuse = ("it has fewer LOGGED_PREGAME rows than the copy in the {0} backup ({1} < {2}); restore the log from that copy" -f $where, $src.Pregame, $base.Pregame); Note = $null }
            }
            return [pscustomobject]@{ Refuse = $null; Note = $null }
        }
        $why = "R cannot read the copy in the $where backup ($($base.Error))"
    }
    else {
        if (-not $baseline) { return [pscustomobject]@{ Refuse = $null; Note = $null } }
        $why = 'Rscript was not found'
    }

    # The row count could not be determined.
    if ($inToday) {
        $existing = Get-Item -LiteralPath $Target -Force
        if ($File.Length -lt $existing.Length) {
            return [pscustomobject]@{ Refuse = ("its row count could not be determined ({0}) and it is smaller than the copy already in today's folder ({1} < {2} bytes); kept the existing copy" -f $why, $File.Length, $existing.Length); Note = $null }
        }
        return [pscustomobject]@{ Refuse = $null; Note = ("[WARN] backup_accumulated_cache: row count of {0} could not be determined ({1}); replaced today's copy because it is not smaller in bytes." -f $File.Name, $why) }
    }
    return [pscustomobject]@{ Refuse = $null; Note = ("[WARN] backup_accumulated_cache: row count of {0} could not be determined ({1}); copied it into today's folder anyway. The {2} copy is untouched." -f $File.Name, $why, $where) }
}

function Get-GitCheckoutRoot([string]$Path) {
    # Walk up from $Path (which may not exist yet) looking for a .git folder
    # or a .git file (a linked worktree). Returns the checkout root or $null.
    $p = [System.IO.Path]::GetFullPath($Path)
    while ($p) {
        if (Test-Path -LiteralPath (Join-Path $p '.git')) { return $p }
        $parent = [System.IO.Path]::GetDirectoryName($p)
        if (-not $parent -or $parent -eq $p) { break }
        $p = $parent
    }
    return $null
}

function Test-HasReparsePoint([string]$Dir) {
    $items = Get-ChildItem -LiteralPath $Dir -Force -Recurse -Attributes ReparsePoint -ErrorAction SilentlyContinue
    return [bool]$items
}

$ErrorActionPreference = 'Stop'
try {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    if (-not $CacheDir) { $CacheDir = Join-Path $repoRoot 'cache' }
    if (-not $LogsDir)  { $LogsDir  = Join-Path (Split-Path -Parent ([System.IO.Path]::GetFullPath($CacheDir))) 'logs' }
    if (-not $BackupRoot) {
        if ($env:NFL_BACKUP_ROOT) { $BackupRoot = $env:NFL_BACKUP_ROOT }
        else { $BackupRoot = Join-Path $env:USERPROFILE 'front-office-backups' }
    }
    if ($Keep -lt 1) { $Keep = 1 }

    $sportRoot = [System.IO.Path]::GetFullPath((Join-Path $BackupRoot 'nfl'))
    $todayName = Get-Date -Format 'yyyy-MM-dd'
    $dest      = Join-Path $sportRoot $todayName

    $checkout = Get-GitCheckoutRoot $dest
    if ($checkout) {
        Write-BackupLine "[WARN] backup_accumulated_cache: refusing to back up into a git checkout or worktree ($checkout). Nothing copied."
        exit 0
    }

    # data/history rows (after NBA_analytics#472). These CSVs are tracked in
    # git, but a day's new rows reach git only in the publish commit. When the
    # publish gate blocks, they sit uncommitted in the working tree, the next
    # run's checkout guard stashes them, and the writers cannot redo a past
    # date. Copy them on every run, before the cache checks below can exit
    # early. Same folder, marker and retention as the cache files.
    $historyDir = if ($HistoryDir) { $HistoryDir } else { Join-Path $repoRoot 'data\history' }
    if (Test-Path -LiteralPath $historyDir -PathType Container) {
        try {
            $hist = @(Get-ChildItem -LiteralPath $historyDir -File -Filter '*.csv' -Force |
                Where-Object { -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) })
            if ($hist.Count -gt 0) {
                $histDest = Join-Path $dest 'history'
                New-Item -ItemType Directory -Force -Path $histDest | Out-Null
                $histMarker = Join-Path $dest $MarkerName
                if (-not (Test-Path -LiteralPath $histMarker)) {
                    Set-Content -LiteralPath $histMarker -Value 'Created by NFL tools/backup_accumulated_cache.ps1. Retention may delete this folder.' -Encoding ASCII
                }
                $histOk = 0
                $histBad = @()
                foreach ($h in $hist) {
                    $ht = Join-Path $histDest $h.Name
                    # Skip a bad source, and never replace today's copy with a
                    # worse one (NFL_analytics#416). Only today's copy counts:
                    # ratings_history.csv is pruned by date.
                    $why = Get-BadSourceReason $h
                    if (-not $why) { $why = Get-CsvHeaderReason $h $ht }
                    if (-not $why) { $why = Get-ShrinkReason $h $ht }
                    if ($why) {
                        Write-BackupLine "[WARN] backup_accumulated_cache: skipped history file $($h.Name): $why."
                        continue
                    }
                    Copy-Item -LiteralPath $h.FullName -Destination $ht -Force -ErrorAction Stop
                    if ((Get-FileHash -LiteralPath $h.FullName -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $ht -Algorithm SHA256).Hash) { $histBad += $h.Name } else { $histOk++ }
                }
                if ($histBad.Count -gt 0) {
                    Write-BackupLine "[WARN] backup_accumulated_cache: SHA-256 mismatch after copy for history files: $($histBad -join ', ')"
                }
                Write-BackupLine ("[BACKUP] {0} data/history files copied to {1}" -f $histOk, $histDest)
            }
        }
        catch {
            Write-BackupLine "[WARN] backup_accumulated_cache: data/history backup failed: $($_.Exception.Message.TrimEnd('.')). The run continues."
        }
    }

    # Build the list of source files: (dir, name, required).
    $wanted = @()
    foreach ($n in $CacheFiles)   { $wanted += ,@($CacheDir, $n, $true) }
    foreach ($n in $LogFiles)     { $wanted += ,@($LogsDir,  $n, $true) }
    foreach ($n in $OptionalLogs) { $wanted += ,@($LogsDir,  $n, $false) }

    $files = @()
    $missing = @()
    $refused = 0
    foreach ($w in $wanted) {
        $src = Join-Path $w[0] $w[1]
        $item = Get-Item -LiteralPath $src -Force -ErrorAction SilentlyContinue
        if ($item -and -not $item.PSIsContainer -and -not ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
            # Leave out empty or unreadable sources (NFL_analytics#416).
            $why = Get-BadSourceReason $item
            if ($why) {
                Write-BackupLine "[WARN] backup_accumulated_cache: skipped $($item.Name): $why."
                $refused++
                continue
            }
            $files += $item
        } elseif ($w[2]) {
            $missing += $src
        }
    }
    if ($missing.Count -gt 0) {
        Write-BackupLine "[WARN] backup_accumulated_cache: append-only file(s) not found, not backed up: $($missing -join ', ')"
    }

    # The two .rds files: judged by readability and row count (and, for the
    # prediction log, LOGGED_PREGAME rows) against today's copy or the newest
    # earlier day's copy (NFL_analytics#416; see SOURCE CHECKS in the header).
    $rowFiles = @($files | Where-Object { $RowJudged -contains $_.Name })
    if ($rowFiles.Count -gt 0) {
        $rscript = Find-Rscript $RscriptPath
        $kept = @()
        foreach ($f in $files) {
            if ($RowJudged -notcontains $f.Name) { $kept += $f; continue }
            $verdict = Get-RowJudgement $f (Join-Path $dest $f.Name) $sportRoot $todayName $rscript
            if ($verdict.Refuse) {
                Write-BackupLine "[WARN] backup_accumulated_cache: skipped $($f.Name): $($verdict.Refuse)."
                $refused++
                continue
            }
            if ($verdict.Note) { Write-BackupLine $verdict.Note }
            $kept += $f
        }
        $files = $kept
    }

    if ($files.Count -eq 0) {
        if ($refused -gt 0) {
            Write-BackupLine "[WARN] backup_accumulated_cache: every append-only file found was refused. Nothing copied."
        } else {
            Write-BackupLine "[WARN] backup_accumulated_cache: no append-only files found. Nothing copied."
        }
        exit 0
    }

    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    $marker = Join-Path $dest $MarkerName
    if (-not (Test-Path -LiteralPath $marker)) {
        Set-Content -LiteralPath $marker -Value 'Created by NFL tools/backup_accumulated_cache.ps1. Retention may delete this folder.' -Encoding ASCII
    }

    $copied = 0
    $bad = @()
    foreach ($f in $files) {
        $target = Join-Path $dest $f.Name
        # Never replace a good backup with a worse one (NFL_analytics#416).
        # The two .rds files were judged by row count above; the WAL shrinks at
        # every checkpoint, so it gets no size rule.
        $why = $null
        if (($RowJudged -notcontains $f.Name) -and ($OptionalLogs -notcontains $f.Name)) { $why = Get-ShrinkReason $f $target }
        if ($why) {
            Write-BackupLine "[WARN] backup_accumulated_cache: skipped $($f.Name): $why."
            continue
        }
        Copy-Item -LiteralPath $f.FullName -Destination $target -Force -ErrorAction Stop
        $h1 = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
        $h2 = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
        if ($h1 -ne $h2) { $bad += $f.Name } else { $copied++ }
    }

    # Retention: only YYYY-MM-DD folders under our own nfl\ root that carry our marker.
    $ours = @(Get-ChildItem -LiteralPath $sportRoot -Directory -Force | Where-Object {
        $_.Name -match $DayFolderRegex -and
        -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -and
        (Test-Path -LiteralPath (Join-Path $_.FullName $MarkerName))
    } | Sort-Object Name -Descending)
    $pruned = 0
    foreach ($old in ($ours | Select-Object -Skip $Keep)) {
        if (Test-HasReparsePoint $old.FullName) {
            Write-BackupLine "[WARN] backup_accumulated_cache: not pruning $($old.FullName): it contains a link."
            continue
        }
        Remove-Item -LiteralPath $old.FullName -Recurse -Force -ErrorAction Stop
        $pruned++
    }

    if ($bad.Count -gt 0) {
        Write-BackupLine "[WARN] backup_accumulated_cache: SHA-256 mismatch after copy for: $($bad -join ', ')"
    }
    Write-BackupLine ("[BACKUP] {0} append-only files copied to {1} (daily folders kept: {2}, pruned: {3})" -f $copied, $dest, ([Math]::Min($ours.Count, $Keep)), $pruned)
    exit 0
}
catch {
    Write-BackupLine "[WARN] backup_accumulated_cache: backup failed: $($_.Exception.Message.TrimEnd('.')). The run continues."
    exit 0
}
