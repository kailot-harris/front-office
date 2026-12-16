# Forecast ledger (contract v1)

Issue: #298 (SB-1), part of #297. The sport repos build their ledgers
against this contract.

- Schema: `schemas/forecast_ledger.schema.json`
- Corrections schema: `schemas/forecast_ledger_corrections.schema.json`
  (#355)
- Check: `scripts/forecast_ledger_check.mjs`, run as gate 5 of
  `scripts/predeploy_gate.mjs` (the deploy gate)
- Tests and fixtures: `tools/test_forecast_ledger.mjs`,
  `tools/fixtures/forecast_ledger/`

## File

Each sport publishes one file at `web/public/data/forecast_ledger.json`
(in the aggregator: `<sport>/web/public/data/forecast_ledger.json`; on the
site: `<sport>/data/forecast_ledger.json`).

```json
{
  "schema_version": 1,
  "sport": "nba",
  "season": "2026-27",
  "generated_at": "2026-12-08T14:05:00Z",
  "rows": [
    {
      "game_id": "the id the sport app already uses",
      "game_date": "2026-12-08",
      "game_start": "2026-12-09T00:30:00Z",
      "home_team": "BOS",
      "away_team": "NYK",
      "kind": "genuine",
      "forecast_generated_at": "2026-12-08T14:05:00Z",
      "home_win_probability": 0.64,
      "baseline_coin_flip": 0.5,
      "baseline_home_record": 0.58,
      "home_won": null
    }
  ]
}
```

| Key | Type | Rule |
| --- | --- | --- |
| `schema_version` | integer | Always `1`. |
| `sport` | string | `mlb`, `nba`, `nfl` or `wnba`; must match the folder it is published from. |
| `season` | string | `2026` or `2026-27`. |
| `generated_at` | string | When the file was written. UTC with `Z`. |
| `rows[].game_id` | string | Non-empty; the id the sport app already uses. |
| `rows[].game_date` | string | `YYYY-MM-DD`. |
| `rows[].game_start` | string | Scheduled start, UTC with `Z`. |
| `rows[].home_team`, `away_team` | string | Non-empty team codes the app already uses; must differ. |
| `rows[].kind` | string | `genuine` or `backtest`. |
| `rows[].forecast_generated_at` | string | When the model wrote the forecast, UTC with `Z`. |
| `rows[].home_win_probability` | number | Strictly between 0 and 1. |
| `rows[].baseline_coin_flip` | number | Always `0.5`. |
| `rows[].baseline_home_record` | number | Strictly between 0 and 1. Definition below (proposed). |
| `rows[].home_won` | boolean or null | `null` until final, then `true` or `false`. |

All keys are required, in the file and in every row. No other keys are
allowed. Times look like `2026-12-09T00:30:00Z` (fractional seconds are
allowed; offsets such as `-05:00` are not).

## Rules

**Genuine timestamp.** A row is `genuine` only if `forecast_generated_at` is
strictly before `game_start`. The timestamp is the only proof; no commit
links or outside evidence. Anything reconstructed after the start is
`backtest` (hindsight) and is shown beside the headline record, not in it.

**One row per game per kind.** `(game_id, kind)` is unique. A game can have
one genuine and one backtest row.

**Append-only.** Once a row has been deployed:

- it may never disappear;
- only `home_won` may change, and only from `null` to `true` or `false`;
- `home_win_probability`, `forecast_generated_at` and every other key are
  never rewritten. If the model reruns before the game, keep the first
  forecast.

The only exception is an owner correction (see "Corrections" below).

The gate compares each ledger with two earlier versions (#356):

- the one currently on the live site (read-only fetch). A 404 there means
  nothing was published yet;
- the versions in git at `HEAD` and up to 20 first-parent commits before
  it (`FORECAST_LEDGER_GIT_DEPTH`), read with `git`, no network. In the
  aggregator these are the subtree-pull commits on `main`;
  `deploy.yml` checks out 30 commits for this.

If one of the two cannot be read, the gate warns and relies on the other.
If neither can be read, the gate fails. When nothing was published or
committed before, only the file's own rules apply.

**Postponed games** keep their row. `game_start` (and `game_date` with it)
may move only while the game has no result and only if
`forecast_generated_at` still precedes the new `game_start`. The gate allows
this but prints a warning; mention it in the PR. Otherwise leave the row as
is.

**Sanity rules.** No `forecast_generated_at` may be later than the file's
`generated_at`, and `home_won` may only be set once `game_start` is at or
before `generated_at`.

## What the gate does

For each of `mlb`, `nba`, `nfl`, `wnba`:

| Situation | Result |
| --- | --- |
| No ledger, none deployed | Warn, pass (until all four publish). |
| No ledger, but one is deployed | Fail (removed ledger). |
| Schema or rule violation | Fail. |
| Deployed row removed or edited, no matching correction | Fail. |
| Deployed row removed or edited, matching correction | Pass; the correction is printed. |
| Correction changes `home_win_probability` or `forecast_generated_at` on a genuine row | Fail. |
| Withdrawn row still (or again) in the ledger | Fail. |
| Live site unreadable (network, 5xx), git history readable | Warn; compared with git only. |
| Git history unreadable (no checkout, depth 1), live site readable | Warn; compared with the live site only. |
| Live site and git history both unreadable | Fail. |

The gate prints each correction it applied and the number of withdrawn
rows per sport (`withdrawn` in the result of `checkForecastLedgers` and
`checkSportLedger`; `countWithdrawn()` reads it from a corrections list).
The track record page (#299) showed that count; it was withdrawn on 2026-12-10, so the count is printed by the gate only until a replacement exists.

`FORECAST_LEDGER_PREVIOUS_BASE` picks where the deployed ledger is read from:
the live site by default, any other base URL, a local folder laid out as
`<base>/<sport>/data/forecast_ledger.json`, or `none` to skip the
comparison.

Every key name also passes the betting-term gate (gate 4).

## Corrections (#355)

A wrong deployed row (a bad `game_id`, a result the league later changed, a
duplicated game) would otherwise block every deploy. The way out is one
reviewed commit to a corrections file.

**Only the owner adds entries. Agents never do**, not even when a deploy is
blocked: report the row and let the owner decide.

The file sits in the sport repo at `data/forecast_ledger_corrections.json`
(in the aggregator: `<sport>/data/forecast_ledger_corrections.json`; it is
not published to the site). A missing file means no corrections.

```json
{
  "schema_version": 1,
  "sport": "nba",
  "corrections": [
    {
      "game_id": "0022600123",
      "kind": "genuine",
      "action": "edit",
      "changes": { "home_won": { "old": true, "new": false } },
      "reason": "The league changed the result after a protest.",
      "date": "2026-12-10",
      "approved_by": "owner"
    },
    {
      "game_id": "0022600124",
      "kind": "backtest",
      "action": "withdraw",
      "reason": "Duplicate row for the same game.",
      "date": "2026-12-10",
      "approved_by": "owner"
    }
  ]
}
```

| Key | Rule |
| --- | --- |
| `game_id`, `kind` | The row as it was deployed. |
| `action` | `edit` (the row stays, with the listed fields changed) or `withdraw` (the row leaves the ledger). |
| `changes` | Edit only: each changed field with its deployed (`old`) and corrected (`new`) value. Not allowed on a withdrawal. |
| `reason` | Why, in plain words. |
| `date` | Day the owner approved it, `YYYY-MM-DD`. |
| `approved_by` | Who approved it. |

Rules the gate enforces:

- An edited or removed row passes only when an entry matches it: same
  `game_id` and `kind`, and every `old` value equals the earlier version.
  The changed row must then carry the `new` values, and every other field
  still follows the append-only rules. Entries apply in file order, so a
  later entry may build on an earlier one; an entry already reflected in
  the earlier version does nothing.
- A genuine row's `home_win_probability` and `forecast_generated_at` can
  never be corrected; such a row can only be withdrawn. A backtest row can
  never become genuine.
- A withdrawn `(game_id, kind)` may not come back into the ledger.
- Withdrawn rows are counted per sport and printed by the gate (the track record page that showed them was withdrawn 2026-12-10).
- Both comparisons (live site and git) honor the corrections file.
- Keep entries forever; they are the record of what changed.

## For sport repos (#357)

The same check runs against one sport repo checkout, outside this repo:

```sh
node <front-office>/scripts/forecast_ledger_check.mjs --sport nba --repo <path-to-sport-repo-root>
```

It reads `<repo>/web/public/data/forecast_ledger.json`, the corrections file
at `<repo>/data/forecast_ledger_corrections.json` and archives under
`<repo>/data/forecast_ledger_archive/`, compares with the live site and with
the sport repo's own git history, and exits non-zero on failure (2 on bad
arguments). The schemas are found relative to the script, at
`../schemas/`. Without `--repo`, `node scripts/forecast_ledger_check.mjs
[rootDir]` checks all four sports in the aggregator layout, as the deploy
gate does. In CI, check out enough history (for example `fetch-depth: 30`).

Pin the scripts; never run front-office `main` directly. Either:

1. **Fetch at a pinned commit.** Download the files from
   `https://raw.githubusercontent.com/kailot-harris/front-office/<sha>/`,
   where `<sha>` is a full 40-character commit SHA kept in the sport repo,
   into a folder that keeps `scripts/` and `schemas/` side by side:
   `scripts/forecast_ledger_check.mjs`,
   `schemas/forecast_ledger.schema.json`,
   `schemas/forecast_ledger_corrections.schema.json` (and for gate 6,
   `scripts/wpa_check.mjs`, `schemas/player_wpa.schema.json`,
   `schemas/wpa_game.schema.json`). Bump the SHA on purpose, in its own
   commit.
2. **Vendor with a hash check**, as the theme files are: commit the same
   files under, say, `tools/front-office/` (again `scripts/` beside
   `schemas/`) with a `SHA256SUMS` file, and run
   `sha256sum -c SHA256SUMS` before the check so a local edit fails loudly.

Both scripts are plain Node 22 with no packages; the ledger check also
needs `git` on the PATH for the git comparison.

## Changes from the proposed v1 in #298

The sport repos should follow these:

1. All keys required in the file and in each row; no extra keys.
2. `schema_version` is the integer `1`; `sport` is one of the four codes and
   must match its folder.
3. `season` must look like `2026` or `2026-27`.
4. Times must be UTC with a `Z` suffix; offsets are rejected.
5. `home_win_probability` and `baseline_home_record` must be strictly between
   0 and 1 (0 and 1 are rejected). `baseline_coin_flip` must be exactly 0.5.
6. `baseline_home_record` must be a number, not `null`. Because rows are
   append-only, a row published with `null` could never be filled in later.
7. `home_team` and `away_team` must differ.
8. "Before `game_start`" means strictly before; equal timestamps are late.
9. No forecast may be newer than the file's `generated_at`, and no result may
   be set before `game_start`.
10. Rows are keyed by `(game_id, kind)` for the append-only check.
11. A postponed game may also change `game_date` together with
    `game_start`, under the same condition. A final game's start never moves.
12. A ledger that was deployed may not be deleted.

## `baseline_home_record` (confirmed by the owner, 2026-12-09)

Identical in all four sports, using only information available before the
game.

1. Take each team's record before this game, shrunk toward .500 by adding
   5 wins and 5 losses: `p = (wins + 5) / (games + 10)`. "Before this game"
   means regular-season games that were final before `game_start`; a tie
   counts as half a win and half a loss.
2. Combine the two with log5 for a neutral-site probability:
   `q = (p_home - p_home * p_away) / (p_home + p_away - 2 * p_home * p_away)`.
3. Shift it in log-odds space by the league's home advantage from the
   previous season: `baseline_home_record = logistic(logit(q) + h)`, where
   `h = logit(league home win share last regular season)`, ties left out.
4. Playoff games use the regular-season record carried in plus the playoff
   games played so far.

The schema only checks that the value is a probability; it cannot check the
formula.

## Season rollover (confirmed by the owner, 2026-12-09)

One season per published file. When a new season starts, the sport repo:

1. copies the finished season's ledger, unchanged, to
   `<sport>/data/forecast_ledger_archive/forecast_ledger_<season>.json` and
   commits it (the archive is not published to the site);
2. starts `web/public/data/forecast_ledger.json` over with the new `season`.

The gate allows this only when the archive for the deployed season is present
and passes the same append-only check the published file would have: every
deployed row is there, and only `home_won` may have gone from `null` to a
result. `season` may never go backwards.

## Other owner decisions (2026-12-09)

- **NFL ties** stay ungraded: `home_won` stays `null` and the game is not
  scored.
- **MLB** logs a genuine forecast only within 36 hours of first pitch, and
  counts a result toward a team's record only if that game's first pitch was
  at least 4 hours before the forecast (the data has no game end times).

## Still open (owner)

- Minimum samples: 50 genuine games for skill figures, 10 games for the team
  section are proposed. They are scoreboard display rules; the ledger and
  the gate do not use them.
