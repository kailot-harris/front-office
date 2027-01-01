# Percentile and z-score convention (ZS-1)

> **Owner decisions recorded 2026-12-09 (#344); draft not yet merged.**
>
> Part of #334 (phase 1, groundwork). Related: #95, #342 (Win Probability
> Added contract), #335 (reliability study). All 20 judgement calls that
> were marked **Proposed** were answered by the owner on 2026-12-09; the
> answers are in [Owner decisions](#8-owner-decisions-2026-12-09). Where a
> section below still says "Proposed", read it as decided as stated there,
> unless section 8 says otherwise. Sample minimums stay pending #335.
> Follow-ups: #378 (one percentile method across sports), #379 (align every
> outlier mention).

This document fixes how the site ranks a stat against its peers: which
number readers see (a percentile), which number sits behind it (a z-score,
plain or transformed), which stats are left alone, who the peers are, what
the new keys are called and when a value is marked as an outlier. It also
gives the shared display spec and a proposed phase order.

The per-sport inventories that this convention is applied to are in
[`docs/zscore-inventory/`](zscore-inventory/): [NBA](zscore-inventory/nba.md),
[WNBA](zscore-inventory/wnba.md), [NFL](zscore-inventory/nfl.md),
[MLB](zscore-inventory/mlb.md).

