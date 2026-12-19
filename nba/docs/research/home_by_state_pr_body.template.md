research: where in a game NBA home advantage shows up, by quarter, margin and close-and-late (NBA_analytics#564)

Implements kailot-harris/NBA_analytics#564 (stat-study v1.2). Uses the merged fourth-quarter possession code of kailot-harris/NBA_analytics#556 (merged in kailot-harris/NBA_analytics#557). Sibling study on home advantage by season and team: kailot-harris/NBA_analytics#561 (not repeated here).

Every figure in this body is rendered by `tools/home_by_state_render.R` from keyed lookups in the study's output files, from `docs/research/home_by_state_pr_body.template.md`; check counts come from the run logs.

Since the third check (head f9aab868): the holdout close-and-late sentence corrected (its own row is beyond chance; "checks disagree" is the holdout-minus-older row); text and render only, no re-run.

Since the re-review (head e0f33554): the Answer now opens with the sign of the main test depending on a play-assignment choice made after looking, with the arguments for the final assignment (labelled as made after the look); verdict words rendered from the results everywhere; HCA verdict per block; holdout marked seen four times; literal-assignment free throws and fouls; both modes re-run from committed code; a banned word removed.

Since the first review (head a492bff3): round 2 of the hand-check reported on its 15 valid stretches; a full account of what was seen before the final run, with the earlier runs' figures; rules amendments appended; a sensitivity run; a third bootstrap block (home team-season), block counts and verdicts from the results; quarter-against-quarter comparisons; recommendations reworded.

## What
- **Rules first** `docs/research/home_by_state_rules.md`, committed before any real-data figure; amendments made after results are appended and dated.
- **Study** `tools/home_by_state_study.R`: home-minus-road points per 100 possessions and per game, free throws and fouls, by quarter, by margin at the start of quarters 2-4, and close and late (last 5:00 of Q4 or OT, margin 5 or fewer); garbage time dropped and kept; game, date and home-team-season block bootstraps; 13 older seasons, holdout 2024-25 + 2025-26, 2026-27 shown; postseason apart. `HBS_PLAY_ASSIGN=literal` runs the sensitivity version.
- **Statistics path** in `R/home_by_state.R` (`hbs_summarise_group`, `hbs_compare`, `hbs_compare_within`, `hbs_team_rel`, `hbs_verdict`), so the tests run the script's own code.
- **Second derivation** `tools/home_by_state_rederive.R`; two hand-check rounds read by AI agents.
- **Write-up** `docs/research/home_by_state_study.md`, rendered from `home_by_state_study.template.md`.
- **Tests** `tests/test_home_by_state.R` (helpers, verdicts, look-ahead), `tests/test_home_by_state_render.R` (the write-up equals its render; no bare decimal figures in the template).

## Findings (older seasons, garbage time dropped, per 100 possessions, game-bootstrap intervals)
- **Read first:** the sign of the main close-and-late result depends on how a play is assigned to a possession, a choice made after looking: final {{ CI("older13", "CL_minus_REST|drop::per100") }}, rules-literal {{ SENS("older13", "CL_minus_REST|drop::per100") }}. Exploratory, not a confirmed test. Arguments for the final assignment, made after the look: the literal rule classes a basket by the margin after it; it credits {{ N(LIT("home_pts") + LIT("road_pts")) }} points to the same {{ N(FIN("home_poss")) }} / {{ N(FIN("road_poss")) }} possessions that hold {{ N(FIN("home_pts") + FIN("road_pts")) }} under the final one; on the {{ H2R$n }} valid hand-check stretches the reader's points (counted as told: points during the close-and-late possessions) equal the final assignment in {{ P2R_EQ }} and the literal one in {{ P2L_EQ }}.
- By quarter: {{ CI("older13", "Q1|drop::per100") }}, {{ CI("older13", "Q2|drop::per100") }}, {{ CI("older13", "Q3|drop::per100") }}, {{ CI("older13", "Q4|drop::per100") }}. Quarter 1 minus quarter 4: {{ WCMP("older13", "Q1", "Q4") }}. Not shown to be even.
- Close and late {{ CI("older13", "CL|drop::per100") }} on {{ POSS("older13", "CL|drop::per100") }} possessions. Main test, close and late minus rest: {{ CI("older13", "CL_minus_REST|drop::per100") }}, {{ V("older13", "CL_minus_REST|drop::per100") }}; could detect about {{ VM("older13", "CL_minus_REST|drop::per100") }} (widest block choice).
- **The main test's verdict moved with the code:** {{ FP("older13", "CL_minus_REST|drop::per100") }} in run 1, {{ PB("older13", "CL_minus_REST|drop::per100") }} in run 2, {{ CI("older13", "CL_minus_REST|drop::per100", 2) }} in the final run, after two fixes made once results were seen. Rules-literal play assignment with the first fix only: {{ SENS("older13", "CL_minus_REST|drop::per100") }}: the sign depends on a definitional choice made after looking.
- Holdout (seen four times): close and late minus rest {{ CI("holdout", "CL_minus_REST|drop::per100") }}, {{ V("holdout", "CL_minus_REST|drop::per100") }} under the final assignment, but seen four times with the assignment chosen after looking, so not a confirmed result; holdout minus older on it {{ CMPV("holdout minus older13", "CL_minus_REST|drop::per100") }}.
- Close-and-late free throws, home minus road, {{ SCI("older13", "CL|drop::fta_per100") }} per 100 against {{ SCI("older13", "REST|drop::fta_per100") }} in the rest of the game.
- Per team: split-half r {{ f(J("results", "reliability", "close_late", "r"), 2) }} ({{ f(J("results", "reliability", "close_late", "lo"), 2) }} to {{ f(J("results", "reliability", "close_late", "hi"), 2) }}): **do not rank**; left unranked.

## Recommendations for the owner
1. Do not rank teams by late-game home advantage.
2. Live win probability (`R/live_wp.R`): no change on this study. The main test shows no extra close-and-late home advantage under the final play assignment, but its verdict moved with post-look fixes and turns negative under the rules' literal assignment, so it supports no change in either direction. "Even through the game" is not supported either (quarter 4 is lower); whether to taper home court late is not answered here.
3. `HCA_POINTS` ({{ f(HCA, 2) }} in `config.R`, copies in `build_game_details.R` and `build_momentum_dataset.R`) against the final-score home margin: older {{ FINAL_CI("older13") }}, holdout (seen four times) {{ FINAL_CI("holdout") }}, {{ HCAV("holdout") }}, 2026-27 {{ FINAL_CI("s2026_27_in_progress") }}. The constant was set with these seasons known and is a rating-model term, not a raw margin. Size question: kailot-harris/NBA_analytics#561.
4. A lead from {{ H2R$n }} stretches read by AI agents: event possession count about {{ H2R_HIGH() }} high close and late on the {{ H2R$n }} valid round-2 stretches ({{ H2R$exact }} of {{ H2R$n }} exact); two causes are fixable in `fq_possessions`.
5. Fix `pf2` in a rules note before using it in a future study.

## Review points
- **Look-ahead:** the test runs the study's statistics path on synthetic games with a planted future season, changes that season's outcomes, and shows every older figure, interval, draw, comparison and the per-team reliability unchanged. Nothing is tuned or fitted.
- **Seen before the final run:** a smoke run on 2021-22 (13:53), run 1 (13:58, kept), run 2 (14:41, figures from the session printout) and the final run (14:48); two code fixes after reading them, now dated amendments in the rules. See the write-up section of that name.
- **Figures tied to keys:** write-up and this body are rendered from tokens; the render test fails if the write-up drifts.
- **Fabrication guard:** CI's guard scans pipeline files; the study files are not in its scan, so it says nothing about them. No path was changed for it and no allowlist entry added.
- Hand-check readers were AI agents (Claude subagents), not a person.

## Checks
- `Rscript tests/test_home_by_state.R`: {{ TESTLINE("hbs564_t_main.log") }}.
- `Rscript tests/test_home_by_state_render.R`: {{ TESTLINE("hbs564_t_render.log") }}.
- `cd web && npm run prepush` (started {{ STAMP("hbs564_prepush5.log") }}): {{ PREPUSH_TOTAL("hbs564_prepush5.log") }}. {{ PREPUSH("hbs564_prepush5.log") }}.
- Full study run and the sensitivity run re-run from committed code {{ J("settings", "source_commit") }} under the compute lock. The earlier outputs had been made on uncommitted code (their `source_commit` named a492bff3); the re-run's cells, per-season, comparison and round-2 files are byte-identical to them, and the results JSON differs only in `source_commit`, run time and start time, and the sensitivity JSON only in `source_commit` and its new fields ( the new free-throw, foul and round-2 fields); refactor check md5s in `docs/research/home_by_state_refactor_check.json`.
- Not checked: the fabrication guard on the study files (out of its scan); 2026-27 and postseason stretches (not in the hand-check pool); `tests/test_fourth_quarter.R` not rerun (`R/fourth_quarter.R` unchanged); the second derivation was not rerun: nothing independently checks the team-season intervals, verdict and detectable-size columns, quarter-pair rows or the sensitivity run.

## Merge danger
**Door:** two-way. New files only (research script, helpers, tests, docs); nothing deleted or rewritten.
**Blast radius:** none for the scheduled pipeline or the site: no file under `web/`, no pipeline script, no `config.R` change, and nothing sources `R/home_by_state.R` except the study, the render tool and the tests. The study reads the fourth-quarter download from a sibling worktree, so rerunning it needs that worktree.

## Worth knowing
- Issue kailot-harris/NBA_analytics#564 already existed (opened with the sibling issues) and is the seed; no duplicate was opened.
- The branch was rebased onto `main` once before its first push; later changes are new commits.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
