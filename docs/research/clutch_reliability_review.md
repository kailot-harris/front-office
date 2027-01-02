# Independent review: clutch and matchup-defence reliability (front-office#383)

Reviewer: an agent session that did not write the study. Date: 2027-01-01. Skill: stat-study v1.3.

**Result: the figures reproduce. One finding must be settled before merge: the clutch usage minimum was measured on more players than the site scores.** The other findings are about wording, disclosure and one choice for the owner. Numbers after a file name are row numbers in that file.

## Findings

1. **Must fix: clutch usage is scored for a narrower group than the study measured.**
   - The site publishes clutch usage only for players with 20 or more clutch shots (`build_clutch_dataset.R:76`, `:430`, `:457`). The study used every player.
   - Among the 1,070 player-seasons with 20 or more clutch shots, r is 0.694 at 6 games (1,045 player-seasons) and 0.732 at 7 (1,024). Measured on that group, the minimum is 7, not 6. Over everyone it is 0.743 at 6.
   - The gap to 0.7 is small, and the 20-shot group was my own cut, made after the results were known. It is not in the rules, so it should be reported as a check; it does not replace the primary result by itself.
   - The write-up (`docs/research/clutch_reliability_study.md:13`, `:139`) and PR body (`docs/research/clutch_reliability_pr_body.md:7`) do not say that the percentile compares only players with 20 or more clutch shots.
   - Either choice gives the same scores today: the 40 scored players all have 9 or more clutch games.
   - Fix: state the group and show this check, then let the owner choose 6 or 7.

2. **Should fix: navigation gets a position percentile from 60 events, but needs 100 within position.**
   - Within position, r is 0.61 at 60 and first passes 0.7 at 100 (0.711, 354 player-seasons). It then falls to 0.678 at 120 and 0.613 at 130, and is 0.781 at 140 (48).
   - `R/clutch_defense_standard_scores.R:328` applies one minimum to both the league and the position scores, and the site shows the position score first (`web/lib/standardScoreDisplay.ts`, `pageStatScore`).
   - The write-up gives the 100 (`study.md:14`) but still offers the percentile from 60 (`:140`), and does not mention the later drop.
   - Fix: hold the position score until 100, or ask the owner to accept 60. Clutch usage does not have this problem: it also passes at 6 within position.

3. **Should fix: "nothing is shared between halves" is not accurate** (`study.md:39`).
   - The navigation score divides by the league's highest steal rate for the whole season (`R/clutch_reliability.R:164`, `tools/clutch_reliability_study.R:107`). Opponents' detailed positions also come from whole-season figures.
   - The verdict stands. With a fixed scale in place of the season maximum, r is 0.709 at 60 and 0.702 at 100 within position.
   - Fix: name the two shared inputs.

