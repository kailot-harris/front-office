# Win Probability Added (contract v1)

Issue: #342 (WP-0), part of #333. The sport repos build their files against
this contract; NBA first (#343), then WNBA, NFL and MLB.

Win Probability Added (WPA) is the long-standing baseball name for a
player's share of the change in the team's win probability, play by play.
This is the site's own method, built on the site's own per-game win
probability curves. It does not use, copy or compare with any outside
provider's score.

- Schemas: `schemas/player_wpa.schema.json` (season),
  `schemas/wpa_game.schema.json` (per game)
- Check: `scripts/wpa_check.mjs`, run as gate 6 of
  `scripts/predeploy_gate.mjs` (the deploy gate)
- Tests and fixtures: `tools/test_wpa_contract.mjs`, `tools/fixtures/wpa/`

Values are in wins: `+0.25` means the team's chance of winning rose by 25
points while the player was credited. Claims stay descriptive: "added 1.8
wins of win probability while on the floor", "against this defence"; never
"caused", "won the game for".

## Files

Each sport publishes, under `web/public/data/` (on the site:
`<sport>/data/`):

| File | What |
| --- | --- |
| `player_wpa.json` | Season tally, one row per player per team. |
| `wpa_games/<game_id>.json` | One file per final game: player values, moment importance, excitement, biggest swing. Location proposed. |

All keys are required; no other keys are allowed. Times are UTC with a `Z`
suffix; dates are `YYYY-MM-DD`. `season` is `2026` or `2026-27`, the current
or most recently completed season.

### Season file: `player_wpa.json`

```json
{
  "schema_version": 1,
  "sport": "nba",
  "season": "2026-27",
  "generated_at": "2026-12-08T14:00:00Z",
  "through_date": "2026-12-07",
  "season_games": 82,
  "parts_available": { "offense": true, "defense_events": true, "defense_shared": true },
  "reliability": { "split_half_agreement": null, "sample_unit": "possessions", "sample_minimum": null },
  "teams": [ { "team": "DET", "games": 23, "wp_change": 2.41, "unattributed": -0.12 } ],
  "players": [
    {
      "player_id": "the id the sport app already uses",
      "player_name": "...", "team": "DET", "position": "G", "games": 22,
      "wpa_offense": 1.12, "wpa_defense_events": 0.31, "wpa_defense_shared": 0.18, "wpa_total": 1.61,
      "wpa_neutral_offense": 0.98, "wpa_neutral_defense_events": 0.27,
      "wpa_neutral_defense_shared": 0.2, "wpa_neutral_total": 1.45,
      "wpa_per_game": 0.0732, "season_share": 0.0196, "sample_count": 1650,
      "wpa_total_percentile_league": null, "wpa_total_z_league": null,
      "wpa_total_percentile_position": null, "wpa_total_z_position": null,
      "top_games": [ { "game_id": "401909088", "game_date": "2026-10-20", "wpa_total": 0.41 } ]
    }
  ]
}
```

| Key | Type | Rule |
| --- | --- | --- |
| `schema_version` | integer | Always `1`. |
| `sport` | string | `mlb`, `nba`, `nfl`, `wnba`; must match its folder. |
| `season`, `generated_at`, `through_date` | string | As above; `through_date` is the last game date included and not after `generated_at`. |
| `season_games` | integer | Regular-season games per team in the league (82, 162, 17, 44 ...). Added so `season_share` is defined in the file. |
| `parts_available` | object | Which parts the league can fill (see [Parts](#parts)). |
| `reliability` | object | Inputs to the reliability rule (see [Ranking](#percentile-z-score-and-ranking)). |
| `teams[]` | object | `team`, `games`, `wp_change`, `unattributed`. |
| `players[].player_id`, `player_name`, `team`, `position` | string | Ids and position labels the sport app already uses. `team` must be in `teams`. |
| `players[].games` | integer | Games for this team, 1 or more, not more than the team's. |
| `players[].wpa_offense`, `wpa_defense_events`, `wpa_defense_shared` | number or null | The three parts. `null` only for a part the league cannot fill. |
| `players[].wpa_total` | number | Sum of the three parts (null counts as 0). |
| `players[].wpa_neutral_*` | number or null | Same four keys, valued as if every moment mattered equally (see [Neutral value](#neutral-value)). |
| `players[].wpa_per_game` | number | `wpa_total / games`. |
| `players[].season_share` | number | `wpa_total / season_games`, so leagues of different length can be compared. |
| `players[].sample_count` | integer or null | Player's sample in `reliability.sample_unit`. |
| `players[].wpa_total_percentile_league`, `_z_league`, `_percentile_position`, `_z_position` | number or null | Pending #344 (see below). |
| `players[].top_games[]` | object | `game_id`, `game_date`, `wpa_total`; largest first, at most 5 (proposed) and at most `games`. |

### Per-game file: `wpa_games/<game_id>.json`

```json
{
  "schema_version": 1, "sport": "nba", "season": "2026-27",
  "game_id": "401909088", "game_date": "2026-10-20", "generated_at": "2026-12-08T14:00:00Z",
  "home_team": "DET", "away_team": "BOS",
  "parts_available": { "offense": true, "defense_events": true, "defense_shared": true },
  "home_wp_start": 0.6, "home_wp_end": 1, "neutral_importance_floor": 0.1,
  "teams": [
    { "team": "DET", "side": "home", "wp_change": 0.4, "unattributed": -0.06 },
    { "team": "BOS", "side": "away", "wp_change": -0.4, "unattributed": -0.05 }
  ],
  "players": [ { "player_id": "...", "player_name": "...", "team": "DET", "position": "G",
                 "wpa_offense": 0.3, "wpa_defense_events": 0.05, "wpa_defense_shared": 0.02, "wpa_total": 0.37,
                 "wpa_neutral_offense": 0.25, "wpa_neutral_defense_events": 0.04,
                 "wpa_neutral_defense_shared": 0.02, "wpa_neutral_total": 0.31 } ],
  "moment_importance": {
    "reference": 0.0125, "peak": 4.0, "peak_order": 455,
    "moments": [ { "order": 0, "period": 1, "clock_sec": 720, "home_wp": 0.62, "importance": 0.8 } ]
  },
  "excitement": { "total_movement": 1.24, "lead_changes": 4 },
  "biggest_swing": { "order": 455, "period": 4, "clock_sec": 5, "home_wp_before": 0.3, "home_wp_after": 0.85,
                     "home_wp_change": 0.55, "team": "DET", "player_ids": ["..."], "description": "play text" }
}
```

| Key | Rule |
| --- | --- |
| `game_id` | The id the sport app already uses; the file is named `<game_id>.json`. |
| `home_wp_start` | Home win probability before the first play (the curve's pregame value), 0 to 1. |
| `home_wp_end` | Final result from the home side: `1`, `0`, or `0.5` for a tie. |
| `teams[]` | Exactly one `home` and one `away` row. `wp_change` is `home_wp_end - home_wp_start` for home and its negative for away. |
| `players[]` | Same value keys as the season rows. `team` is the home or away code. |
| `moment_importance` | See [Moment importance](#moment-importance). |
| `excitement` | See [Game excitement](#game-excitement). |
| `biggest_swing` | See [Biggest swing play](#biggest-swing-play). `null` only if the curve never moves. |

## Rules

### Sum to team

**Player values in a game sum to the team's win-probability change, to
rounding.** For each team in each game:

    sum over the team's players of wpa_total  +  unattributed  =  wp_change

where `wp_change = home_wp_end - home_wp_start` for the home team and the
negative of that for the away team. Every play's change is credited in full
to both sides: if a play moves the home team's chance by `+d`, home players
(and home `unattributed`) share `+d` and away players (and away
`unattributed`) share `-d`. Each team's `wpa_total` over a game is therefore
the result minus the pregame expectation, and over a season it is wins
above the pregame expectation.

The season file carries the same rule over the season totals: per team,
the players' `wpa_total` plus `teams[].unattributed` equals
`teams[].wp_change`.

**Rounding.** Values may be rounded to 4 decimals. A sum of `n` published
values may then be off by up to `n` half-units of the 4th decimal; the gate
allows exactly that (`tolerance(n) = n * 0.00005`), counting each player
total, `unattributed` and `wp_change` as one term. The same applies to
`wpa_total` against its parts, `wpa_per_game` and `season_share`.

The neutral values do **not** sum to the team (each play is rescaled by its
importance), so the rule applies to `wpa_*`, not `wpa_neutral_*`.

### Plays with no named player

Some plays name nobody: timeouts, period ends, team rebounds, shot-clock
and other team violations, clock running out, some penalties. Their change
is never dropped and never handed to one player.

1. If the league knows who was on the field or floor for that play, the
   change goes to those players in equal shares as `wpa_defense_shared`
   (defending side) or the offensive side's shared part (proposed: counted
   in `wpa_offense`, split equally among the five, nine or eleven on the
   field).
2. Otherwise it goes to the team's `unattributed` value, which is published
   in both files so the sum still closes and readers can see how much of a
   team's change is not credited to anyone.

### Parts

- `wpa_offense`: change credited to the players named on a play for the
  side with the ball (or at bat).
- `wpa_defense_events`: change credited to defenders named on a play (steal,
  block, defensive rebound, tackle, sack, pass defended, forced fumble,
  fielder making the out ...).
- `wpa_defense_shared`: the rest of the defending side's change, shared
  equally among the defenders on the floor or field. Shown as a separate
  part (owner decision on #333).

How much of a play goes to named defenders versus the shared part is the
method's job (#343) and is listed below as open. The contract only fixes
that the three parts add up to `wpa_total`.

`parts_available` says which parts a league can fill. A part marked `false`
is `null` in every row of both files; a part marked `true` is a number in
every row. A league that cannot see who is on the field sets
`defense_shared: false`; that change then goes to `unattributed`.

### Moment importance

**Moment importance** is how far the next play could move win probability,
relative to an average play:

    importance = expected |change in home win probability on the next play|
                 / reference

where `reference` is the league-season average of that expected absolute
change over all plays. An average moment is `1.0`; a tie game with seconds
left is far above it, a blowout far below. It is published for every moment
in `moment_importance.moments[]` (the importance of the moment *before*
the play, with `home_wp` after it), with the game's `peak` and the `order`
of the peak moment. How the expected change is estimated is per sport
(#343 for NBA); the shape is shared.

### Neutral value

The **neutral value** of a play is the same play valued as if every moment
mattered equally:

    neutral change = change / max(importance, neutral_importance_floor)

`wpa_neutral_*` are the sums of neutral changes, credited by the same rules
as the regular values. A late, close-game basket counts the same as the
same basket in the first minute. The floor stops garbage-time plays with
near-zero importance from being blown up; `0.1` is proposed and the value
used is published in each game file.

### Game excitement

**Game excitement** is the total movement of the win-probability curve:

    total_movement = sum over moments of |home_wp(after) - home_wp(before)|

starting from `home_wp_start`, plus `lead_changes`, the number of times the
curve crosses 0.5 (a moment at exactly 0.5 keeps the previous side). This
is the same definition as the live excitement index already on the NBA and
NFL boards (`web/lib/live/excitement.ts`), applied to the archived curve.

### Biggest swing play

The moment with the largest absolute change in `home_wp`: its `order`,
`period`, `clock_sec`, `home_wp_before`, `home_wp_after`, `home_wp_change`,
the `team` whose chance went up, the named `player_ids` and the play text.

### Percentile, z-score and ranking

Each player row carries a percentile and a z-score of `wpa_total` within the
league (`_league`) and within the league and position (`_position`).

**Pending #344 (ZS-1).** The exact convention (plain or transformed
z-score, which transform, percentile method, minimums for the peer group)
is not written yet. Until it is, publishers leave all four `null`. The
field names are fixed here so the convention can fill them without a
schema change.

The owner's reliability rule (2026-12-09) is enforced now: percentile and
z-score are set only when `reliability.split_half_agreement` is 0.7 or
higher, and only for players with `sample_count` at or above
`reliability.sample_minimum` (minimums from the existing study method, #335).
Below 0.7 the values stay `null`; from 0.5 to 0.7 the page shows the stat
greyed and unranked as an "early read" with its sample count, and below 0.5
hides it. Percentile is shown; the z-score goes in the tooltip and detail
panel.

## What the gate does

For each of `mlb`, `nba`, `nfl`, `wnba`:

| Situation | Result |
| --- | --- |
| No `player_wpa.json` and no `wpa_games/` | Warn, pass (no sport publishes yet). |
| Only one of the two | Check it, warn about the other. |
| Schema violation | Fail. |
| Parts do not add up, or `parts_available` not respected | Fail. |
| Sum to team broken (game or season) | Fail. |
| Excitement, peak importance or biggest swing do not match the moments | Fail. |
| `wpa_per_game` or `season_share` do not match `wpa_total` | Fail. |
| Percentile or z-score set while the reliability rule says unranked | Fail. |

Every key name also passes the banned-word gate (gate 4), which scans the
published WPA files with the rest of `web/public/data/` and, since #342,
the contract schemas under `schemas/`.

## For sport repos (#357)

The same check runs against one sport repo checkout, outside this repo:

```sh
node <front-office>/scripts/wpa_check.mjs --sport nba --repo <path-to-sport-repo-root>
```

It reads `<repo>/web/public/data/player_wpa.json` and
`<repo>/web/public/data/wpa_games/*.json`, finds the schemas relative to the
script (`../schemas/player_wpa.schema.json`,
`../schemas/wpa_game.schema.json`), and exits non-zero on failure (2 on bad
arguments). Without `--repo`, `node scripts/wpa_check.mjs [rootDir]` checks
all four sports in the aggregator layout, as the deploy gate does.

Pin the script and schemas the same way as the forecast ledger check: fetch
them from front-office at a full 40-character commit SHA, or vendor them
with a `SHA256SUMS` file checked by `sha256sum -c`. Keep `scripts/` beside
`schemas/`. See "For sport repos" in `docs/forecast-ledger.md`.

## What each league can fill today

Read from the aggregator's read-only mirrors on 2026-12-09. None of the four
has a `wp_curves/` folder; the per-game win probability curves the issue
refers to are the game-flow archives in `web/public/data/flow/`.

| League | Per-play win probability | Named players | On-floor / on-field players | Can fill today | Cannot fill today |
| --- | --- | --- | --- | --- | --- |
| NBA | Yes. `flow/` has 342 final 2026-27 games, every play with `homeWp` (the live companion's possession-aware formula, `web/lib/flow/nbaArchive.ts`, `R/live_wp.R`). | Yes: `athleteIds`, `nba.athleteNames`, `nba.athleteSides` (shooter, assister, stealer, blocker, rebounder). About 8% of plays name nobody (timeouts, team rebounds, period ends). | Not published, but `Substitution` plays (23,335) let lineups be rebuilt; `R/clutch_dwpa.R` already builds stint lineups for clutch dWPA. | Offence, defence events, defence shared, unattributed, moment importance, excitement, biggest swing, neutral values. Positions from `games/<id>.json` box scores (same ESPN ids). | Percentile and z-score (pending #344); reliability minimum (pending #335). |
| NFL | Yes. `flow/` has 193 final 2026 games, every play with `homeWp` from the situation model (`web/lib/live/playWp.ts`, `live_wp_model.json`, status shipped). | Yes: `nfl.participants` with roles (passer, rusher, receiver, tackler, sackedBy, passDefender, forcedBy, recoverer, kicker, returner ...). About 16% of plays name nobody (timeouts, period ends, some penalties). | No. The feed lists only players involved in each play, not the 22 on the field. | Offence, defence events, unattributed, moment importance, excitement, biggest swing, neutral values. | `wpa_defense_shared` (set `parts_available.defense_shared: false`). Positions need the ESPN id to GSIS id join (flow uses ESPN ids; `games/` box scores use GSIS ids; the R crosswalk is in `config.R` / `player_id_crosswalk.R`). Percentile and z-score (pending #344). |
| WNBA | No. No `flow/` or `wp_curves/` folder and no in-game win probability model in the repo. | ESPN play-by-play is cached by `pbp_engine.R` (`wehoop::load_wnba_pbp()`, 2026 season included), with `athlete_id_1..3`. Not published. | Not in `pbp_engine.R`; lineups exist only in `rapm_engine.R`'s possession feed. | Nothing yet. | Everything until an in-game model and per-game curves exist (the NBA formula is the natural port). |
| MLB | No site-own curve. No `flow/` or `wp_curves/` folder. | Statcast pitch cache (`mlb_ingest.R`, `cache/ingest/statcast_pitches_<season>.rds`) names batter and pitcher; whether fielder ids are kept was not checked in the mirror. | Not checked (see left). | Nothing yet. | Everything until the site builds its own base-out-inning-score model. Do not use the existing `wpaTotal` in `clutch_leverage_metrics.json` (outside provider's value or a wOBA stand-in), MLB's own win-probability feed, or Statcast's win-expectancy columns: they are not the site's method. |

## Additions to the list in #342

1. `season_games` (season file) so `season_share` is defined inside the file.
2. `teams[]` with `wp_change` and `unattributed` in both files, so the
   sum-to-team rule can be checked and plays with no named player have a
   home.
3. `parts_available`, so a league that cannot fill a part says so instead
   of publishing zeros.
4. `reliability` and `sample_count`, the inputs to the owner's
   reliability rule.
5. `home_wp_start`, `home_wp_end`, `neutral_importance_floor` and
   `moment_importance.reference` in the game file, so every published
   number can be rechecked from the file.

## Proposed, awaiting owner confirmation

- Per-game file location `wpa_games/<game_id>.json`.
- Plays with no named player: equal shares among the players on the field
  when known, otherwise the team's `unattributed` value.
- Offensive share of such plays counted in `wpa_offense`.
- Split between named defenders (`wpa_defense_events`) and the shared part
  on a play that names a defender (method detail for #343).
- `neutral_importance_floor` of `0.1`.
- One row per player per team for traded players.
- `top_games` limited to 5.
- Rounding to 4 decimals and the tolerance above.
- Percentile and z-score convention: pending #344. Sample unit and minimum:
  pending #335.
