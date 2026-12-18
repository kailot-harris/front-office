<#
.SYNOPSIS
  Copy the WNBA pipeline's append-only files to a dated folder OUTSIDE any git
  checkout (WNBA_analytics issue #200; ported from NBA_analytics #164/#182).

.DESCRIPTION
  cache/ and logs/ are gitignored and live inside the checkout, so nothing backs
  them up. On 2026-11-16 a `git worktree remove` that followed a cache/ junction
  (NBA_analytics #163, WNBA #199) emptied the NBA primary checkout's cache/.
  This script, run by schedule_daily.bat and schedule_weekly_offseason.bat after
  their pipeline steps, copies only the files a run builds up and cannot
  refetch into:

      <BackupRoot>\wnba\YYYY-MM-DD\cache\...
      <BackupRoot>\wnba\YYYY-MM-DD\logs\...

  - <BackupRoot> is -BackupRoot, else $env:WNBA_BACKUP_ROOT, else
    $env:USERPROFILE\front-office-backups.
  - Files are COPIED (Copy-Item), never moved and never linked, and each copy
    is checked against its source by SHA-256.
  - A second run on the same day refreshes that day's folder, but never with
    a worse file (WNBA_analytics#385, see SOURCE CHECKS below).
  - Retention: keeps the $Keep newest daily folders. It deletes only folders
    under its own <BackupRoot>\wnba\ whose name is exactly YYYY-MM-DD AND that
    hold the marker file this script writes, and never one with a link inside.
  - Refuses (logs [WARN], copies nothing) when the destination is inside a git
    checkout or worktree.
  - A named file that is missing is a [WARN] line; the others are still copied.
  - Prints one [BACKUP] line with the path and file count. Any failure prints
    [WARN] and the script still exits 0, so the scheduled run always finishes.

  APPEND-ONLY FILES (sorted for #200; everything else in cache/ is skipped):
    cache/prediction_accuracy_log.rds / .csv
        prediction_accuracy_logger.R: get_prediction_log() reads the existing
        log, log_todays_predictions() adds today's pre-game rows and
        reconcile_predictions() grades finished games, and save_prediction_log()
        writes the whole log back to both files. Pre-game probabilities cannot
        be recomputed after the fact.
    cache/series_length_predictions.rds
        The archived 2026 semifinal forecasts, generated 2026-10-04 before the
        series were played. tools/series_length_predictor.R writes it only when
        it is absent or overwrite = TRUE; build_playoff_bracket_2026.R reads it
        and never writes it. Write-once, not rebuildable. (It is also tracked
        in git; this copy is a second safety net.)
    logs/logs.duckdb
        The run log database. logging_utils.R opens the existing file,
        CREATE TABLE IF NOT EXISTS and INSERTs each log row.
  Not included: cache/finals_game_predictions_2026.rds is rebuilt from the
  bracket artifact on every run (build_finals_game_predictions.R never reads
  its previous copy), and the other caches are re-derivable from fetched
  data. cache/raw_ingest_archive/ is append-only too, but is not copied here:
  it is 26 MB of raw fetched pages and was left for the owner to decide (#200).

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\backup_accumulated_cache.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\backup_accumulated_cache.ps1 -CacheDir .\cache -LogsDir .\logs -BackupRoot $env:TEMP\wnba-bk

  ALSO COPIED: data/history/*.csv, to <day>\history\ (after NBA_analytics#472).
  They are tracked in git, but a day's rows reach git only in the publish
  commit, so a blocked publish leaves them uncommitted until the next guard
  stashes them. Copied before the cache checks, so they are saved even when
  no cache file is found. -HistoryDir overrides the source folder (tests).

  SOURCE CHECKS (WNBA_analytics#385, ported from NBA_analytics#522). On
  2026-12-11 a full disk left the NBA prediction log at 0 bytes and the NBA
  copy of this script copied it over that day's good backup. Now, for the
  cache/logs files and the data/history files alike:
    - a source is skipped when it is 0 bytes, or does not read back:
        .rds     must start with the gzip header 1F 8B (saveRDS() compresses
                 with gzip by default);
        .duckdb  must carry the ASCII magic "DUCK" at bytes 8-11 (checked
                 against DuckDB 1.5.6, the version in renv.lock);
        .csv     must hold no NUL bytes and start with its header line:
                 ratings_history.csv starts with "date", the prediction log's
                 header contains game_id, any other history .csv needs a
                 non-blank first line;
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
      Rscript is found on PATH, else as C:\Program Files\R\R-*\bin\x64\Rscript.exe;
      -RscriptPath overrides it (tests pass a missing path to simulate "no
      Rscript").
  Each skipped file prints one [WARN] line naming it and the reason. Skipped
  files are not counted as copied, and the exit code stays 0.
  A corrupt file is restored from these folders (or from git for the tracked
  ones), never deleted.
#>
[CmdletBinding()]
param(
    [string]$CacheDir,
    [string]$LogsDir,
    [string]$BackupRoot,
    [int]$Keep = 30,
    # Source of the data/history copy. Default: <repo>\data\history.
    [string]$HistoryDir,
    # Rscript used to count the prediction log's rows. Default: found on PATH or
    # under C:\Program Files\R. A path that does not run means "no Rscript".
    [string]$RscriptPath
)

# Named append-only files (see the header for the reasoning behind each).
# Copied into <day>/cache/ and <day>/logs/ respectively, so a restore is a straight copy back.
$AppendOnlyCache = @(
    'prediction_accuracy_log.rds',
    'prediction_accuracy_log.csv',
    'series_length_predictions.rds'
)
$AppendOnlyLogs = @(
    'logs.duckdb'
)
$DayFolderRegex = '^\d{4}-\d{2}-\d{2}$'
$MarkerName     = '.created-by-backup_accumulated_cache'

# The prediction log pair, judged by row count rather than bytes (WNBA_analytics#385).
$LogPairNames = @('prediction_accuracy_log.rds', 'prediction_accuracy_log.csv')

function Write-BackupLine([string]$Text) { Write-Output $Text }

function Read-HeadBytes([string]$Path, [int]$Count) {
    $buf = New-Object byte[] $Count
    $fs = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try { $n = $fs.Read($buf, 0, $Count) } finally { $fs.Dispose() }
    if ($n -lt $Count) { $short = New-Object byte[] $n; [Array]::Copy($buf, $short, $n); return ,$short }
    return ,$buf
}

function Get-CsvBadReason([System.IO.FileInfo]$File) {
    # Returns why a .csv does not read back, or $null. No NUL bytes anywhere (a
    # cut-off write on a full disk can leave NUL padding), and the expected header.
    $bytes = [System.IO.File]::ReadAllBytes($File.FullName)
    if ([Array]::IndexOf($bytes, [byte]0) -ge 0) { return 'it contains NUL bytes, so it cannot be read' }
    $text = [System.Text.Encoding]::UTF8.GetString($bytes)
    $first = ($text -split "`r?`n", 2)[0].TrimStart([char]0xFEFF)
    if (-not $first.Trim()) { return 'its first line is blank, so it has no header' }
    $name = $File.Name.ToLowerInvariant()
    if ($name -eq 'ratings_history.csv' -and $first -notmatch '^"?date"?(,|$)') {
        return 'its first line is not the expected header (starting with "date")'
    }
    if ($name -eq 'prediction_accuracy_log.csv' -and $first -notmatch 'game_id') {
        return 'its first line is not the expected header (containing game_id)'
    }
    return $null
}

function Get-BadSourceReason([System.IO.FileInfo]$File) {
    # Returns why $File must not be backed up, or $null when it looks sound.
    if ($File.Length -eq 0) { return 'it is empty (0 bytes)' }
    $ext = $File.Extension.ToLowerInvariant()
    switch ($ext) {
        '.rds' {
            $head = Read-HeadBytes $File.FullName 2
            if ($head.Length -lt 2) { return 'it is too short to hold the gzip header 1F 8B' }
            if ($head[0] -ne 0x1F -or $head[1] -ne 0x8B) { return 'it does not start with the gzip header 1F 8B, so it cannot be read' }
        }
        '.duckdb' {
            $head = Read-HeadBytes $File.FullName 12
            if ($head.Length -lt 12) { return 'it is too short to hold the DuckDB magic "DUCK" at bytes 8-11' }
            if ([System.Text.Encoding]::ASCII.GetString($head, 8, 4) -ne 'DUCK') { return 'it does not carry the DuckDB magic "DUCK" at bytes 8-11, so it cannot be read' }
        }
        '.csv' { return (Get-CsvBadReason $File) }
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
# One line, no double quotes inside: Windows PowerShell 5.1 would mangle them on the
# way out, and a multi-line -e is unreliable with Rscript on this machine.
$RowCountCode = "options(warn = 2); a <- commandArgs(TRUE); x <- if (a[2] == 'csv') utils::read.csv(a[1]) else readRDS(a[1]); cat(NROW(x))"

function Find-Rscript([string]$Override) {
    # Returns a working Rscript path, or $null. R is not always on PATH here, so
    # the R install folders are searched too (as CLAUDE.md "Environment" notes).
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

function Get-LogPairReason([System.IO.FileInfo]$File, [string]$Target, [string]$SportRoot, [string]$TodayName, [string]$Sub, $Rscript) {
    # Judges one prediction log file by readability and row count.
    # Returns [pscustomobject]@{ Refuse = <reason or $null>; Note = <line or $null> }.
    $inToday = Test-Path -LiteralPath $Target -PathType Leaf
    $baseline = $null; $where = $null
    if ($inToday) { $baseline = $Target; $where = "today's folder" }
    elseif (Test-Path -LiteralPath $SportRoot -PathType Container) {
        $earlier = @(Get-ChildItem -LiteralPath $SportRoot -Directory -Force | Where-Object {
            $_.Name -match $DayFolderRegex -and $_.Name -lt $TodayName -and
            (Test-Path -LiteralPath (Join-Path (Join-Path $_.FullName $Sub) $File.Name) -PathType Leaf)
        } | Sort-Object Name -Descending)
        if ($earlier.Count -gt 0) { $baseline = Join-Path (Join-Path $earlier[0].FullName $Sub) $File.Name; $where = $earlier[0].Name }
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
    $repoRoot = Split-Path -Parent $PSScriptRoot
    if (-not $CacheDir) { $CacheDir = Join-Path $repoRoot 'cache' }
    if (-not $LogsDir)  { $LogsDir  = Join-Path $repoRoot 'logs' }
    if (-not $BackupRoot) {
        if ($env:WNBA_BACKUP_ROOT) { $BackupRoot = $env:WNBA_BACKUP_ROOT }
        else { $BackupRoot = Join-Path $env:USERPROFILE 'front-office-backups' }
    }
    if ($Keep -lt 1) { $Keep = 1 }

    $sportRoot = [System.IO.Path]::GetFullPath((Join-Path $BackupRoot 'wnba'))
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
                    Set-Content -LiteralPath $histMarker -Value 'Created by WNBA tools/backup_accumulated_cache.ps1. Retention may delete this folder.' -Encoding ASCII
                }
                $histOk = 0
                $histBad = @()
                foreach ($h in $hist) {
                    $ht = Join-Path $histDest $h.Name
                    # Never copy an empty or unreadable file, or one smaller than
                    # today's copy (WNBA_analytics#385).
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

    # Resolve the named files; a missing one is a [WARN], the rest still copy.
    $wanted = @()
    foreach ($n in $AppendOnlyCache) { $wanted += [pscustomobject]@{ Sub = 'cache'; Path = (Join-Path $CacheDir $n) } }
    foreach ($n in $AppendOnlyLogs)  { $wanted += [pscustomobject]@{ Sub = 'logs';  Path = (Join-Path $LogsDir  $n) } }

    $files = @()
    $refusedLog = @{}
    foreach ($w in $wanted) {
        $item = Get-Item -LiteralPath $w.Path -Force -ErrorAction SilentlyContinue
        if (-not $item -or $item.PSIsContainer) {
            Write-BackupLine "[WARN] backup_accumulated_cache: append-only file not found, not copied: $($w.Path)"
            continue
        }
        if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            Write-BackupLine "[WARN] backup_accumulated_cache: $($w.Path) is a link, not copied."
            continue
        }
        # Leave out empty or unreadable sources (WNBA_analytics#385).
        $why = Get-BadSourceReason $item
        if ($why) {
            Write-BackupLine "[WARN] backup_accumulated_cache: skipped $($w.Sub)/$($item.Name): $why."
            if ($LogPairNames -contains $item.Name) { $refusedLog[$item.Name] = $why }
            continue
        }
        $files += [pscustomobject]@{ Sub = $w.Sub; Item = $item }
    }

    # The prediction log pair: judged by readability and row count, and copied
    # or skipped together (WNBA_analytics#385; see SOURCE CHECKS in the header).
    $logFiles = @($files | Where-Object { $LogPairNames -contains $_.Item.Name })
    $logNotes = @()
    if ($logFiles.Count -gt 0) {
        if ($refusedLog.Count -eq 0) {
            $rscript = Find-Rscript $RscriptPath
            foreach ($f in $logFiles) {
                $target = Join-Path (Join-Path $dest $f.Sub) $f.Item.Name
                $verdict = Get-LogPairReason $f.Item $target $sportRoot $todayName $f.Sub $rscript
                if ($verdict.Refuse) {
                    Write-BackupLine "[WARN] backup_accumulated_cache: skipped $($f.Sub)/$($f.Item.Name): $($verdict.Refuse)."
                    $refusedLog[$f.Item.Name] = $verdict.Refuse
                }
                elseif ($verdict.Note) { $logNotes += $verdict.Note }
            }
        }
        if ($refusedLog.Count -gt 0) {
            $refusedNames = @($refusedLog.Keys | Sort-Object)
            foreach ($f in $logFiles) {
                if ($refusedLog.ContainsKey($f.Item.Name)) { continue }
                Write-BackupLine ("[WARN] backup_accumulated_cache: skipped {0}/{1}: the prediction log is backed up as a pair and {2} was refused; kept the existing copies." -f $f.Sub, $f.Item.Name, ($refusedNames -join ', '))
            }
            $files = @($files | Where-Object { $LogPairNames -notcontains $_.Item.Name })
        }
        else {
            foreach ($n in $logNotes) { Write-BackupLine $n }
        }
    }
    if ($files.Count -eq 0) {
        Write-BackupLine "[WARN] backup_accumulated_cache: no append-only file to copy from $CacheDir or $LogsDir (missing or refused, see above). Nothing copied."
        exit 0
    }

    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    $marker = Join-Path $dest $MarkerName
    if (-not (Test-Path -LiteralPath $marker)) {
        Set-Content -LiteralPath $marker -Value 'Created by WNBA tools/backup_accumulated_cache.ps1. Retention may delete this folder.' -Encoding ASCII
    }

    $copied = 0
    $bad = @()
    foreach ($f in $files) {
        $subDir = Join-Path $dest $f.Sub
        New-Item -ItemType Directory -Force -Path $subDir | Out-Null
        $target = Join-Path $subDir $f.Item.Name
        # Never replace a good backup with a smaller one (WNBA_analytics#385). The
        # prediction log pair was already judged by row count above.
        $why = $null
        if ($LogPairNames -notcontains $f.Item.Name) { $why = Get-ShrinkReason $f.Item $target }
        if ($why) {
            Write-BackupLine "[WARN] backup_accumulated_cache: skipped $($f.Sub)/$($f.Item.Name): $why."
            continue
        }
        try {
            Copy-Item -LiteralPath $f.Item.FullName -Destination $target -Force -ErrorAction Stop
            $h1 = (Get-FileHash -LiteralPath $f.Item.FullName -Algorithm SHA256).Hash
            $h2 = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
            if ($h1 -ne $h2) { $bad += "$($f.Sub)/$($f.Item.Name) (hash mismatch)" } else { $copied++ }
        } catch {
            $bad += "$($f.Sub)/$($f.Item.Name) ($($_.Exception.Message.TrimEnd('.')))"
        }
    }

    # Retention: only YYYY-MM-DD folders under our own wnba\ root that carry our marker.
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
        Write-BackupLine "[WARN] backup_accumulated_cache: not backed up: $($bad -join '; ')"
    }
    Write-BackupLine ("[BACKUP] {0} append-only files copied to {1} (daily folders kept: {2}, pruned: {3})" -f $copied, $dest, ([Math]::Min($ours.Count, $Keep)), $pruned)
    exit 0
}
catch {
    Write-BackupLine "[WARN] backup_accumulated_cache: backup failed: $($_.Exception.Message.TrimEnd('.')). The run continues."
    exit 0
}