4. **Should fix: the sentence on the unranked figures says too much** (`study.md:16`).
   - "They do not separate one player from another" is stronger than the evidence. The shooting-zone curves stop at 15 attempts and the others at 20 games or 40 attempts.
   - Defensive win probability (events) has an interval of 0.27 to 0.55, which includes the 0.5 bar.
   - The bullet also leaves out two of the 12 figures: the unassisted shot creation index (0.48, and an early read in the rest-of-season check) and matchup versatility (an early read with the site's prior).
   - Fix: say they "did not reach the bar at the samples measured", and name those two.

5. **Should fix: a few exhibition games are in the "NBA regular season" data** (`study.md:20`, `tools/clutch_reliability_study.R:50`).
   - The filter is the feed's season type, which also covers All-Star-type teams. I found 15 such games, 3 of them with a clutch play, holding 66 of 60,291 clutch shots and 349 of 424,723 matchup events.
   - Without them, clutch usage is 0.743 at 6, navigation 0.737 at 60 and the unassisted share 0.645 at 10. No minimum I re-ran changes.
   - Fix: drop them or say they are included.

6. **Should fix: the production comparison reads as fuller than it was** (`study.md:50`).
   - Only about 240 to 255 of roughly 450 players per season had a production total to compare. The rest are empty in production.
   - The 190,190 lineup rows were matched using the feed as it was before the newer free-throw rule (amendment 2). The study itself used the current rule.
   - Fix: say both.

7. **Should fix: the PR body is not ready to post.**
   - `pr_body.md:26` still holds the `@@PREPUSH@@` placeholder.
   - `pr_body.md:5` says "1 are early reads".
   - `pr_body.md:7` lists navigation as ranked without saying that no player has a score until the next build. The write-up does say so (`study.md:140`).
   - `pr_body.md:21` says 33 points match, without saying that the win probability figures started from the study's own per-game table (`study.md:49` does).

8. **Should fix: conflicts with earlier studies are not named in Limits** (`study.md:144`). The skill asks for its known conflicts, such as which r and which seasons, to be named where they apply.

9. **Note: no person has read the hand-check sample.** An agent did. This is disclosed (`study.md:51`, `:157`).

10. **Note: the render check passes with no banned-word hits,** so there was nothing to rule on.

## What I checked

- **Headline figures.** In my own R code, without the study's functions, I rebuilt the halves from the per-player-per-game table the study saved (`clr_player_games.rds`). I recomputed every grid point of the 15 curves, plain and within position. All match `clutch_reliability_curves.csv`, with the same player counts.
  - Clutch usage: 0.680 at 5, 0.743 at 6 (1,783).
  - Navigation: 0.685 at 50, 0.737 at 60 (1,423); within position 0.711 at 100 (354).
  - Unassisted share: 0.493 at 5 (719), 0.631 at 10 (250), 0.672 at 15 (82).
  - Each minimum is the first grid point to reach its bar. The verdicts are the same: 2 rank, 1 early read, 12 do not rank.
- **Prose.** Write-up and PR body against the results JSON, rules and amendments. Apart from the findings above, I found no unsupported claim. Git history shows the rules and both amendments committed before the results.
- **Data files.** Statuses and minimums match the study. Only clutch usage has scores (40 players). No hidden or early-read figure has one, and the defence file has none at all. Against `origin/main`, no published figure changed; only score fields and their descriptions did.
- **Wiring.** Each player is judged on the same unit the study used, for every figure. The group of players differs for clutch usage (finding 1). I found no other bug.
- **Tests.** `test_clutch_reliability.R` 17 passed; `test_clutch_defense_standard_scores.R` 39 passed.

## End checklist: not met

- Conflicts named in Limits (finding 8).
- Pre-push result in the PR body (finding 7).
- "Every check shown failing once": I saw this only for the render check's self-test.
- Posted PR body equal to the file: cannot be checked until it is posted.

## What I did not check

- The step from raw play-by-play to the per-game table. My recomputation starts after it, so a mistake there would not show.
- The bootstrap intervals, the "as published" and "with prior" curves, and the other secondary checks.
- The hand-check sample, and any video.
- The site in a browser, the production build and the pre-push run.
- Whether production's own data also includes the exhibition games.

## What was done about each finding

Added by the session that ran the study, 2027-01-01.

1. Fixed in the write-up and PR body. `tools/clutch_reliability_checks.R` runs the check again and gives the same figures. The study's minimum stays at the primary result. The owner decided on 2027-01-01 to rank from 7 games.
2. Disclosed with the later drop. One minimum is kept for both percentiles. The owner decided on 2027-01-01 to rank from 100 events, for both.
3. Fixed. Both shared inputs are named, with the fixed-scale check.
4. Fixed.
5. Disclosed, with the check without those games. They were not dropped: the results were already known, and no minimum changes.
6. Fixed.
7. Fixed; the pre-push result is filled in just before the push.
8. Fixed.
9. Still true, and stated in the write-up and PR body.
10. Nothing to do.

## After the correction of the win probability function

Added by the session that ran the study, 2027-01-01. The whole study was run again with the function corrected by kailot-harris/NBA_analytics#739 (rules, Amendment 5). Every curve, interval and verdict is identical to the run reviewed above, so the recomputed figures still stand. What changed is which curves set the status: the corrected win probability curves now do, and all of them stay below the early-read bar. The review above describes the write-up as it was before this change.

### Second review, of the re-run

By an agent that did not write the change, 2027-01-01; this summary is by the session that ran the study. It read the re-run's commits and recomputed every point of the three corrected and three earlier win probability curves from the per-game tables with its own code.

- All points and player counts match the study. All four statuses follow from the bars, with no special handling left in the code.
- The "before the fix" curves do use the old calculation: on 400 games in each of two seasons the play values equal the old function's.
- Finding, high: until kailot-harris/NBA_analytics#739 is merged into this branch, `clutch_leverage_metrics.json` here still holds the uncorrected win probability figures, and the page note and PR body describe the state after that merge. Open: merge it first, then run `tools/attach_clutch_defense_standard_scores.R` again. Resolved after that merge: the branch took in `main`, the attach step was run again, and every win probability value equals the one on `main`.
- Finding, medium: the pre-push result in the PR body is from before the re-run. Fixed: replaced by a run after the merge of `main`.
- Finding, low: the PR body cited only the first review. Fixed.
- Not checked: the step from play-by-play to per-game tables, the intervals, the secondary checks, the games-floor re-run and the site in a browser.
