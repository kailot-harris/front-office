<#
.SYNOPSIS
    Tests tools/backup_accumulated_cache.ps1's source checks (NFL_analytics#416).

.DESCRIPTION
    Replays the failure seen in the NBA repo on 2026-12-11: a good
    prediction_accuracy_log.rds sits in today's backup folder, then the cache
    copy becomes (a) 0 bytes, (b) not gzip, (c) readable but with fewer rows,
    and (d) the NFL-only case: as many rows but fewer LOGGED_PREGAME rows (a
    log refilled with backtest rows). Each run must keep the backup copy
    unchanged, print a [WARN] line and exit 0. Also covers:
      - the earlier-day comparison for the prediction log and
        accuracy_history.rds (only marker folders count);
      - a log smaller in bytes but not in rows is copied;
      - no Rscript: the log is copied into today's folder and the earlier
        day's copy is untouched; with a copy in today's folder the byte rule
        decides;
      - an .rds whose gzip stream is not R's (no "X\n" header), one whose
        gzip stream is broken, and a valid gzip stream that starts "X\n" and
        then holds garbage (only R reading it back can refuse that one);
      - source and backup paths that contain a space (as the real cache path
        does), so Rscript gets quoted path arguments;
      - logs.duckdb without the DUCK header, and a smaller logs.duckdb;
      - logs.duckdb.wal: 0 bytes is skipped, a smaller WAL is still copied;
      - data/history: 0-byte, empty header, a header that differs from
        today's copy, a smaller file, and a good file;
      - a normal run copies the same four files as before, and R's temp files
        (".<name>.<random>.tmp") are never picked up.
    Real .rds files are written with Rscript, so R must be installed.

    Everything lives in a temp folder outside any git checkout; nothing real
    is read or written.

    powershell -NoProfile -ExecutionPolicy Bypass -File tools\test_backup_accumulated_cache.ps1
#>
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:failures = 0
$script:passes = 0
function Assert-That {
    param([string] $Label, [bool] $Condition)
    if ($Condition) { Write-Host "[PASS] $Label"; $script:passes++ }
    else { Write-Host "[FAIL] $Label"; $script:failures++ }
}

$backupScript = Join-Path $PSScriptRoot 'backup_accumulated_cache.ps1'
$hostExe = (Get-Process -Id $PID).Path

function New-Bytes([byte[]]$Head, [int]$Total) {
    $b = New-Object byte[] $Total
    for ($i = 0; $i -lt $Total; $i++) { $b[$i] = [byte](65 + ($i % 26)) }
    for ($i = 0; $i -lt $Head.Length -and $i -lt $Total; $i++) { $b[$i] = $Head[$i] }
    return ,$b
}
$GZ = [byte[]](0x1F, 0x8B, 0x08, 0x00)
function Set-Bytes([string]$Path, [byte[]]$Bytes) { [System.IO.File]::WriteAllBytes($Path, $Bytes) }
function Get-Hash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
# A file that looks like a DuckDB database: "DUCK" at bytes 8-11.
function New-Duck([string]$Path, [int]$Total) {
    $b = New-Bytes ([byte[]]@()) $Total
    $d = [System.Text.Encoding]::ASCII.GetBytes('DUCK')
    for ($i = 0; $i -lt 4; $i++) { $b[8 + $i] = $d[$i] }
    Set-Bytes $Path $b
}
# A gzip file whose content is not an R serialization (first bytes "AB").
function New-ForeignGzip([string]$Path) {
    $fs = [System.IO.File]::Create($Path)
    try {
        $gz = New-Object System.IO.Compression.GZipStream($fs, [System.IO.Compression.CompressionMode]::Compress)
        try { $p = [System.Text.Encoding]::ASCII.GetBytes('AB not an R file'); $gz.Write($p, 0, $p.Length) } finally { $gz.Dispose() }
    } finally { $fs.Dispose() }
}
# A valid gzip stream whose content starts with R's "X\n" header and then holds
# garbage: it passes the header checks, so only R reading it can refuse it.
function New-RHeaderGarbageGzip([string]$Path) {
    $fs = [System.IO.File]::Create($Path)
    try {
        $gz = New-Object System.IO.Compression.GZipStream($fs, [System.IO.Compression.CompressionMode]::Compress)
        try {
            $p = [System.Text.Encoding]::ASCII.GetBytes("X`n" + ('this is not an R serialization ' * 200))
            $gz.Write($p, 0, $p.Length)
        } finally { $gz.Dispose() }
    } finally { $fs.Dispose() }
}

