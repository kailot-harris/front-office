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

Each merge into the aggregator `main` deployed the site (#345, #347 and #361).

## Green or merging when this was written

- **NFL_analytics#351**, NF-3 coverage defenders (#341): verified. It merges on green after **front-office#366** (one allow-list entry for its seeded bootstrap). #366 deploys the site when it merges.

## Running

- **#338, DS-2 adjusted defence study.** A study only, run alone. The adjusted view waits for #337. It merges on green when ready.

## Queue (approved to merge on green, in order)

1. #337, the shot chart, team level first.
2. #326, the clutch league-average rule.
3. #327, rolling shot quality. It only adds figures; existing board numbers stay unchanged.
4. #328, schedule difficulty. The month threshold of 4 is the owner's decision.
5. #312, shared My Teams code. It follows the release order in `tools/sync-fo-shared-ui.mjs`.
6. #313, NBA My Teams.
7. #329, the duplicate NBA sidebar entry. The owner approved touching the NBA nav files.
8. #314, NFL My Teams.
9. #315, WNBA My Teams.
10. #316, MLB My Teams. The MLB research session confirmed MLB is clear. Expect one `data_manifest.json` rebase after MLB#232.
11. #317, site-wide search.

## Posted

- **The #336 DS-0 review** is posted on #336. It recommends keeping the rim proxy for comparison, with honest labels.
- **The #344 ZS-1 draft** is front-office#359, with a summary on #344. It lists 20 decisions for the owner.

## Results the owner should know

- **Reliability.** No individual figure reaches 0.5 this season for NBA player deterrence and contest (RS-1), NFL rushers by lane (NF-2), or NFL coverage defenders (NF-3). All of these are withheld and greyed. Team deterrence reaches 0.7 at the rim, in the paint and from the corner 3.
- **NBA Win Probability Added.** The best split-half agreement is 0.63, so no player is ranked. The 290 rows with at least 2,000 plays on the floor show as "early read".
- **WP-1 change to `archive-flow.yml`.** The PR added a step that builds season WPA after games. I made it `continue-on-error`, so a failure there can never block the score close-out commit.
- **NBA#436's first CI run** failed because the runner could not install R or Playwright (apt exit 100). Re-running it passed.

## Waiting on the owner

- **#336:** keep, salvage or improve the rim proxy; the display name; and whether the label corrections ship before 12-16.
- **#359:** the 20 z-score convention decisions.
- **#341:** the pass-snap estimate, one curve or two, and the proposed minimums.
- **#343:** whether WPA replaces the Clutch figure or sits beside it; the assist and named-defender splits; and the 2,000-play minimum.
- **#340:** whether earlier seasons may seed the lane minimums. Also #358, coarser NFL groupings.
- **Follow-ups filed by the reviewer:** #355 (ledger corrections), #356 (ledger compared against git), #357 (sport repos run gates 5 and 6 before pushing).
