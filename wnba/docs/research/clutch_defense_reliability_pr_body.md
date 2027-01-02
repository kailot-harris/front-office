Part of kailot-harris/front-office#384.

## What

The WNBA clutch and defensive figures had no score status: they were waiting for a reliability study. This PR adds the study and sets every status from it, then applies two stricter owner decisions.

**Study verdict:** 7 published figures: 0 rank, 3 early read, 4 do not rank.

**Shown after the owner's decision of 2027-01-01:** 0 rank, 1 early read, 6 hidden.

- **Early reads in the study** (greyed with a sample count, no percentile): clutch points from 14 games played; rim shooting allowed from 1000 rim shots on the floor; shot-position mix (`versatilityScore`) from 1000 opponent shots on the floor.
- **Do not rank:** `clutchFgPct`, `clutchPpp`, `rimDeterrenceIndex`, `dRapm`.
- **Owner decision: rim shooting allowed is hidden,** not an early read. It reached the early-read level only at the largest sample measured, and most of the study's other checks left it below that level. (11 of 14 checks; 18% of random splits reach the bar.)
- **Owner decision: the shot-position mix is hidden,** not an early read. Much of its agreement comes from players being given a default position, and with all positions found by name it fell back below the early-read level at larger samples. With the season effect removed, the name-matched form is 0.39.
- **Clutch points stay an early read** from 14 games.
- **Builders:** `R/clutch_defense_standard_scores.R` and `R/standard_scores.R` read status and minimum from the study's results file, then the owner's decisions from `docs/research/clutch_defense_reliability_owner_decisions.json`; nothing is typed in. A decision that is looser than the study, or was made on a verdict the study no longer holds, stops the step. The two `.standard_scores.json` files change; the raw figures do not.
- **Methodology:** the Clutch and Defense methodology pages say how repeatable each figure is. In the score table on the main methodology page, the stats hidden by the owner's decision read "Hidden by decision"; "None reached" stays for the stats the study itself hid. The page reads this at build time from the same decisions file the builder applies.
- **Workflow folder:** this PR also adds one line to `.github/scripts/run-tests.R`, which puts the new test file `tests/test_clutch_defense_reliability.R` in the runner's list. Edits in that folder need the owner's yes.
- **Frozen season files:** the two score files belong to the finished season, whose files are locked by content hash. Changing them without a new lock would have stopped the next weekly publish, so both are re-locked with `tools/freeze_season.R --replace` and a reason in `data/season_lifecycle.json`; the old hashes are kept there. `data_manifest.json` follows.

Write-up: `docs/research/clutch_defense_reliability_study.md`. Source commit `1b9f8aef8f086fcb9c7c9e09f1f8486b57724a88`, rules commit `85dcfb9d368ad5a02f6fdc623c67c8e397948ea9`. Skill: stat-study v1.3.

## Checks

- Second derivation: 25 curve points match, largest difference 0.0000; a planted error was caught.
- Hand-check: 90 of 90 drawn rows read, 0 wrong.
- `Rscript tools/clutch_defense_reliability_render.R --check` passes; `--selftest` shows each of its checks failing on a planted error.
- Independent review: `docs/research/clutch_defense_reliability_review.md`.
- R tests: `test_clutch_defense_reliability.R` 17, `test_clutch_defense_standard_scores.R` 46, `test_standard_scores.R` 84 checks, none failed.
- **Fabrication guard: passes** with the owner-approved list entry (kailot-harris/front-office#548 merged as `dc51a65539531e6c6803a47adfd5c50a6c50ede6`). 65 R files scanned, 0 violations. The entry covers 5 hits, all in `tools/clutch_defense_reliability_study.R`: seeded resampling for the intervals, the seeded hand-check draw, and the noise used only by the rehearsal switch (off in the committed run). None writes site data. Files under `docs/research` and the web pages: not scanned.
- Gate seven (standard scores): passed on both changed files.
- The publisher's lifecycle check (assertion L): passes on this branch. Before the new lock, both score files' hashes differed from the recorded ones, which that check rejects.
- `cd web && npm run prepush` passed in 331 seconds on 2027-01-02: 1301 vitest tests and 61 R test files.
- Not checked: the full browser suite (CI runs it; locally only `players-standard-scores.spec.ts` ran, and passed, on a production build). No person or independent reader has read the hand-check sample; the session that ran the study did.

## Merge danger

**Door:** two-way. A revert restores the old "waiting for a study" status; no data is deleted.
**Merge order:** none left; the front-office list entry has merged.
**Blast radius:** the next daily run reads the new statuses when it rebuilds the two score files. No page shows these scores today, so the visible change is on the methodology pages (Clutch, Defense and the main score table). Independent of the NBA and NFL pull requests for the same epic.

## Worth knowing

- **Do not edit the excepted lines** in the study script without a new list entry: the fabrication guard would flag them again.
- **If the study is run again** and either verdict changes, the builder stops trusting the decisions file and every score on both pages goes back to "waiting" until the owner's choice is confirmed.
- **Found, not changed:** the published clutch shooting figures count free throws as shots. The site's player list covers 2026 only, so many past shooters get a default position. About 2% of shots are counted against the shooter's own team through whole-second clocks.

## Follow-ups

- The Clutch and Defense pages have no score view. An early read for clutch points also needs games played per player in the data, and should show points per game, not the season total.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