function Invoke-Backup([string]$Cache, [string]$Logs, [string]$Root, [string]$History, [string]$Rscript) {
    if ($Rscript) {
        $out = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $backupScript -CacheDir $Cache -LogsDir $Logs -BackupRoot $Root -HistoryDir $History -RscriptPath $Rscript
    } else {
        $out = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $backupScript -CacheDir $Cache -LogsDir $Logs -BackupRoot $Root -HistoryDir $History
    }
    return [pscustomobject]@{ Lines = @($out | ForEach-Object { "$_" }); Code = $LASTEXITCODE }
}
function Test-Warned($Run, [string]$Name, [string]$Pattern) {
    return [bool](@($Run.Lines | Where-Object { $_ -like '`[WARN`]*' -and $_ -like "*$Name*" -and $_ -match $Pattern }).Count -gt 0)
}
function Get-CopiedCount($Run, [string]$Kind) {
    $line = @($Run.Lines | Where-Object { $_ -match "^\[BACKUP\] (\d+) $Kind" })
    if ($line.Count -eq 0) { return -1 }
    return [int]([regex]::Match($line[0], "^\[BACKUP\] (\d+)").Groups[1].Value)
}

$rscriptExe = (Get-Command Rscript -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1)
if ($rscriptExe) { $rscriptExe = $rscriptExe.Source }
else { $rscriptExe = @(Get-ChildItem -Path 'C:\Program Files\R\R-*\bin\x64\Rscript.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | ForEach-Object { $_.FullName }) | Select-Object -First 1 }
if (-not $rscriptExe) { Write-Host '[FAIL] Rscript not found; these tests write real .rds files with R'; exit 1 }

$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ("nfl-backup-test-" + [guid]::NewGuid().ToString('N'))
$script:makeRds = Join-Path $scratch 'make_rds.R'
# New-Rds <path> <rows> [-Pregame n] [-Wide]: a prediction-log-like data frame
# (the first n rows LOGGED_PREGAME, the rest BACKTEST_PREWEEK). -Wide adds a
# long text column, so a wide file has more bytes than a narrow one with as
# many (or more) rows.
function New-Rds([string]$Path, [int]$Rows, [int]$Pregame = 0, [switch]$Wide) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) | Out-Null
    $w = if ($Wide) { '1' } else { '0' }
    & $rscriptExe --vanilla $script:makeRds $Path $Rows $Pregame $w
    if ($LASTEXITCODE -ne 0) { throw "could not write a test .rds at $Path" }
}

