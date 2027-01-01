Part of kailot-harris/NFL_analytics#516. Builds on kailot-harris/NFL_analytics#558 (playoff games on the live wall) and kailot-harris/front-office#544 (the guard entry this study needs).

Skill: stat-study v1.3. Research only: nothing here changes the site, the shipped model file or the pipeline.

## What
- **Answer: yes.** By the pass mark set beforehand, the live win chance can be shown on playoff games, up to the end of the fourth quarter, without the "regular-season games only" note. Overtime was not studied.
- **It is a narrow pass.** The model had to keep at least half of its advantage: the range allows a loss of up to 0.019 against a limit of 0.025. Without neutral-site games (19 playoff games, 18 of them Super Bowls), a check the pass mark does not count, the range reaches 0.027. Both ends come from single-game blocks, the furthest of the three block choices; with home-club season blocks they are 0.018 and 0.026.
- **Main result.** On 210 past playoff games (30,777 plays, 2008 to 2025) the live model was better than a simple score-and-clock model: log loss 0.477 against 0.531, a difference of −0.0533 (−0.0803 to −0.0273; 146 home-club season blocks). Ranges are 95%. Lower is better.
- **Compared with the regular season.** The size of that advantage cannot be told apart from its size on 4,673 regular-season games: −0.0082 (−0.0350 to 0.0182; 576 home-club season blocks). A change smaller than about 0.028 would not show, so this is not proof that the two are equal.
- **Write-up** `docs/research/live_wp_playoffs_study.md`. It and this text (`live_wp_playoffs_pr_body.md`) are filled from `live_wp_playoffs_study_results.json` by `tools/live_wp_playoffs_render.R`. The rules, the check of single plays and a summary of the independent review sit beside them.
- **Code** `R/live_wp_playoffs.R` and `tools/live_wp_playoffs_study.R` (the study), `tools/live_wp_playoffs_check.py` (second derivation), `tests/test_live_wp_playoffs_lookahead.R` (look-ahead test). One new row in `docs/research/STUDIES.md`.

## Why
Since kailot-harris/NFL_analytics#558 the site shows the live number in playoff regulation with a note saying it has only been checked on regular-season games. This study is that check.

## Checks
- `cd web && npm run prepush`: passed, 77 s. TypeScript and ESLint clean; vitest 3,144 of 3,144 (node) and 827 of 828 (components, none failed, one skipped); 270 R files parsed; chart-script and offline-import checks passed; the one selected R test file passed.
- `Rscript tests/test_live_wp_playoffs_lookahead.R`: 21 of 21 passed. With the guard off and the scored season let into training, it fails, as it should.
- `Rscript tools/live_wp_playoffs_render.R --check`: passed; every figure in the write-up and in this text matches the results file or the list of typed literals.
- `python tools/live_wp_playoffs_check.py <work folder>`: 1,397 comparisons, 0 off, answer yes. With errors planted, 759 fail.
- Automated check of single plays: 0 of 60 wrong (`live_wp_playoffs_handcheck.csv`). No hand check was made.
- Independent review: agrees with the yes; all 9 findings addressed. A second review, of this pull request, asked for changes to wording, labels and rendering; no figure of the study changed.
- **Fabrication guard: pass, 0 violations.** It scanned 74 files, with the entry merged in kailot-harris/front-office#544, among them `tools/live_wp_playoffs_study.R`. It did not scan `R/live_wp_playoffs.R`, the render script, the test or the Python check.
- After `main` was merged in, the study itself was not run again.
- **Not checked:** playoff overtime; the live feed during a playoff game; the site's JavaScript scorer on playoff plays; the full R suite, production build and browser suite (left to CI). No person read the 60 single plays, and that check cannot be repeated from this repo: the study script only draws the plays, and the short script that compared them and wrote the verdicts is not committed. That the pre-game margins are free of later games is taken over from kailot-harris/NFL_analytics#535. The exported raw rows were not compared with the original play files. The second derivation uses the study's own expected-points tables, rebuilt independently for 3 of the 18 seasons. Edits made after the first review were not seen again by that reviewer.

## Merge danger
**Door:** two-way. A revert removes the study's files; nothing is deleted or rewritten.
**Blast radius:** small. No production script sources `R/live_wp_playoffs.R`, and no file under `web/` changes. The scheduled runs will pull the new files in and not run them. The new test joins the R suite, so a fault in it would turn CI red. No sibling pull request is needed first.

## Worth knowing
- **The yes is weakest for the Super Bowl.** The live model's chance and how often the listed home club won were 0.149 apart on average there, the most of any round, over 18 games, too few to tell a fault from chance. The model has no term for a neutral site; only the pre-game margin leaves out the home advantage.
- The 18 playoff games that went to overtime supply −0.0265 of the −0.0533.
- This is a backtest. The model was refitted for each season on earlier regular seasons, and none of these chances was shown to anyone during those games.
- The rules have four amendments. Three came after the results: one changed only the checking script, two record wording, labelling and rendering changes.

## Follow-ups
- Dropping the note is a separate change that needs the owner's decision: delete `PLAYOFF_REG_NOTE` in `web/lib/live/playoffGames.ts` and the three places that show it. The overtime rule stays.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
