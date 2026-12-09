# Forecast ledger (contract v1)

Issue: #298 (SB-1), part of #297. The sport repos build their ledgers
against this contract.

- Schema: `schemas/forecast_ledger.schema.json`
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

The gate compares each ledger with the one currently on the live site
(read-only fetch). A 404 there means nothing was published yet, so only the
file's own rules apply.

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
| Deployed row removed or edited | Fail. |
| Deployed ledger unreadable (network, 5xx) | Warn; append-only part skipped, the rest still runs. |

`FORECAST_LEDGER_PREVIOUS_BASE` picks where the deployed ledger is read from:
the live site by default, any other base URL, a local folder laid out as
`<base>/<sport>/data/forecast_ledger.json`, or `none` to skip the
comparison.

Every key name also passes the betting-term gate (gate 4).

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

## Proposed, awaiting owner confirmation: `baseline_home_record`

Not confirmed by the owner yet. Must be identical in all four sports and
use only information available before the game.

1. Take each team's record before this game, shrunk toward .500 by adding
   5 wins and 5 losses: `p = (wins + 5) / (games + 10)`.
2. Combine the two with log5 for a neutral-site probability:
   `q = (p_home - p_home * p_away) / (p_home + p_away - 2 * p_home * p_away)`.
3. Shift it in log-odds space by the league's home advantage from the
   previous season: `baseline_home_record = logistic(logit(q) + h)`, where
   `h` is that advantage in log-odds. How `h` is measured (for example
   `logit` of the league's home win rate last season) is part of what the
   owner confirms.

The schema only checks that the value is a probability; it cannot check the
formula.

## Still open (owner)

- Confirm or change the `baseline_home_record` definition above.
- Minimum samples: 50 genuine games for skill figures, 10 games for the team
  section are proposed. They are scoreboard display rules; the ledger and
  the gate do not use them.
- Season rollover: v1 keeps the ledger cumulative (rows never disappear),
  and `season` is the current season. Whether a new season starts a fresh
  file instead is not decided.
