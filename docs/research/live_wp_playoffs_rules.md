# Rules: the live win chance on playoff games (NFL_analytics#516)

Committed before any live-model score was computed on a playoff play. Skill: stat-study v1.3. Seed 516.
`live_wp_playoffs_rules.json` holds the exact definitions and every data file's size and md5. Research only:
nothing here changes the site, the shipped model file or the pipeline.

**Question.** Does our live win chance work on playoff games, up to the end of the fourth quarter, well enough to
drop the note that says it was built on regular-season games only?

**Answer.** Yes, no, or cannot tell. "Cannot tell" keeps the note.

## Games and plays

| | Playoffs | Regular season |
|---|---|---|
| Games scored, 2008 to 2025 | 210 | 4,673 |
| Plays in quarters 1 to 4 | 30,777 | 689,131 |

- Same play filter as the bake-off (`lw_build_plays()`), then quarters 1 to 4 only. Overtime is out of scope.
- Games that went to overtime keep their first four quarters; 18 of the 210 playoff games did.
- Score, clock and timeouts are as they stood at the snap. Ties are left out.
- 2026 is neither fitted nor scored.

**Why 2008.** It is the first season with five earlier ones to train on. The bake-off's 2018 to 2025 holds only 100
playoff games.

## What is scored

The shipped specification: logistic, with timeouts and its expected-points table. For each scored season it is refitted on
the regular seasons from 2003 up to the year before. No playoff play is ever trained on, and both groups in a season
are scored by the same fit. The shipped coefficients themselves are not scored, because they were fitted on 2002 to 2025.

**Pre-game input.** `margin_forecast` from the issue 535 study: production's pre-game model replayed from earlier
games only. It is a **backtest**, not what the site showed. The same source serves training, both groups and both models.

**Baseline.** The bake-off's score-and-clock model, with the same pre-game margin.

**First, match the bake-off.** Before any playoff score, the same code scores the bake-off's regular-season plays for 2018 to
2025. Each season's log loss must be within 0.005 of the published figure, or the study stops.

## Comparisons

| | What | Better is |
|---|---|---|
| **Primary: playoff advantage** | playoff plays: log loss, live model minus baseline | below 0 |
| Advantage change | playoff advantage minus regular-season advantage | below 0 |
| Own gap | playoffs minus regular season: Brier score beyond what the model's own chances expect, which takes out how close the games were | below 0 |
| Playoff advantage, Brier | the primary in Brier score | below 0 |

Smallest difference that matters: 0.005 log loss, 0.002 Brier, as in issues 498, 517 and 535.

## Pass mark

Checked in this order.

1. **No:** the playoff advantage, the advantage change or the own gap reads "worse".
2. **Yes:** all four of these hold.
   - The playoff advantage reads "better".
   - The model kept at least half of its advantage: the upper end of the range of the advantage change is below 0.025
     for every block choice, all games in.
   - The live model's calibration error on playoff plays is no higher than the baseline's.
   - On 2018 to 2025 alone, the playoff advantage is below 0 and the advantage change is below 0.025.
3. **Cannot tell:** anything else. The write-up names each condition that failed.

0.025 is half of 0.04977, the shipped model's advantage in its final regular-season test. A model that lost more than
half of it in the playoffs should not go without a note.

## What 210 games can detect

Worked out beforehand from the bake-off's published range and from made-up games, with no real score.

| Comparison | Detectable, either way |
|---|---|
| Playoff advantage | about 0.024 log loss |
| Advantage change | about 0.024 log loss |
| Own gap | about 0.016 Brier |

- An advantage like the regular season's 0.050 should show.
- **The kept-half test is tight.** If the advantage did not change at all in the playoffs, that test would still pass only
  about half the time. "Cannot tell" is a likely answer even for a model that works just as well.
- A drop smaller than about 0.024 log loss would not show.

## Ranges and checks

Plays from one game are not independent, so whole blocks are resampled, both groups together: 2,000 times, seed 516,
95% ranges, three ways.

- The home club's season: 576 blocks, 146 of them with a playoff game.
- The season: 18 blocks, so labelled optimistic.
- The game: 4,883 blocks.

