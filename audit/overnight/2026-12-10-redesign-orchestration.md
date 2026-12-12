# Overnight status, 2026-12-10: multi-repo redesign orchestration

The owner approved every merge below in this lane's session. All of them went through `tools/merge_when_green.sh <pr> <full sha>` after `main` was merged into the branch.

## Merged

| PR | What | Merge commit |
|---|---|---|
| front-office#345 | Shared UI moved into the aggregator as `shared-ui/`, with the sync script and the mirrors-agree drift check. Closes #348 | `dee357d2` |
| front-office#347 | WP-0 Win Probability Added contract and gate 6 (#342), rebased over gate 5 from #346 | `537baa93` |
| front-office#361 | Fabrication-guard allow-list entries for the NFL deterrence and run-direction bootstraps | `93ba4043` |
| NBA_analytics#436 | RS-1 defensive reliability study (#335) | `80802c9d` |
| NBA_analytics#437 | MB-1a: Momentum labels read "Last N games" (#325). Text only | `3743652b` |
| NBA_analytics#439 | WP-1: NBA season Win Probability Added (#343) | `c46c4a33` |
| NFL_analytics#347 | NF-1: defence deterrence (#339) | `e5b4d4c8` |
| NFL_analytics#349 | NF-2: run direction by rusher (#340) | `3e792742` |
| front-office#366 | Fabrication-guard allow-list entry for the NFL coverage-defender bootstrap | `dd952900` |
| NFL_analytics#351 | NF-3: coverage defenders (#341); all values withheld, below 0.5 | `4437afe2` |
| NBA_analytics#440 | DS-2: adjusted defence study (#338), study only; finding on /defense/methodology | `9747cffe` |
| front-office#367 | This status note, first version | `86d8c35b` |
| NBA_analytics#442 | DS-1: team shot chart (#337), team level only | `cf3ff328` |
| NBA_analytics#444 | MB-1b: clutch league-average rule (#326) | `5dfe47c4` |
| NBA_analytics#446 | MB-2: rolling shot quality (#327); adds figures only | `1f3c1bf4` |
| NBA_analytics#449 | MB-3: schedule difficulty (#328), month threshold 4 | `d9fde95d` |
| NFL_analytics#353 | MT-1 shared UI sync into NFL (#312) | `21b1e8ea` |
| WNBA_analytics#338 | MT-1 shared UI sync into WNBA (#312) | `9735b50f` |
| NBA_analytics#445 | MT-1 shared UI sync into NBA (#312) | `30292f82` |
| MLB-Analytics#239 | MT-1 shared UI sync into MLB (#312) | `6cb6b12f` |
| front-office#369 | MT-1: My Teams shared storage, hook, follow button, highlight, picker (#312). Merged after the subtree pull (sync run 48326977933, deploy run 48327081102) | `e5a50a9f` |
| NFL_analytics#355 | MT-3: NFL My Teams (#314). It went in without the hydration-fix sync (an earlier version of this note said otherwise); NFL_analytics#359 adds it | `28224849` |
| MLB-Analytics#241 | Hydration-fix sync into MLB (front-office#370) | `0b8c7c3d` |
| NBA_analytics#450 | MT-2: NBA My Teams (#313), with the hydration-fix sync | `5977fec7` |
| WNBA_analytics#340 | MT-4: WNBA My Teams (#315), with the hydration-fix sync. The player-panel axe test timed out twice under load and passed on a quiet re-run | `5b89e737` |
| MLB-Analytics#242 | MT-5: MLB My Teams (#316). Team list built from the pipeline's team table (30 teams, no `espn_abbr`). One of its own R tests assumed a fresh R session; fixed before merging | `6e7c4f10` |
| front-office#371 | SS-1: site search index, deploy URL check and landing search box (#317). Indexes pages and players until the next subtree pull brings the team lists | `a0cec64a` |
| front-office#391 | #355 and #356: ledger corrections file, withdrawn rows counted, ledger compared against git (HEAD..HEAD~20), single-sport CLI for gates 5 and 6 | `a8631316` |
| NBA_analytics#460 | #357: vendored gate 5/6 checks, non-fatal publish assertion and CI job | `53e96044` |
| WNBA_analytics#345 | #357, same as NBA | `0b006bd8` |
| NFL_analytics#372 | Live-card team codes sized to 24x24; the phone tap-target test failed on game days and blocked #364 | `59809fc2` |
| NFL_analytics#364 | #357, same as NBA | `6d9fd848` |
| MLB-Analytics#251 | #357, same as NBA; a restored ledger is listed as held back by assertions A, F and H instead of stale (review asked) | `58c70185` |
| front-office#397 | #357: gates 5 and 6 hold back only the failing sport at deploy; the others publish. Merged on the owner's approval after ORCH confirmed the WNBA#362 deploy. First deploy with it: run 48706474976 at `a5ccf34a`, all four sports built, none held back, `release-latest` and the four `release-<sport>-latest` tags at `a5ccf34a`; live NBA, MLB, WNBA and NFL probe stamps match aggregator main | `1cafb3c2` |
| NBA_analytics#475 | #383: Players hub switcher (Raw default with today's 43-player outlier set; Percentile and z-score views use the position rule, abs(z) >= 2 on projected PRA). Merged by the z-score session on the owner's approval; live in deploy run 48705215913 | `528bbfe3` |
| NFL_analytics#395 | Launch gate removed (owner: "No remove launch gate") | `babb01e1` |
| MLB-Analytics#273 | Launch gate removed, same as NFL | `77665037` |
| WNBA_analytics#366 | Launch gate removed, same as NFL | `1d8cc950` |
| NFL_analytics#402 | #357 decisions of 2026-12-11: rejected copies go to `logs/fo_contract_rejected/` and stamp folders older than 30 days are deleted on live runs | `5ddd407e` |
| WNBA_analytics#372 | #357, same as NFL; also moves WNBA's rejected copies out of the backup folder and runs the #357 tests in CI | `0168b935` |
| MLB-Analytics#280 | #357, same as NFL | `29267032` |
| NBA_analytics#496 | #357, same as NFL; moves NBA's rejected copies from `cache/` to `logs/` | `1923cc29` |
| WNBA_analytics#378 | #357 follow-up: the manifest test uses offseason mode when a dataset is `season_final` (it failed on a 37-day lag after the season ended) | `88464ec6` |

