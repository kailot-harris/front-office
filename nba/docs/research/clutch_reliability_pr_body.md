Part of kailot-harris/front-office#383.

## What

A study of whether the clutch and matchup-defence figures hold steady within a season, and the statuses that follow from it, with two stricter owner decisions on top. 15 figures measured. **Study verdict:** ranked 2, early read 1, not ranked 12. **Settings after the owner's decision of 2027-01-01:** ranked 2, early read 1, hidden 12. Of the ranked figures, only clutch usage has scores in this PR. Navigation is set to ranked but stays "Pending" on the site until the published file carries each player's matchup events.

- **Ranked in the study:** clutch usage, from 6 clutch games, and point-of-attack navigation, from 60 matchup events. **Navigation turns on by itself:** the first scheduled defence build after merge publishes the count it needs and starts its percentile and z-score, with no further merge. Approving this PR approves that too.
- **Owner decision: clutch usage is ranked from 7 clutch games,** not 6. The site scores only players with enough clutch shots, and among them agreement first reaches the ranking level at this minimum. Today's scores are the same either way.
- **Owner decision: navigation is ranked from 100 matchup events,** not 60, for both the league and the position percentile. Among players at the same position, agreement first reaches the ranking level at this minimum, and one minimum serves both the league and the position percentile.
- **Early read:** unassisted share of clutch makes, from 10 makes.
- **Not ranked:** clutch shooting, efficiency, turnovers, clutch defensive win probability and the versatility score. The highest correlation among these is 0.48, under the early-read bar.

What changes:

- **Score blocks:** the clutch and defence builders now read this study, then the owner's decisions from `docs/research/clutch_reliability_owner_decisions.json`, so each figure carries a measured status and minimum where the study settles it. Nothing is typed in. A decision that is looser than the study, or was made on a verdict the study no longer holds, stops the step.
- **Methodology pages:** the clutch and defence pages list each figure's correlation, minimum and status, and state the owner decisions apart from the study's results. Until the player counts are published, the defence page's score table shows navigation as "Pending: player sample counts not published yet" with the decided minimum, read from the same study data, instead of "no reliability curve yet". The sentence on the owner's decision follows the published status for every figure: "will be ranked from" while it waits, "is ranked from" once the scores are out.
- **New field:** the defence file publishes `matchupEvents`, the count the two matchup figures are judged on.
- **Workflow folder:** no file under `.github` is edited.

Write-up: `docs/research/clutch_reliability_study.md`. Source commit `3b3d5c01b7cbf9939b147663bb0ce3fbd950d5d1`, rules commit `6481f44824dc18aa991b11edcdf03a3f1a1cbed5`. Skill: stat-study v1.3.

## Checks

- Second derivation: 33 points match (largest difference 0.0000). For the win probability figures it starts from the study's own per-game values.
- Hand-check: 60 of 60 sampled shots read, 0 wrong, 0 unclear.
- `Rscript tools/clutch_reliability_render.R --check` passes.
- Independent review: `docs/research/clutch_reliability_review.md`, with a second one of the win probability re-run. Each finding is fixed or listed there.
- Fabrication guard: passes with no violation. It scanned the builders this change touches (`build_clutch_dataset.R`, `build_defense_dataset.R`, `tools/attach_clutch_defense_standard_scores.R`, `tools/build_leader_methodology.R`). It does not scan the study script, its library, the second derivation, the review checks script or the renderer.
- R tests: `tests/test_clutch_reliability.R` 17 checks, `tests/test_clutch_defense_standard_scores.R` 51, `tests/test_standard_scores.R` 65, `tests/test_build_defense_dataset.R` 28, `tests/test_leader_methodology.R` 149; none failed.
- `cd web && npm run prepush` passed in 237 s on 2027-01-02: types, lint, vitest (1612 contract and 844 component tests), 72 R test files and the contract checks.
- The Clutch and Defense methodology pages were read as served by the development server.
- Not checked: the production build and the browser suite, and no person has read the hand-check sample; an agent did.

## Merge danger

**Door:** two-way. Reverting puts the figures back to unscored.
**Blast radius:** the score blocks in the clutch and defence data files and their methodology pages. No key is renamed and no published figure changes. The fix in kailot-harris/NBA_analytics#739 has merged and is included here: the corrected win probability values are the same as on `main`, and `data_manifest.json` carries the new hashes of the changed files. The scheduled daily run picks the change up on its next run after merge; that build adds `matchupEvents` and turns the navigation percentile and z-score on, without another merge or approval. Independent of the sibling pull requests in the other sport repos; merge order does not matter.

## Worth knowing

- **Clutch defensive win probability was measured again after its fix.** kailot-harris/NBA_analytics#739 corrects the sign of the margin before each play. On the corrected figures the highest correlation is 0.21 for the published mix, 0.03 on court and 0.41 for a player's own events, so none gets a percentile or z-score. The raw figures stay on the page.
- **Navigation within a position stays the weaker percentile.** Agreement reaches the bar at 100 events, then reads 0.61 at 130, on only 89 player-seasons.
- **If the study is run again** and either verdict or minimum changes, the builders stop trusting the decisions file: the clutch page's scores go back to "waiting" and the defence build stops, until the owner's choice is confirmed.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