Everything here was read from the aggregator's read-only subtree mirrors
(`mlb/ nba/ nfl/ wnba/`, which mirror each sport's `main`) on 2026-12-09.
File references are relative to the aggregator root.

## 1. Decisions already made (owner, 2026-12-09)

Copied from #344 so this document can be read on its own. These are not
open.

- **Claims:** "while on the floor", "against this defence". No causal wording.
- **Reliability rule:** a stat is ranked and can be flagged only when its
  split-half agreement is 0.7 or higher. From 0.5 to 0.7 it is shown greyed,
  unranked, labelled "early read", with its sample count. Below 0.5 it is
  hidden. Minimums come from the existing study method (NBA_analytics#253,
  `leader_methodology.json`) in shots, attempts, minutes or possessions, not
  picked by hand. **One exception since:** `wpa_total` early reads are ranked
  (owner, 2026-12-30; section 8).
- **Seasons:** every displayed number is for the current or most recently
  completed season. Earlier seasons may only be a starting estimate inside a
  calculation, explained on the methodology page.
- **Scale:** show the percentile; keep the z-score in the tooltip and detail
  panel.
- **Scope:** NBA first; data shapes must let WNBA, NFL and MLB follow.
- **Not part of the 2026-12-16 presentation.** Do not change pages or
  numbers the presentation uses.

## 2. Current rules, per sport (as found)

### 2.1 Player outlier flags (`is_outlier`) and player z-scores

| Sport | Where | Pool (peer group today) | z-scores | `is_outlier` rule |
| --- | --- | --- | --- | --- |
| NBA | `nba/season_simulator.R:1061-1069` (means and SDs), `:1075-1079` (z and flag) | All 330 projected rotation players in `player_projections`, one league pool, **no position split**. | Plain z of the projected per-game value: `pts_zscore`, `reb_zscore`, `ast_zscore`, `pra_zscore` (PRA = points + rebounds + assists), sample SD, rounded to 2 dp. | `projection_is_outlier(pts_zscore, reb_zscore, ast_zscore, pra_zscore)` (`:1079`, defined in `nba/R/projection_outliers.R`): any of the four with `abs(z) >= 2.0`. Since 2026-12-11 `pra_zscore` sets the flag too (kailot-harris/front-office#422, kailot-harris/NBA_analytics#487); before that the rule was the three-stat one WNBA still uses. |
| WNBA | `wnba/export_web_json.R:484-493` (means and SDs), `:495-504` (z and flag) | All players in `players_joined` (221 today), one league pool, no position split. | Same four keys and formula as NBA. | `abs(pts_zscore) >= 2.0 \| abs(reb_zscore) >= 2.0 \| abs(ast_zscore) >= 2.0` (`:503`). `pra_zscore` does not set the flag (NBA's rule until 2026-12-11). |
| MLB | `mlb/tools/export_web_data.R:511-516` and `:568-577` (batters); `:621-626` and `:678-687` (pitchers) | Batters (`batters_joined`, 630) and pitchers (`pitchers_joined`, SP and RP together, 649) are two pools. No finer position split. | `primary_zscore` (batters: pooled wOBA; pitchers: pooled xFIP with the sign flipped so positive is better), `secondary_zscore` (ISO; K%), `counting_zscore` (projected HR; projected SO), `composite_zscore` = 0.5 primary + 0.3 secondary + 0.2 counting. | `abs(primary_zscore) >= 2.0 \| abs(secondary_zscore) >= 2.0 \| abs(counting_zscore) >= 2.0` (`:577`, `:687`). `composite_zscore` does not set the flag. |
| NFL | none | n/a | **No player z-scores.** | **No `is_outlier`.** |

Details that matter for "match today's behaviour":

- In all three sports the flag is computed **after** the z-scores are rounded
  to 2 dp (the `mutate()` uses the rounded columns), so the rule in effect
  is `|round(z, 2)| >= 2.00`, i.e. an unrounded `|z| >= 1.995`.
- The test is two-sided (very low values are flagged too) and inclusive
  (`>=`).
- The NBA and WNBA Players tables label the badge "|z| > 2.0"
  (`nba/web/components/PlayersClient.tsx:380-386` and `:437-441`), which
  says "greater than" while the code uses "greater than or equal". The
  badge is a rose-coloured pill with the word "OUTLIER" and, in the second
  column, a warning icon; the `pra_zscore` cell is tinted by colour alone
  (`:422-433`: above 2.0, above 1.0, below -1.0).
- Since 2026-12-11 the NBA and WNBA Players tables show the shared outlier
  marker (section 4.3) in place of that pill, with the text "|z| ≥ 2"
  (kailot-harris/NBA_analytics#475, kailot-harris/WNBA_analytics#369).
- The pools are projections (model output), not observed season stats, and
  they mix positions: a centre's rebounds are compared with guards'.

Counts on 2026-12-09: NBA 43 of 330 flagged, WNBA 30 of 221, MLB 124 of
1,279.

### 2.2 Team momentum z-scores (`form_z` and others)

| Sport | Where | Pool | Keys | Threshold |
| --- | --- | --- | --- | --- |
| NBA | `nba/build_momentum_dataset.R:557-575` (`score_states()`), exported at `:1226` | Ranked teams that have the component, per window (5, 10, 18 games). Mean and SD need at least 3 such teams (`:562-563`); a component with SD below 1e-9 gets z = 0. | `combined_score.components.form_z`, `trend_z`, `residual_z`, `elo_z`; `combined_score.value` is their weighted sum. | No outlier flag on these. |
| NFL | `nfl/build_momentum_board.R:298-306` (`mb_zscore()`), exported at `:683` | All teams within the season-week, per window (3, 6, 9 games); null when fewer than `MOMENTUM_BOARD_MIN_Z_TEAMS` = 10 teams have a value (`nfl/config.R:957`). | `combined_score.components.form_z`, `trend_z`, `residual_z`, `elo_change_z`. | No outlier flag on these. |

### 2.3 Other z-like numbers already published (not peer outliers)

These are tests or model internals. The convention does not replace them
and does not reuse their thresholds.

- **Momentum flags (NBA):** each flag carries a test `statistic` (a z) and
  is `significant` when `|z| >= 1.96` (`Z_CRITICAL`,
  `nba/build_momentum_dataset.R:89`; `is_significant()` at `:146-149`).
  This is a significance test on one team's window, not a peer comparison.
- **Momentum flags (NFL):** raw values only; `significant` is always
  `FALSE` (owner decision 4, `nfl/build_momentum_board.R:360` and `:400`).
- **Game explainability (NBA):** `explainability/<game_id>.json` carries
  `factors[].z_score`, the standardised model feature
  (`nba/xgboost_shap_engine.R:720`). It is not displayed
  (`components/gameDetail/GameDetailSections.tsx` shows `feature_value` and
  `shap_prob_approx`).
- **Percentile-scaled scores already published:** DNA skill axes are ecdf
  percentiles rescaled to 15-98 across the whole league in NBA
  (`nba/build_player_dna_dataset.R:42`), within position in NFL (15-99,
  `nfl/build_player_dna_dataset.R:43-44`), across the roster in WNBA
  (`wnba/build_player_dna_dataset.R:281-288`) and within batters or
  pitchers in MLB (mid-rank percentile, `mlb/mlb_player_dna_engine.R:36-37`,
  `:217-218`). Coaching radar values are `percent_rank` scaled to 1-99
  (`nba/build_coaching_dataset.R:290`, `:299-305`).
- **MLB clutch score:** `clutchScore` is the outside provider's "Clutch"
  column copied in (`mlb/mlb_clutch_leverage_engine.R:133`, `:227`), not
  the site's own method.

## 3. The convention

### 3.1 Percentile: every ranked stat

**Proposed.** Every stat in class *plain z* or *transformed z* (section
3.2) gets a percentile in each of its peer groups.

- **Method:** mid-rank empirical percentile within the peer group,
  `100 * (count(peers below x) + 0.5 * count(peers equal to x)) / n`, where
  `n` counts the player or team itself. This is the method the MLB DNA
  engine already uses (`mlb/mlb_player_dna_engine.R:217-218`); it never
  gives exactly 0 or 100 and treats ties fairly.
  **Decided (owner, 2026-12-09):** this is the one percentile method for
  the whole site. The existing NBA, WNBA and NFL DNA axes (`ecdf`) and the
  NBA coaching radar (`percent_rank`) move to it for parity; that work is
  sport-repo code tracked in #378, not before 2026-12-16.
- **Orientation:** the percentile follows the raw value (a high percentile
  means a high value), never flipped. The display says whether high is good
  using the stat's existing `lower_is_better` flag ("more turnovers than 91%
  of guards"). Existing keys that already flip the sign (MLB pitcher
  `primary_zscore`) keep doing so.
- **Precision:** published to 1 dp, shown as a whole-number ordinal
  ("72nd").
- Computed from unrounded values. Players or teams outside the peer group
  (below the sample minimum) get `null`, not a percentile against a pool
  they are not in.

### 3.2 Three classes

| Class | When | What is published |
| --- | --- | --- |
| **Plain z** | Bell-shaped stats that can take either sign or sit well inside their bounds: differentials, per-100 ratings, EPA per play, RAPM, CPOE, residuals, WPA. | Percentile and `z = (x - mean) / sd` within the peer group. |
| **Transformed z** | Skewed stats: money, counting totals and per-game counts, bounded rates near a bound, constructed indices with long tails. The transform is named per stat (section 3.3). | Percentile (on the raw value; a monotone transform does not change it) and `z = (t(x) - mean(t)) / sd(t)`. |
| **Leave alone** | Already on a common scale, or not a peer comparison at all (codes below). | Nothing new; shown as today. |

Leave-alone codes used in the inventories:

| Code | Meaning | Examples |
| --- | --- | --- |
| `LA-prob` | A probability or a share of simulations. | Win probability, playoff and title chances, series length distribution. |
| `LA-rating` | A rating system on its own common scale. | Elo, NFL power rating, coach impact rating, 0-100 tactical ratings. |
| `LA-pctl` | Already a percentile or built from percentiles. | DNA skill axes, category scores, `overallRating`, coaching radar. |
| `LA-z` | Already a z-score, a weighted sum of z-scores, or a test statistic. | `pts_zscore`, momentum `form_z`, `combined_score`, flag `statistic`. |
| `LA-model` | Model output, input or evaluation, or a projection range. | Projected team wins, `*_p10`/`*_p90`, coefficients, accuracy, Brier. |
| `LA-context` | Sample sizes, minimums, ranks, records, ages, constants, map coordinates, shares of a whole. | `sample`, `required`, `games`, cap thresholds, `matchupDist`. |
| `LA-outside` | A value from an outside provider, not the site's own method. | MLB `clutchScore`, MLB `wpaTotal` (see #342 doc). |
| `LA-estimate` | An estimate that already carries its own interval and false-discovery test; ranking it against peers would rank noise. | NBA rotation pair effects (`adjusted`, `interval_low/high`, `passed_fdr`). |

**Proposed:** *leave alone* means no new percentile and no new z-score.
(#344 says "every stat gets a percentile"; read literally that would add a
percentile of a win probability or of a percentile. This draft does not;
it is listed as an owner decision.)

**Check before a stat is published as plain.** In the phase that adds a
stat, the publisher computes the sample skewness of the stat over its
current-season peer group. **Proposed:** if `|skewness| > 1` the stat moves
to *transformed z* with the transform from section 3.3 and the change is
noted on the methodology page. The inventories give the expected class; the
check decides.

### 3.3 Named transforms

| Name (`z_type`) | Formula | Used for | Notes |
| --- | --- | --- | --- |
| `plain` | `x` | See 3.2. | |
| `log` | `ln(x)`, `x > 0` | Money: salaries, payroll, contract APY, guarantees. | Zero or missing salaries are not in the peer group (not on a payroll). |
| `sqrt` | `sqrt(x)`, `x >= 0` | Counting totals and per-game counts: points, rebounds, assists, home runs, sacks, touchdowns, receptions, yards per game. | Variance-stabilising for count data. If any peer value is negative (rushing yards can be), use `normal_score` for that stat. |
| `logit` | `ln((p*n + 0.5) / ((1 - p)*n + 0.5))` with `p` the rate as a fraction and `n` the player's attempts in the stat's sample unit | Bounded rates: FG%, 3P%, FT%, usage rate, rebound rates, K%, BB%, success rate, catch rate, zone shares. | The empirical logit: the `0.5` terms keep 0% and 100% finite without picking a clip. Needs the attempts; every such stat already publishes or can publish its sample. |
| `normal_score` | `qnorm(percentile / 100)` using the mid-rank percentile from 3.1 | Skewed constructed indices with no natural transform: rim deterrence index, USCI, versatility (entropy), bullpen vulnerability. | Rank-based; the z then carries no more than the percentile, so the display shows its type so readers are not misled. |

### 3.4 Peer group, season and sample

**Peer group: same league, same position.** Each ranked player stat is
published in two peer groups, as fixed by the #342 contract:

- `league`: all qualified players in the league this season;
- `position`: qualified players in the league this season at the same
  position group.

| League | Position groups (from the files today) |
| --- | --- |
| NBA | `G`, `F`, `C` (the `position` field in `projections_season_players.json`; the leader cards' `qualified_count` and `leaders` use the same three). |
| WNBA | `G`, `F`, `C` (same fields). |
| NFL | `QB`, `RB`, `WR`, `TE` for offence (DNA and clutch files). Defensive leader cards carry only a `position` string per row; **proposed** groups `DL`, `LB`, `DB`, with the mapping published, pending owner. |
| MLB | Batters `IF`, `OF`, `C_DH` (the leader cards' groups); pitchers `SP`, `RP`. The projection file's `player_type` (`B`, `SP`, `RP`) is coarser; **proposed:** use the leader-card groups everywhere. |

- **Team stats** have one peer group, `league` (all teams this season).
  Coaches: all head coaches this season. No position.
- **Season:** the peer group is the current or most recently completed
  season only. Earlier seasons never enter a peer group (they may enter
  the stat's own calculation as a starting estimate, per the owner's rule).
- **Sample unit:** each stat names the unit its minimum is counted in:
  games, minutes, FGA, 3PA, FTA, possessions, possessions per side,
  dropbacks, designed carries, targets, PA, BF, appearances, relief
  appearances. Where a leader card exists, its `unit` is used unchanged
  (NBA, WNBA, NFL, MLB `player_leaders.json`, from the study method of
  NBA_analytics#253, `leader_methodology.json`).
- **Sample minimum:** **pending #335** for every stat. Not picked here. The
  existing leader-card minimums (`minimum_full_season`) are the owner's
  leader-board choices and are not reused as peer-group minimums unless
  #335 says so.
- **Reliability rule:** ranked (percentile, z and outlier marker) only when
  the stat's split-half agreement is 0.7 or higher and the player's sample
  is at or above the minimum. From 0.5 to 0.7: percentile and z are `null`,
  the page shows the raw value greyed, labelled "early read", with the
  sample count. Below 0.5: hidden. The one exception is `wpa_total`
  (section 8, "Early reads of win probability added").
- **Peer-group size:** **Proposed:** a peer group with fewer than 10
  qualified members publishes `null` for that group (reusing the NFL
  momentum board's existing `MOMENTUM_BOARD_MIN_Z_TEAMS = 10`,
  `nfl/config.R:957`), rather than merging positions. Owner decision.
- **Traded players:** one row per player per team, as in #342; the peer
  group uses the player's season total (all teams) when the stat is a
  player stat, the team row when it is a team-context stat. Owner decision.

### 3.5 One outlier threshold

**Proposed: a value is an outlier when `|z| >= 2.00`, where `z` is the
published z-score rounded to 2 dp, in the stat's position peer group, and
the stat is ranked under the reliability rule.**

- This is exactly today's `is_outlier` test in NBA, WNBA and MLB (inclusive,
  two-sided, applied to the 2 dp rounded z; section 2.1), so readers can
  recheck every marker from the file.
- It applies per stat. The existing `is_outlier` (any of three stats; four on
  NBA, section 2.1) stays
  as it is and keeps its meaning; new code does not write to it.
- It is not the momentum flags' 1.96 (a significance test, section 2.3)
  and does not change them.
- The UI text becomes "|z| ≥ 2" (today's "|z| > 2.0" label is off by the
  equals case).
- **Proposed:** the marker uses the `position` group z for players (the
  fairer comparison) and the `league` z for teams. Owner decision.

### 3.6 Key naming for new fields

**Never rename an existing key.** New fields go beside the value they
describe. The pattern is the one #342 already fixed for WPA:

| File style | Value key | New keys |
| --- | --- | --- |
| snake_case, flat row | `proj_pts` | `proj_pts_percentile_league`, `proj_pts_z_league`, `proj_pts_percentile_position`, `proj_pts_z_position` |
| camelCase, flat row | `clutchTsPct` | `clutchTsPctPercentileLeague`, `clutchTsPctZLeague`, `clutchTsPctPercentilePosition`, `clutchTsPctZPosition` |
| nested object with a `value` | `ratings.ortg.value` | `ratings.ortg.percentile_league`, `ratings.ortg.z_league` (siblings of `value`) |
| leader card row | `cards[].leaders.G[].value` | `percentile_position`, `z_position` on the row, and in the player-level file for the full pool |

Rules:

- `percentile` and `z` are spelled out; never `pct` (already used for rates
  such as `fg_pct`), never `_p` + number (already used for projection
  quantiles such as `pts_p10`, `ensemble_p90`), never `zscore` (kept for the
  existing keys only, so old and new cannot be confused).
- Peer suffix is `league` or `position`, nothing else.
- Where a derived value has no key of its own today (NBA/WNBA projected PRA
  is computed in R but not published), add the value first beside the
  others (`proj_pra`), then its fields.
- Each file that publishes new fields carries one metadata block,
  `standard_scores`, so the gate and the display can read the type, peer
  group and sample rule without guessing:

```json
"standard_scores": {
  "convention_version": 1,
  "season": "2026-27",
  "outlier_abs_z": 2.0,
  "stats": {
    "proj_pts": {
      "z_type": "sqrt",
      "lower_is_better": false,
      "peer_groups": { "league": 312, "position": { "G": 151, "F": 109, "C": 52 } },
      "sample_unit": "games",
      "sample_minimum": null,
      "split_half_agreement": null,
      "status": "pending_335"
    }
  }
}
```

  `status` is one of `ranked`, `early_read`, `hidden`, `pending_335`.
  Percentile and z are `null` unless it is `ranked`; `wpa_total` alone may
  also carry them as `early_read` (section 8).
  Counts in `peer_groups` are the qualified members actually used. The
  numbers above are an illustration of the shape, not values.
- All new key names pass the banned-word gate (gate 4 of
  `scripts/predeploy_gate.mjs`); none of the words above is on the list.

### 3.7 The #342 WPA fields

PR #347 (`docs/win-probability-added.md` on `feat/342-wpa-contract`) leaves
four keys "pending #344". This convention fills them:

| Key | Class | Peer group | Sample unit | Minimum |
| --- | --- | --- | --- | --- |
| `players[].wpa_total_percentile_league` | percentile (3.1) | league, this season | `reliability.sample_unit` (NBA: possessions) | `reliability.sample_minimum`, pending #335 |
| `players[].wpa_total_z_league` | **plain z** (signed total; can be negative) | same | same | same |
| `players[].wpa_total_percentile_position` | percentile | league and position (section 3.4 groups) | same | same |
| `players[].wpa_total_z_position` | plain z | same | same | same |

- `wpa_total` is a season total, so it grows with games played. **Proposed:**
  rank the total as the contract names it, and run the skewness check of
  3.2 on the first full NBA file; if it fails, switch to `normal_score` and
  say so on the methodology page. Ranking `season_share` or `wpa_per_game`
  instead would need new keys (owner decision).
- The neutral values (`wpa_neutral_*`), the parts and the per-game file get
  no percentile or z (no keys exist for them in the contract).
- The reliability gate in #342 already nulls these four keys when the rule
  says unranked; that matches section 3.4. The exception in section 8 does not
  change these keys: the win probability check (`scripts/wpa_check.mjs`) still
  requires them to be null below 0.7.
- The outlier marker (3.5) uses `wpa_total_z_position`.

## 4. Shared display spec

The Shared UI lane builds one component from this spec, in the shared UI
folder (synced to `web/components/fo-shared/` in each sport). This document
describes it; it does not build it. Names are **proposed**.

### 4.1 In the table or card (always visible)

- The raw value stays where it is today. The **percentile** sits beside it
  (or on a second line in narrow cells) as a whole-number ordinal:
  `27.4  92nd`. It is never shown alone without the raw value.
- A short peer label is reachable from the column header, not repeated in
  every cell: "Percentile among guards, 2026-27".
- For stats where lower is better, the ordinal is followed by the word
  "fewest" or "lowest" in the tooltip, not a flipped number.

### 4.2 Tooltip and detail panel

Opened by hover, keyboard focus and tap (a real button; never hover only).
Content, in this order:

1. Value and unit: "27.4 points per game".
2. Percentile and peer group: "Higher than 92% of guards (151 qualified,
   2026-27)".
3. z-score with its type in words: "z = +1.84 (square-root scale)". Types:
   plain → "standard", `log` → "log scale", `sqrt` → "square-root scale",
   `logit` → "log-odds scale", `normal_score` → "rank-based".
4. Sample: "Sample: 1,611 minutes; minimum 1,000 (from the reliability
   study)".
5. The league-wide line when the position line is the headline: "League:
   88th, z = +1.21".
6. If an outlier: "Outlier: more than 2 standard deviations above other
   guards."

The detail panel (player and team panels already on the site) shows the
same lines in a small table under the stat. Wording follows the claims rule:
"while on the floor", "against this defence"; never "caused", never "best".

### 4.3 Outlier marker

One marker, used everywhere a ranked stat is an outlier:

- **Shape and text, not colour:** a small diamond outline glyph with a
  direction arrow and the visible word "Outlier", e.g. `◇↑ Outlier` /
  `◇↓ Outlier`. In tight cells the glyph and arrow alone, with the word in
  the accessible name.
- **Accessible name:** "Outlier: 2.3 standard deviations above other guards"
  (`aria-label` on the button that opens the tooltip).
- **Colour** comes only from design tokens and is a secondary cue; the
  marker reads the same in greyscale, in print, and in forced-colours mode
  (outline glyph, text, no background fill needed).
- It replaces, in the phase work, the rose "OUTLIER" pill and the
  colour-only `pra_zscore` tint on the NBA and WNBA Players tables, and the
  MLB outlier badge, without renaming `is_outlier`.
- **Decided (owner, 2026-12-09):** every outlier mention on the site, in
  every sport, moves to this marker and the "|z| ≥ 2" wording (#379).
- Not shown for early reads, hidden stats, or `null` z.

### 4.4 Early read and hidden

- **Early read** (split-half 0.5 to 0.7): raw value in the muted text token,
  the label "early read" in text, the sample count, no percentile, no z,
  no marker. The tooltip says why: "Not ranked yet: this stat needs more
  minutes to be stable." For `wpa_total` see the exception in section 8.
- **Hidden** (below 0.5): not rendered; the methodology page lists the stat
  and why.

### 4.5 Rules carried over

Static export only; fonts self-hosted; colours from design tokens; never
colour alone; no new sidebar items or top-level pages (percentiles live in
existing tabs and detail panels); no betting language in text, keys or data.

## 5. Proposed phase order

Inventory totals: rows to rank (plain + transformed) out of all rows, per
hub and sport. Each row is one stat or one family of stats with the same
class, key pattern and sample unit; exact splits are in each inventory's
summary table.

| Hub | NBA | WNBA | NFL | MLB | z today |
| --- | --- | --- | --- | --- | --- |
| Players | 40 / 56 | 33 / 44 | 32 / 40 | 38 / 55 | NBA, WNBA, MLB player z-scores and `is_outlier` |
| Standings & Playoffs | 1 / 12 | 1 / 12 | 8 / 15 | 5 / 16 | none |
| Today | 6 / 20 | 0 / 4 | 5 / 18 | 0 / 2 | NBA and NFL momentum `form_z` and others |
| Roster & Payroll | 5 / 15 | 4 / 10 | 13 / 15 | 3 / 6 | none |
| Model | 0 / 3 | 0 / 4 | 0 / 3 | 0 / 4 | none |
| **All hubs** | **52 / 106** | **38 / 74** | **58 / 91** | **46 / 83** | |

**Proposed order** (the default holds, with two changes the inventory
argues for):

1. **Players hub, NBA first.** It holds almost all rankable stats, every
   existing player z-score and `is_outlier`, and the only stats with a
   published reliability study (NBA leader cards, `leader_methodology.json`).
   Within it: Ratings (leader cards and projections) → Clutch and Defense →
   Spatial Charts. DNA is left alone (already percentiles). Then the same for
   WNBA (same shapes as NBA), MLB, NFL (no player z today, so it starts
   from zero).
2. **Standings & Playoffs and Today.** Small except for NFL: most values
   are probabilities or model output (leave alone). The work is the team
   efficiency rows (NBA/NFL momentum ratings, the NFL Teams tab's EPA
   profile, MLB team rGS/wOBA/xFIP and bullpen) and bringing the existing
   momentum z-scores under the display spec.
3. **Roster & Payroll.** Salaries and payroll (`log`), coaching rates. NFL
   has the most here (positional spending, contracts, coaching decision
   rates with their own `n` and `min_n`); it could move ahead of NFL's
   Standings work if the owner prefers.
4. **Model: no phase.** Every row in the Model hub is model evaluation or
   media; the inventory proposes leave alone for all of it, so it needs
   no z-score work. (Change from the default.)

Also: no page or number used in the 2026-12-16 presentation changes before
that date. Every phase waits for the stat's #335 minimum; a stat whose
reliability is below 0.7 ships as "early read" with no percentile (except
`wpa_total`, section 8).

## 6. What each sport can fill today

- **NBA:** all player stats have their inputs in the published files;
  sample counts exist for leader cards (`sample`) and for clutch, ATO and
  rotation stats. Positions G/F/C everywhere. Reliability study inputs
  exist (`leader_methodology.json`); minimums pending #335.
- **WNBA:** same shapes as NBA; leader cards with units; no momentum board,
  no rotations tab. The clutch file is thinner (5 numbers) and has no
  position field, so the position must be joined from the projection file.
  The cap sheet has no contract amounts to rank.
- **NFL:** leader cards with units; DNA axes already percentiles within
  position; no player z today; defensive positions need a published
  mapping.
- **MLB:** leader cards with units and IF/OF/C_DH/SP/RP groups; projection
  z-scores exist on a coarser pool (all batters; all pitchers); several
  clutch values come from an outside provider (leave alone).

## 7. Out of scope here

No code, schema, gate, data file or component is changed by this PR. The
Shared UI lane builds the marker; the sport lanes add the fields; the gate
check for `standard_scores` comes with the first phase.

## 8. Owner decisions (2026-12-09)

All 20 answered by the owner on 2026-12-09, walked through one batch at a
time. "Yes" means the draft's proposal is adopted as written.

| # | Decision | Owner answer |
| --- | --- | --- |
| 1 | *Leave alone* means no new percentile and no new z (probabilities, ratings, existing percentiles, context values) (3.2). | Yes. |
| 2 | Percentile follows the raw value; direction is explained in words, never flipped (3.1). | Yes. |
| 3 | Mid-rank percentile, published to 1 dp, shown as a whole-number ordinal (3.1). | Yes, and for parity it becomes the one method site-wide: existing NBA/WNBA/NFL DNA axes (`ecdf`) and the NBA coaching radar (`percent_rank`) move to mid-rank. Sport-repo work, after 2026-12-16: #378. |
| 4 | `\|skewness\| > 1` over the current-season peer group moves a stat from plain to transformed (3.2). | Yes. |
| 5 | Transforms `log` (money), `sqrt` (counts), empirical `logit` (bounded rates), `normal_score` (constructed indices), and the per-stat assignments in the inventories (3.3). | Yes. |
| 6 | Position groups: NBA/WNBA G/F/C; NFL QB/RB/WR/TE plus DL/LB/DB with a published mapping; MLB IF/OF/C_DH/SP/RP from the leader cards (3.4). | Yes. |
| 7 | Peer groups with fewer than 10 qualified members publish `null`; positions are not merged (3.4). | Yes. |
| 8 | Traded players: season total across teams for player stats; team row for team-context stats (3.4). | Yes. |
| 9 | Outlier when `\|z\| >= 2.00` on the 2 dp z, per stat; position group for players, league for teams (3.5). | Yes. |
| 10 | `is_outlier` and existing `*_zscore` keys stay unchanged in the files. | Yes. Once the new per-peer fields exist, the Players tables show the new per-position fields and marker; the old keys stay in the JSON. |
| 11 | Key pattern `<key>_percentile_<peer>` / `<key>_z_<peer>` (camelCase in camelCase files), the `standard_scores` block, and `proj_pra` published (3.6). | Yes. |
| 12 | WPA: rank `wpa_total` (not per game or season share), plain z, with the skewness check (3.7). | Yes. |
| 13 | Marker: diamond outline glyph + arrow + the word "Outlier"; z type in words in the tooltip (4.2, 4.3). | Yes, and every outlier mention site-wide is aligned with it and with "\|z\| ≥ 2": #379. |
| 14 | Phase order: default kept, Model hub dropped as a phase (5). | Yes. |
| 15 | Season totals in the player panel left alone; rate stats carry the percentile. | Yes. |
| 16 | Offseason pages (previous-season lines, model deltas) left alone. | Yes. |
| 17 | MLB fireman values (`shutdowns`, `meltdowns`, `firemanIndex`) left alone because they derive from `composite_zscore` (`mlb/mlb_clutch_leverage_engine.R:285-287`); `strandRatePct` ranked only where it comes from inherited runners (M-064, M-065). | Yes. |
| 18 | Outside-provider values (MLB `clutchScore`, `wpaTotal`) left alone (`LA-outside`). | Yes. |
| 19 | NFL Roster & Payroll: positional spending and contract amounts ranked (`log`/`logit`); coaching rates ranked against the 32 head coaches using the file's own `n` (F-074 to F-087). | Yes. |
| 20 | MLB projection fields named per meaning (wOBA, xFIP, ...), not per generic column (`stat1_*`); no renames. | Yes. |

Later owner decision (2026-12-09): a sample minimum is the first grid
point where the #253/#335 split-half curve reaches 0.7 (ranked) or 0.5
(early read), and a season minimum equals that per-half `n` (the same
pairing the leader cards use), not `2n`.

Later owner decision (2026-12-09): projected values (NBA/WNBA
`proj_pts`, `proj_reb`, `proj_ast`, `proj_pra`, and the like) are **ranked,
labelled projected**. They get percentile and z within league and position
like observed stats, with no split-half gate (a projection has no observed
sample); the `standard_scores` entry carries `"basis": "projection"` and the
tooltip says the value is a projection. Observed stats carry
`"basis": "observed"` (the default).

Later owner decision: **Early reads of win probability added.** On
2026-12-30 the owner decided to rank them, with percentile and z; on
2026-12-31, to let the deploy check and this document allow it. On the
leaders card, players at or above the early-read
minimum for `wpa_total` are ranked, with percentile and z, even while the
stat's split-half agreement is between 0.5 and 0.7. This replaces the
2026-12-09 reliability rule for this one stat; every other stat keeps it.

- The peer group is the players at or above the early-read minimum, and a
  group with fewer than 10 of them still publishes `null`.
- A player below the ranked minimum is greyed and labelled "early read" with
  the sample count; a player at or above it is shown as ranked. The change
  between the two is held until it is stable: ranked starts after 7 finished
  game dates in a row with a ranked minimum, and ends after 3 in a row without
  one. Until ranked starts, every player is an early read. While it lasts, the
  latest ranked minimum stays in use, so for up to 3 game dates in a row
  players can show as ranked while that day's split-half agreement is under
  0.70. That is an exception to the 0.70 bar, for this stat only (owner
  decision, 2026-12-31).
- The block keeps the honest status: `"status": "early_read"`, not `ranked`.
- The deploy check (`scripts/standard_scores_check.mjs`) accepts non-null
  scores for the stat key `wpa_total` with status `early_read`, and for no
  other key or status. Below 0.5 (`hidden`) it still requires `null`.
  This check goes by stat key, not by file or sport, so it would pass such
  scores in any file with a `standard_scores` block. Only the leaders card is
  meant to carry them. In `player_wpa.json` a second check
  (`scripts/wpa_check.mjs`) still rejects them; for other files nothing does.
- Early reads get no outlier marker (4.3).

Still open, outside this list: whether the rescaled DNA/coaching display ranges stay (#378); the
MLB "Pythagorean Outliers & Luck" tab name (#379).
