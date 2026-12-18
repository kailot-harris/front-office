<#
.SYNOPSIS
  Copy the MLB pipeline's append-only files to a dated folder OUTSIDE any git
  checkout (MLB-Analytics issue #103; ported from NBA_analytics #164/#182).

.DESCRIPTION
  cache/ and logs/ are gitignored and live inside the checkout, so nothing backs
  them up. On 2026-11-16 a `git worktree remove` that followed a cache/ junction
  emptied a sibling sport's primary cache/ (NBA_analytics #163). This script, run
  by the scheduled entry points after each run, copies only the files a run
  builds up and cannot refetch into:

      <BackupRoot>\mlb\YYYY-MM-DD\<same relative path as in the checkout>

  - <BackupRoot> is -BackupRoot, else $env:MLB_BACKUP_ROOT, else
    $env:USERPROFILE\front-office-backups.
  - Files are COPIED, never moved out of the checkout and never linked. Each
    copy goes to <target>.partial in the day folder first, is checked against
    its source by SHA-256 and by the SOURCE CHECKS below, and only then is
    moved over <target>.
  - A second run on the same day refreshes that day's folder, but never with
    a worse file (MLB-Analytics#292, see SOURCE CHECKS below).
  - Retention: keeps the $Keep newest daily folders. It deletes only folders
    under its own <BackupRoot>\mlb\ whose name is exactly YYYY-MM-DD AND that
    hold the marker file this script writes, and never one with a link inside.
  - Refuses (logs [WARN], copies nothing) when the destination is inside a git
    checkout or worktree.
  - Prints one [BACKUP] line with the path and file count. Any failure, a
    named file that is missing, or a file refused by the checks prints [WARN]
    and the script still exits 0, so the scheduled run always finishes.

  APPEND-ONLY FILES (sorted for #103; everything else is rebuilt from fetched
  data and is skipped):
    logs\logs.duckdb
        logging_utils.R INSERTs one row per log call into the existing `logs`
        table (CREATE TABLE IF NOT EXISTS). Every earlier run's rows exist
        only here.
    logs\logs_pending_*.tsv
        logging_utils.R appends log rows here when the DuckDB store cannot be
        opened; nothing drains them back, so they exist only here.
  Checked and skipped (rebuilt on every write, no earlier copy is read):
    cache\ratings\mlb_elo_history.rds, cache\ratings\pitcher_rgs_tracker.rds
        mlb_elo_engine.R rewrites both from a full walk-forward replay of the
        season schedule (simulate_elo_walkforward); the old files are only
        read on the cache-hit path, never merged.
    cache\accuracy_governance.rds
        accuracy_governance.R recomputes it from mlb_elo_history.rds and
        overwrites it.
    cache\offseason_wire_items.json, cache\ingestion_manifest.json,
    cache\raw_ingest_archive\YYYYMMDD\, cache\league_state_staged.json
        Re-fetched or recomputed per run by tools/offseason/ingest_sources.R and
        reconcile_state.R; league_state_baseline.json is tracked in git.

  ALSO COPIED: data/history/*.csv, to <day>\history\ (after NBA_analytics#472).
  They are tracked in git, but a day's rows reach git only in the publish
  commit, so a blocked publish leaves them uncommitted until the next guard
  stashes them. Copied before the cache checks, so they are saved even when
  no cache file is found.

  SOURCE CHECKS (MLB-Analytics#292, after NBA_analytics#514). On 2026-12-11 a
  full disk on the NBA laptop left a 0-byte log, and that repo's backup copied
  it over the day's good copy. Here, for every file:
    1. A 0-byte source is skipped when the files are picked.
    2. logs.duckdb is skipped while another process holds it open (it cannot
       be opened with FileShare None) and while logs.duckdb.wal exists (rows
       not yet folded into the main file; the next normal run folds them in).
    3. The copy (<target>.partial, never the live file) must read back:
         .duckdb  bytes 8-11 are "DUCK", and Rscript opens it read-only with
                  DBI/duckdb and counts the `logs` rows. If Rscript or the
                  duckdb package cannot run, a [WARN] says so and only the
                  header and size checks apply.
         .tsv     ends with a newline, no NUL bytes, and every line has exactly
                  5 tab-separated fields (logging_utils.R's spill layout).
         .csv     ends with a newline, no NUL bytes, the first line is the
                  expected header ("date,team,metric,value" for
                  ratings_history.csv), Import-Csv parses it, and every row has
                  a YYYY-MM-DD date (and, for ratings_history.csv, a number).
    4. It may not have fewer rows than its baseline: the copy already in
       today's folder, else the copy in the newest earlier day folder that has
       one (so the first run of a day cannot start the day from a broken file).
         .duckdb  `logs` row count (never bytes: a checkpoint changes the size);
         .tsv     line count;
         .csv     ratings_history.csv: rows dated on or after the new file's
                  newest date minus 400 days (LD_HISTORY_KEEP_DAYS in
                  tools/export_landing_digest.R, the cutoff its pruning uses);
                  any other csv: plain row count.
       A baseline that cannot itself be read is not a reason to keep it: the
       source is copied with a [WARN] (an earlier day's copy is never touched).
       When the duckdb row count cannot be determined (no Rscript or no duckdb
       package), the copy goes into today's folder with a [WARN]; if today's
       folder already holds one, it is replaced only if not smaller in bytes.
    5. A logs_pending_*.tsv that fails check 3 (for example a cut-off last
       line) is still copied, with a [WARN], when no day folder holds a
       readable copy of it: spill files are per process and never written
       again, so a partial copy beats none. With a readable copy anywhere, it
       is refused like any other file.
  The checked copy replaces today's copy with [System.IO.File]::Replace (or a
  plain move when today has none), never delete-then-move, so a failed swap
  leaves today's copy in place.
  A refused file prints one [WARN] line naming it and the reason, the
  .partial copy is deleted, the existing backup is kept, it is not counted as
  copied, and the exit code stays 0. A broken file is restored from these
  folders (or from git for data/history), never deleted.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\backup_accumulated_cache.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\backup_accumulated_cache.ps1 -ProjectDir . -BackupRoot $env:TEMP\mlb-bk
#>
[CmdletBinding()]
param(
    [string]$ProjectDir,
    [string]$BackupRoot,
    [int]$Keep = 30,
    # Rscript used to count logs.duckdb rows. Default: found as the scheduled
    # entry points find it. A path that does not run means "no Rscript" (tests).
    [string]$RscriptPath
)

# Named append-only files, relative to the checkout root (see the header for
# the evidence behind each). Exact names are expected to exist and give a
# [WARN] when missing; wildcard patterns may match nothing.
$AppendOnlyFiles    = @('logs\logs.duckdb')
$AppendOnlyPatterns = @('logs\logs_pending_*.tsv')
$Sport          = 'mlb'
$DayFolderRegex = '^\d{4}-\d{2}-\d{2}$'
$MarkerName     = '.created-by-backup_accumulated_cache'
$TsvFieldCount  = 5
# Expected first line per data/history file (others: any non-empty header).
$HistoryHeaders = @{ 'ratings_history.csv' = 'date,team,metric,value' }
# Days a history file keeps behind its newest date (LD_HISTORY_KEEP_DAYS in
# tools/export_landing_digest.R). Rows older than that drop off by design.
$HistoryKeepDays = @{ 'ratings_history.csv' = 400 }

function Write-BackupLine([string]$Text) { Write-Output $Text }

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

function Test-IsLink($Item) {
    return [bool]($Item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
}

# ---------------------------------------------------------------------------
# Rscript (only for counting logs.duckdb rows)
# ---------------------------------------------------------------------------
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

# R code. No double quotes inside: Windows PowerShell 5.1 would mangle them on
# the way out. The path is argument 1, never part of the code.
$DuckProbeCode = "cat(requireNamespace('DBI', quietly = TRUE) && requireNamespace('duckdb', quietly = TRUE))"
$DuckCountCode = "a <- commandArgs(TRUE); con <- DBI::dbConnect(duckdb::duckdb(), a[1], read_only = TRUE); on.exit(DBI::dbDisconnect(con, shutdown = TRUE)); cat(sprintf('%.0f', as.numeric(DBI::dbGetQuery(con, 'SELECT count(*) AS n FROM logs')[[1]][1])))"
# (sprintf, not cat of the number: cat prints a round count such as 100000 as 1e+05.)

function Find-Rscript([string]$Override) {
    # Returns a working Rscript path, or $null. Lookup as the scheduled entry
    # points do it (PATH, else C:\Program Files\R\R-*\bin).
    $candidates = @()
    if ($Override) { $candidates = @($Override) }
    else {
        $onPath = Get-Command Rscript -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($onPath) { $candidates += $onPath.Source }
        foreach ($glob in @('C:\Program Files\R\R-*\bin\Rscript.exe', 'C:\Program Files\R\R-*\bin\x64\Rscript.exe')) {
            $candidates += @(Get-ChildItem -Path $glob -ErrorAction SilentlyContinue |
                Sort-Object FullName -Descending | ForEach-Object { $_.FullName })
        }
    }
    foreach ($c in $candidates) {
        try {
            $r = Invoke-Rscript $c @('--vanilla', '-e', 'cat(1)') 60000
            if ($r.ExitCode -eq 0 -and $r.Out.Trim() -eq '1') { return $c }
        } catch { }
    }
    return $null
}

$script:DuckCounter = $null      # Rscript path that can count, once known
$script:DuckCounterWhy = $null   # why it cannot, once known
$script:DuckCounterProbed = $false
function Get-DuckCounter {
    # Returns a Rscript path that has DBI and duckdb, or $null (reason in
    # $script:DuckCounterWhy). Probed once per run.
    if ($script:DuckCounterProbed) { return $script:DuckCounter }
    $script:DuckCounterProbed = $true
    $rs = Find-Rscript $RscriptPath
    if (-not $rs) { $script:DuckCounterWhy = 'Rscript was not found'; return $null }
    try { $r = Invoke-Rscript $rs @('--vanilla', '-e', $DuckProbeCode) 120000 }
    catch { $script:DuckCounterWhy = "Rscript could not run ($($_.Exception.Message))"; return $null }
    if ($r.ExitCode -ne 0 -or "$($r.Out)".Trim() -ne 'TRUE') {
        $script:DuckCounterWhy = 'the R packages DBI and duckdb are not available'
        return $null
    }
    $script:DuckCounter = $rs
    return $rs
}

function Get-DuckRows([string]$Rscript, [string]$Path) {
    # Returns [pscustomobject]@{ Rows = <int64 or $null>; Error = <text or $null> }.
    try { $r = Invoke-Rscript $Rscript @('--vanilla', '-e', $DuckCountCode, $Path) }
    catch { return [pscustomobject]@{ Rows = $null; Error = $_.Exception.Message } }
    $out = "$($r.Out)".Trim()
    if ($r.ExitCode -eq 0 -and $out -match '^\d+$') { return [pscustomobject]@{ Rows = [int64]$out; Error = $null } }
    $err = (("$($r.Err)" -split "`r?`n") | Where-Object { $_.Trim() } | Select-Object -First 2) -join ' '
    if (-not $err) { $err = "Rscript exit code $($r.ExitCode)" }
    return [pscustomobject]@{ Rows = $null; Error = $err.Trim() }
}

# ---------------------------------------------------------------------------
# Readability and row counts, per file type. Each Measure-* returns
#   [pscustomobject]@{ Ok = $true/$false; Rows = <int64 or $null>; Why = <text>; Data = <extra> }
# Ok = $false means the file is unreadable. Rows = $null with Ok = $true means
# readable but the row count could not be determined (duckdb without R).
# ---------------------------------------------------------------------------
function New-Verdict([bool]$Ok, $Rows, [string]$Why, $Data = $null) {
    return [pscustomobject]@{ Ok = $Ok; Rows = $Rows; Why = $Why; Data = $Data }
}

function Read-AllBytesShared([string]$Path) {
    $fs = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        $ms = New-Object System.IO.MemoryStream
        $fs.CopyTo($ms)
        return ,$ms.ToArray()
    } finally { $fs.Dispose() }
}

function Test-EndsWithNewline([byte[]]$Bytes) {
    return ($Bytes.Length -gt 0 -and $Bytes[$Bytes.Length - 1] -eq 0x0A)
}

function Measure-Duck([string]$Path) {
    $len = (Get-Item -LiteralPath $Path -Force).Length
    if ($len -eq 0) { return New-Verdict $false $null 'it is empty (0 bytes)' }
    $buf = New-Object byte[] 12
    $fs = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try { $n = $fs.Read($buf, 0, 12) } finally { $fs.Dispose() }
    if ($n -lt 12 -or [System.Text.Encoding]::ASCII.GetString($buf, 8, 4) -ne 'DUCK') {
        return New-Verdict $false $null 'it does not have the DuckDB file header (DUCK at byte 8), so it cannot be read'
    }
    $rs = Get-DuckCounter
    if (-not $rs) { return New-Verdict $true $null $script:DuckCounterWhy }
    $c = Get-DuckRows $rs $Path
    if ($null -eq $c.Rows) { return New-Verdict $false $null "DuckDB cannot read its logs table ($($c.Error))" }
    return New-Verdict $true $c.Rows $null
}

function Measure-Tsv([string]$Path) {
    $bytes = Read-AllBytesShared $Path
    if ($bytes.Length -eq 0) { return New-Verdict $false $null 'it is empty (0 bytes)' }
    if ([Array]::IndexOf($bytes, [byte]0) -ge 0) { return New-Verdict $false $null 'it contains NUL bytes' }
    if (-not (Test-EndsWithNewline $bytes)) { return New-Verdict $false $null 'it does not end with a newline (a cut-off last line)' }
    $text = [System.Text.Encoding]::UTF8.GetString($bytes)
    $lines = $text.Substring(0, $text.Length - 1) -split "`n"
    $i = 0
    foreach ($ln in $lines) {
        $i++
        # -split keeps empty fields, including a trailing empty extra_json.
        $fields = ($ln.TrimEnd("`r")) -split "`t"
        if ($fields.Count -ne $TsvFieldCount) {
            return New-Verdict $false $null ("line {0} has {1} tab-separated fields, not {2}" -f $i, $fields.Count, $TsvFieldCount)
        }
    }
    return New-Verdict $true ([int64]$lines.Count) $null
}

function Measure-Csv([string]$Path) {
    $bytes = Read-AllBytesShared $Path
    if ($bytes.Length -eq 0) { return New-Verdict $false $null 'it is empty (0 bytes)' }
    if ([Array]::IndexOf($bytes, [byte]0) -ge 0) { return New-Verdict $false $null 'it contains NUL bytes' }
    if (-not (Test-EndsWithNewline $bytes)) { return New-Verdict $false $null 'it does not end with a newline (a cut-off last row)' }
    $text = [System.Text.Encoding]::UTF8.GetString($bytes)
    $first = ($text -split "`n", 2)[0].TrimEnd("`r")
    $name = [System.IO.Path]::GetFileName($Path) -replace '\.partial$', ''
    $want = $HistoryHeaders[$name]
    if ($want -and $first -ne $want) { return New-Verdict $false $null "its first line is not the expected header '$want'" }
    if (-not $want -and -not $first.Trim()) { return New-Verdict $false $null 'its first line (the header) is empty' }
    # One string per line (the writers use quote = FALSE, so no field spans lines).
    $csvLines = ($text.TrimEnd("`r", "`n")) -split "`r?`n"
    try { $rows = @($csvLines | ConvertFrom-Csv -ErrorAction Stop) }
    catch { return New-Verdict $false $null "Import-Csv cannot parse it ($($_.Exception.Message))" }
    $cols = @($first -split ',')
    $dates = $null
    if ($cols -contains 'date') {
        $dates = New-Object System.Collections.Generic.List[string]
        $r = 1
        foreach ($row in $rows) {
            $r++
            if ("$($row.date)" -notmatch '^\d{4}-\d{2}-\d{2}$') { return New-Verdict $false $null "row $r has no YYYY-MM-DD date" }
            if ($want -and $cols -contains 'value') {
                $v = 0.0
                if (-not [double]::TryParse("$($row.value)", [System.Globalization.NumberStyles]::Float,
                        [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) {
                    return New-Verdict $false $null "row $r has no numeric value"
                }
            }
            $dates.Add("$($row.date)")
        }
    }
    return New-Verdict $true ([int64]$rows.Count) $null $dates
}

function Measure-File([string]$Path) {
    switch -Regex ($Path.ToLowerInvariant() -replace '\.partial$', '') {
        '\.duckdb$' { return Measure-Duck $Path }
        '\.tsv$'    { return Measure-Tsv $Path }
        '\.csv$'    { return Measure-Csv $Path }
    }
    return New-Verdict $true $null $null
}

function Get-ComparableRows($New, $Old, [string]$Rel) {
    # How many of the baseline's rows the new file must at least hold. For a
    # history file with a keep window, only rows dated on or after the new
    # file's newest date minus that window (the writer's own pruning cutoff).
    $keep = $HistoryKeepDays[[System.IO.Path]::GetFileName($Rel)]
    if ($keep -and $null -ne $New.Data -and $null -ne $Old.Data -and $New.Data.Count -gt 0) {
        $newest = ($New.Data | Sort-Object -Descending | Select-Object -First 1)
        $cutoff = [datetime]::ParseExact($newest, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture).AddDays(-$keep).ToString('yyyy-MM-dd')
        return [int64]@($Old.Data | Where-Object { $_ -ge $cutoff }).Count
    }
    return $Old.Rows
}

function Test-AnyReadableCopy([string]$Rel, [string]$SportRoot) {
    # True if any YYYY-MM-DD day folder holds a copy of $Rel that passes the
    # read-back checks.
    if (-not (Test-Path -LiteralPath $SportRoot -PathType Container)) { return $false }
    foreach ($d in @(Get-ChildItem -LiteralPath $SportRoot -Directory -Force | Where-Object { $_.Name -match $DayFolderRegex } | Sort-Object Name -Descending)) {
        $p = Join-Path $d.FullName $Rel
        if ((Test-Path -LiteralPath $p -PathType Leaf) -and (Measure-File $p).Ok) { return $true }
    }
    return $false
}

function Find-Baseline([string]$Target, [string]$Rel, [string]$SportRoot, [string]$TodayName) {
    # Today's copy, else the copy in the newest earlier day folder that has one.
    if (Test-Path -LiteralPath $Target -PathType Leaf) { return [pscustomobject]@{ Path = $Target; Where = "today's folder"; Today = $true } }
    if (Test-Path -LiteralPath $SportRoot -PathType Container) {
        $earlier = @(Get-ChildItem -LiteralPath $SportRoot -Directory -Force | Where-Object {
            $_.Name -match $DayFolderRegex -and $_.Name -lt $TodayName -and
            (Test-Path -LiteralPath (Join-Path $_.FullName $Rel) -PathType Leaf)
        } | Sort-Object Name -Descending)
        if ($earlier.Count -gt 0) {
            return [pscustomobject]@{ Path = (Join-Path $earlier[0].FullName $Rel); Where = "the $($earlier[0].Name) backup"; Today = $false }
        }
    }
    return $null
}

function Get-CopyVerdict([string]$Partial, [string]$Target, [string]$Rel, [string]$SportRoot, [string]$TodayName) {
    # Judges the .partial copy. Returns [pscustomobject]@{ Refuse = <reason or $null>; Note = <[WARN] line or $null> }.
    $new = Measure-File $Partial
    if (-not $new.Ok) {
        # A spill file is written by one process and never again: if no day
        # folder holds a readable copy, a partial copy beats none.
        if ($Rel -like '*.tsv' -and -not (Test-AnyReadableCopy $Rel $SportRoot)) {
            return [pscustomobject]@{ Refuse = $null; Note = ("[WARN] backup_accumulated_cache: {0} does not read back ({1}); copied it anyway because no backup folder holds a readable copy of it." -f $Rel, $new.Why) }
        }
        return [pscustomobject]@{ Refuse = $new.Why; Note = $null }
    }
    $base = Find-Baseline $Target $Rel $SportRoot $TodayName
    if (-not $base) {
        $note = $null
        if ($null -eq $new.Rows -and $new.Why) { $note = "[WARN] backup_accumulated_cache: $Rel copied with only the header and size checks: $($new.Why)." }
        return [pscustomobject]@{ Refuse = $null; Note = $note }
    }
    if ($null -eq $new.Rows) {
        # Readable, but its row count cannot be determined (duckdb without R).
        if ($base.Today) {
            $srcLen = (Get-Item -LiteralPath $Partial -Force).Length
            $oldLen = (Get-Item -LiteralPath $base.Path -Force).Length
            if ($srcLen -lt $oldLen) {
                return [pscustomobject]@{ Refuse = ("its row count could not be determined ({0}) and it is smaller than the copy already in today's folder ({1} < {2} bytes); kept the existing copy" -f $new.Why, $srcLen, $oldLen); Note = $null }
            }
            return [pscustomobject]@{ Refuse = $null; Note = ("[WARN] backup_accumulated_cache: row count of {0} could not be determined ({1}); replaced today's copy because it is not smaller in bytes." -f $Rel, $new.Why) }
        }
        return [pscustomobject]@{ Refuse = $null; Note = ("[WARN] backup_accumulated_cache: row count of {0} could not be determined ({1}); copied it into today's folder anyway. The copy in {2} is untouched." -f $Rel, $new.Why, $base.Where) }
    }
    $old = Measure-File $base.Path
    if (-not $old.Ok -or $null -eq $old.Rows) {
        $why = if ($old.Why) { $old.Why } else { 'its row count could not be determined' }
        return [pscustomobject]@{ Refuse = $null; Note = ("[WARN] backup_accumulated_cache: the copy of {0} in {1} cannot be read ({2}); backed up the readable source in today's folder." -f $Rel, $base.Where, $why) }
    }
    $need = Get-ComparableRows $new $old $Rel
    if ($new.Rows -lt $need) {
        return [pscustomobject]@{ Refuse = ("it has fewer rows than the copy in {0} ({1} < {2} rows); kept the existing copy" -f $base.Where, $new.Rows, $need); Note = $null }
    }
    return [pscustomobject]@{ Refuse = $null; Note = $null }
}

function Get-HeldReason([System.IO.FileInfo]$File) {
    # logs.duckdb only: skip it while a writer holds it or a WAL is pending.
    if (Test-Path -LiteralPath ($File.FullName + '.wal')) {
        return "$($File.Name).wal exists, so rows may not be in the main file yet (a writer is running, or one stopped without closing); the next normal run folds them in"
    }
    try {
        $fs = [System.IO.File]::Open($File.FullName, 'Open', 'Read', 'None')
        $fs.Dispose()
    } catch {
        return 'another process has it open'
    }
    return $null
}

function Copy-Checked([System.IO.FileInfo]$Source, [string]$Target, [string]$Rel, [string]$SportRoot, [string]$TodayName) {
    # Copy to <target>.partial, check it, then move it over <target>.
    # Returns [pscustomobject]@{ Copied = $true/$false; Lines = @(...) }.
    $lines = @()
    $partial = $Target + '.partial'
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Target) | Out-Null
        Copy-Item -LiteralPath $Source.FullName -Destination $partial -Force -ErrorAction Stop
        $h1 = (Get-FileHash -LiteralPath $Source.FullName -Algorithm SHA256).Hash
        $h2 = (Get-FileHash -LiteralPath $partial -Algorithm SHA256).Hash
        if ($h1 -ne $h2) {
            $lines += "[WARN] backup_accumulated_cache: skipped ${Rel}: SHA-256 mismatch after copy (it changed while being copied); kept the existing copy."
            return [pscustomobject]@{ Copied = $false; Lines = $lines }
        }
        $v = Get-CopyVerdict $partial $Target $Rel $SportRoot $TodayName
        if ($v.Refuse) {
            $lines += "[WARN] backup_accumulated_cache: skipped ${Rel}: $($v.Refuse)."
            return [pscustomobject]@{ Copied = $false; Lines = $lines }
        }
        if ($v.Note) { $lines += $v.Note }
        # Never Move-Item -Force: in Windows PowerShell 5.1 it deletes the
        # target first, so a failed move would lose today's copy. Replace
        # swaps in one step and leaves the target as it was if it fails.
        if (Test-Path -LiteralPath $Target -PathType Leaf) {
            [System.IO.File]::Replace($partial, $Target, [NullString]::Value)
        } else {
            [System.IO.File]::Move($partial, $Target)
        }
        return [pscustomobject]@{ Copied = $true; Lines = $lines }
    }
    catch {
        $lines += "[WARN] backup_accumulated_cache: skipped ${Rel}: $($_.Exception.Message.TrimEnd('.')); kept the existing copy."
        return [pscustomobject]@{ Copied = $false; Lines = $lines }
    }
    finally {
        if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue }
    }
}

$ErrorActionPreference = 'Stop'
try {
    if (-not $ProjectDir) { $ProjectDir = Split-Path -Parent $PSScriptRoot }
    $ProjectDir = [System.IO.Path]::GetFullPath($ProjectDir)
    if (-not $BackupRoot) {
        if ($env:MLB_BACKUP_ROOT) { $BackupRoot = $env:MLB_BACKUP_ROOT }
        else { $BackupRoot = Join-Path $env:USERPROFILE 'front-office-backups' }
    }
    if ($Keep -lt 1) { $Keep = 1 }

    $sportRoot = [System.IO.Path]::GetFullPath((Join-Path $BackupRoot $Sport))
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
    $historyDir = Join-Path $ProjectDir 'data\history'
    if (Test-Path -LiteralPath $historyDir -PathType Container) {
        try {
            $hist = @()
            foreach ($h in @(Get-ChildItem -LiteralPath $historyDir -File -Filter '*.csv' -Force |
                Where-Object { -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) })) {
                if ($h.Length -eq 0) {
                    Write-BackupLine "[WARN] backup_accumulated_cache: skipped history file $($h.Name): it is empty (0 bytes); kept the existing copy."
                    continue
                }
                $hist += $h
            }
            if ($hist.Count -gt 0) {
                $histDest = Join-Path $dest 'history'
                New-Item -ItemType Directory -Force -Path $histDest | Out-Null
                $histMarker = Join-Path $dest $MarkerName
                if (-not (Test-Path -LiteralPath $histMarker)) {
                    Set-Content -LiteralPath $histMarker -Value 'Created by MLB tools/backup_accumulated_cache.ps1. Retention may delete this folder.' -Encoding ASCII
                }
                $histOk = 0
                foreach ($h in $hist) {
                    $res = Copy-Checked $h (Join-Path $histDest $h.Name) (Join-Path 'history' $h.Name) $sportRoot $todayName
                    foreach ($l in $res.Lines) { Write-BackupLine $l }
                    if ($res.Copied) { $histOk++ }
                }
                Write-BackupLine ("[BACKUP] {0} data/history files copied to {1}" -f $histOk, $histDest)
            }
        }
        catch {
            Write-BackupLine "[WARN] backup_accumulated_cache: data/history backup failed: $($_.Exception.Message.TrimEnd('.')). The run continues."
        }
    }

    if (-not (Test-Path -LiteralPath $ProjectDir -PathType Container)) {
        Write-BackupLine "[WARN] backup_accumulated_cache: project folder not found ($ProjectDir). Nothing copied."
        exit 0
    }

    # Collect sources as (relative path, FileInfo). Links are never copied; a
    # 0-byte source, or logs.duckdb while held open or with a pending WAL, is
    # left out with a [WARN] (MLB-Analytics#292).
    $sources = @()
    $found = 0
    foreach ($rel in $AppendOnlyFiles) {
        $full = Join-Path $ProjectDir $rel
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $fi = Get-Item -LiteralPath $full -Force
            if (Test-IsLink $fi) {
                Write-BackupLine "[WARN] backup_accumulated_cache: $rel is a link; not copied."
                continue
            }
            $found++
            if ($fi.Length -eq 0) {
                Write-BackupLine "[WARN] backup_accumulated_cache: skipped ${rel}: it is empty (0 bytes); kept the existing copy."
                continue
            }
            if ($fi.Extension -eq '.duckdb') {
                $held = Get-HeldReason $fi
                if ($held) {
                    Write-BackupLine "[WARN] backup_accumulated_cache: skipped ${rel}: $held; kept the existing copy."
                    continue
                }
            }
            $sources += [pscustomobject]@{ Rel = $rel; File = $fi }
        } else {
            Write-BackupLine "[WARN] backup_accumulated_cache: expected append-only file is missing: $rel"
        }
    }
    foreach ($pat in $AppendOnlyPatterns) {
        $dirRel = Split-Path -Parent $pat
        $leaf   = Split-Path -Leaf $pat
        $dirFull = Join-Path $ProjectDir $dirRel
        if (-not (Test-Path -LiteralPath $dirFull -PathType Container)) { continue }
        foreach ($fi in (Get-ChildItem -LiteralPath $dirFull -File -Force | Where-Object { $_.Name -like $leaf })) {
            if (Test-IsLink $fi) { continue }
            $found++
            $rel = Join-Path $dirRel $fi.Name
            if ($fi.Length -eq 0) {
                Write-BackupLine "[WARN] backup_accumulated_cache: skipped ${rel}: it is empty (0 bytes); kept the existing copy."
                continue
            }
            $sources += [pscustomobject]@{ Rel = $rel; File = $fi }
        }
    }
    if (-not $sources) {
        if ($found -gt 0) {
            Write-BackupLine "[WARN] backup_accumulated_cache: every append-only file under $ProjectDir was refused (see the lines above). Nothing copied."
        } else {
            Write-BackupLine "[WARN] backup_accumulated_cache: no append-only files found under $ProjectDir. Nothing copied."
        }
        exit 0
    }

    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    $marker = Join-Path $dest $MarkerName
    if (-not (Test-Path -LiteralPath $marker)) {
        Set-Content -LiteralPath $marker -Value 'Created by MLB tools/backup_accumulated_cache.ps1. Retention may delete this folder.' -Encoding ASCII
    }

    $copied = 0
    foreach ($s in $sources) {
        $res = Copy-Checked $s.File (Join-Path $dest $s.Rel) $s.Rel $sportRoot $todayName
        foreach ($l in $res.Lines) { Write-BackupLine $l }
        if ($res.Copied) { $copied++ }
    }

    # Retention: only YYYY-MM-DD folders under our own mlb\ root that carry our marker.
    $ours = @(Get-ChildItem -LiteralPath $sportRoot -Directory -Force | Where-Object {
        $_.Name -match $DayFolderRegex -and
        -not (Test-IsLink $_) -and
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

    Write-BackupLine ("[BACKUP] {0} append-only files copied to {1} (daily folders kept: {2}, pruned: {3})" -f $copied, $dest, ([Math]::Min($ours.Count, $Keep)), $pruned)
    exit 0
}
catch {
    Write-BackupLine "[WARN] backup_accumulated_cache: backup failed: $($_.Exception.Message.TrimEnd('.')). The run continues."
    exit 0
}
