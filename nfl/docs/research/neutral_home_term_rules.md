# Rules: no home term at neutral sites (NFL_analytics#498)

Written and committed before any score was computed for this study. Skill: stat-study v1.3.
The machine-readable copy, with every data file's size and md5, is `neutral_home_term_rules.json`.

**Question.** When a game is played at a neutral site, does leaving out the home term change how good our pre-game win chances were?

**Games.** Completed NFL games with a decided winner, seasons 2003 to 2026 to date, regular season and postseason, that the walk-forward table can rate. Ties are left out, as production grading does.

**Three versions of the forecast**
- old: the four model files exactly as at the base commit (`bb638c85c3b6ae33e97bcdb10abb1655eebfe48f`).
- map: new code with the schedule's location column removed: only the old team codes are mapped (issue 488).
- new: new code: team codes mapped and no home term at neutral sites.

A game is neutral when the schedule says so or when its id is in `NEUTRAL_SITE_GAME_IDS`
(`config.R`): 20 games from 2002 to 2012 labelled Home but played outside the listed home club's own
area (Chicago's 2002 season in Champaign, New Orleans' 2005 season in New Jersey, San Antonio and
Baton Rouge, four Buffalo games in Toronto). Minnesota's December 2010 game at another Minneapolis
stadium stays a home game. The 2002 ones are used by Elo but not scored.

**Primary comparison.** mean Brier score, new minus map, over neutral games.

**Secondary.**
- neutral_logloss: log loss, new minus map, neutral games.
- all_brier: Brier, new minus map, all games.
- all_logloss: log loss, new minus map, all games.
- map_brier: Brier, map minus old, games all arms score.

**Smallest difference that matters.** 0.002 for neutral games, 0.0005 for all games.
Taking 1.9 points off a forecast moves the win chance by about 0.06. If the true home term at neutral sites were zero the expected gain is about 0.06 squared, 0.0036 a neutral game; about half of that is the least worth calling a gain. Neutral games are about 1 in 60 of all games, so the all-games figure can only move by a small part of that; 0.0005 is used there as the size below which nobody reading the site would notice.

**Blocks.** The home club's season, and the whole season. Both hold several games of one team.
2000 resamples, seed 498. The season block count is under 30, so its intervals are labelled
optimistic.

**Checks.** all games in the set; without the 20 listed games; regular season only; without 2020; each season left out in turn.

**Decision rule.** The change is a correction to what the forecast means and was approved as one. It is recommended unless the primary comparison or all_brier reads 'worse'. A result of 'cannot be told apart' is expected and is not evidence of a gain.

**Scores already known.**
- Issue 439 study, neutral games 2016-2026 (66 games): Brier 0.2249 with production's term and 0.2233 with none, difference -0.0016 (-0.0153 to 0.0114), on a rating-only version of the model; about 0 without 2020.
- The same study's all-game holdout scores and its per-game file for 2002-2026.
- Production's published accuracy, Brier and log loss for 2025 and 2026, and the harness figures in earlier write-ups (5,548 games scored).
- The 2026 games' results are known. There is no untouched test season.

**No tuning.** One rule is tested and no constant is fitted: K, sigma, NFL_HCA (1.93) and the Elo home term (48) stay as they are. There is no holdout stage because every season has been seen.

**Rehearsal.** synthetic games in tests/test_neutral_home_term.R and tests/test_neutral_home_term_lookahead.R only.

## Amendment 1 (2026-12-27, 00:10)

No code had been run and no score of this study computed. The owner confirmed that the Super Bowl
is always neutral, so `neutral_site_flags()` also flags any game of type SB. The schedule already
labels all 24 Super Bowls of 2002-2025 as neutral, so the set of games does not change.

## Amendment 2 (2026-12-27, 03:52)

The first run stopped at its first step, before any game was scored and with nothing printed or
written: the rules named the base commit as bb638c85 plus two wrong characters. The base is commit
`bb638c85c3b6ae33e97bcdb10abb1655eebfe48f`, the parent of the rules commit, now written in full. The
script also stops with a clear message when the base cannot be read. Nothing else changed.

## Amendment 3 (2026-12-27, 04:02)

The second run was stopped from outside by a ten-minute time limit while it was making the third
set of forecasts. No score was computed, printed or written. The same code runs again.
