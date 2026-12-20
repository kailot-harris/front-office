# Review of NBA_analytics#576 and responses (NBA_analytics#568)

Independent review of head 9e052454 by the orchestrator session (not the author), 2026-12-18: arithmetic sound (185 of about 190 figures matched; parts add up to the margin every season), not ready. Responses below; "fixed" means fixed in the next head, checked by the render check and the re-run.

## Blocking
- B1. No rules before results; after seasons already seen. Response: the study is labelled descriptive and exploratory throughout; the write-up says no comparison was fixed in advance, that 2024-25 and 2025-26 were the #556/#559 holdout and are counted as seen four times by #564, and that this study added two full views and a failed smoke run. No rules file was written after the fact. Verdict words are exploratory ("shrank", "grew", "cannot be told apart").
- B2. Four wrong statements (older-season range; first season of "Personal Take Foul" and "Transition Take Foul"; sign of the overtime range). Response: all four are now rendered from the results JSON (`render.early_labels`, `render.first_seen`, `render.overtime_adds_min/max`).
- B3. Branch carries an old head of #560. Response: the study needs `R/q13_forecast.R` (`qf_team_games()`, `QF_NEED`, `QF_GARBAGE_RULE`), which only #560 has; #560's current head is merged in (merge commit, no rebase, no force-push), as agreed with the orchestrator; the PR is retargeted to `research/q13-forecast-559` (stacked on #560) and must merge after it.
- B4. Machine paths. Response: `HC_PRIMARY` env var with a relative default; outputs show `<primary>`; completed-season inputs stop on an md5 different from `home_components_inputs.json`.

