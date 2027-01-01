<#
.SYNOPSIS
  Copy the NBA pipeline's append-only cache files to a dated folder OUTSIDE
  any git checkout (NBA_analytics issue #164).

.DESCRIPTION
  cache/ is gitignored and lives inside the checkout, so nothing backs it up.
  On 2026-11-16 a `git worktree remove` that followed a cache/ junction (#163)
  emptied the primary checkout's cache/, and the backups that sat in the same
  folder went with it. This script, run by schedule_daily.bat after the
  pipeline and publish steps, copies only the files a run builds up and cannot
  refetch into:

      <BackupRoot>\nba\YYYY-MM-DD\

  - <BackupRoot> is -BackupRoot, else $env:NBA_BACKUP_ROOT, else
    $env:USERPROFILE\front-office-backups.
  - Files are COPIED (Copy-Item), never moved and never linked, and each copy
    is checked against its source by SHA-256.
  - A second run on the same day refreshes that day's folder, but never with
    a worse file (NBA_analytics#514, see SOURCE CHECKS below).
  - Retention: keeps the $Keep newest daily folders. It deletes only folders
    under its own <BackupRoot>\nba\ whose name is exactly YYYY-MM-DD AND that
    hold the marker file this script writes, and never one with a link inside.
  - Refuses (logs [WARN], copies nothing) when the destination is inside a git
    checkout or worktree.
  - Prints one [BACKUP] line with the path and file count. Any failure prints
    [WARN] and the script still exits 0, so the scheduled run always finishes.

  APPEND-ONLY FILES (everything else in cache/ is rebuilt from fetched data on
  every run and is skipped):
    prediction_accuracy_log.rds / .csv
        prediction_accuracy_logger.R reads the existing log, adds today's
        pre-game win probabilities and grades finished games, and writes the
        whole log back. Pre-tip-off probabilities cannot be recomputed after
        the fact, so earlier rows exist nowhere else.
    prediction_accuracy_log.backup-*.rds
        Written by tools/backfill_week1_predictions.R before it inserts rows;
        a snapshot of the log at that moment.
    nba_predictions_YYYY-MM-DD.png / .gif
        tools/plot_today_predictions.R writes one dated pair per day and never
        rewrites an earlier date. (nba_predictions_today.* is overwritten every
        run and is skipped.)
  Not included: box_scores_cache.rds and the other *_cache.rds files grow run
  by run but are re-downloadable from hoopR, and most live outside cache/.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\backup_accumulated_cache.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\backup_accumulated_cache.ps1 -CacheDir .\cache -BackupRoot $env:TEMP\nba-bk

  ALSO COPIED: data/history/*.csv, to <day>\history\ (after NBA_analytics#472).
  They are tracked in git, but a day's rows reach git only in the publish
  commit, so a blocked publish leaves them uncommitted until the next guard
  stashes them. Copied before the cache checks, so they are saved even when
  no cache file is found. -HistoryDir overrides the source folder (tests).

  SOURCE CHECKS (NBA_analytics#514). On 2026-12-11 a full disk left the
  prediction log at 0 bytes and this script copied it over that day's good
  backup. Now, for the cache files and the data/history files alike:
    - a source is skipped when it is 0 bytes, an .rds without the gzip header
      (1F 8B; saveRDS() compresses with gzip), a .png without the PNG
      signature or a .gif without "GIF8";
    - a source smaller than the copy already in today's folder is skipped and
      the existing copy is kept;
    - prediction_accuracy_log.rds / .csv are judged by readability and row
      count, not bytes (gzip and CSV text can shrink without losing rows). Each
      source is read back with Rscript (readRDS / read.csv, warnings as errors)
      and compared with a baseline: the copy already in today's folder, else
      the copy in the newest earlier day folder that has one. A source is
      refused only when R cannot read it or it has fewer rows than its
      baseline. The .rds and .csv are one pair: if either is refused, both are
      skipped. When the row count cannot be determined (no Rscript, or R cannot
      read the baseline), the log is copied into today's folder anyway with a
      [WARN] line (an earlier day's copy is never touched); if today's folder
      already holds a copy, the byte rule above decides instead.
      Rscript is found as schedule_daily.bat finds it (PATH, else
      C:\Program Files\R\R-*\bin\x64\Rscript.exe); -RscriptPath overrides it
      (tests pass a missing path to simulate "no Rscript").
  Each skipped file prints one [WARN] line naming it and the reason. Skipped
  files are not counted as copied, and the exit code stays 0.
  A corrupt log is restored from these folders, never deleted or reseeded.
#>
[CmdletBinding()]
param(
    [string]$CacheDir,
    [string]$BackupRoot,
    [int]$Keep = 30,
    # Source of the data/history copy. Default: <repo>\data\history.
    [string]$HistoryDir,
    # Source of the #515 shadow forecast copy. Default: $env:NBA_SHADOW_DIR,
    # else <workspace>\shadow_forecast\nba. Skipped cleanly when absent.
    [string]$ShadowDir,
    # Rscript used to count the prediction log's rows. Default: found as
    # schedule_daily.bat finds it. A path that does not run means "no Rscript".
    [string]$RscriptPath
)

# Named append-only files (see the header for the reasoning behind each).
$AppendOnlyPatterns = @(
    'prediction_accuracy_log.rds',
    'prediction_accuracy_log.csv',
    'prediction_accuracy_log.backup-*.rds',
    'nba_predictions_????-??-??.png',
    'nba_predictions_????-??-??.gif'
)
$DatedImageRegex = '^nba_predictions_\d{4}-\d{2}-\d{2}\.(png|gif)$'
$DayFolderRegex  = '^\d{4}-\d{2}-\d{2}$'
$MarkerName      = '.created-by-backup_accumulated_cache'

function Write-BackupLine([string]$Text) { Write-Output $Text }

# The prediction log pair, judged by row count rather than bytes (NBA_analytics#514).
$LogPairNames = @('prediction_accuracy_log.rds', 'prediction_accuracy_log.csv')

function Get-BadSourceReason([System.IO.FileInfo]$File) {
    # Returns why $File must not be backed up, or $null when it looks sound.
    if ($File.Length -eq 0) { return 'it is empty (0 bytes)' }
    $ext = $File.Extension.ToLowerInvariant()
    $want = $null; $what = $null
    switch ($ext) {
        '.rds' { $want = [byte[]](0x1F, 0x8B); $what = 'gzip header 1F 8B' }
        '.png' { $want = [byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A); $what = 'PNG signature' }
        '.gif' { $want = [byte[]](0x47, 0x49, 0x46, 0x38); $what = 'GIF8 signature' }
    }
    if ($null -eq $want) { return $null }
    $buf = New-Object byte[] $want.Length
    $fs = [System.IO.File]::OpenRead($File.FullName)
    try { $n = $fs.Read($buf, 0, $want.Length) } finally { $fs.Dispose() }
    if ($n -lt $want.Length) { return "it is too short to hold the $what" }
    for ($i = 0; $i -lt $want.Length; $i++) {
        if ($buf[$i] -ne $want[$i]) { return "it does not start with the $what, so it cannot be read" }
    }
    return $null
}

function Get-ShrinkReason([System.IO.FileInfo]$File, [string]$Target) {
    # Returns why copying $File to $Target would replace a better backup, or $null.
    # Byte rule for everything except the prediction log pair (see Get-LogPairReason).
    if (Test-Path -LiteralPath $Target -PathType Leaf) {
        $existing = Get-Item -LiteralPath $Target -Force
        if ($File.Length -lt $existing.Length) {
            return ("it is smaller than the copy already in today's folder ({0} < {1} bytes); kept the existing copy" -f $File.Length, $existing.Length)
        }
    }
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

# R code that prints the row count of the file in argument 1 (kind in argument 2).
# Warnings are errors, so a cut-off CSV ("EOF within quoted string") does not count.
# No double quotes inside: Windows PowerShell 5.1 would mangle them on the way out.
$RowCountCode = "options(warn = 2); a <- commandArgs(TRUE); x <- if (a[2] == 'csv') utils::read.csv(a[1]) else readRDS(a[1]); cat(NROW(x))"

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

function Get-LogRowCount([string]$Rscript, [string]$Path) {
    # Returns [pscustomobject]@{ Rows = <int or $null>; Error = <text or $null> }.
    $kind = if ($Path.ToLowerInvariant().EndsWith('.csv')) { 'csv' } else { 'rds' }
    try {
        $r = Invoke-Rscript $Rscript @('--vanilla', '-e', $RowCountCode, $Path, $kind)
    } catch {
        return [pscustomobject]@{ Rows = $null; Error = $_.Exception.Message }
    }
    $out = "$($r.Out)".Trim()
    if ($r.ExitCode -eq 0 -and $out -match '^\d+$') { return [pscustomobject]@{ Rows = [int64]$out; Error = $null } }
    $err = (("$($r.Err)" -split "`r?`n") | Where-Object { $_.Trim() } | Select-Object -First 2) -join ' '
    if (-not $err) { $err = "Rscript exit code $($r.ExitCode)" }
    return [pscustomobject]@{ Rows = $null; Error = $err.Trim() }
}

function Get-LogPairReason([System.IO.FileInfo]$File, [string]$Target, [string]$SportRoot, [string]$TodayName, $Rscript) {
    # Judges one prediction log file by readability and row count.
    # Returns [pscustomobject]@{ Refuse = <reason or $null>; Note = <line or $null> }.
    $inToday = Test-Path -LiteralPath $Target -PathType Leaf
    $baseline = $null; $where = $null
    if ($inToday) { $baseline = $Target; $where = "today's folder" }
    elseif (Test-Path -LiteralPath $SportRoot -PathType Container) {
        $earlier = @(Get-ChildItem -LiteralPath $SportRoot -Directory -Force | Where-Object {
            $_.Name -match $DayFolderRegex -and $_.Name -lt $TodayName -and
            (Test-Path -LiteralPath (Join-Path $_.FullName $File.Name) -PathType Leaf)
        } | Sort-Object Name -Descending)
        if ($earlier.Count -gt 0) { $baseline = Join-Path $earlier[0].FullName $File.Name; $where = $earlier[0].Name }
    }

    $why = $null
    $srcRows = $null
    if ($Rscript) {
        $src = Get-LogRowCount $Rscript $File.FullName
        if ($null -eq $src.Rows) {
            return [pscustomobject]@{ Refuse = "R cannot read it back ($($src.Error))"; Note = $null }
        }
        $srcRows = $src.Rows
        if (-not $baseline) { return [pscustomobject]@{ Refuse = $null; Note = $null } }
        $base = Get-LogRowCount $Rscript $baseline
        if ($null -ne $base.Rows) {
            if ($srcRows -lt $base.Rows) {
                return [pscustomobject]@{ Refuse = ("it has fewer rows than the copy in the {0} backup ({1} < {2} rows)" -f $where, $srcRows, $base.Rows); Note = $null }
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
    if (-not $CacheDir) { $CacheDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'cache' }
    if (-not $BackupRoot) {
        if ($env:NBA_BACKUP_ROOT) { $BackupRoot = $env:NBA_BACKUP_ROOT }
        else { $BackupRoot = Join-Path $env:USERPROFILE 'front-office-backups' }
    }
    if ($Keep -lt 1) { $Keep = 1 }

    $sportRoot = [System.IO.Path]::GetFullPath((Join-Path $BackupRoot 'nba'))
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
    $historyDir = if ($HistoryDir) { $HistoryDir } else { Join-Path (Split-Path -Parent $PSScriptRoot) 'data\history' }
    if (Test-Path -LiteralPath $historyDir -PathType Container) {
        try {
            $hist = @(Get-ChildItem -LiteralPath $historyDir -File -Filter '*.csv' -Force |
                Where-Object { -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) })
            if ($hist.Count -gt 0) {
                $histDest = Join-Path $dest 'history'
                New-Item -ItemType Directory -Force -Path $histDest | Out-Null
                $histMarker = Join-Path $dest $MarkerName
                if (-not (Test-Path -LiteralPath $histMarker)) {
                    Set-Content -LiteralPath $histMarker -Value 'Created by NBA tools/backup_accumulated_cache.ps1. Retention may delete this folder.' -Encoding ASCII
                }
                $histOk = 0
                $histBad = @()
                foreach ($h in $hist) {
                    $ht = Join-Path $histDest $h.Name
                    $why = Get-BadSourceReason $h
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

    # Shadow forecast records (NBA_analytics#515). Read-only copy of games.csv
    # and records/*.json when the shadow folder exists; skipped silently on
    # machines/CI where it is absent.
    $shadowRoot = if ($ShadowDir) { $ShadowDir }
                  elseif ($env:NBA_SHADOW_DIR) { $env:NBA_SHADOW_DIR }
                  else { Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'shadow_forecast\nba' }
    # The weekly-against-daily record (#699) lives beside it, in its own folder.
    $timingRoot = if ($env:NBA_TIMING_SHADOW_DIR) { $env:NBA_TIMING_SHADOW_DIR }
                  else { Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'shadow_forecast\nba_timing' }
    $timingCsv = Join-Path $timingRoot 'forecast_timing_shadow.csv'
    $hasTiming = Test-Path -LiteralPath $timingCsv -PathType Leaf
    if ($hasTiming -or ($shadowRoot -and (Test-Path -LiteralPath $shadowRoot -PathType Container))) {
        try {
            $shadowSrc = @()
            if ($hasTiming) {
                $tItem = Get-Item -LiteralPath $timingCsv -Force
                if (-not ($tItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                    $shadowSrc += [pscustomobject]@{ File = $tItem; Rel = 'nba_timing\forecast_timing_shadow.csv' }
                }
            }
            $gamesCsv = Join-Path $shadowRoot 'games.csv'
            if (Test-Path -LiteralPath $gamesCsv -PathType Leaf) {
                $gItem = Get-Item -LiteralPath $gamesCsv -Force
                if (-not ($gItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                    $shadowSrc += [pscustomobject]@{ File = $gItem; Rel = 'games.csv' }
                }
            }
            $recDir = Join-Path $shadowRoot 'records'
            if (Test-Path -LiteralPath $recDir -PathType Container) {
                $recDirItem = Get-Item -LiteralPath $recDir -Force
                if (-not ($recDirItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                    foreach ($rf in @(Get-ChildItem -LiteralPath $recDir -File -Filter '*.json' -Force |
                        Where-Object { -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) })) {
                        $shadowSrc += [pscustomobject]@{ File = $rf; Rel = (Join-Path 'records' $rf.Name) }
                    }
                }
            }
            if ($shadowSrc.Count -gt 0) {
                $shadowDest = Join-Path $dest 'shadow_forecast'
                New-Item -ItemType Directory -Force -Path $shadowDest | Out-Null
                $shadowMarker = Join-Path $dest $MarkerName
                if (-not (Test-Path -LiteralPath $shadowMarker)) {
                    Set-Content -LiteralPath $shadowMarker -Value 'Created by NBA tools/backup_accumulated_cache.ps1. Retention may delete this folder.' -Encoding ASCII
                }
                $shOk = 0
                $shBad = @()
                foreach ($entry in $shadowSrc) {
                    $sf = $entry.File
                    $st = Join-Path $shadowDest $entry.Rel
                    $stParent = Split-Path -Parent $st
                    if (-not (Test-Path -LiteralPath $stParent -PathType Container)) {
                        New-Item -ItemType Directory -Force -Path $stParent | Out-Null
                    }
                    $why = Get-BadSourceReason $sf
                    if (-not $why) { $why = Get-ShrinkReason $sf $st }
                    if ($why) {
                        Write-BackupLine "[WARN] backup_accumulated_cache: skipped shadow file $($entry.Rel): $why."
                        continue
                    }
                    Copy-Item -LiteralPath $sf.FullName -Destination $st -Force -ErrorAction Stop
                    if ((Get-FileHash -LiteralPath $sf.FullName -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $st -Algorithm SHA256).Hash) { $shBad += $entry.Rel } else { $shOk++ }
                }
                if ($shBad.Count -gt 0) {
                    Write-BackupLine "[WARN] backup_accumulated_cache: SHA-256 mismatch after copy for shadow files: $($shBad -join ', ')"
                }
                Write-BackupLine ("[BACKUP] {0} shadow_forecast files copied to {1}" -f $shOk, $shadowDest)
            }
        }
        catch {
            Write-BackupLine "[WARN] backup_accumulated_cache: shadow_forecast backup failed: $($_.Exception.Message.TrimEnd('.')). The run continues."
        }
    }

    if (-not (Test-Path -LiteralPath $CacheDir -PathType Container)) {
        Write-BackupLine "[WARN] backup_accumulated_cache: cache folder not found ($CacheDir). Nothing copied."
        exit 0
    }

    $named = @(Get-ChildItem -LiteralPath $CacheDir -File -Force | Where-Object {
        $name = $_.Name
        $hit = $false
        foreach ($pat in $AppendOnlyPatterns) { if ($name -like $pat) { $hit = $true; break } }
        if ($hit -and $name -like 'nba_predictions_*') { $hit = $name -match $DatedImageRegex }
        $hit -and -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
    })
    # Leave out empty or unreadable sources (NBA_analytics#514).
    $files = @()
    $refusedLog = @{}
    foreach ($f in $named) {
        $why = Get-BadSourceReason $f
        if ($why) {
            Write-BackupLine "[WARN] backup_accumulated_cache: skipped $($f.Name): $why."
            if ($LogPairNames -contains $f.Name) { $refusedLog[$f.Name] = $why }
            continue
        }
        $files += $f
    }

    # The prediction log pair: judged by readability and row count, and copied
    # or skipped together (NBA_analytics#514; see SOURCE CHECKS in the header).
    $logFiles = @($files | Where-Object { $LogPairNames -contains $_.Name })
    $logNotes = @()
    if ($logFiles.Count -gt 0) {
        $rscript = $null
        if ($refusedLog.Count -eq 0) {
            $rscript = Find-Rscript $RscriptPath
            foreach ($f in $logFiles) {
                $verdict = Get-LogPairReason $f (Join-Path $dest $f.Name) $sportRoot $todayName $rscript
                if ($verdict.Refuse) {
                    Write-BackupLine "[WARN] backup_accumulated_cache: skipped $($f.Name): $($verdict.Refuse)."
                    $refusedLog[$f.Name] = $verdict.Refuse
                }
                elseif ($verdict.Note) { $logNotes += $verdict.Note }
            }
        }
        if ($refusedLog.Count -gt 0) {
            $refusedNames = @($refusedLog.Keys | Sort-Object)
            foreach ($f in $logFiles) {
                if ($refusedLog.ContainsKey($f.Name)) { continue }
                Write-BackupLine ("[WARN] backup_accumulated_cache: skipped {0}: the prediction log is backed up as a pair and {1} was refused; kept the existing copies." -f $f.Name, ($refusedNames -join ', '))
            }
            $files = @($files | Where-Object { $LogPairNames -notcontains $_.Name })
        }
        else {
            foreach ($n in $logNotes) { Write-BackupLine $n }
        }
    }
    if ($files.Count -eq 0) {
        Write-BackupLine "[WARN] backup_accumulated_cache: no append-only files found in $CacheDir. Nothing copied."
        exit 0
    }

    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    $marker = Join-Path $dest $MarkerName
    if (-not (Test-Path -LiteralPath $marker)) {
        Set-Content -LiteralPath $marker -Value 'Created by NBA tools/backup_accumulated_cache.ps1. Retention may delete this folder.' -Encoding ASCII
    }

    $copied = 0
    $bad = @()
    foreach ($f in $files) {
        $target = Join-Path $dest $f.Name
        # Never replace a good backup with a worse one (NBA_analytics#514). The
        # prediction log pair was already judged by row count above.
        $why = $null
        if ($LogPairNames -notcontains $f.Name) { $why = Get-ShrinkReason $f $target }
        if ($why) {
            Write-BackupLine "[WARN] backup_accumulated_cache: skipped $($f.Name): $why."
            continue
        }
        Copy-Item -LiteralPath $f.FullName -Destination $target -Force -ErrorAction Stop
        $h1 = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
        $h2 = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
        if ($h1 -ne $h2) { $bad += $f.Name } else { $copied++ }
    }

    # Retention: only YYYY-MM-DD folders under our own nba\ root that carry our marker.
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
    Write-BackupLine ("[BACKUP] {0} append-only cache files copied to {1} (daily folders kept: {2}, pruned: {3})" -f $copied, $dest, ([Math]::Min($ours.Count, $Keep)), $pruned)
    exit 0
}
catch {
    Write-BackupLine "[WARN] backup_accumulated_cache: backup failed: $($_.Exception.Message.TrimEnd('.')). The run continues."
    exit 0
}