try {
    New-Item -ItemType Directory -Force -Path $scratch | Out-Null
    Set-Content -LiteralPath $script:makeRds -Encoding ASCII -Value @(
        'a <- commandArgs(TRUE); n <- as.integer(a[2]); k <- as.integer(a[3])',
        "df <- data.frame(game_id = sprintf('g%03d', seq_len(n)), log_source = ifelse(seq_len(n) <= k, 'LOGGED_PREGAME', 'BACKTEST_PREWEEK'), p = round(seq_len(n) / (n + 1), 3), stringsAsFactors = FALSE)",
        "if (a[4] == '1') df`$note <- vapply(seq_len(n), function(i) paste(rep(letters[(i %% 26) + 1], 400), collapse = ''), '')",
        'saveRDS(df, a[1])'
    )
    $today = Get-Date -Format 'yyyy-MM-dd'
    $marker = '.created-by-backup_accumulated_cache'
    function New-DayFolder([string]$Root, [string]$Name) {
        $p = Join-Path (Join-Path $Root 'nfl') $Name
        New-Item -ItemType Directory -Force -Path $p | Out-Null
        Set-Content -LiteralPath (Join-Path $p $marker) -Value 'test' -Encoding ASCII
        return $p
    }
    $log = 'prediction_accuracy_log.rds'
    $acc = 'accuracy_history.rds'
    $hist = Join-Path $scratch 'history-empty'
    New-Item -ItemType Directory -Force -Path $hist | Out-Null

    # ---- (a)-(e) prediction log against a good copy in today's folder ----------
    $cache = Join-Path $scratch 'cache'
    $logs  = Join-Path $scratch 'logs'
    $root  = Join-Path $scratch 'bk'
    New-Item -ItemType Directory -Force -Path $cache, $logs | Out-Null
    $day = New-DayFolder $root $today
    $bkLog = Join-Path $day $log
    $srcLog = Join-Path $cache $log
    New-Rds $bkLog 10 -Pregame 4
    $goodHash = Get-Hash $bkLog

    # (a) 0-byte source.
    Set-Bytes $srcLog ([byte[]]@())
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(a) 0-byte source: exit code 0' ($r.Code -eq 0)
    Assert-That '(a) 0-byte source: backup copy unchanged' ((Get-Hash $bkLog) -eq $goodHash)
    Assert-That '(a) 0-byte source: [WARN] names the file and says empty' (Test-Warned $r $log 'empty')
    Assert-That '(a) skipped file not counted: the run says nothing was copied' ([bool](@($r.Lines | Where-Object { $_ -match 'Nothing copied' }).Count -gt 0))

    # (b) non-gzip source (larger than the backup, so only the header check can stop it).
    Set-Bytes $srcLog (New-Bytes ([byte[]](0x58, 0x0A)) 5000)
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(b) non-gzip source: exit code 0' ($r.Code -eq 0)
    Assert-That '(b) non-gzip source: backup copy unchanged' ((Get-Hash $bkLog) -eq $goodHash)
    Assert-That '(b) non-gzip source: [WARN] names the file and the gzip header' (Test-Warned $r $log 'gzip')

    # (b2) gzip, but not an R serialization.
    New-ForeignGzip $srcLog
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(b2) gzip without the R header: backup copy unchanged, exit 0' (((Get-Hash $bkLog) -eq $goodHash) -and $r.Code -eq 0)
    Assert-That '(b2) gzip without the R header: [WARN] says so' (Test-Warned $r $log 'serialization header')

    # (b3) the gzip magic bytes, then filler that is not a deflate stream: the
    # header check refuses it before R is called.
    Set-Bytes $srcLog (New-Bytes $GZ 5000)
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(b3) broken gzip stream: backup copy unchanged, exit 0' (((Get-Hash $bkLog) -eq $goodHash) -and $r.Code -eq 0)
    Assert-That '(b3) broken gzip stream: one [WARN] for the log' (@($r.Lines | Where-Object { $_ -like '`[WARN`]*prediction_accuracy_log*' }).Count -eq 1)
    Assert-That '(b3) broken gzip stream: refused by the gzip check, not by R' ((Test-Warned $r $log 'gzip stream cannot be read|serialization header') -and -not (Test-Warned $r $log 'R cannot read it back'))

    # (b4) a valid gzip stream that starts with R's X\n header, then garbage: it
    # passes the header checks and only R reading it can refuse it.
    New-RHeaderGarbageGzip $srcLog
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(b4) R header then garbage: backup copy unchanged, exit 0' (((Get-Hash $bkLog) -eq $goodHash) -and $r.Code -eq 0)
    Assert-That '(b4) R header then garbage: refused because R cannot read it back' (Test-Warned $r $log 'skipped .*R cannot read it back \(.+\)')
    Assert-That '(b4) R header then garbage: not refused by a header check' (-not (Test-Warned $r $log 'gzip header|gzip stream cannot be read|serialization header'))
    Assert-That '(b4) R header then garbage: one [WARN] for the log' (@($r.Lines | Where-Object { $_ -like '`[WARN`]*prediction_accuracy_log*' }).Count -eq 1)

    # (c) readable source with fewer rows than today's copy.
    New-Rds $srcLog 5 -Pregame 4
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(c) fewer rows: exit code 0' ($r.Code -eq 0)
    Assert-That '(c) fewer rows: backup copy unchanged' ((Get-Hash $bkLog) -eq $goodHash)
    Assert-That '(c) fewer rows: [WARN] names the file and says fewer rows' (Test-Warned $r $log 'fewer rows')

    # (d) as many rows (more, even) but fewer LOGGED_PREGAME rows: a refilled log.
    New-Rds $srcLog 12 -Pregame 0 -Wide
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(d) fewer LOGGED_PREGAME rows: exit code 0' ($r.Code -eq 0)
    Assert-That '(d) fewer LOGGED_PREGAME rows: backup copy unchanged' ((Get-Hash $bkLog) -eq $goodHash)
    Assert-That '(d) fewer LOGGED_PREGAME rows: [WARN] says so' (Test-Warned $r $log 'LOGGED_PREGAME')

    # (e) good source with more rows and as many LOGGED_PREGAME rows replaces it.
    New-Rds $srcLog 12 -Pregame 5
    $r = Invoke-Backup $cache $logs $root $hist
    Assert-That '(e) good source: exit code 0' ($r.Code -eq 0)
    Assert-That '(e) good source: backup copy refreshed' ((Get-Hash $bkLog) -eq (Get-Hash $srcLog))
    Assert-That '(e) good source: no [WARN] for it' (-not (Test-Warned $r $log '.'))
    Assert-That '(e) good source: 1 file copied' ((Get-CopiedCount $r 'append-only') -eq 1)

    # (f) fewer bytes but as many rows -> copied (bytes do not decide for the log).
    $k = Join-Path $scratch 'bkf'
    $kDay = New-DayFolder $k $today
    New-Rds (Join-Path $kDay $log) 10 -Pregame 4 -Wide
    New-Rds $srcLog 10 -Pregame 4
    Assert-That '(f) setup: the source is smaller in bytes than today''s copy' ((Get-Item $srcLog).Length -lt (Get-Item (Join-Path $kDay $log)).Length)
    $r = Invoke-Backup $cache $logs $k $hist
    Assert-That '(f) smaller but as many rows: copied' ((Get-Hash (Join-Path $kDay $log)) -eq (Get-Hash $srcLog))
    Assert-That '(f) smaller but as many rows: no [WARN] for the log, exit 0' ((-not (Test-Warned $r $log '.')) -and $r.Code -eq 0)

    # (g) source and backup paths with a space (the real cache path has one), so
    # Rscript gets quoted path arguments for both the source and today's copy.
    $sp = Join-Path $scratch 'with space'
    $spCache = Join-Path $sp 'NFL Analytics\cache'
    $spLogs  = Join-Path $sp 'NFL Analytics\logs'
    $spRoot  = Join-Path $sp 'front office backups'
    New-Item -ItemType Directory -Force -Path $spCache, $spLogs | Out-Null
    $spDay = New-DayFolder $spRoot $today
    $spBk = Join-Path $spDay $log
    $spSrc = Join-Path $spCache $log
    New-Rds $spBk 10 -Pregame 4
    $spHash = Get-Hash $spBk
    New-Rds $spSrc 6 -Pregame 4 -Wide
    Assert-That '(g) setup: both paths hold a space' (($spSrc -like '* *') -and ($spBk -like '* *'))
    $r = Invoke-Backup $spCache $spLogs $spRoot $hist
    Assert-That '(g) space in paths, fewer rows: refused with both row counts read by R' (Test-Warned $r $log "skipped .*fewer rows than the copy in the today's folder backup \(6 < 10 rows\)")
    Assert-That '(g) space in paths, fewer rows: backup copy unchanged, exit 0' (((Get-Hash $spBk) -eq $spHash) -and $r.Code -eq 0)
    Assert-That '(g) space in paths: no row-count or read failure reported' (-not (Test-Warned $r $log 'could not be determined|cannot read'))
    New-Rds $spSrc 11 -Pregame 3
    $r = Invoke-Backup $spCache $spLogs $spRoot $hist
    Assert-That '(g) space in paths, fewer LOGGED_PREGAME rows: refused with both counts read by R' (Test-Warned $r $log 'skipped .*fewer LOGGED_PREGAME rows than the copy in the today''s folder backup \(3 < 4\)')
    New-Rds $spSrc 11 -Pregame 4
    $r = Invoke-Backup $spCache $spLogs $spRoot $hist
    Assert-That '(g) space in paths, more rows: copied with no [WARN] for the log, exit 0' (((Get-Hash $spBk) -eq (Get-Hash $spSrc)) -and (-not (Test-Warned $r $log '.')) -and $r.Code -eq 0)

    # ---- earlier-day comparison (today has no copy yet) -------------------------
    $root2 = Join-Path $scratch 'bk2'
    $prevName = (Get-Date).AddDays(-3).ToString('yyyy-MM-dd')
    $olderName = (Get-Date).AddDays(-5).ToString('yyyy-MM-dd')
    $noMarkName = (Get-Date).AddDays(-1).ToString('yyyy-MM-dd')
    $prev = New-DayFolder $root2 $prevName
    $older = New-DayFolder $root2 $olderName
    # A newer folder without the marker is not one of ours and is ignored.
    $noMark = Join-Path (Join-Path $root2 'nfl') $noMarkName
    New-Item -ItemType Directory -Force -Path $noMark | Out-Null
    New-Rds (Join-Path $noMark $log) 2 -Pregame 0
    New-Rds (Join-Path $prev $log) 10 -Pregame 4
    New-Rds (Join-Path $older $log) 30 -Pregame 4
    $prevHash = Get-Hash (Join-Path $prev $log)
    New-Rds $srcLog 8 -Pregame 4
    $r = Invoke-Backup $cache $logs $root2 $hist
    $day2Log = Join-Path (Join-Path (Join-Path $root2 'nfl') $today) $log
    Assert-That 'earlier day: exit code 0' ($r.Code -eq 0)
    Assert-That 'earlier day: fewer rows than the newest earlier backup is not copied' (-not (Test-Path -LiteralPath $day2Log))
    Assert-That 'earlier day: [WARN] names the file and the earlier day' (Test-Warned $r $log $prevName)
    Assert-That 'earlier day: a folder without the marker is not used as the baseline' (-not (Test-Warned $r $log $noMarkName))
    New-Rds $srcLog 12 -Pregame 3
    $r = Invoke-Backup $cache $logs $root2 $hist
    Assert-That 'earlier day: fewer LOGGED_PREGAME rows than the earlier backup is not copied' ((-not (Test-Path -LiteralPath $day2Log)) -and (Test-Warned $r $log 'LOGGED_PREGAME'))
    New-Rds $srcLog 12 -Pregame 4
    $r = Invoke-Backup $cache $logs $root2 $hist
    Assert-That 'earlier day: at least as many rows and LOGGED_PREGAME rows is copied' ((Test-Path -LiteralPath $day2Log) -and ((Get-Hash $day2Log) -eq (Get-Hash $srcLog)))
    Assert-That 'earlier day: compares with the newest earlier day, not an older one' (-not (Test-Warned $r $log 'fewer rows'))
    Assert-That 'earlier day: the earlier copy is byte-identical' ((Get-Hash (Join-Path $prev $log)) -eq $prevHash)

    # accuracy_history.rds: rows against the earlier day, no LOGGED_PREGAME rule.
    $root2b = Join-Path $scratch 'bk2b'
    $prevB = New-DayFolder $root2b $prevName
    New-Rds (Join-Path $prevB $acc) 6
    New-Rds (Join-Path $cache $acc) 5
    $r = Invoke-Backup $cache $logs $root2b $hist
    $day2Acc = Join-Path (Join-Path (Join-Path $root2b 'nfl') $today) $acc
    Assert-That 'accuracy history: fewer rows than the earlier day is not copied' ((-not (Test-Path -LiteralPath $day2Acc)) -and (Test-Warned $r $acc 'fewer rows') -and $r.Code -eq 0)
    New-Rds (Join-Path $cache $acc) 7
    $r = Invoke-Backup $cache $logs $root2b $hist
    Assert-That 'accuracy history: more rows is copied' ((Test-Path -LiteralPath $day2Acc) -and ((Get-Hash $day2Acc) -eq (Get-Hash (Join-Path $cache $acc))))
    Set-Bytes (Join-Path $cache $acc) ([byte[]]@())
    $accHash = Get-Hash $day2Acc
    $r = Invoke-Backup $cache $logs $root2b $hist
    Assert-That 'accuracy history: a 0-byte source keeps today''s copy' (((Get-Hash $day2Acc) -eq $accHash) -and (Test-Warned $r $acc 'empty'))
    Remove-Item -LiteralPath (Join-Path $cache $acc) -Force

    # ---- no Rscript ---------------------------------------------------------------
    $noR = Join-Path $scratch 'no-such-R\Rscript.exe'
    $root3 = Join-Path $scratch 'bk3'
    $prev3 = New-DayFolder $root3 $prevName
    New-Rds (Join-Path $prev3 $log) 10 -Pregame 4 -Wide
    $prev3Hash = Get-Hash (Join-Path $prev3 $log)
    New-Rds $srcLog 9 -Pregame 4
    $r = Invoke-Backup $cache $logs $root3 $hist $noR
    $day3Log = Join-Path (Join-Path (Join-Path $root3 'nfl') $today) $log
    Assert-That 'no Rscript: exit code 0' ($r.Code -eq 0)
    Assert-That 'no Rscript: the log is copied into today''s folder' ((Test-Path -LiteralPath $day3Log) -and ((Get-Hash $day3Log) -eq (Get-Hash $srcLog)))
    Assert-That 'no Rscript: a [WARN] says the row count could not be determined' (Test-Warned $r $log 'could not be determined')
    Assert-That 'no Rscript: the earlier day''s copy is byte-identical' ((Get-Hash (Join-Path $prev3 $log)) -eq $prev3Hash)
    $today3Hash = Get-Hash $day3Log
    New-Rds $srcLog 3 -Pregame 0
    $r = Invoke-Backup $cache $logs $root3 $hist $noR
    Assert-That 'no Rscript, today has a copy: a smaller source keeps today''s copy' (((Get-Hash $day3Log) -eq $today3Hash) -and (Test-Warned $r $log 'smaller') -and $r.Code -eq 0)

    # ---- logs.duckdb and its WAL --------------------------------------------------
    $root4 = Join-Path $scratch 'bk4'
    $cache4 = Join-Path $scratch 'cache4'
    New-Item -ItemType Directory -Force -Path $cache4 | Out-Null
    $db = Join-Path $logs 'logs.duckdb'
    $wal = Join-Path $logs 'logs.duckdb.wal'
    New-Duck $db 4096
    Set-Bytes $wal (New-Bytes ([byte[]]@()) 900)
    $r = Invoke-Backup $cache4 $logs $root4 $hist
    $d4 = Join-Path (Join-Path $root4 'nfl') $today
    Assert-That 'duckdb: a good database and WAL are copied' ((Test-Path -LiteralPath (Join-Path $d4 'logs.duckdb')) -and (Test-Path -LiteralPath (Join-Path $d4 'logs.duckdb.wal')) -and $r.Code -eq 0)
    $dbHash = Get-Hash (Join-Path $d4 'logs.duckdb')
    Set-Bytes $db (New-Bytes ([byte[]]@()) 8192)
    $r = Invoke-Backup $cache4 $logs $root4 $hist
    Assert-That 'duckdb: no DUCK header -> skipped, today''s copy kept' (((Get-Hash (Join-Path $d4 'logs.duckdb')) -eq $dbHash) -and (Test-Warned $r 'logs.duckdb' 'DuckDB header'))
    New-Duck $db 2048
    $r = Invoke-Backup $cache4 $logs $root4 $hist
    Assert-That 'duckdb: a smaller database keeps today''s copy' (((Get-Hash (Join-Path $d4 'logs.duckdb')) -eq $dbHash) -and (Test-Warned $r 'logs.duckdb' 'smaller'))
    New-Duck $db 4096
    Set-Bytes $wal (New-Bytes ([byte[]]@()) 100)
    $r = Invoke-Backup $cache4 $logs $root4 $hist
    Assert-That 'WAL: a smaller WAL is still copied (it shrinks at every checkpoint)' (((Get-Hash (Join-Path $d4 'logs.duckdb.wal')) -eq (Get-Hash $wal)) -and -not (Test-Warned $r 'logs.duckdb.wal' '.'))
    $walHash = Get-Hash (Join-Path $d4 'logs.duckdb.wal')
    Set-Bytes $wal ([byte[]]@())
    $r = Invoke-Backup $cache4 $logs $root4 $hist
    Assert-That 'WAL: a 0-byte WAL is skipped with a [WARN], exit 0' (((Get-Hash (Join-Path $d4 'logs.duckdb.wal')) -eq $walHash) -and (Test-Warned $r 'logs.duckdb.wal' 'empty') -and $r.Code -eq 0)
    Remove-Item -LiteralPath $wal -Force

    # ---- data/history -------------------------------------------------------------
    $root5 = Join-Path $scratch 'bk5'
    $hist5 = Join-Path $scratch 'history5'
    New-Item -ItemType Directory -Force -Path $hist5 | Out-Null
    Set-Content -LiteralPath (Join-Path $hist5 'good_history.csv') -Value "date,value`r`n2026-12-01,1`r`n2026-12-02,2" -Encoding ASCII
    Set-Bytes (Join-Path $hist5 'empty_history.csv') ([byte[]]@())
    Set-Content -LiteralPath (Join-Path $hist5 'blank_header.csv') -Value "`r`n2026-12-01,1" -Encoding ASCII
    $r = Invoke-Backup $cache4 $logs $root5 $hist5
    $hDay = Join-Path (Join-Path (Join-Path $root5 'nfl') $today) 'history'
    Assert-That 'history: exit code 0' ($r.Code -eq 0)
    Assert-That 'history: good file copied' (Test-Path -LiteralPath (Join-Path $hDay 'good_history.csv'))
    Assert-That 'history: 0-byte file not copied, [WARN] says empty' ((-not (Test-Path -LiteralPath (Join-Path $hDay 'empty_history.csv'))) -and (Test-Warned $r 'empty_history.csv' 'empty'))
    Assert-That 'history: empty header not copied, [WARN] says header' ((-not (Test-Path -LiteralPath (Join-Path $hDay 'blank_header.csv'))) -and (Test-Warned $r 'blank_header.csv' 'header'))
    Assert-That 'history: count excludes the skipped files' ((Get-CopiedCount $r 'data/history') -eq 1)
    $hGoodHash = Get-Hash (Join-Path $hDay 'good_history.csv')
    Set-Content -LiteralPath (Join-Path $hist5 'good_history.csv') -Value "date" -Encoding ASCII
    $r = Invoke-Backup $cache4 $logs $root5 $hist5
    Assert-That 'history: smaller source keeps the existing copy' ((Get-Hash (Join-Path $hDay 'good_history.csv')) -eq $hGoodHash)
    Assert-That 'history: [WARN] for the smaller or changed file' (Test-Warned $r 'good_history.csv' 'smaller|first line')
    Set-Content -LiteralPath (Join-Path $hist5 'good_history.csv') -Value "day,value,extra`r`n2026-12-01,1,0`r`n2026-12-02,2,0`r`n2026-12-03,3,0" -Encoding ASCII
    $r = Invoke-Backup $cache4 $logs $root5 $hist5
    Assert-That 'history: a different header keeps the existing copy' (((Get-Hash (Join-Path $hDay 'good_history.csv')) -eq $hGoodHash) -and (Test-Warned $r 'good_history.csv' 'first line'))
    Set-Content -LiteralPath (Join-Path $hist5 'good_history.csv') -Value "date,value`r`n2026-12-01,1`r`n2026-12-02,2`r`n2026-12-03,3" -Encoding ASCII
    $r = Invoke-Backup $cache4 $logs $root5 $hist5
    Assert-That 'history: a grown file with the same header replaces today''s copy' (((Get-Hash (Join-Path $hDay 'good_history.csv')) -eq (Get-Hash (Join-Path $hist5 'good_history.csv'))) -and $r.Code -eq 0)

    # ---- a normal run copies the same files as before -----------------------------
    $root6 = Join-Path $scratch 'bk6'
    $cache6 = Join-Path $scratch 'cache6'
    $logs6 = Join-Path $scratch 'logs6'
    New-Item -ItemType Directory -Force -Path $cache6, $logs6 | Out-Null
    New-Rds (Join-Path $cache6 $log) 20 -Pregame 6
    New-Rds (Join-Path $cache6 $acc) 4
    New-Duck (Join-Path $logs6 'logs.duckdb') 4096
    Set-Bytes (Join-Path $logs6 'logs.duckdb.wal') (New-Bytes ([byte[]]@()) 300)
    Set-Bytes (Join-Path $cache6 '.prediction_accuracy_log.rds.1a2b3c.tmp') (New-Bytes $GZ 50)
    $r = Invoke-Backup $cache6 $logs6 $root6 $hist
    $d6 = Join-Path (Join-Path $root6 'nfl') $today
    Assert-That 'normal run: exit code 0, no [WARN]' (($r.Code -eq 0) -and (@($r.Lines | Where-Object { $_ -like '`[WARN`]*' }).Count -eq 0))
    Assert-That 'normal run: 4 append-only files copied' ((Get-CopiedCount $r 'append-only') -eq 4)
    Assert-That 'normal run: each copy matches its source' (
        ((Get-Hash (Join-Path $d6 $log)) -eq (Get-Hash (Join-Path $cache6 $log))) -and
        ((Get-Hash (Join-Path $d6 $acc)) -eq (Get-Hash (Join-Path $cache6 $acc))) -and
        ((Get-Hash (Join-Path $d6 'logs.duckdb')) -eq (Get-Hash (Join-Path $logs6 'logs.duckdb'))) -and
        ((Get-Hash (Join-Path $d6 'logs.duckdb.wal')) -eq (Get-Hash (Join-Path $logs6 'logs.duckdb.wal'))))
    Assert-That 'normal run: temp files from R/atomic_write.R are not backed up' (-not (Test-Path -LiteralPath (Join-Path $d6 '.prediction_accuracy_log.rds.1a2b3c.tmp')))
    $r = Invoke-Backup $cache6 $logs6 $root6 $hist
    Assert-That 'normal run repeated the same day: copies again, no [WARN]' (((Get-CopiedCount $r 'append-only') -eq 4) -and (@($r.Lines | Where-Object { $_ -like '`[WARN`]*' }).Count -eq 0))
}
finally {
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}

Write-Host ("{0} passed, {1} failed" -f $script:passes, $script:failures)
if ($script:failures -gt 0) { exit 1 }
exit 0
