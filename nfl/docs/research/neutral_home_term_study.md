# No home term at neutral sites (kailot-harris/NFL_analytics#498)

Skill: stat-study v1.3. Source commit: `c435c9048d869e0cf1d35f6e9fa7a79a8d8a203b`. Rules commit: `d1c7a665`. Script: `tools/neutral_home_term_study.R`.
Base: `main` at `bb638c85c3b6ae33e97bcdb10abb1655eebfe48f`.
Rules: `docs/research/neutral_home_term_rules.md` and `.json`, with three amendments. No score had been seen when any of them was written.
The code change that this study measures is in the same pull request. No constant was re-fitted.

## Answer
A game at a neutral site no longer gives the listed home team a home term. Over 110 neutral-site games since 2003, the mean Brier score (squared error of the win chance, lower is better) was 0.2215 with the term and 0.2095 without it. The difference is −0.0120 (−0.0233 to 0.0011; 98 home-club season blocks). Verdict: cannot be told apart (checks disagree); this set of games could detect a difference of about 0.0123.
Over all 6,444 games the difference is −0.00019 (−0.00043 to 0.00002; 768 home-club season blocks). Verdict: cannot be told apart (checks disagree); detectable size 0.0002.
Neither comparison reads worse, so by the rule set beforehand the change is recommended. It is a correction to what the forecast means, not a proven gain in accuracy.
Every season had been seen before, so this is a backtest with no untouched test season.

## Question
When a game is played at a neutral site, does leaving out the home term change how good our pre-game win chances were?

- Unit: one game. Population: Completed NFL games with a decided winner, seasons 2003 to 2026 to date, regular season and postseason, that the walk-forward table can rate. Ties are left out, as production grading does.
- Primary comparison: mean Brier score, new minus map, over neutral games.
- Secondary: neutral_logloss: log loss, new minus map, neutral games; all_brier: Brier, new minus map, all games; all_logloss: log loss, new minus map, all games; map_brier: Brier, map minus old, games all arms score.
- Smallest difference that matters: 0.002 for neutral games, 0.0005 for all games. Taking 1.9 points off a forecast moves the win chance by about 0.06. If the true home term at neutral sites were zero the expected gain is about 0.06 squared, 0.0036 a neutral game; about half of that is the least worth calling a gain. Neutral games are about 1 in 60 of all games, so the all-games figure can only move by a small part of that; 0.0005 is used there as the size below which nobody reading the site would notice.
- Blocks: the home club's season, and the whole season. Checks: all games in the set; without the 20 listed games; regular season only; without 2020; each season left out in turn.
- Rehearsal: synthetic games in tests/test_neutral_home_term.R and tests/test_neutral_home_term_lookahead.R only.
- Three versions: **old**, the four model files exactly as at the base commit; **map**, new code with the schedule's location column removed: only the old team codes are mapped (issue 488); **new**, new code: team codes mapped and no home term at neutral sites.

## Data
- Schedules, play-by-play team ratings and depth charts from nflverse, read from existing local files. The 28 files, with size and md5, are in the rules JSON; the script stops if one is missing or different. Nothing was downloaded.
- 6,460 completed games, 2003 to 2026 to date. 16 ties are not scored, as in production grading.
- Neutral games: 111, of which 110 had a winner. The schedule labels 99 of them. The other 12 come from a list of 20 games in `config.R` that were labelled as home games but played outside the club's area; the 2002 ones are used by Elo and not scored. The listed home side won 44 of 110 (40.0%).
- Clubs that moved are followed under today's code: OAK as LV, SD as LAC, STL as LA.

## Method
- The forecast is the production blend: half ridge model, half Elo, each with the quarterback-backup adjustment where a depth chart is on record (see Data quality). The ridge model is trained only on earlier seasons and Elo uses only earlier games.
- Ridge half at a neutral site: the fitted home term is subtracted from the forecast. The fit itself is unchanged. Elo half: no home term in the forecast or in the rating update after the game.
- Ranges are 95% ranges from 2,000 resamples of whole blocks, seed 498. Ranges with fewer than thirty blocks are labelled optimistic.
- One rule was tested and nothing was tuned, so there is no holdout stage.
- Production as comparator: its constants were chosen with most of these seasons known.

## Verification
- **Second derivation.** `tools/neutral_home_term_check.py` recomputes from the committed games CSV the win chances (from the margins), the main game counts, and each comparison's scores, differences, ranges and verdict. Its own resamples may differ from the reported range ends by up to a tenth of the range. It shares no function with the R script. The independent review recomputed the correct picks, margin gaps and 2026 figures; the fitted home terms were computed once only. It passes, and fails when one result is reversed (`--plant`). It does not rebuild the ratings behind the margins.
- **Hand-check.** None was made for this study: the neutral labels are an automated check. `tests/test_neutral_home_term.R` compares the listed games with the stadium recorded in the finished home-advantage study.
- **Look-ahead test.** `tests/test_neutral_home_term_lookahead.R` calls the study's own forecast function on made-up seasons, changes every result of the last one, and requires all earlier forecasts to stay the same.
- **Rendering.** `Rscript tools/neutral_home_term_render.R --check` compares this file and the pull request text with the results.
- **Independent review.** `docs/research/neutral_home_term_review.md`.