Each merge into the aggregator `main` deployed the site (#345, #347, #361, #366, #367, #369 and #371).

## Open, approved to merge on green

- **NBA_analytics#481, switcher on the Clutch and Defense pages (#383).** Owner approved merge on green; the z-score session's merge script is waiting on CI at `a80eabbd`. Only two defence stats are ranked; Spatial is not in it.
- **front-office#370, shared `<style>` hydration fix.** NBA, WNBA and MLB have the synced copy; NFL gets it in NFL_analytics#359 (live NFL team pages throw React #418/#425 until then). MLB's copy already includes the detail-panel widen toggle from another session's shared-UI release (MLB-Analytics#245, stacked on #370), so MLB will differ from `shared-ui/` until that release's aggregator PR merges. Merges after the subtree pull brings all four mirrors in line.
- **#329, the duplicate NBA sidebar entry.** Not started yet.

## Found and fixed along the way

- **Subtree pull after the My Teams merges** (sync run 48354854366, deploy run 48354946111): all four `teams_index.json` files are live (NBA 30, NFL 32, WNBA 15, MLB 30) and the search index has 1,573 entries, 107 of them teams.

- **Shared Follow button hydration errors (React #418/#425)** on static-export team pages: React escaped the `<style>` text on the server. Fixed in front-office#370 with `dangerouslySetInnerHTML` and a test that forbids `<style>{...}</style>` in shared components.
- **NBA#449 first CI run:** the /momentum/methodology page printed a bare "null". The methods text was reworded before merging.
- **MLB main** (fixed by the MLB research session in MLB-Analytics#243): control characters in two Step 2b paths of `schedule_weekly_offseason.bat`, and a "Max Spread" table header.
- **Flaky Playwright tests under load** (NFL nav smoke, NBA and WNBA player panel): each passed locally and on a quiet re-run.

## Posted

- **The #336 DS-0 review** is posted on #336. It recommends keeping the rim proxy for comparison, with honest labels.
- **The #344 ZS-1 draft** is front-office#359, with a summary on #344. It lists 20 decisions for the owner.

## Results the owner should know

- **Reliability.** No individual figure reaches 0.5 this season for NBA player deterrence and contest (RS-1), NFL rushers by lane (NF-2), or NFL coverage defenders (NF-3). All of these are withheld and greyed. Team deterrence reaches 0.7 at the rim, in the paint and from the corner 3.
- **DS-2 adjusted model (#338).** Nothing reaches 0.7 in either season, with or without a prior-season start, so no adjusted view ships. Rim, paint and corner-3 deterrence and rim contest reach the 0.5 early-read bar. 10 player pairs share the floor 90% or more of the time and can't be separated.
- **NBA Win Probability Added.** The best split-half agreement is 0.63, so no player is ranked. The 290 rows with at least 2,000 plays on the floor show as "early read".
- **WP-1 change to `archive-flow.yml`.** The PR added a step that builds season WPA after games. I made it `continue-on-error`, so a failure there can never block the score close-out commit.
- **NBA#436's first CI run** failed because the runner could not install R or Playwright (apt exit 100). Re-running it passed.

## Waiting on the owner

Already decided by the owner on 2026-12-09, so not open: figures between 0.5 and 0.7 show greyed, unranked and labelled "early read", and anything below 0.5 is hidden; shot charts are team-level first, with the player level kept as a study (#337, #338).

Decided on 2026-12-09 (evening), recorded on each issue: WPA sits beside the Clutch figure, with the assist and defence splits and the 2,000-play minimum accepted, and defence to be shown as one figure (#343, needs an NBA change); #338 and #341 proposals accepted; #340 earlier seasons may seed the minimums, and #358 is the next NFL study; #336 label corrections ship before 12-16. Z-score convention: all 20 decisions settled with the owner; spec front-office#359 merged as `96c680d7`; follow-ups #378, #379 and the phase issues under #334. Momentum: interval width and default window accepted, CHI/LAC blanks explained on the page, shrinkage weight to be estimated from the data (#327, needs an NBA change), "Next week" and the month fallback kept, expected wins and neutral sites after the Cup. Search: group order, limits, landing box and second labels accepted (#317).


- **#336:** keep, salvage or improve the rim proxy, and the display name (the label corrections ship before 12-16: decided).
- **#355 to #357 (shipped, see Merged):** owner decided on 2026-12-10 that the other sports still deploy when one fails gate 5 or 6 (shipped as front-office#397). The five agent questions were decided on 2026-12-11 and recorded on front-office#357: the fatal cases and whole-set WPA restore stay; rejected copies go to `logs/fo_contract_rejected/` in every sport and are deleted after 30 days; WNBA runs the new tests in CI; MLB keeps "held back" for A, F and H. All five follow-up PRs merged on the owner's "merge on green" (see Merged): NFL#402, WNBA#372, MLB#280, NBA#496 and WNBA#378.
- **My Teams (#312 to #316):** the "Following" name, the landing-page picker, the storage key and the contrast tolerance; the `short_name` rule and picker default; the `teams_index.json` lifecycle (rebuilt all year); MLB `espn_abbr` (none in the pipeline); NBA's hand-typed full names in `config.R` may need a fabrication allow-list entry.
