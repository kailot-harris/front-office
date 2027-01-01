# Win probability added on the Change board: rules (2026-12-30)

Skill: stat-study v1.3. Issue: kailot-harris/NBA_analytics#676 (seed 676). Follows
NBA_analytics#620 (`change_board_stats_rules.md`): same board and test, changed only where this file
says so. The machine-readable copy is `wpa_change_board_rules.json`; where the two differ, the JSON
governs.

**Written before the results.** At this commit no 2025-26 pregame margin of this study had been built
(apart from one game in the feasibility step), and no 2025-26 win probability added or change-board
figure existed. The backfill has not run.

## Question

If the Change board tracked win probability added per 36 minutes, would it list players whose level
really moved, or mostly chance?

- **Unit:** one view (a stat and a window) on one night. A listing is one player in one view on one night.
- **Population:** the 1,230 regular-season games of 2025-26. 2026-27 is run separately as a season in
  progress and sets nothing.
- "Every view fails" is a full answer, and the expected one.

## Stats and windows

- **Raw:** win probability added. **Neutral:** the same, with each play divided by how much the moment
  mattered. Both are ratios of sums: total over a stretch / minutes over the stretch x 36.
- Study-only: `CB_STAT_DEFS`, `CB_SHOWN_VIEWS` and the published board do not change.
- Windows 5, 9 and 18 games. Windows 25 and 30 are **exploratory**: the board has no such windows, and a
  pass there cannot be shown without a separate decision. Ten views in all.
- Minutes come from the box scores through `hp_clean_box()` (`R/hot_players.R`). A player-game with
  minutes but no figure is dropped and counted, never set to 0.

## Who is tested, and how

The board's own code, unchanged (`cb_eligible()`, `cb_test_view()` in `R/change_board.R`):

- at least window + 10 games; 15 minutes a game in both the recent and the earlier stretch; a game in the
  last 14 days;
- a shuffle test of the player's own games (2,000 shuffles, 200,000 when p < 0.01);
- a 10% false-alarm limit per view and night (Benjamini-Hochberg).

**Nights:** every date with a regular-season game, from the first date by which 150 games have been
played. #620 read nights 28 days apart, so its listings were nearly separate; consecutive nights share
almost all their games, and one player can be listed many nights running. Distinct players and first
listings are therefore printed beside every count, and a named check repeats the rule on nights 28 days
apart.

## Chance baseline: fixed denominator

The player's level never changes, while games, dates and minutes keep their real order. #620 did this by
sharing a whole-number total over the games, which cannot be done for a signed figure. Here, for each
player and stat:

