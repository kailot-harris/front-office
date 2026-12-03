# Rotation analysis: JSON contract

Issue: NBA_analytics#295 (C0), part of the rotation analysis epic #294.

This is the contract between the R pipeline (writes the files) and the web app
(reads them). The R track (R1 to R6) and the web track (W1 to W5) build against
it in parallel. Changing a field means changing all four of these together:

- zod schemas: `web/tests/contracts/schemas.ts` (`Rotation*Schema`, `ROTATION_STAT_KEYS`)
- TypeScript types: `web/lib/types.ts` (`Rotation*`)
- invariant tests: `web/tests/contracts/rotations.contract.test.ts`
- constants: the `ROTATION_*` block in `config.R`

Every schema is `.strict()`: an unexpected key fails validation.

## Files

All files live under `web/public/data/rotations/`. Team codes in file names are
lower case (`nyk`, `lal`); inside files they are the upper-case codes used
everywhere else on the site. Season labels look like `2026-27`. The current
season is `season_label(CURRENT_SEASON)` in `config.R`. Every file is published
for the current season only: the rotation stage (`build_rotation_dataset.R`)
builds no other season, and after a team's current-season files are published
it deletes that team's `<team>_stints_<season>.json` files of any other season.
A team whose stage run failed keeps all of its old files until its next
successful run.

| File | One per | Seasons |
|---|---|---|
| `rotations/<team>_stints_<season>.json` | team | current season only |
| `rotations/<team>_cards.json` | team | current season only |
| `rotations/<team>_estimates.json` | team | current season only |
| `rotations/<team>_map.json` | team | current season only |
| `rotations/index.json` | site | - |

Teams with live rotation pages are `ROTATION_PILOT_TEAMS` in `config.R`: all 30
teams (`ROTATION_ALL_TEAMS`; the name is kept from the two-team pilot so the
contract does not change). The daily stage writes every team's files; a team
whose first build fails has no files until a later run succeeds. The test-only
fixtures are described at the end.

## Common field types

