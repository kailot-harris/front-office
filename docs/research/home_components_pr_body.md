Part of kailot-harris/NBA_analytics#568. Builds on kailot-harris/NBA_analytics#560, now merged to main (57c49838); base is `main`. Builds on kailot-harris/NBA_analytics#559. Sibling: kailot-harris/NBA_analytics#561. Related merged study: kailot-harris/NBA_analytics#564.

Since the review of aed64310 (round 5, render and text only; results JSON, CSVs, rules and tests unchanged): owner decision applied: the four three- and two-point parts keep their figures and intervals but carry no verdict ("not measured comparably across the before/after boundary (22-ft rule)") and are out of the list of parts that moved; the rule change is left to the 2026-27 re-run with rules committed first.

Round 4 (review of 464a0631, text and render only; no rule, figure or result file changed): the distance-rule finding is stated per season group; the play-by-play excess of three-point attempts over the box in 2025-26 and 2026-27 is reported; the Answer says the margin's word depends on amendment 1; direction words replace "shrank" in the Answer; the hand-check states its single, non-blind reader, its stock reason, its Wilson bound and its low power on the failed rule, and the edit to its script after the draw; the disclosure table now shows the first version's blocks; the amendment note's self-contradiction is stated. The owner decision on the three/two split parts was then pending.

Round 3 (review of 408a7a83): a hand-check of play text and a near-miss test of the 22-foot three rule were added (rates under Checks; the distance rule miscounts long twos as threes, nearly always in 2006-07 to 2013-14 and about one in five in 2017-18 to 2023-24; the rule and the figures were not changed); the method-change section now shows the words with all four blocks beside the current words and states that the home-and-road answer was previewed; counts and intervals sit beside the win shares and box-agreement shares; dropped-game counts are in the write-up; direction words say whether a gap moved toward zero; the render rounds halves away from zero and never prints "-0.00"; `origin/main` merged. No results JSON or CSV changed.

Earlier, after the second review (head 53ddf155): a fourth block, one team-season holding that team's home and road games, was defined in `docs/research/home_components_rules_amendment1.md` (118a6d89) and then run once. That note also took the home-only block out of the verdict set. With both changes the margin's change reads "fell, toward zero" (home-and-road -1.39 to -0.56; home-only, labelled as including team-strength variation, -2.51 to 0.62); with all four blocks it read "cannot be told apart (checks disagree)".

## What
- **Study** `tools/home_components_study.R`, helpers `R/home_components.R` (`hc_classify()`, `hc_game_counts()`, `hc_components()`, `hc_boot()`, `hc_trend_step()`, `hc_verdict()`), tests `tests/test_home_components.R`, render `tools/home_components_render.R`.
- **Hand-check** `tools/home_components_handcheck.R` (seeded draw; play text kept outside the repo), `home_components_handcheck_sample.csv`, `home_components_handcheck_verdicts.csv`, `home_components_handcheck_draw.json`.
- **Write-up** `docs/research/home_components_study.md` (rendered from `home_components_study_template.md`), results JSON, CSVs, input md5s `home_components_inputs.json`, review with responses `home_components_review.md`.
- **Answer (exploratory):** regulation home margin 2.64 before, 1.67 after, change -0.97; intervals -1.67 to -0.28 (14,392 game blocks); -1.60 to -0.28 (1,922 date blocks); -1.39 to -0.56 (360 team-season home-and-road blocks); -2.51 to 0.62 (360 home-only team-season blocks; includes team-strength variation, not used for the verdict); fell, toward zero, a word that depends on amendment 1, written after an approximate home-and-road result was seen (first version's blocks: "cannot be told apart (checks disagree)"). Parts that moved under all three verdict blocks: pace (fell, toward zero), offensive rebounds (fell, toward zero), possession remainder (rose, toward zero). Three-point attempts and accuracy and two-point attempts and accuracy carry no verdict (owner decision): not measured comparably across the before/after boundary (22-ft rule); figures kept. The rule change is left to the 2026-27 re-run, with rules committed before the data is looked at.

## Why
Home teams won 8,402 of 14,392 games (58.4%, Wilson 95% interval 57.6% to 59.2%) in the 12 "before" seasons (the older seasons less 2020-21) and 1,350 of 2,458 (54.9%, 52.9% to 56.9%) in 2024-25, 2025-26. The owner asked which parts of the game the home margin is made of and whether any of them changed.

## Checks
- Study figures: from the single run with the fourth block (source commit ae294275ae0585b6fb37cdbbf1cf350063d60583, 1,000 resamples). Not re-run since; the results JSON and the season, team-season and check30 CSVs are byte-identical to 408a7a83.
- Hand-check (play text read): counted events wrong 0 of 120 (30 per group in 4 groups, 2006-07 to 2013-14 included), unclear 0. Near-miss, missed shots counted as threes on distance alone: wrong 1 of 11 (2006-07 to 2013-14) and 1 of 10 (2017-18 to 2023-24), unclear 10 and 9; counted as twos: 19 of 19 and 20 of 20 correct. Automated, made shots the distance rule alone would call threes: 10,657 of 11,013 were twos in 2006-07 to 2013-14, 4,199 of 19,081 in 2017-18 to 2023-24. One reader, not blind to the rule's answer; Wilson upper bound on the event error rate 3.1%.
- `Rscript tools/home_components_render.R --check` and `Rscript tests/test_home_components.R` on 943e16c1: rendered files match the results; 43 checks, 0 failures (includes the rounding tests and the render check).
- `cd web && npm run prepush` on 943e16c1 (2026-12-20): passed in 71 s: test:fast (types, lint, vitest), R parse, chart-script authenticity, offline-import check, R test `tests/test_home_components.R`.
- Fabrication guard (front-office tools from front-office main 53fa94a31, the allowlist CI reads, run on `git archive` of 943e16c1): OK, 77 R files scanned, 0 violations.
- Not checked: play text for events the rules missed outside the near-miss set; the event possession count (pace and the possession remainder rest on it); coverage of the home-and-road block; the full list is under "Not checked" in the write-up.

## Merge danger
**Door:** two-way. New research files only; no existing file is modified by this study's own commits.
**Blast radius:** nothing sourced by the pipeline or the site. The study calls `qf_team_games()` from `R/q13_forecast.R`, which #560 added and is on main.

## Worth knowing
- Fabrication guard: #560's three draws are allow-listed on front-office main, and this study's files are not in the guard's scope. They do draw seeded random numbers and type numeric vectors; none was rewritten to avoid the guard. Draws: `tools/home_components_study.R` (`set.seed`, `sample.int` win-share bootstrap, `sample` for the seeded check games), `R/home_components.R` (`rmultinom` block weights), `tools/home_components_handcheck.R` (`set.seed`, `sample.int`). Typed vectors: season constants and the interval quantiles 0.025 and 0.975 in `tools/home_components_study.R`.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
