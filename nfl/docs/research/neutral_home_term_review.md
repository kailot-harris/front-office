# Independent review of the neutral-site study (kailot-harris/NFL_analytics#498)

Date: 2026-12-27. Reviewed at commit `5c067652` by a separate agent that did not write the work. It read the code, rules and texts, recomputed the figures from `neutral_home_term_study_games.csv` with its own script, and ran no R.

## Result
No defect in the live forecast. Every point estimate it recomputed matches the results JSON, and every verdict agrees with its own ranges.

| Figure | Review | Results JSON |
|---|---|---|
| Games, ties, neutral, rated by the old code | 6,460, 16, 111, 5,776 | same |
| Primary: before, after, difference (110 games) | 0.221499, 0.209484, -0.012015 | same |
| Primary range, home-club season blocks | -0.0237 to 0.0007 | -0.0233 to 0.0011 |
| Primary range, season blocks | -0.0235 to 0.0012 | -0.0233 to 0.0013 |
| Correct picks with and without the term, neutral games | 71 and 79 | same |
| Correct picks with and without the term, all games | 4,130 and 4,146 | same |

One borderline row: the upper end of the `neutral_logloss` range (home-club season blocks) was -0.0005 in the review's resamples and 0.0012 in the reported run. Its verdict is "cannot be told apart (checks disagree)" either way.

## Findings and what was done
1. Two other ridge candidates and the baseline of `tools/model_backtest_harness.R` still gave a home term at neutral sites. **Fixed**; tests NH-21, NH-25 and NH-26 failed first.
2. The write-up did not say that no quarterback record exists for 2025, 2026 or the playoffs in this study. **Fixed** in the text; the same in all three versions.
3. The write-up claimed too much for `tools/neutral_home_term_check.py`. **Fixed**: the text is narrower, and the script now checks ties, neutral games and home wins, and takes its verdict from its own ranges.
4. No test covered the live per-game forecast. **Fixed**: it is now the function `project_upcoming_game()`, tested by NH-23 and NH-24, which failed first. The line that hands it the schedule's flag was tested later (NH-27 to NH-29), after the review.
5. Four display scripts read the schedule's own neutral label instead of the shared function. **Listed** in the pull request; no effect today.
6. Small text and date slips. **Fixed**, except that the times typed on the three amendments are one to two minutes later than their commits.
7. Notes on wording and scope. **Added** to the write-up and pull request where useful.

## Words ruled on
- "better" (write-up, pull request): only in "lower is better". Allowed.
- "odds" (pull request): playoff odds, the site's own name for that page. Allowed.
- "because" (pull request): says why code output moves, not why a game went as it did. Allowed.
- "line" (pull request): a line of code. Allowed.

## Not checked by the review
The ratings behind the margins, the fitted home terms, the file checksums, the web source for the 2005 Saints games, and the web pages as displayed. The fixes above were made after the review and were not reviewed again.