1. take the season level L, and each game's leftover after L x minutes;
2. divide each leftover by the square root of the minutes, so long and short games are on one scale (in
   #620's draw, too, a game's variance grows with its minutes);
3. shuffle the leftovers over the player's games, put the minutes back, and add L x minutes;
4. shift in proportion to minutes so the season total is exactly the real one.

Draw 1 decides, as #620 used one draw. Draws 2 to 5 are printed and can flag a view as borderline.
Also run: three plain shuffles and one shuffle of 3-game runs.

## Showing rule

The owner's rule from #620: real listings **at least 4 times** the chance listings, and **at least 10**.
The 10 was set on 53 nights, so both floors are printed: plain 10, and 10 x nights tested / 53. **Only the
scaled floor can pass a view (confirmed by the owner, Amendment 4).** With no chance listings the ratio counts as met
and the (scaled) floor decides. A view is borderline when one listing either
way, or another baseline draw, would change its result. No check can turn a fail into a pass; a pass that
the 28-day, shuffle or unscaled check overturns is "pass, checks disagree".

## Did listings hold up?

For each first listing with at least 5 later games: was the player's level over the next 5 games still on
the listed side of the earlier level? Count and share, beside the same count and share on the no-change
runs.

## Pregame margins for 2025-26

Each win probability curve needs a pregame margin. Those on file for 2025-26 were made from full-season
ratings, so they already know the results. They are replaced by margins built **only from games on earlier
dates**.

- **Not the production path.** This season's margins come from `build_matchups_dataset.R`. It cannot be run
  as of a 2025-26 date: its rosters, injuries and player ratings are overwritten daily, with no dated
  copies for that season.
- **Used instead:** candidate b of the prior-season study (NBA_analytics#563), an existing walk-forward
  forecast, with its constants frozen on seasons to 2023-24. Nothing is refitted. Code:
  `R/wpa_pregame_margins.R`, run by `tools/wpa_pregame_margins.R`.
  - r = net points per 100 possessions in this season's games on earlier dates; n = how many;
  - estimate = (n x r + m x rho x last season's final rating) / (n + m), with m about 20 and rho about 0.51;
  - home win probability = logistic(intercept + slope x estimate gap); margin = 11.8 x its normal quantile.
- **First weeks: last season is carried over and no game is left out.** On opening night a team's estimate
  is about half of last season's rating; the carry-over weighs as much as about 20 games. Why: #563 found
  last season says more than this one until about game 8 (95% 5 to 11); home advantage alone would treat
  every opening-week game as even teams; dropping the weeks would take games out of the earlier level that
  every listing is compared with. This was decided before any 2025-26 figure of this study was seen.
- **Neutral sites** are not marked in any file here, so the listed home team keeps its home term (production
  gives none).
- **A game with no usable play-by-play** still gets a margin from earlier games, but does not count in later
  ratings. Nothing is fetched.
- **Also reported, never used instead:** estimate gap + 2.40 points, the way production adds its home term.

Checks on the margins, fixed here:

1. **Look-ahead:** for every date, change all results on or after it; no margin up to that date may move. The
   same test must fail on a planted leak. The file cut off before 2026-02-01 must give the same margins.
2. **Calibration:** final home margin against pregame margin by fifth, with counts and 95% intervals (both
   teams' seasons, 30 blocks; weeks). A fifth is flagged when both intervals leave out 0. A home tilt of
   about 1 point is expected, because 2025-26 home margins were smaller than in the fit seasons.
3. **Against the hindsight margins**, by month, in points.

Nothing in the method changes because of these checks. A smallest difference of 1 point matters (about 3
percentage points of starting probability in an even game).

## Already known

- #563 scored candidate b on 2024-25 and 2025-26 together: Brier 0.2094, home record 0.2133; against the
  version without carry-over -0.0006 (-0.0026 to +0.0014). The constants are blind to 2025-26; the choice of
  this candidate is not.
- The first measurement on 48 nights of 2026-27 predicts that every view fails.
- One 2025-26 game was built in the feasibility step.

## Season in progress

2026-27 is rerun with the same code. Its margins are the ones the production pipeline logged before each
game, a different method from the 2025-26 margins; that is said beside every comparison.

## Before any listing is computed

An amendment lists the backfilled files (count, size, md5). Backfill checks: games built against scheduled
with every skip named; team change equal to players plus the unattributed part; event-type and missing-field
counts. Second derivation: the 40th tested night, all ten views, by separate code. Hand-check: every real
first listing if 100 or fewer, otherwise 30 drawn with seed 676.

## Amendment 1 (2026-12-30, 19:55)

**Seen by then:** the margin checks above, run once at commit 3f42af2f. No win probability added or
change-board figure for 2025-26 exists. **No rule and no code changes.** It corrects one sentence and records
three data facts.

1. **Correction.** The section on margins says the margins on file came from full-season ratings and "already
   know the results". More exactly: they use one fixed rating per team for the whole season, taken after the
   season from an undated projected-standings file (`seed_prediction_log()`). Backed out of the 1,230 margins,
   those ratings do not match the teams' final 2025-26 ratings (correlation 0.77, average gap 3.1 points per 100
   possessions). They were not available before the games and do not follow the season; they are still
   replaced, for that reason.
2. **Play-by-play needs attention for three games, not one**, before the backfill: 401810469 (absent),
   401810087 (score goes backward, 24 rows) and 401810102 (score ends 6 points short of the box score, whose
   player points add up). The other 1,227 finals agree with the box scores. How the last two are handled is to be
   written here before the backfill.
3. **The player box is missing minutes for the Bulls in 9 games** (8 to 17 of 240 or more; in 6 of the 9, and one
   further game, player points also fall short of the team score). Affected players would lose those games; the
   count is to be reported with the results.
4. Every scheduled game, 401810469 included, has a box-score result, so calibration covers all 1,230.

## Amendment 2 (2026-12-30, 20:00)

**Seen by then:** the cached play-by-play and box scores of all 1,230 scheduled games (counts, clocks, scores,
players), and the one game fetched tonight. No win probability added, archive or change-board figure for 2025-26 was
seen, apart from the single step 0 game. The rules on views, chance baseline and showing bar do not change.

1. **Correction.** Amendment 1 gives its time as 19:55; it was committed at 19:45. The JSON names the build as
   `tools/build_wpa_dataset.R`; the file is `build_wpa_dataset.R` at the repository root.
2. **Which games are built.** A game is built only if, over its plays in order, neither team's score ever falls and the
   last play shows the official final score. The test was fixed after looking at the plays, and before any win
   probability added. 1,227 of 1,230 games pass. Three fail and are **left out: 401810087, 401810102, 401810469.**
   - **401810087** (DEN 123 at MIN 112): the score falls at 24 of 506 plays, by 1 to 4 points, all in periods 3 and 4.
     The last play has the right final, but the scoring plays add up to 127 to 116, four too many for each team: four
     scoring plays are there twice. The box score adds up; the plays are wrong.
   - **401810102** (OKC 126 at NOP 109): the plays end 120 to 109. OKC is 6 short, all of it one player: 17 points in the
     box score, 11 in the plays, with 3 shots missing, two of them made threes. The box score adds up; the plays are
     incomplete.
   - **401810469** (LAC 110 at CHI 138): it was absent from the cache and was fetched tonight (one request, 35,050 bytes
     received, 327,308 unpacked, 426 plays). **The fetched plays are incomplete too:** they end 107 to 129, so LAC is 3
     short and CHI 9, all in period 4. The box score adds up.
3. **Why leave them out instead of repairing them.** For 401810102 and 401810469 a repair would mean inventing plays:
   nothing shows when the missing shots happened. For 401810087 a mechanical repair was tried on the plays (drop the
   later of two plays with the same period, type, team and players within 2 seconds; add the score up again). It
   removes 11 plays and gets the final score, and every player's made shots and free throws, right. One shot attempt
   and four rebounds are still extra and the order of plays in periods 3 and 4 stays uncertain, so the repaired curve
   could not be checked. The same rule cannot be used season-wide: 612 games have such pairs, and nearly all of those
   games add up without removing any.
4. **What leaving them out drops.** 64 player-games with minutes (18, 22 and 24) of 26,547, 46 of them with 15 or more
   minutes. In those games neither the win probability added nor the minutes count, for either team, so a window or an
   earlier level reaches one game further back. The three games keep their margins and stay in the calibration.
5. **Alternative, pending owner decision:** ask the provider again for 401810087 and 401810102, one request each. If a
   new copy passes the test in point 2 it is built and an amendment says so; if not, the game stays out. For 401810469
   tonight's copy is already the provider's current one, so asking again now is unlikely to help.
6. **The Bulls player without an id.** In 22 Bulls games the cached box score has one row with no player id, no name and
   no minutes, for someone who played. In all 21 that have plays in the cache it is the same player id, 5107156, who is
   absent from the box score and comes on or goes off for the Bulls. Two rules:
   - **On the floor:** a player id missing from a game's box score that takes part in that game's substitutions, always
     for the same team, is treated as that team's player, named "unlisted <id>". Without this the five players on
     the floor are wrong and value goes to the wrong teammates. It applies to these 21 games and no others. The other
     ids missing from box scores never take part in a substitution and get no team and no value.
   - **On the board:** a player-game without minutes has no rate, so all 22 are left out and counted, never filled in
     (21 in built games, and 401810469). No named Bulls player loses a game. Nine games had looked short by 8 or more
     minutes; the missing player explains them, and the 13 others are short by 5 minutes or fewer.
   - Also without a rate, all teams: 80 player-games listed with 0 minutes and 13 with an id but no minutes (2 of the 13
     appear in a play).
7. **Clock format and dropped plays.** The cache writes the last minute of a period as "0:38.5" or "0:8.5", where
   the provider sends "38.5" and "8.5". The archive builder skips "0:8.5" without an error (25,931 of 596,774 plays) and
   reads "0:38.5" without its tenth of a second (42,216 plays). `tools/wpa_backfill_archives.mjs`
   rewrites the clock and compares plays in with plays out for every game; one lost play fails the run. Play text is
   not read or stored.
8. **Kept, but noted:** in 10 built games some players' points in the plays differ from the box score. In nine, points
   sit with a different teammate; in 401809511 a one-point step is missing from the scoring plays, though the
   running score is right. The change goes to whoever the plays name.

## Amendment 3 (2026-12-30, 20:23)

**Seen by then:** the backfill checks below, run once on the archives built at commit f756a40d. They print team totals for
the 8 team-games with the largest unattributed value and no player's value. The build also writes a season player
table and a reliability curve; neither was opened. No change-board listing or chance baseline exists. **No rule
changes.**

1. **Backfilled files** (study scratch folder, not published). The last column is the md5 of the sorted list of each file's md5.

| Folder | Files | Bytes | md5 |
|---|---|---|---|
| flow | 1,227 | 207,596,824 | f532dfeeb17569cfdc52a77202d38df7 |
| games | 1,227 | 2,799,899 | 523c2f5f4e8e5aeb13f18eddc014b4d5 |
| wpa_games | 1,227 | 55,844,784 | b82bc2d56ced1ce6bcfbfc4fa4d3803e |

2. **Games built: 1,227 of 1,230.** The three left out are the ones in Amendment 2. 595,787 plays went in and 595,787
   came out; no game lost a play.
3. **Team change against players plus unattributed:** equal in 2,454 of 2,454 team-games, largest gap 3.3e-16 at full
   precision; from the written files, rounded to 4 places, the largest gap is 0.0003 and all are within rounding.
4. **Player-games:** all 26,483 with minutes in the built games have a win probability added. 96 have one but no
   minutes and are left out: 21 of the Bulls player without an id, 73 listed with 0 minutes, 2 with no minutes recorded.
5. **Unattributed value, for the owner to know about:** in 9 team-games (9 of 2,454) the five players on the floor
   cannot be worked out for all or part of one period, so changes nobody is named for go to the team, not to players. The largest
   is HOU in 401809947, period 4: -0.80 of a win. They are kept, as in the published build for the current season, and
   the players' minutes count in full. The other seven are 401809510 BOS, 401810020 MIL, 401810162 MEM,
   401810360 PHX, 401810453 MIN, 401810778 MIA and 401839023 MIA; 401810517 HOU has 4 such plays and no value.
6. **Cache against the provider:** compared for one game only, 401810434: 544 of 544 plays, 11 fields each, no
   difference. For 401810469 only the box score and final could be compared; they agree, apart from the Bulls player whose
   id the cache lacks. The other 1,228 games, all 54 overtime games among them, are unchecked against the provider.

## Amendment 4 (2026-12-30, 20:24)

**Seen by then:** nothing beyond Amendment 3. No change-board listing or chance baseline exists for any season.

1. **The listing floor is settled.** Asked "Should a view need the scaled minimum of about 27 listings to pass, or the
   plain 10?", the owner answered on 2026-12-30, 20:23 EST: "Use the scaled minimum, about 27". This replaces "pending
   owner confirmation" in the showing rule; the rule itself is as first written.
2. **Floor:** 10 x nights tested / 53, where nights tested is the view's own count of nights with at least one player
   tested. "About 27" is what about 143 nights give; the count found for each view is used, not 27.
3. **Rounding:** the floor is not rounded before the comparison. A view meets it when its real listings are at or above the
   exact figure, which is the same as rounding the floor up to a whole listing: 143 nights give 26.98, so 27 are needed;
   144 give 27.17, so 28. It is printed to 1 decimal beside the whole number needed.
4. **2026-27 so far:** the same formula and rounding with that run's own nights tested. Under 53 nights the floor is below
   the plain 10 (48 nights give 9.06, so 10 are needed; 47 give 8.87, so 9). No separate minimum of 10 is added.
5. **Unchanged:** real listings at least 4 times the chance listings. Both floors are printed for every view, and a view
   passes only on the scaled one.

## Amendment 5 (2026-12-30, 20:33)

**Seen by then:** nothing beyond Amendment 4. The two games below have not been asked for again yet. No change-board listing
or chance baseline exists for any season. The rules on views, chance baseline and showing bar do not change.

1. **Owner decision.** Asked on 2026-12-30, about 20:40 EST by the asker's note, "Should the 676 session fetch the two
   faulty 2025-26 games again, or leave both out?", the owner answered that and one other question together: "Yes all the
   above". Read as: fetch both. This settles point 5 of Amendment 2.
2. **What is fetched.** 401810087 and 401810102 only, one request each, same address as before. A request that fails
   is not repeated.
3. **Checks on each fresh copy.** All must pass:
   - **A.** It answers with status 200, is the same game with the same home and away teams, is marked completed, has plays,
     and its final score equals the cached box score's for both teams.
   - **B.** Over its plays in the order sent, neither team's score ever falls.
   - **C.** The last play shows the final score for both teams.
   - **D.** The points of its scoring plays add up to the final score for each team. This is stricter than the rule
     for the other games, because the cached 401810087 passed C while four scoring plays were there twice.
4. **If all pass,** the fresh plays replace the cached plays for that game and it is built. Names, sides and minutes still
   come from the cached box score, as for every game; any difference from the fresh box score is reported.
5. **If any fails,** the game is left out and counted as in Amendment 2, with the failed check named. No repair, no
   mixing of the two copies. One game can come in while the other stays out.
6. **Reported, but deciding nothing:** each player's points in the plays against the box score, plays that look doubled, and
   plays in the fresh copy against the cached one.
7. **After the build,** as for every game: plays in must equal plays out, every play has a win probability, and team
   change must equal players plus unattributed. A failure here stops the run and is reported.
8. **What is rebuilt.** Archives: only the two games. The win probability added step runs on the whole season, because each
   moment's importance is measured against the season's average; the importance-adjusted figures of other games can
   move slightly. The plain figures of other games must not move at all, and that is checked.
   Amendment 3's file list is replaced if any game comes in.

## Amendment 6 (2026-12-30, 20:43)

**Seen by then:** the two fresh copies and the results of Amendment 5's checks on them. No change-board listing or chance
baseline exists. **No rule changes.**

1. **Both fresh copies show the same faults, so both games stay out**, as Amendment 5 says. The backfill stays at 1,227 of
   1,230 games. The three left out are 401810087, 401810102 and 401810469.

| Game | Bytes received | Bytes unpacked | Plays | A | B | C | D |
|---|---|---|---|---|---|---|---|
| 401810087 | 40,324 | 420,934 | 506 | pass | **fail:** score falls at 24 plays | pass | **fail:** 127 to 116, final 123 to 112 |
| 401810102 | 39,391 | 390,268 | 481 | pass | pass | **fail:** OKC 6 short | **fail:** OKC 120, final 126 |

2. **The faults are the provider's, not the cache's.** Every play id is in both copies, 506 of 506 and 481 of 481. Score,
   clock, type, points and team agree on every play; the players named differ on 1 play of 401810087. All 408
   box-score figures compared agree with the cached box score.
3. **Nothing was rebuilt.** The file list in Amendment 3 still holds: all three md5s were taken again and match. The
   check on the written files was run again: 2,454 of 2,454 team-games balance.
4. **Compared with the provider so far:** plays of 3 games (401810434, 401810087, 401810102) and the box score and final of
   those and 401810469. The other 1,226 built games, all 54 overtime games among them, are unchecked.

## Amendment 7 (2026-12-30, 23:16)

**Seen by then:** nothing beyond Amendment 6, plus the model constants below, read from the code and the written files'
headers. The floor count in point 4 has not been computed. No change-board listing or chance baseline exists for
2025-26. **No rule changes.**

1. **Time correction.** The owner's "Yes all the above" came at about 20:31 EST on 2026-12-30. Amendment 5 says about
   20:40, which was the asker's error. Its commit time, 20:33, fits 20:31.
2. **Copied from the .json into the showing rule above:** with no chance listings the ratio counts as met and the
   (scaled) floor decides. The rule was already in force; the .md had left it out.
3. **Which season the model's constants come from.** The study's 2025-26 figures are a **hindsight reconstruction**.
   - *Importance scale.* The neutral figure divides each play's change by the play's importance, or by 0.1 when the
     importance is lower. Importance is measured against the average of the whole 2025-26 season (0.0109696), with that
     season's average seconds per play (5.962). Both were known only when the season was over. As a pure scale the
     average cancels in the shuffle test, but it also sets which plays fall at the 0.1 floor, and that does not cancel.
     A neutral view's p values, and a listing near the cutoff, can therefore move slightly. The plain figure uses
     neither constant.
   - *Win probability curve.* It was not fitted on a season here. Its sigma of 11.8 points comes from published work
     (see `config.R`).
   - *Possession term.* 1.117 points per possession and a 0.305 offensive rebound rate were derived from 2025-26 itself.
     They enter both the plain and the neutral figure.
   - *Why this does not by itself favor one side.* All of these were fixed before any shuffle and are the same for a
     player's early and late games, in the real order and in every shuffled order. That is the same treatment of early
     and late games. It does not mean the constants cannot move the test.
   - *Not tested.* A nightly board would have had only the averages to date. This study does not test that.
4. **Declared now: the floor count.** Season-wide for 2025-26, the number and share of plays at the 0.1 floor, and the
   share of neutral value they carry (the sum of absolute neutral changes). It is seen before any listing, is
   **reported, decides nothing** and changes no rule.
5. **The two seasons do not use the same method.** They differ in margins and in what the constants are based on:

| | 2025-26 (the study) | 2026-27 (in progress, sets nothing) |
|---|---|---|
| Pregame margins | rebuilt from earlier games only | logged by the production pipeline before each game |
| Average importance | 0.0109696, whole season | 0.0110757, season to 2026-12-29 |
| Seconds per play | 5.962, whole season | 5.866, season to 2026-12-29 |
| Possession term | from 2025-26, the same season | from 2025-26, the season before |
| Sigma | 11.8 | 11.8 |

   The 2026-27 averages are one pair for all its nights, so its early nights also use later games.
6. **2026-27 files**, listed before any listing is computed, as the rules ask: `web/public/data/wpa_games` at commit
   08c97307, 491 games from 2026-10-20 to 2026-12-29, 22,728,311 bytes, md5 of the md5 list
   `205a96bb0f56511eb62170bc1dd15dba`; and `nba_player_box_2027.rds`, 430,409 bytes, md5
   `48128498d4f6d1c22501912494e60926`. The 2025-26 files are those of Amendment 3.

## Amendment 8 (2026-12-30, 23:32)

**Seen by then:** beyond Amendment 7, only the floor count declared there: 133,700 of 595,787 plays (22.4%) are at the
0.1 floor and carry 7.5% of neutral value (0.6% of plain value); 5,774 plays (1.0%) lie within 10% of the floor. The study code ran on made-up seasons only. No 2025-26 listing or chance
baseline exists. **No rule changes**: this says how the code reads the rules where they left a choice.

1. **Faster code, same p values.** The board's shuffle runs too slowly for this many runs. `tools/wpa_change_board_shuffle.cpp`
   counts the same shuffles for several runs of one player at once: same seed, same random numbers in the same order,
   same subsets, same tie rule. `tests/test_wpa_change_board.R` requires p values identical to the unchanged
   `cb_test_view()` on a made-up season, and fails on a planted wrong game order. The same comparison is run on real
   nights after the results exist, and reported.
2. **Draws.** One order per player and draw is used for both figures. `unscaled_residuals` uses the order of draw 1.
   `fixed_home_margins` and `from_game_20` are each compared with their own fixed-denominator draw 1.
3. **NBA Cup finals are left out as games** in both seasons: 401809839 (2025-26) and 401909456 (2026-27). A date whose
   only game is the Cup final is not a night.
4. **`every_28_days`**: the first night and every 28th day after it; if that date had no game, the next night.
5. **First listing**: a player's first listed night in a view and direction. A later night, or a return after a gap, is
   not a new one. "The 40th tested night" of the second derivation is the 40th on which the 5-game views test a player.
6. **2026-27** gets the main runs, `every_28_days`, `shuffle_baseline` and `unscaled_residuals`. It does not get
   `fixed_home_margins` or `from_game_20`.
7. **First-measurement figures, defined:** regulars are players with 20 or more usable games and 15 or more minutes a
   game. The swing is the median regular's standard deviation of the single-game figure. "Averages differ by" is the
   standard deviation of the regulars' season averages. The change needed is z(1 - 0.1 / 2m) x swing x
   sqrt(1/n + 1/(k - n)), with m the players tested on an average night and k their median games: the smallest change that
   would be listed alone. Each is given per game and per 36 minutes. They describe; they decide nothing.

## Amendment 9 (2026-12-31, 01:19)

**Seen by then:** all results of both seasons, the second derivation and the games behind every first listing.
**No rule changes, and no 2025-26 figure changes.**

1. **A view that never tested anyone is "not tested".** The 2026-27 views at last 30 (plain and neutral) had 0 nights
   tested. With 0 listings on both sides and a floor of 0, the formula printed "pass". Old result: pass, for both. New
   result: "not tested". Code: `tools/wpa_change_board_results.R`, commit a4e9c6aa. All other results are as before.
2. **Second derivation, comparison of p values.** The standard error took both sides as using 200,000 shuffles whenever
   either p was under 0.01. Now each side uses its own number (200,000 under 0.01, otherwise 2,000). Old largest gap:
   13.7 standard errors. The new one is printed in the write-up. The p values themselves did not change.

## Amendment 10 (2026-12-31, 01:26)

**Seen by then:** all results and the independent review. **No rule changes. No listing, chance figure, floor or result changes.**

1. **The swing per 36 minutes now follows Amendment 8, point 7.** The code had weighted each game by its minutes; the rule is
   the plain standard deviation of the single-game figure. Old figures for 2025-26: 0.178 plain and 0.158 neutral. The new ones
   are in the write-up, and the changes needed move with them. The figures per game were already as defined.
2. **Added after the results, deciding nothing:** `tools/wpa_change_board_extra.py` (large neutral games, what one game does to
   one player's listing, a summary of the margin checks run on 2026-12-30) and `tools/wpa_change_board_same_code.R` (the
   comparison of Amendment 8, point 1, from a committed script, with the count that agrees).