## Should-fix
- Possession remainder reported in the table, with where a possession miscount would land: fixed.
- Three/two attempt parts: the deciding field is complete only from 2024-25, exactly the before/after line; box check covers 4 of 12 older seasons: stated beside the figures and in Limits.
- Team-season block bootstrap, block counts, change and trend intervals under each block: added (`hc_boot(G, G$home, ...)`).
- Verdict words from intervals with detectable sizes (`hc_verdict()`): added; "partly offset" removed.
- Step results misreported: the lists of parts where the line or the step has the lower error are rendered from the JSON.
- Recommendations 1 and 2: reworded as weakly supported; 2.40 named as a rating-model term compared here with raw margins.
- `source_commit`: the re-run is from committed code; outputs compared with a second run.
- Wording: "edge", "best", "because" removed.
- PR body: Why, guard result and blast radius (carries #560) added.
- Skill version: v1.2 named as followed, with why.

## Fabrication guard exposure (not rewritten to avoid the guard)
- `tools/home_components_study.R`: `SEED <- 568L`; season ids `c(2025L, 2026L)`; `sample.int(nrow(G), replace = TRUE)` (win-share bootstrap, seeded); `head(..., 20)` (the rule-setting games left out); `sample(..., 30)` twice (check games, seeded). The typed garbage rule is replaced by `QF_GARBAGE_RULE` from #560, not to avoid the guard but to use the named constant.
- `R/home_components.R`: `rmultinom` (bootstrap weights; caller seeds); `0.44` (free-throw factor).
- `tests/test_home_components.R`: typed fixtures, `set.seed(568)`, `rpois` synthetic data.

## Minor
- Dead `lin_pred` stub: removed. Season in the `points_attempted` comment: fixed. 2019-20 named with its reason. Box margin gap rendered (no "within 0.005").

## What changed in the answer
- With the home team-season block added, the before/after change of the margin is "cannot be told apart (checks disagree)": game and date intervals exclude zero, the team-season interval does not. The write-up's answer, verdicts and plain-words section follow the rendered words. Two-point accuracy, two-point attempts and free-throw attempts, which excluded zero under the game block in the first version, now also read "checks disagree".
- `docs/research/STUDIES.md` does not exist in this repo (not on `main` either); no line added. Not created here: owner or orchestrator to decide.

## Re-run receipt
- Run from commit 31148ff8 with tracked files clean at start (`settings.tracked_files_clean_at_start`), `R/q13_forecast.R` blob cf806db3 (`settings.q13_forecast_blob`). A second run straight after gave the same results JSON apart from `runtime_minutes` and the clean flag (the first run had rewritten tracked outputs), and a byte-identical season CSV. The committed JSON is the first run's.

## Round 2 (second review, head 53ddf155) - summary
- A fourth block (team-season holding home and road games) was defined in `home_components_rules_amendment1.md` and committed before it ran once. The same note took the home-only block out of the verdict set. The write-up's "Method change after the first results" section gives both.

## Round 3 (review of 408a7a83)
Supersedes B3 above and "What changed in the answer" above, which describe the state before round 2.
- B3 now: #560 is merged to main (57c49838); this branch has main merged in and its base is `main`. Nothing is stacked.
- What changed in the answer now: with game, date and home-and-road blocks the margin, two-point attempts and two-point accuracy read "shrank"; with all four blocks (the earlier rule) they read "cannot be told apart (checks disagree)". The write-up shows both columns side by side and states that the reviewer's approximate home-and-road interval (about -1.39 to -0.57) was seen before the note was written.
- Must 1 (stale PR body): re-rendered, with checks at the new head; the guard line and "Worth knowing" agree (allow-listed on front-office main).
- Must 2 (verdict-block disclosure): done as above; nothing re-run.
- Must 3 (counts beside rates): win shares with wins, games and a Wilson interval over the 12 "before" seasons; box-agreement shares with counts.
- Must 4 (hand-check): `tools/home_components_handcheck.R`, committed before the draw; seeded 30 counted events per season group (four groups, 2006-07 to 2013-14 included) read from cached play text, and a seeded near-miss set for the 22-foot rule. Verdicts and references in `home_components_handcheck_verdicts.csv`; text held in the workspace held-data folder. Finding (made-shot test): in 2006-07 to 2013-14 nearly all distance-only "threes" were twos (10,657 of 11,013); in 2017-18 to 2023-24 about one in five (4,199 of 19,081). Round 4 corrected the earlier wording, which applied the first group's rate to both. The rule was not changed; it is a recommendation to the owner.
- Should-fix done: "-0.00" no longer printed; dropped-game counts in Data quality; direction words say toward or away from zero; "line" replaced by "linear trend" or "boundary"; the "Not checked" additions asked for.
- Should-fix not done, listed under "Not checked" instead: JSON decimals (a change would need a re-run and could move rendered digits); typed constants in code (moving them without a re-run is unverified).

## Round 4 (review of 464a0631)
Text and render only; no rule, figure or result file changed.
- Blocking item (the three/two split taints three- and two-point attempts and accuracy): owner decision pending; not acted on beyond adding the warning sentences in the Answer and Limits.
- Should-fix 1-7 done: per-group distance-rule wording; box three-point excess in 2025-26 and 2026-27 and the older-season home-minus-road comparison; the Answer names amendment 1; direction words replace "shrank" in the Answer and PR body; hand-check reader, non-blind, stock reason; the handcheck script's edit after the draw.
- Minor done: disclosure table shows the first version's blocks, all four, and now, with three-point accuracy and shot-making; "line" replaced; comparability count footnoted with its definition; Wilson bound on 0 of the event sample; low power of the 2006-07 to 2013-14 sample on the failed rule; the amendment note's self-contradiction stated (note not edited).

## Round 5 (owner decision on the three/two split, after aed64310)
- Owner: "Yes, drop verdicts". Three-point attempts, three-point accuracy, two-point attempts and two-point accuracy keep every figure and interval but carry no verdict ("not measured comparably across the before/after boundary (22-ft rule)"); they are out of the list of parts that moved, the Answer and the PR body. Applied in the render (`NO_VERDICT` in `tools/home_components_render.R`); the results JSON still holds the stored verdict fields, unchanged.
- The rule change is left to the 2026-27 re-run, with rules committed before the data is looked at. No re-run now, no rule chosen after the fact.
- Possession-based parts keep their verdicts.