## Data quality
- Duplicate game ids: 0. Missing location: 0. Missing game type: 0.
- The old code rated 5,776 of the games and silently left out 684, all involving a club that has since moved. Seasons 2003 to 2019 are affected. The new code rates 6,460.
- A quarterback record was found for 91.4% of home sides and 91.4% of away sides, regular season only. The reader used here has none for 2025, 2026 or the playoffs, so 40 of the 111 neutral games have no quarterback adjustment. This is the same in all three versions.

## Findings

| Comparison | Games | Before | After | Difference, home-club season blocks | Difference, season blocks | Detectable | Verdict |
|---|---|---|---|---|---|---|---|
| neutral_brier (primary) | 110 | 0.2215 | 0.2095 | −0.0120 (−0.0233 to 0.0011; 98 home-club season blocks) | −0.0120 (−0.0233 to 0.0013; 24 season blocks, optimistic) | 0.0123 | cannot be told apart (checks disagree) |
| neutral_logloss | 110 | 0.6333 | 0.6065 | −0.0267 (−0.0506 to 0.0012; 98 home-club season blocks) | −0.0267 (−0.0508 to 0.0019; 24 season blocks, optimistic) | 0.0264 | cannot be told apart (checks disagree) |
| all_brier | 6,444 | 0.2209 | 0.2207 | −0.00019 (−0.00043 to 0.00002; 768 home-club season blocks) | −0.00019 (−0.00038 to 0.00004; 24 season blocks, optimistic) | 0.0002 | cannot be told apart (checks disagree) |
| all_logloss | 6,444 | 0.6321 | 0.6317 | −0.00041 (−0.00093 to 0.00003; 768 home-club season blocks) | −0.00041 (−0.00083 to 0.00008; 24 season blocks, optimistic) | 0.0005 | cannot be told apart (checks disagree) |
| map_brier | 5,761 | 0.2219 | 0.2220 | 0.00003 (−0.00010 to 0.00016; 724 home-club season blocks) | 0.00003 (−0.00012 to 0.00017; 24 season blocks, optimistic) | 0.0001 | cannot be told apart |

`map_brier` is old code against mapped team codes (kailot-harris/NFL_analytics#488); the other rows are the neutral rule alone.

Primary comparison, other checks (home-club season blocks):
- without the listed games: −0.0087 (−0.0211 to 0.0039; 93 home-club season blocks)
- regular season only: −0.0094 (−0.0226 to 0.0056; 76 home-club season blocks)
- without 2020: −0.0115 (−0.0233 to 0.0009; 96 home-club season blocks)
- each season left out in turn: the range excludes zero only when one of these is left out: 2015, 2021, 2024

### Exploratory
- Correct picks at neutral sites: 71 of 110 (64.5%) with the term, 79 of 110 (71.8%) without. All games: 4,130 of 6,444 (64.1%) and 4,146 of 6,444 (64.3%).
- Actual minus forecast margin of the listed home side at neutral sites, in points: −2.6 (−5.3 to −0.1; 99 home-club season blocks) with the term, −0.4 (−3.0 to 2.1; 99 blocks) without.
- The ridge model's fitted home term is 2.29 points when trained on all games and 2.34 when neutral games are left out of training (102 of 6,232). The fit was left as it is.
- 2026 so far: 9 neutral games, whose home win chance falls by 6.4 percentage points on average. No other 2026 game moves by more than 0.7 points.

## What could be shown
Nothing new. The forecast for a neutral game changes on the pages that already show it.

## Limits
- "Detectable" is half the width of the wider range, not a power calculation.
- Neutral games are few, and 24 of the 110 are playoff games, most of them Super Bowls.
- Some neutral games are closer to one club's home, or are a second home for it. The rule treats all of them alike.
- Travel and crowd make-up are not recorded in the data used.

## Not checked
- The ratings behind the margins were not rebuilt on a second path.
- The full model comparison harness (`tools/model_backtest_harness.R`) was not re-run: it rewrites published files. Its published game counts still leave out the OAK, SD and STL games.
- The live quarterback rule merged from `main` after this run (kailot-harris/NFL_analytics#490) changes live forecasts only; the comparison was not re-run on it.

## Reproduce
`Rscript tools/neutral_home_term_study.R` from the repo root, with `NHT_DATA_DIR` naming the folder that holds the files listed in the rules JSON. Then `Rscript tools/neutral_home_term_render.R`.