| Type | Format |
|---|---|
| player id | ESPN athlete id as a digit string, e.g. `"3934672"` |
| game id | ESPN game id as a digit string |
| stint id | `"<game_id>-<period>-<n>"`, `n` counting stints within the period from 1. Stable across runs (the cache's integer `stint_id` is a factor index and is not). |
| date | `YYYY-MM-DD` |
| `generated_at` | ISO 8601 date-time, UTC |
| season | `YYYY-YY` |

## 1. `rotations/<team>_stints_<season>.json`

The raw material for the explorer (browser-side unadjusted splits) and the input
the models are fitted on. Top level:

| Field | Type | Meaning |
|---|---|---|
| `team` | team code | The team this file is about. Every count below is from this team's side. |
| `season` | season | |
| `generated_at` | date-time | |
| `players` | array | The season roster: everyone who appears in a `lineup`. |
| `games` | array | Every game the team played in the season so far. |
| `stints` | array | Every stint in those games, in game then clock order. |

`players[]`: `player_id`, `player_name`, `position` (granular form such as `PG`,
`SF`, `PF/C`; null when unknown, never a guessed value).

`games[]`:

| Field | Meaning |
|---|---|
| `game_id`, `game_date` | |
| `opponent` | Opponent team code. |
| `is_home` | True when this team was at home. |
| `periods` | 4 plus the number of overtimes. Game length in minutes is `48 + 5 * (periods - 4)`. |
| `team_points`, `opponent_points` | Final score from this team's side. |

`stints[]`: a span with both five-man units unchanged, cut at every substitution
and every period boundary.

| Field | Meaning |
|---|---|
| `stint_id`, `game_id`, `game_date` | |
| `period` | 1 to 4, then 5, 6, ... for overtimes. |
| `start_clock`, `end_clock` | Elapsed game seconds since the opening tip: 0 at tip, 720 per regulation period, 300 per overtime (2880 = end of regulation). `start_clock < end_clock`, both inside the stint's period. |
| `minutes` | `(end_clock - start_clock) / 60`. |
| `possessions` | This team's offensive possessions in the stint (may be fractional if the estimate is). |
| `team_points`, `opponent_points` | Points scored during the stint. |
| `team_margin` | `team_points - opponent_points`, **already corrected to this team's side** (see below). |
| `opponent` | Opponent team code. |
| `lineup` | This team's five player ids. |
| `player_counts` | Five objects, one per player, **in the same order as `lineup`**. |
| `oreb_chances` | This team's missed shots available to rebound (the OREB rate denominator). |
| `dreb_chances` | The opponent's missed shots available to rebound (the DREB rate denominator). |
| `opponent_shooting` | `fga`, `fgm`, `fg3a`, `fg3m`, `fta`, `ftm` for the opponent during the stint. |

`player_counts[]`: that player's own events during the stint. Shots are split
into three zones that add up to all field goals: `rim` (restricted area), `mid`
(every other two), `three`.

`player_id`, `fga_rim`, `fgm_rim`, `fga_mid`, `fgm_mid`, `fga_three`,
`fgm_three`, `fta`, `ftm`, `ast`, `tov`, `oreb`, `dreb`.

### The `team_margin` flip

In `cache/stint_lineups.rds`, `net_points` is the **home team's** margin for the
stint, by design: every row of a stint carries the same value whichever side the
player is on. The stint exporter (R2, #299) must write `team_margin` from the
file's team's side: `team_margin = net_points` when `is_home` is true, and
`team_margin = -net_points` for away games. A publish that leaves an away
stint's margin unflipped makes every away split read backwards. The contract
test catches this because `team_margin` must equal
`team_points - opponent_points`, and those two are counted from the events.

### A miss and its rebound share a stint

Events are placed in stints by `join_events_to_stints()` in
`build_rotation_events.R`. Two steps decide where each event lands:

1. **Boundary repair** (per event). When play order puts an event in a stint
   whose five does not hold the player it names, and the event sits on a
   boundary where two stints meet at the same clock, the event moves to the
   neighbouring stint at that clock whose five does hold the player. This
   covers events the feed logs on the wrong side of a substitution.
2. **Pair rule** (applied after the repair). A missed shot and the rebound of
   that miss always land in the same stint. The ball is live between them, so
   no real substitution can come in between. `classify_game_events()` records
   each rebound's `rebound_of` (the `game_play_number` of the miss it follows).
   The pair goes to the earlier of its two stints whose five holds both the
   shooter and the rebounder, and whose clock span holds both events. If that
   fails, it goes to the later stint. If neither stint fits, the pair stays
   split and the whole game is left out of the export with the reason
   "rebound(s) not in the stint of the miss they follow". No event is dropped,
   moved to a stint that does not contain its player, or recounted.

**Why the pair rule exists (2026-12-02).** HOU vs SAS on 2026-10-23
(game 401909096), Q2 at 4:13: after a timeout and an overturned coach's
challenge, the feed logged three substitutions (one took the HOU rebounder out)
and only then the SAS missed layup (play 192) and the HOU defensive rebound
(play 193). Row order, `game_play_number` and `sequence_number` all agree on
that order, so re-sorting does not help. The boundary repair moved the rebound
back to the rebounder's earlier stint. The miss stayed in the later stint,
because the shooter was in both fives. The earlier stint then had 3 HOU
defensive rebounds against 2 SAS misses, and failed the contract invariant
`dreb <= dreb_chances`.

The same pattern is common with free throws. The feed often logs a
substitution between the last free throw and its rebound. Adding the rule moved
722 of 20,834 stints (all 30 teams, 2026-27 to date), all in adjacent pairs.
Per-game and per-player totals did not change.

**Checks.** The R file checks (`rotation_file_checks.R`) now test every per-stint
invariant that the web contract (`web/tests/contracts/rotationInvariants.ts`)
tests, including `oreb <= oreb_chances <= misses` and
`dreb <= dreb_chances <= opponent misses`. A team whose files break one of them
fails inside the rotation stage and keeps its last good files; it does not
pass R and then block the whole publish at assertion G. The regression test is
`tests/test_rotation_boundary.R`, on real fixture data from that game
(`tests/fixtures/rotation_boundary_{pbp,box}.csv`).

### How the 11 stats come from the counts

The explorer and the models compute every stat from these counts; no rate is
stored. With team totals summed over the five players of the stints in a split
(`FGA = fga_rim + fga_mid + fga_three`, likewise `FGM`, `3PM = fgm_three`):

| Stat key | Name | Formula | Unit |
|---|---|---|---|
| `net_rating` | Net rating | `100 * (team_points - opponent_points) / possessions` | points per 100 possessions |
| `off_rating` | Offensive rating | `100 * team_points / possessions` | points per 100 possessions |
| `def_rating` | Defensive rating | `100 * opponent_points / possessions` (lower is better) | points per 100 possessions |
| `ast_rate` | Assist rate | `100 * AST / FGM` | percent |
| `ts_pct` | True shooting % | `100 * PTS / (2 * (FGA + 0.44 * FTA))` | percent |
| `shot_mix` | Shot mix | `100 * (fga_rim + fga_three) / FGA` (rim-or-three share) | percent |
| `tov_rate` | Turnover rate | `100 * TOV / (FGA + 0.44 * FTA + TOV)` | percent |
| `oreb_rate` | Offensive rebound rate | `100 * OREB / oreb_chances` | percent |
| `dreb_rate` | Defensive rebound rate | `100 * DREB / dreb_chances` | percent |
| `usage` | Usage | for one player: `100 * (fga + 0.44 * fta + tov) / (team FGA + 0.44 * team FTA + team TOV)` over the same stints | percent |
| `opp_efg_pct` | Opponent eFG% while on the floor | `100 * (opp fgm + 0.5 * opp fg3m) / opp fga` (lower is better) | percent |

Card values (`adjusted`, `raw`, interval) use these units: differences in
points per 100 possessions for the ratings, percentage points for the rest.

### Stat categories (#317)

Each stat belongs to one category, set in `config.R` as
`ROTATION_STAT_CATEGORY_<STAT>` and mirrored in `ROTATION_STAT_META[stat].category`
(`web/lib/rotationsConfig.ts`). **Only Impact stats are tested and carded.**
Style stats are not tested, never appear in a cards file and stay in the
explorer, where rows are grouped by category.

| Category | Question it answers | Stats | Tested and carded |
|---|---|---|---|
| `impact` | Is the team better or worse with the pair on the floor together? Each stat has a better direction. | `net_rating`, `off_rating`, `def_rating`, `ts_pct`, `tov_rate`, `oreb_rate`, `dreb_rate`, `opp_efg_pct` | Yes |
| `style` | How does the team play with the pair together? Neither direction is better or worse. | `usage`, `shot_mix`, `ast_rate` | No (explorer only) |

The Style stats are exactly those whose `better` is null in `ROTATION_STAT_META`.

## 2. `rotations/<team>_cards.json`

Checked findings about pairs of teammates, from the ridge model with player and
pair terms on current-season stints.

| Field | Type | Meaning |
|---|---|---|
| `team`, `season`, `generated_at` | | `season` is always the current season. |
| `fdr_q` | number | `ROTATION_FDR_Q` (0.10), the false discovery rate controlled with the Benjamini-Hochberg (BH) method across the team's pair x Impact-stat tests. |
| `bootstrap_n` | integer | `ROTATION_BOOTSTRAP_N` (1000) game-level bootstrap refits behind each interval. |
| `floors` | object | Minimum shared minutes per stat. All 11 stat keys are required. Each is at least `ROTATION_FLOOR_MINUTES_MIN` (100); until the reliability study (#302) sets per-stat values they are all `ROTATION_FLOOR_MINUTES_DEFAULT` (300). |
| `cards` | array | Up to 9 findings shown as cards (`ROTATION_MAX_CARDS`), best first. Every card is an Impact stat. |
| `also_passed` | array | Findings that passed the same bar but were cut by a cap. Same shape as `cards`. |
| `near_qualifying` | array | Pair x Impact-stat combinations that are short of the floor in shared minutes. |
| `unavailable_reason` | string or null | Plain-language reason when `cards` is empty; null whenever there is at least one card. |

`cards[]` and `also_passed[]`:

| Field | Meaning |
|---|---|
| `rank` | 1, 2, ... in order of how clearly the finding passed (absolute `adjusted` over its jackknife standard error, `se`). `also_passed` ranks continue after the last card. |
| `player_a_id`, `player_a_name`, `player_b_id`, `player_b_name` | The pair (two different players; order carries no meaning). |
| `stat` | One of the 8 Impact stat keys (see "Stat categories"). There is no `category` field: every entry is Impact. |
| `adjusted` | Model-adjusted effect of the pair playing together, in the stat's unit. Required. |
| `raw` | Unadjusted difference for the same split: the stat with both players on the floor minus the stat with the pair not on the floor together. Required. The page shows "adjusted +x (raw +y)". |
| `interval_low`, `interval_high` | Bootstrap interval for `adjusted`. |
| `minutes`, `possessions` | Shared minutes and possessions of the pair this season. |
| `passed_fdr` | True: the test survived false discovery rate control at `fdr_q` across all of the team's qualified pair x Impact-stat tests, using the Benjamini-Hochberg (BH) method (`ROTATION_FDR_METHOD`). |
| `explorer` | `{season, on, off}`: the explorer split the card opens. `on` is the pair's two ids, `off` is empty, `season` equals the file's season. Opening this split in the explorer reproduces `raw`. |

Selection (`build_rotation_cards.R`): the correction family is the team's
qualified pair x Impact-stat tests only; Style tests are not corrected and
never become cards. The Benjamini-Hochberg correction runs once over that
family. Passing findings are ranked by absolute `adjusted` over its jackknife
standard error. Walking down the ranking, a finding becomes a card unless the
cards are full (`ROTATION_MAX_CARDS`, 9) or its pair already has
`ROTATION_MAX_CARDS_PER_PAIR` (3) cards. Everything cut goes to `also_passed`.

**p-values (#318).** Each test's `se` is the delete-one-game jackknife
standard error of `adjusted` (G refits, each leaving one of the G games with
rows for the stat out), and `p_value = 2 * pt(-|adjusted / se|, G - 1)`, a t
reference with G - 1 degrees of freedom. Player terms (and usage's teammate
terms) get a weak ridge prior of `ROTATION_RIDGE_PLAYER_PRIOR_MINUTES` (1
minute); pair terms keep `ROTATION_RIDGE_PRIOR_MINUTES` (100). The interval is
still the bootstrap percentile interval. Before #318 the p came from the
bootstrap SD with a normal reference and every term had the 100-minute prior;
under no effect those p-values ran small (share with p < 0.01 up to 0.038 for
usage).

**False-card rate (owner decisions, #317 and #318).** Benjamini-Hochberg on the
Impact family replaced Benjamini-Yekutieli over all 11 stats (#317). On 300
no-effect synthetic seasons (no pair effects, 200 bootstrap refits;
`tools/study_rotation_pvalue_calibration.R`), every stat's share of tests with
p < 0.01 is 0.008-0.011 (nominal 0.01), and the share of seasons with at least
one false card is **0.077 (95% interval 0.049-0.113) for BH on the Impact
family**, within the nominal 0.10; it was 0.260 with the pre-#318 p-values.
So **about 1 team in 13 with no real effects would show a false card**. The
cost, accepted by the owner: early in a season few or no teams have cards.
`tests/test_rotation_models.R` section 4 guards this on 20 seeds. The
methodology page can cite these figures.

`near_qualifying[]`: `player_a_id`, `player_a_name`, `player_b_id`,
`player_b_name`, `stat`, `minutes` (shared minutes so far),
`minutes_needed` (`floor - minutes` for that stat; always positive).

## 2b. `rotations/<team>_estimates.json`

Ranked estimates (ranked-estimates spec on #294, built by
`build_rotation_estimates.R`): every tested pairing of the team, with its
estimate and uncertainty, for each "minutes together" option. The cards file is
unchanged; this file sits next to it.

| Field | Type | Meaning |
|---|---|---|
| `team`, `season`, `generated_at` | as in the cards file | |
| `fdr_q` | number | `ROTATION_FDR_Q` |
| `fdr_method` | string | `ROTATION_FDR_METHOD` (`"BH"`) |
| `bootstrap_n` | integer | bootstrap refits behind each interval |
| `minutes_options` | number[] | `ROTATION_ESTIMATE_MINUTES_OPTIONS` (100, 250, 450) |
| `minutes_default` | number | `ROTATION_ESTIMATE_MINUTES_DEFAULT` (250), one of the options |
| `options` | object[] | one per minutes option, in the same order |

Each `options[]` entry: `min_minutes` (the option), `tests` (Impact tests
corrected together), `dropped` (tested rows left out because the estimate lies
outside its own interval or has no raw figure), `clear_of_zero` and `strong`
(counts of rows with that flag) and `estimates` (rows).

Each option is its own model fit with that option as the floor of every stat
(never under `ROTATION_FLOOR_MINUTES_MIN`): the floor sets which pair terms
enter the ridge model, so a pair's estimate depends on the option. A row is a
pair x stat (all 11 stats) with shared minutes at or above the option and a
p-value. Rows are ordered by stat (contract order), then `adjusted`, largest
first.

| Row field | Type | Meaning |
|---|---|---|
| `player_a_id`, `player_a_name`, `player_b_id`, `player_b_name` | string | the pair |
| `stat` | stat key | |
| `stat_category` | `"impact"` / `"style"` | `ROTATION_STAT_CATEGORY_<STAT>` |
| `raw` | number | raw on-together minus apart figure |
| `adjusted` | number | ridge pair effect (shrunk toward zero), the ranking key |
| `interval_low`, `interval_high` | number | bootstrap 2.5% / 97.5% percentiles; contain `adjusted` |
| `se` | number > 0 | jackknife standard error |
| `p_value` | 0..1 | t reference (#318) |
| `p_adjusted` | 0..1 or null | BH across the option's Impact rows (the cards' family); null for Style rows |
| `minutes`, `possessions` | number | shared, equal to the cards file's for the same pair |
| `clear_of_zero` | boolean | the interval excludes zero |
| `strong` | boolean | today's card rule: Impact, `p_adjusted <= fdr_q` and `clear_of_zero` |

Invariants (checked by `estimateViolations` / `estimatesVsCardsViolations` in
`rotationInvariants.ts` and by `rotation_file_checks.R`): the options and
default equal `config.R`; `min_minutes` follows `minutes_options`; every row has
`minutes >= min_minutes`, `interval_low <= adjusted <= interval_high`,
`clear_of_zero` equal to the interval test, `strong` exactly as defined above
(so `strong` implies `clear_of_zero`), `p_adjusted` null exactly for Style rows
and at least `p_value` otherwise; no pair x stat twice in an option; the counts
agree with the rows; every card and also-passed entry of the team's cards file
appears, with the same minutes, in each option whose minutes it reaches.

## 3. `rotations/<team>_map.json`

The rotation map: who plays which minutes.

| Field | Meaning |
|---|---|
| `team`, `season`, `generated_at` | Current season. |
| `players[]` | `player_id`, `player_name`, `share` (48 numbers: the season share of games in which the player was on court at each game minute, index 0 = minute 1, computed as the mean of the per-game `on_court` values), `ot_share` (share of all the team's overtime minutes the player was on court; null when the team has played no overtime). |
| `games[]` | `game_id`, `game_date`, `opponent`, `is_home`, `periods`, `margin`, `players`. |
| `games[].margin` | This team's score margin at the end of each game minute; one entry per game minute (`48 + 5 * (periods - 4)` entries). The last entry is the final margin. |
| `games[].players[]` | `player_id` and `on_court`: for each game minute, the fraction of that minute (0 to 1) the player was on court. A player who never left is 1; a mid-minute substitution splits the minute. |

## 4. `rotations/index.json`

| Field | Meaning |
|---|---|
| `generated_at` | |
| `current_season` | Season label of `CURRENT_SEASON`. |
| `seasons` | Seasons with stint files, newest first (`seasons[0] == current_season`). With stints published for the current season only, this is `[current_season]`; an older season is listed only while a failed team still holds its stale stints file. |
| `teams[]` | All 30 teams: `team`, `pilot_active` (the exporter sets it true exactly for `ROTATION_PILOT_TEAMS`; the checks accept any subset of that list, so an index written before a team was added still passes). |

## Invariants

Enforced by `web/tests/contracts/rotations.contract.test.ts` (each with a
negative case that must fail). The publish gate (R6, #305) should apply the same
checks to the published files.

Stint files:

1. A team's stint minutes in each game add up to the game length,
   `48 + 5 * (periods - 4)` (tolerance 0.01 minutes).
2. `minutes == (end_clock - start_clock) / 60`, and the clock span sits inside
   the stint's period.
3. `lineup` is five distinct players from `players[]`; `player_counts[i]` is
   `lineup[i]`.
4. Makes never exceed attempts (per zone, free throws, and for the opponent).
5. `team_points` equals the points counted from `player_counts`;
   `opponent_points` equals the points counted from `opponent_shooting`;
   `team_margin == team_points - opponent_points` (this team's side).
6. Stint points summed per game equal the final score in `games[]`.
7. Assists never exceed made shots; rebounds never exceed their chances, and
   chances never exceed the misses they come from.

Cards files:

8. At most `ROTATION_MAX_CARDS` (9) cards. Every card, also-passed and
   near-qualifying entry is an Impact stat (no Style stat appears in a cards
   file).
9. At most `ROTATION_MAX_CARDS_PER_PAIR` (3) cards for any one pair.
10. Every card and also-passed entry has `minutes >= floors[stat]` from the
    same file.
11. Every card and also-passed entry has both `adjusted` and `raw`.
12. Every card and also-passed entry has `passed_fdr` true, an interval that
    excludes zero, and `interval_low <= adjusted <= interval_high`.
13. Card ranks run 1..n; also-passed ranks continue from n + 1; every
    also-passed entry was cut by a cap (cards full, or its pair already has 3).
14. No pair x stat appears twice; each explorer link opens its own pair.
15. Every floor is at least `ROTATION_FLOOR_MINUTES_MIN` (100).
16. `near_qualifying` entries are under their floor and
    `minutes_needed == floor - minutes`.
17. No cards means a non-empty `unavailable_reason`; any card means it is null.

Map files:

18. Each game's `margin` and every `on_court` have one entry per game minute.
19. On-court fractions add up to 5 in every minute of every game.
20. Season `share` is the mean of the per-game values and adds up to 5 per
    minute; `ot_share` is null exactly when the team has played no overtime.

Index:

21. 30 distinct teams; `pilot_active` true only for teams in `ROTATION_PILOT_TEAMS`;
    `seasons[0] == current_season`.

## Sample tiers (explorer)

Not stored in any file; the explorer applies them to any split it computes:
under `ROTATION_SMALL_SAMPLE_MINUTES` (100) minutes is grey, "mostly noise";
from 100 up to the stat's floor is "small sample"; at or above the floor is
shown normally. Explorer splits are always labelled "unadjusted".

## Test-only fixtures

`web/tests/fixtures/rotations/` holds small, hand-checked fixtures used only by
the contract test. They are made up: players are named "Test Guard One" and so
on (ids 9000001 to 9000007 and 9100001 onwards), games use ids 900000001 and
900000002, and the numbers are toy values. They must never be copied into
`web/public/data/`.

| Fixture | What it covers |
|---|---|
| `nyk_stints_2026-27.json` | 10 stints over a regulation game (home, 48 minutes) and an overtime game (away, 53 minutes); away margins already flipped. |
| `nyk_cards.json` | 4 cards (one pair at the 3-card cap, a per-stat floor of 200 for `ts_pct`), one also-passed entry (`off_rating`) cut by the pair cap, two near-qualifying entries. Impact stats only: no Style card. |
| `lal_cards_empty.json` | No cards: `unavailable_reason` and one near-qualifying entry. |
| `nyk_estimates.json` | Three minutes options (100, 250, 450) built to agree with `nyk_cards.json`: strong rows for every card, a Style row (`usage`) and one interval crossing zero. |
| `nyk_map.json` | Map for the same two games as the stint fixture. |
| `index.json` | All 30 teams with NYK and LAL active. |
