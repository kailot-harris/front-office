# Research data store (MLB-Analytics#308)

A historical store of MLB game data that research studies read from, instead of
each study fetching for itself. **History comes from Retrosheet, with the
Chadwick register for player ids.** The MLB Stats API is not a backfill source:
it is used only for small, owner-approved, per-study requests. Nothing here is
read by the daily pipeline or the site. Code: `tools/research_store/`. Tests:
`tests/testthat/test-research-store.R` and `tests/testthat/test-research-store-core.R`.
The code is split into a sport-neutral core (`core.R`) and the MLB sport file
(`store.R`); see section 8.

## 1. Sources and their terms

| Source | What its terms say | How the store follows them |
|---|---|---|
| MLB Stats API (statsapi.mlb.com) | The notice at `http://gdx.mlb.com/components/copyright.txt` reads: "Only individual, non-commercial, non-bulk use of the Materials is permitted". (Read at the owner's request on 2026-12-18 and relayed by the orchestrator; every Stats API response also carries a `copyright` field pointing to that notice.) The relay also said other uses need written authorization; that sentence was not quoted exactly, so its wording is **unverified** here. | No backfill. Per-study requests only, at most 100 per request file, each file approved by an owner comment on GitHub that carries the file's hash (section 6; what this does not enforce is listed there). The response's `copyright` field is stored as that file's attribution. |
| Retrosheet (www.retrosheet.org) | `https://www.retrosheet.org/notice.txt` (read once on 2026-12-18 with the owner's permission, relayed by the orchestrator): "Recipients of Retrosheet data are free to make any desired use of the information, including (but not limited to) selling it, giving it away, or producing a commercial product based upon the data." Its one requirement is that this statement "must appear prominently": "The information used here was obtained free of charge from and is copyrighted by Retrosheet. Interested parties may contact Retrosheet at "www.retrosheet.org"." The page says nothing about bulk download, rate or automated access. The copy on `downloads/csvdownloads.html` ends instead "Interested parties may contact Retrosheet at 20 Sunset Rd., Newark, DE 19711." The store uses the `notice.txt` wording, the one the notice page itself requires; the repo's earlier copies (`tools/model_upgrade/fetch_retrosheet.R`, `history.R`) already match it. | The notice is stored verbatim as the attribution of every Retrosheet file, and must appear in any study that uses this data. |
| Chadwick Baseball Bureau register (github.com/chadwickbureau/register) | The register README (read once on 2026-12-18, relayed by the orchestrator): "This dataset is made available under the Open Data Commons Attribution License: http://opendatacommons.org/licenses/by/1.0/". The people index is 16 files, `data/people-0.csv` to `data/people-f.csv` (also `data/names.csv`, not used), updated "roughly once per week"; the public version is "an extract". The README gives no attribution wording and the repo has no LICENSE file. The ODC-By text was not read, so **the exact attribution duty is unverified**. | Proposed credit line, stored as the attribution of every register file: "Chadwick Baseball Bureau register (github.com/chadwickbureau/register), Open Data Commons Attribution License (ODC-By)". No licence version is written, since the licence text was not read. To be checked against the ODC-By text before any study is published. The daily pipeline already loads this register, through `baseballr::chadwick_player_lu()` (`mlb_id_crosswalk.R`, lines 103-106). |

All three terms pages were read once on 2026-12-18 with the owner's permission. That
does not permit any data download; that is a separate owner decision (section 9).

## 2. What Retrosheet gives, against what the tables need

Retrosheet publishes, per season, a zip of parsed CSV files (`<season>csvs.zip`)
and one biographical file (`biodata.zip`). The repo's SB-8c research already
used three files from each season zip: `<season>gameinfo.csv`,
`<season>batting.csv` and `<season>pitching.csv` (see `tools/model_upgrade/history.R`).
Checked in a read-only local copy (fetched 2026-12-08 for the SB-8 research, in
another worktree's ignored cache; only sizes and CSV headers were read): each
season zip holds 7 files, `allplayers`, `batting`, `fielding`, `gameinfo`,
`pitching`, `plays` and `teamstats`. 2015's unzips to about 130 MB, of which
`plays.csv` is 110 MB. The store unzips only the 3 files it uses.

**Seasons:** the download page (read 2026-12-18) lists `downloads/<year>/<year>csvs.zip`
for every season 1871-2026, so 2026 is listed, but the page does not say whether 2026
is complete. **Proposed range: 2012-2025** (14 seasons, all complete; 2012 matches the
rest of the repo's history). 2026 is left out until Retrosheet's 2026 file is known
to be complete.

**Options for the owner** (sizes from the local copy of 2026-12-08: the 14 season
zips plus `biodata.zip` are 134,753,203 bytes, about 135 MB; the 16 register
files are 68,395,309 bytes, about 68 MB; about 203 MB in all):

| Option | Requests | Note |
|---|---|---|
| A. Per-season files 2012-2025 + `biodata.zip` (proposed) | 15 (+16 register) | Fetches only the seasons used; each file checked and resumable on its own; about 203 MB |
| B. The single main archive `downloads/csvdownloads.zip` (1897-2025) | 1 (+16 register) | One request, but far more seasons than needed (size not known), and the store's planner and checks would need a new path for it |
| **C. Seed the store from the existing local copy (owner's choice, 2026-12-18)** | 0 | The same 31 files, already on this machine, fetched 2026-12-08. Built as `--seed-from` (section 5); not run yet |

The page also lists `basiccsvs.zip` and master files (`allplayers.zip`, `gameinfo.zip`,
`teamstats.zip`, `batting.zip`, `pitching.zip`, `fielding.zip`); the store uses none of them.

**Requests (option A):** 1 `biodata.zip` + 14 season zips (2012-2025) + 16 register files
= **31 requests**, about 203 MB, for the whole history. At the 2-second pause that
is about a minute of pauses plus download time. The download page shows no sizes;
the sizes above come from the local copy and may differ slightly today.

Field mapping (derived tables, built by `convert_retrosheet_season()`):

| Table / column | From Retrosheet | Same as the old Stats API table? |
|---|---|---|
| schedule: date, game type, teams, score, doubleheader number | `gameinfo.csv` (`date`, `gametype`, `hometeam`, `visteam`, `hruns`, `vruns`, `number`) | Mostly; team codes map to MLBAM team ids. Game types `regular`, `wildcard`, `divisionseries`, `lcs`, `worldseries` are kept as R, F, D, L, W. Retrosheet's `playoff` (tiebreaker games: 1 in 2013, 2 in 2018) and `allstar` games are **dropped**, as in `history.R`; the report counts them per season. How the Stats API files those tiebreakers was not checked |
| schedule: game id | `game_pk` is a surrogate (`season * 100000 + order`), plus `retro_gid`. The order is `history.R`'s (date, start time with a blank time sorted as 19:00, game number, game id). The reviewer's read-only check of the local copy for 2012-2025 found the same `game_pk` as `history.R` in every season | **No**: not the MLBAM `gamePk` |
| schedule: start time | `starttime`, local clock time (`local_start`), sometimes blank | **No**: the API gave UTC |
| pitching: outs, K, BB, HBP, H, R, ER, HR, batters faced, order of appearance | `pitching.csv` (`p_ipouts`, `p_k`, `p_w`, `p_hbp`, `p_h`, `p_r`, `p_er`, `p_hr`, `p_bfp`, `p_seq`) | Yes |
| batting: lineup slot, PA, AB, H, 2B, 3B, HR, BB, HBP, SF, SO | `batting.csv` (`b_lp`, `b_seq`, `b_pa`, ...); a batter who changed slot is summed to one row | Yes |
| player ids | Retrosheet ids, mapped to MLBAM ids through the Chadwick register (`NA` when unmapped; counted in the report) | Yes, after mapping |

What Retrosheet cannot supply that the Stats API did:
- the MLBAM `gamePk` and UTC first-pitch times;
- **pitch counts** in the derived tables: `pitching.csv` has none. `plays.csv`
  has `pitches` and `nump` columns (header checked in the local copy), so they
  could be built from it; not built here;
- venue ids and full team names;
- batting side and throwing hand: `biodata.zip`'s `biofile0.csv` has `bats` and
  `throws` columns (header checked in the local copy); no `people` table is
  built from it yet;
- the current season before Retrosheet publishes it (it publishes after the
  season ends).

A study that needs one of these asks for it per study (section 6).

## 3. Where the store lives (owner's pick: option A)

The path comes from **`FO_RESEARCH_STORE`**, a user environment variable the owner
sets. There is no default. The code refuses to run without it and refuses any
folder inside a git checkout or worktree, ignored folders included. That check
runs before anything is created. The pick is a folder in the user profile on the internal
disk. It is not in the nightly backup: every file can be fetched again, and
`manifest.csv` records exactly what was held.

```
<FO_RESEARCH_STORE>/
  mlb/
    manifest.csv            one line per fetched file (append-only)
    failed.csv              files that failed: status, reason, runs, permanent
    completeness.csv        rewritten after every run
    raw/                    responses exactly as fetched, never edited
      retrosheet/all/biodata.zip
      retrosheet/<season>/<season>csvs.zip
      chadwick/all/people-<0-f>.csv
      statsapi/study/<study>/<kind>_<id>.json     per-study files only
    derived/                built from raw/ only; delete and rebuild any time
      schedule/<season>.rds  pitching/<season>.rds  batting/<season>.rds
      register/all.rds
      meta/<season>.rds, meta/register.rds   SHA-256 of the inputs and script version
    logs/run_<UTC>.log, logs/last_run.json
    .writer-lock/           present only while a run holds the store
  nba/ nfl/ wnba/           later (section 8)
```

Manifest columns: `sport, source, season, rel_path, url, fetched_at_utc, bytes,
sha256, script_version, http_status, attribution, origin`. `origin` is
`fetched`, `fetched; "approve study <name> <hash>" in <issue> <comment url>`
(Stats API), or `seeded <time> from a local copy; fetched_at_utc is the source
file's modification time` (seeded files; `http_status` is then empty). No store
was filled before `origin` was added; a manifest with other columns is refused.

## 4. Fetching rules

| Rule | Value |
|---|---|
| Pause | **2 s** before every request but the first, retries included. A pause below 2 s is refused by the library (`run_fetch()`, `run_backfill()`), not only by the command line |
| Cap | Hard cap per run, default 200, at most 200, also enforced by the library |
| Retries | Transient failures (timeout, connection error, 5xx) are retried up to **3** times. The wait is the larger of the pause and `4 * 2^(k-1)` s plus 0-1 s jitter (4, 8, 16 s), capped at 120 s. A `Retry-After` in whole seconds is used instead (never below the pause). A `Retry-After` over 120 s stops the run. An HTTP-date or negative `Retry-After` is ignored. Every retry counts against the cap and is logged as `[RETRY]` |
| Never retried | 429 and 403 stop the run at once. Redirects (not followed) and other 4xx such as 404 are marked **permanent** in `failed.csv`, never asked for again, and do not block other files. Delete a file's row from `failed.csv` to try it again |
| Not available yet | A 404 for the Retrosheet archive of this year or last year (2026 or 2025 now) is "not available yet": recorded in `failed.csv`, asked again next run, never made permanent, and not a failure for the exit code |
| Repeated failure | A file failing in 3 separate runs becomes permanent. 5 failed files in a row stop the run |
| Hosts | Data only from `www.retrosheet.org`, `raw.githubusercontent.com` and `statsapi.mlb.com`. A Stats API study also calls GitHub (`gh api --hostname github.com`, 30 s timeout) to check its approval; nothing else does |
| Body checks | Retrosheet: a zip whose central directory reads. Chadwick: the whole file parses as CSV with the register header (`key_person`, `key_mlbam`, `key_retro`), at least one row, a `key_person` on every row, and a final newline (a download cut mid-line fails; one cut exactly at a line end would pass). Stats API: JSON with the key its endpoint returns (`dates`, `teams` with home and away, a non-empty `people`). A 200 with an error payload, or a Chadwick or Stats API body with NUL bytes, counts as failed |
| Writes | A failed response is never written. A good one goes to `<file>.part`, then is renamed straight over the target (no moment without a target), then its manifest line, written in one call. Only if that rename fails is the old file moved to `<file>.old` first; a run killed in between has the manifest put back from `.old` at the next start. A partial last manifest line left by a killed run is dropped at the next start |
| Resume | Skips files whose manifest size matches. `--verify` also checks SHA-256, only for the files this run would fetch (its sources and seasons); a mismatch is moved to `<file>.corrupt` (kept) and fetched again in the same run. If the move fails, that is logged and the file is still fetched again |
| Errors | The whole command-line run is one function; the store lock is released on every exit, an uncaught error included (exit 1). If the lock's `owner.txt` cannot be written, the lock folder is removed and the run stops. A season whose derived tables cannot be built fails the run (exit 4) |
| Not atomic | `manifest.csv` lines (one append each; a partial last line is repaired), the run log, the lock's `owner.txt` and a study's `provenance_file`. Everything else is written to a temp file and renamed |
| One writer | `<store>/mlb/.writer-lock`, tagged by its owner; a lock older than 6 h is taken over as left behind |
| Clock | Refuses to start in a no-run window (17:45-18:45, 01:45-03:00, 08:30-10:00 local), `--report-only` included, and stops sending requests on entering one. Building derived tables and the report are skipped, and logged as `[STOP]`, once the clock is inside a window. It also stops at `--deadline` (default 00:45). 08:30-10:00 is a fixed clock stand-in for "until the 09:00 pipeline has finished"; the code cannot see that pipeline |
| User-Agent | `front-office-research-store/2.3 (historical research data, paced; <link to #308>)`; no personal details |

Exit codes: 0 ok; 1 setup or unexpected error; 2 hard stop; 3 started in a no-run
window; 4 a season's derived tables could not be built; 5 no file fetched
although work remained, or files failed this run; 6 store lock held. Each is
tested through `rs_cli()`.

## 5. How the store is filled: seeded once from the local copy, no scheduled task

The owner chose option C: fill the store from the local copy fetched on
2026-12-08, with no request. It is one supervised run, started by a person once
`FO_RESEARCH_STORE` is set and this PR is merged:

```powershell
$env:FO_RESEARCH_STORE   # must print the store folder
Rscript --vanilla tools/research_store/run_backfill.R --seed-from=<folder holding retrosheet/ and chadwick/> --seasons=2012:2025
```

`--seed-from` (`seed_from_local()`):
- reads `<folder>/retrosheet/biodata.zip`, `<folder>/retrosheet/<YYYY>csvs.zip`
  and `<folder>/chadwick/people-<0-f>.csv` (the layout of `tools/model_upgrade`'s
  cache) and **copies** them: it reads the source's bytes and writes new files
  in the store, so it never moves or changes the source and makes no link (a
  link inside the source is read through like any file). It refuses a source
  folder that overlaps the store, and cannot be combined with `--verify`,
  `--report-only` or `--sources=statsapi`;
- checks each file with `validate_body()`, exactly as a fetched file;
- writes each with `.part` and rename, and a manifest line with its usual URL,
  SHA-256, `origin` "seeded ... from a local copy", and `fetched_at_utc` taken
  from the source file's modification time, because the copy keeps no fetch
  record (`tools/model_upgrade/fetch_retrosheet.R` writes none);
- then builds the derived tables and the report, as every run does. The no-run
  windows, deadline and store lock apply. No network request is made.

The fetch path stays for later refreshes (the Chadwick register changes about
weekly). Each fetch run still needs the owner's permission:

```powershell
Rscript --vanilla tools/research_store/run_backfill.R --sources=retrosheet,chadwick --seasons=2012:2025
```

The run logs to `<store>/mlb/logs/run_<UTC>.log`: `[START]`, a `[RETRY]` or
`[WARN]` line per problem, `[STOP]` if it stopped early, one `[SEASON]` line per
season, then `[END]` and a
`[FAIL]` line for any non-zero exit. A second run fetches only what is missing.

Each `[SEASON]` line (and `completeness.csv`) shows: archive held or failed;
register files; games kept; regular-season games; the fewest and most regular
games (home plus away) of any team; game types dropped; **orphan games**, which
have lines in `pitching.csv` or `batting.csv` but no `gameinfo.csv` row (a check
of the three files against each other; such games are left out of the tables);
kept games without pitching or batting lines; duplicate Retrosheet game ids;
player lines without an MLBAM id. No expected per-season count is typed in: in
the local copy, regular seasons have 2,430 games except 2,429 (2015, 2018, 2019,
2021, 2024), 2,428 (2016) and 898 (2020), because some games were never made up.
Orphan games are reported only; they do not change the run's exit code.
**Nothing here detects an archive published short**, that is, a game missing
from all three files alike. The team range only hints at one (a team well
under 162).
No scheduled task is proposed. If the owner later wants one (for example to
pick up 2026 once Retrosheet publishes it), its text will be shown first.

## 6. The Stats API, per study only

A study that needs Stats API data writes a request file (CSV) with columns
`study, season, endpoint, approval_issue`.
- **Endpoints allowed:** `schedule?sportId=1&season=YYYY[&gameType=..][&hydrate=..]`,
  `game/<gamePk>/boxscore` and `people?personIds=<ids>`.
- **Size:** at most 100 rows, at most 50 ids per `people` request. One study name.
- **Season:** 2012-2026 on every row, and equal to a schedule endpoint's season.
- **Approval (owner's decision, 2026-12-18: a real record):** `approval_issue`
  names one GitHub issue, `owner/repo#N`, the same on every row; missing or
  malformed is refused. The approval is bound to the exact request file: the
  run prints the line to post,
  `approve study <study> <SHA-256 of the file, all 64 hex>`
  (`rs_approval_line()`), and any change to the file changes it. The file is
  read once: the same bytes are hashed and parsed. It must have exactly the
  columns `study, season, endpoint, approval_issue`. In a run,
  after the no-run-window check (never under `--report-only`),
  `rs_check_approval_gh()` asks GitHub through
  `gh api --hostname github.com` (30 s timeout) and refuses unless:
  - the repository belongs to `kailot-harris` (an issue in anyone else's
    repository is refused);
  - the issue exists;
  - one of its first 100 comments is by `kailot-harris` and has a line that
    is exactly that text (spaces trimmed, any case). "I do not approve study
    x ..." or another study's line does not match. Accepted: the line on its
    own, also inside a code fence. Refused: a quoted line (`> ...`) and a line
    wrapped in backticks.

  Offline, not signed in, timed out, or any `gh` error: **refused**. The
  approved line, the issue and the comment's URL go into each file's manifest
  `origin`.
- **Not enforced:**
  - a comment past the first 100;
  - a comment edited after the run;
  - anyone acting with the owner's own GitHub sign-in;
  - a different `gh` program on PATH, or `gh`'s own configuration (its
    signed-in account and settings) and proxy variables such as `HTTPS_PROXY`:
    the `gh` found is trusted as found;
  - R callers: the check is a library default, not a lock. `rs_cli()`,
    `run_backfill()` and `plan_statsapi_study()` take another `approve`
    function, and `run_fetch()` takes a plan made by hand;
  - the number of request files, or the total requests across them (each file
    needs its own approval line).

  Whether one full-season schedule request (7.3 MB in the pilot) counts as
  "non-bulk" is the owner's call, not assumed here.

```
Rscript --vanilla tools/research_store/run_backfill.R --sources=statsapi --study-request=<file.csv>
```

Files land under `raw/statsapi/study/<study>/`, each with a manifest line. The
study reads them through `study_files("<study>")`. There is no Stats API
schedule and no Stats API task.

## 7. What research agents get

```r
source("tools/research_store/store.R")
pit <- load_research_store("pitching", 2015:2019, provenance_file = "provenance.csv")
reg <- load_research_store("register")
rep <- completeness_report(research_store_root(), 2012:2025)
```

- **Read-only:** `load_research_store()` reads `derived/` only and never
  fetches. A missing season stops with a message naming every missing season.
  So does a season whose tables no longer match their raw files (a raw file
  refetched since, or a newer script version), until they are rebuilt.
- **Provenance:** each result carries the derived files read with their
  SHA-256. `provenance_file` also writes every raw file behind them (path,
  SHA-256, fetched-at, `origin`), so a study can record exactly what it read;
  for a seeded file `origin` says that fetched-at is a file time.
  `study_files()` also returns `origin`.
- **Rebuild:** every run, `--report-only` included, rebuilds a season's derived
  tables when the SHA-256 of its inputs (the season zip, the 16 register files)
  in the manifest or the script version differ from those recorded in
  `derived/meta/`. Before building, the bytes on disk are hashed and must match
  the manifest, else the build stops (run `--verify`). No network request is
  made by `--report-only`.
- **Out of scope:** a drift check against the daily pipeline's cache. The two
  hold different sources for different purposes.

## 8. Core and sport file; other sports (kailot-harris/MLB-Analytics#312)

The owner wants the same store for NBA, NFL and WNBA:
kailot-harris/NBA_analytics#575, kailot-harris/NFL_analytics#440 and
kailot-harris/WNBA_analytics#399. Their surveys recommended splitting a shared
core out of `store.R` before any of them is built, and the owner agreed.

- **Layout:** one store root, laid out **sport / source / season**
  (`<store>/<sport>/raw/<source>/<season>/`), with `manifest.csv`, `failed.csv`,
  `derived/`, `logs/` per sport.
- **Terms first:** each sport's source terms must be read and quoted before any
  design or pilot, as was done here.

### The split

| File | Holds |
|---|---|
| `tools/research_store/core.R` (sport-neutral, meant to be identical in every repo) | store root and the refusal of git folders; writer lock; manifest, repair, `manifest_done()`; `failed.csv`; `rs_commit()`; `http_get_curl()` with the host allow-list (redirects not followed); backoff, pause and cap limits; run windows and deadline; the paced fetcher `run_fetch()`; seeding's folder checks and copy loop (`rs_seed_source_dir()`, `rs_seed_copy()`); derived-table currency (`rs_input_hashes()`, `rs_disk_hashes()`, `rs_derived_current()`, meta files); the per-study approval check on GitHub (`rs_gh_api()`, `rs_read_request_bytes()`, `rs_approval_line()`, `rs_check_approval_gh()`) |
| `tools/research_store/store.R` (MLB sport file) | sources `core.R` first; the interface values below; `plan_retrosheet()`, `plan_chadwick()`, `plan_statsapi_study()` and its endpoint rules; `parse_seasons()` (2012-2026); `run_backfill()` (which sources, in which order); `seed_from_local()` (which sources can be seeded); conversion and derived builders; `load_research_store()`, `study_files()`, `completeness_report()` |

Nothing changed in behaviour: the same public functions with the same
arguments and defaults, the same `rs_cli()` and flags, the same manifest,
provenance and failed-list formats, and the same approval line
(`approve study <study> <64-hex SHA-256>`, hashed and parsed from one read,
checked through `gh api --hostname github.com`). Core functions that took
`sport = "mlb"` now take `sport = RS_SPORT`, which the sport file sets to
`"mlb"`. `tests/testthat/test-research-store-core.R` fails if `core.R` names an
MLB source, host, endpoint, column or season.

### What a sport file must provide

The core looks these names up when it runs; `rs_check_sport_interface()` (the
last line of the sport file) stops naming any that are missing
(`RS_SPORT_INTERFACE` in `core.R`):

| Name | What it is |
|---|---|
| `RS_SPORT` | the sport folder under the store root (`"mlb"`) |
| `RS_SCRIPT_VERSION` | written to every manifest line and derived meta; a new value rebuilds derived tables |
| `RS_USER_AGENT` | sent with every request |
| `RS_ALLOWED_HOSTS` | the only hosts `http_get_curl()` contacts |
| `RS_ATTRIBUTION` | named list: attribution text per source (used for seeded files) |
| `validate_body(source, body, rel_path)` | `NULL` if the bytes are what that file should be, else the reason; used for fetched and seeded files alike |
| `rs_attribution(source, body)` | the attribution for a manifest line (may read it from the body) |
| `rs_not_yet(p, status, this_year)` | `TRUE` when a failure means "not published yet" (recorded, retried, never permanent) |
| `rs_seed_source_path(src, p)` | where plan row `p` sits in a local copy |

`rs_check_sport_interface()` also checks kinds: the three names that are text
must be one non-empty string, hosts a non-empty vector of non-empty strings,
attribution a named list of strings, the rest functions. A wrong kind stops
the load, before any request.

**A sport file must not redefine any name the core defines** (for example
`RS_MAX_CAP`, `RS_MIN_PAUSE`, `RS_NO_RUN_WINDOWS`, `RS_APPROVAL_OWNER` or any
core function); `test-research-store-core.R` fails if `store.R` does. **It must
call the approval check** (`rs_check_approval_gh()`, or pass it as `approve`)
for any per-study request: the core does not enforce approval by itself.

`store.R` must be loaded with `source("<path>/store.R")`. It loads the `core.R`
beside it and stops otherwise (loaded another way, or no `core.R` beside it),
so it can never pick up another checkout's core.

The wording of a "not published yet" failure is fixed in the core
(`not available yet (HTTP 404)`, in `failed.csv` and the log) while the rule is
the sport's `rs_not_yet()`. MLB's `completeness_report()` reads that wording.
It was left as it is, because changing it would change the failed list and
the report; a comment in both files names the coupling.

Beyond the interface, a sport file supplies what its CLI (`run_backfill.R`)
calls: planners returning `data.frame(source, season, rel_path, url, origin)`
(a planner never fetches), `parse_seasons()`, `run_backfill()`,
`seed_from_local()`, `build_derived_season()`, `completeness_report()`, and its
loader. A per-study request flow, if the sport has one, reads the file with
`rs_read_request_bytes()` and passes `rs_approval_line(study, sha256)` to its
`approve` function (default `rs_check_approval_gh()`), as `plan_statsapi_study()`
does.

Notes for the other sports, from their surveys (not verified here):
- **NFL** (one GitHub host, per-season release assets, some all-season files):
  `nflreadr` loaders download on their own, so the store must not call them;
  its planners list the release asset URLs and the core fetches the bytes
  (`http_get_curl()`), so each file's URL, SHA-256 and time are in the
  manifest. The validator reads the file as obtained (for `.rds`, `readRDS()`
  on a temp copy) and checks its columns, rows and season.
- **GitHub release downloads usually redirect** (survey, general knowledge, not
  checked). The core treats every 3xx as a permanent failure and follows none.
  A sport that needs release assets needs an owner-approved redirect rule (for
  example: follow one redirect, only to hosts in `RS_ALLOWED_HOSTS`). That is a
  core change, made once and copied to every repo, not a sport-file change.
- **WNBA:** `wehoop` turns a failed download into an empty table, so a loader
  call can "succeed" with nothing. Same rule as NFL: fetch the bytes, and the
  validator refuses a file with zero rows or missing columns.
- **NBA:** `hoopR` release `.rds` files, the same host family as WNBA; NBA and
  WNBA planners could be one near-identical table of release tag, file prefix
  and seasons.

### Proposal (not done): sharing the core with NBA, NFL and WNBA

1. Each sport repo gets a copy of `tools/research_store/core.R`, unchanged,
   and its own sport file, purity test (its own word list) and CLI.
2. Add `tools/research_store/core.R` to `SHARED_FILES` in the aggregator's
   `tools/check_shared_file_drift.mjs`. That check compares plain text of the
   subtree mirrors after replacing the sport name in any casing, so an R file
   works: the list already holds `R/gif_duration.R` and
   `R/media_generated_at.R`. `core.R` names no sport, so the copies must be
   byte-identical. The check skips a file present in fewer than two sports, so
   it can be added before the second copy exists.
3. Add `^(mlb|nba|nfl|wnba)/tools/research_store/core[.]R$` to the path filter
   in the aggregator's `check-shared-file-drift.yml`; its `--list` self-check
   (kailot-harris/front-office#446) fails when a listed file is not covered by the filter.
4. Not the core's test file: `test-research-store-core.R` holds MLB's word list
   and `MLB_PROJECT_DIR`, so each sport keeps its own.
5. Follow-up, not in this split: the core could enforce approval itself (for
   example, `run_fetch()` refusing a per-study plan row without an approval
   record), instead of trusting each sport file to call the check.
6. A core change is made in one repo's PR and copied to the other three
   unchanged; until all four match, the aggregator's drift check fails and
   names the repos that differ.

## 9. What needs the owner's permission before any request

The three terms pages (`retrosheet.org/notice.txt`, `retrosheet.org/downloads/csvdownloads.html`,
the `chadwickbureau/register` README) were read once on 2026-12-18 with the owner's
permission. Still needed:

| URL | Why | Size |
|---|---|---|
| `http://opendatacommons.org/licenses/by/1.0/` | Confirm the exact ODC-By attribution duty | small, not measured |
| Retrosheet data: `https://www.retrosheet.org/downloads/biodata.zip` and `https://www.retrosheet.org/downloads/<YYYY>/<YYYY>csvs.zip` for 2012-2025 (option A) | The history itself (15 requests) | 134,753,203 bytes in the local copy of 2026-12-08 |
| Chadwick data: `https://raw.githubusercontent.com/chadwickbureau/register/master/data/people-<0-9,a-f>.csv` | Player id mapping (16 requests) | 68,395,309 bytes in the local copy of 2026-12-08 |

The owner chose option C (seed from the local copy, no request), so the two data
rows above are needed only for a later refresh, each run with its own permission.

## 10. History of this design

- **First design:** backfilled every Stats API boxscore 2012-2026.
  - A 25-request pilot (2026-12-18, 23:46 UTC) measured 2.25 s a request and
    166 KB a boxscore, projecting about 35,700 requests and 6 GB.
  - The issue's first estimate of 10,000-12,000 requests matched the old
    research cache, which took only 2022-2026 from the Stats API (about 2,450 a
    season) and 2012-2021 from Retrosheet.
- **Why it was dropped:** the MLB notice permits non-bulk use only. The owner
  chose Retrosheet for history and small Stats API requests per study.
- **Leftovers:** the 25 pilot files stay in the worktree's ignored pilot cache.
  They are not part of the store. The reviewer's points that only concerned the
  Stats API backfill no longer apply: gzip and `fields=` trims of boxscores,
  per-run parse overhead, and the nightly schedule. The scheduled-task wrapper
  and the `--pilot-in-checkout` flag were removed.