Each is crossed with: all games, without 2020, without neutral-site games, and each season left out in turn. The words
"better", "worse" and "cannot be told apart" follow section 11 of the skill and need every block and check to agree.

## No untouched season

The model family was picked on the 2018 to 2025 regular seasons, and production's constants were set on seasons through
2025, playoffs included. So there is no holdout stage. The live model has never been fitted to, chosen on or scored on a
playoff play. The 2026 postseason is the first fully untouched one.

Choosing on regular seasons may flatter that side, which works against a "yes". The other known biases are in the JSON.

## Scores already known

- **Playoffs:** no live-model score, anywhere.
- **Regular season:** the bake-off's fold and 2026 figures (`docs/live_wp_model_bakeoff.md`).
- **Pre-game forecasts alone (issue 535):** Brier 0.2227 on playoff games, 0.2208 on regular-season games; cannot be told
  apart, too few to judge.

Before this commit only field counts, team codes and pre-game margins were looked at. Nothing was fitted or scored.

## Checks on the work

- **Look-ahead test** on made-up seasons, running the study's own fold function.
- **Second derivation** in Python: own features, own model fit, own baseline, scores, ranges and answer. It shares the file
  reader, the pre-game margins and the expected-points tables. Scores must agree to 0.00001 and range ends to 12% of the range's width.
- **Planted faults,** all three must be caught:
  - the scored season let into training (the look-ahead test must fail);
  - a swapped winner and a season of turned-round scores (the second derivation must fail);
  - the chance given to the wrong club in 42 of the 210 playoff games (the answer must not be "yes").
- **Hand check** of 30 playoff and 30 regular-season plays, and of all 210 playoff winners.
- **Independent review** by a reviewer that did not write the study.

## The study stops and reports if

a data file is missing or its md5 differs, a count above differs, the bake-off match fails, or an input turns out to
need after-game information. Nothing is downloaded.

## Amendment 1 (2026-12-31, 00:10)

**What had been seen:** the counts, the bake-off match (all eight seasons within 0.0032) and which fits lacked a
coefficient. The first full run stopped with an error on the 2008 season before it printed or wrote any score. No
playoff score had been seen.

**What changed:** code only. In the five fits for 2008 to 2012, every training play in overtime was tied, because a first
score ended the game under the rules of the time. The model's term for the lead in overtime was therefore zero on every
play and got no coefficient, and the scoring code stopped. The study now sets that one coefficient to zero, and stops if
any other is missing. The term is zero on every regulation play, so no scored chance depends on it. The question, games,
comparisons, limits and pass mark are unchanged.

## Amendment 2 (2026-12-31, 00:21)

**What had been seen:** all results of the full run at `2890f1c5`: answer "yes", with every comparison.

**What changed:** only the Python check. Its model fit did not finish for 2013, and so nothing had been compared yet. In
2012 whoever led in overtime won, on every training play, so the weight of the overtime lead term has no finite answer
and the fit kept stepping until it failed. The fit now stops once the loss no longer changes. The tolerances set in the
rules are the same. The study's code and results were not changed or run again.

## Amendment 3 (2026-12-31, 01:15)

**What had been seen:** all results, the second derivation and the independent review.

**What changed:** the write-up and the script that fills it, not the study. After the results were seen the render script
gained functions that fill the pass-mark table, list the leave-out checks past the 0.025 limit, and give the share of the
advantage from games that reached overtime and the number of Super Bowls at neutral sites. The write-up was reworded after
the review. Left out of the two amendments above: Amendment 1 also changed the Python check, in the same way as the study
code, and added three tests. The rules JSON was not changed after the rules commit, so its `amendments` list is empty;
the amendments are in this file only.

## Amendment 4 (2026-12-31, 11:30)

**What had been seen:** everything in Amendment 3 and the review of the pull request.

**What changed:** wording, labels and rendering, not the study; no figure changed.

- The hand check named under the planned checks was not made. The author's script compared the 60 plays with the raw
  rows, and so did a script of the reviewer. No person read them. It is now labelled an automated check.
- The render script also fills and checks the pull request text, and reads the Super Bowl figures from the results.
- The write-up gained a section on neutral sites and the Super Bowl, and three entries under "Not checked".
- One comment in the Python check was reworded.
