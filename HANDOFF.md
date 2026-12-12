# HANDOFF: multi-repo redesign orchestration (front-office#308 and friends)

Written 2026-12-09, evening (local time), after the NFL subtree pull `01b09555` on aggregator `main`. For whoever picks this up next. Re-check every PR state below with `gh` before acting; it moves.

## 1. What this is

The front-office site (https://kailot-harris.github.io/front-office/) is built from this repo, the **aggregator** (`kailot-harris/front-office`). It carries the four sport apps as git subtrees under `mlb/ nba/ nfl/ wnba/`. Each sport has its own repo: `kailot-harris/NBA_analytics`, `NFL_analytics`, `WNBA_analytics`, `MLB-Analytics` (hyphen, title case). A sport commit reaches the site only after a subtree pull: the `front-office-deploy` skill, `fo_deploy.ps1 -Action sync`.

This workstream ran a five-lane redesign plan: Shared UI, Front-office, NBA, NFL, WNBA+MLB. Subagents did the work, each from a brief, in its own worktree.

**Read these first, in this order:**

1. `audit/overnight/2026-12-10-redesign-orchestration.md`: what merged, with SHAs, what is open, and every decision waiting on the owner. Its latest version is on the branch `docs/overnight-status-2`, PR #372.
2. `CLAUDE.md`: the betting-term policy and gates 4 to 6.
3. `tools/sync-fo-shared-ui.mjs`: the header comment is the shared-UI release order.
4. The issues themselves (`gh issue view <n> -R kailot-harris/front-office`): #308 (My Teams and search epic), #312 to #317, #325 to #329, #336 to #344.

### Hard rules (owner's overnight rules, 2026-12-09)

**Merging:**

- Merge only with `tools/merge_when_green.sh <pr> <full 40-char sha>`. Never use bare `gh pr merge`, `--admin`, the web UI or `--no-verify`.
- Each merge needs the owner's written approval in your own session.
- Before any merge, merge `main` into the branch and let CI re-run. On a data-file conflict, take `main`.

**CI:**

- At most 2 of your PRs in CI at once. The desktop runner has 3 job slots, shared by everyone.
- Don't re-run a green run.

**Files and workflows:**

- Don't touch these without asking the owner:
  - `nav/switcher.json`, the page count, `foSportConfig.ts`, `navOrder.ts`.
  - `assets/design-tokens.css`, `assets/site-header.css`, `404.html`, the vendored theme files.
  - The aggregator's sport subtree folders.
- `shared-ui/` and `fo-shared/` belong to this orchestration.
- Never edit workflows in bulk.

**Git:**

- No `checkout -- .`, `git clean` or `reset --hard`.
- Stash only with `git stash push -u -m <tag>`.
- Never touch primary checkouts, the MLB one above all. Work in worktrees.
- Never link worktrees: no junctions or symlinks. Copy `node_modules` or run `npm ci`.

**Text and commits:**

- No betting words in UI text, no Google Fonts, no "overnight" label in UI.
- Commit trailer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- PR bodies end with the Claude Code line.

## 2. Progress

Everything merged is listed with SHAs in the status note. In short:

| Item | Where | State |
|---|---|---|
| #325 to #328 Momentum Board (labels, clutch rule, shot quality, schedule difficulty) | NBA#437, #444, #446, #449 | merged |
| #335, #337, #338 defence studies and shot chart | NBA#436, #442, #440 | merged |
| #339 to #341 NFL studies | NFL#347, #349, #351 | merged |
| #342, #343 Win Probability Added contract and NBA WPA | front-office#347, NBA#439 | merged |
| #312 My Teams shared code | front-office#369 plus 4 sport syncs | merged |
| #313 to #316 My Teams per sport | NBA#450, NFL#355, WNBA#340, MLB#242 | merged; team lists live (NBA 30, NFL 32, WNBA 15, MLB 30) |
| #317 site search | front-office#371 | merged and live; 1,573 entries, 107 of them teams |
| #329 duplicate NBA "Standings Table" entry | none | **already fixed by NBA#435**, the C1 hubs. The owner can close the issue; it hasn't been commented on |
| Shared `<style>` hydration fix | front-office#370 | **open, next up**; see §6 |
| Status note, 2nd update | front-office#372 | open; red on `check-drift`, see §5 |

Subagent run records live in `<workspace>\.subagent-runs\` (`<workspace>` is the local folder that holds the aggregator and the four sport checkouts); `runlog.py labels` lists them. Labels: `mt1-312`, `mt2-313`, `mt4-315`, `mt5-316`, `ss1-317`, plus the momentum and defence runs. Each run's result JSON holds the evidence. Read it there instead of trusting this table.

## 3. Open work owned by another session (the widen toggle)

A separate session, which the owner pasted messages from, is releasing a **detail-panel widen toggle** through `shared-ui/`. It is built on top of #370.

**Its PRs:**

- Aggregator: **front-office#373**. Its base is #370's branch `fix/312-follow-button-hydration`. It should switch to `main` automatically when #370 merges.
- Sport copies merged: MLB#245, NFL#356.
- Sport copies open: **NBA#451**, which had a failing check at the time of writing, and **WNBA#341**, in CI.
- After all four merge, that session runs the subtree sync and deploy, then merges #373.

**Don't touch those PRs.** Coordinate through the owner.

## 4. What's actually on `main` (aggregator) right now

- `shared-ui/` is at #369 plus #371. It does **not** have the hydration fix yet; that is in #370.
- All four subtree mirrors (`<sport>/web/components/fo-shared/`) have the hydration fix.
- MLB and NFL mirrors also have the widen toggle. NBA and WNBA don't yet.
- The live NFL team pages threw React #418/#425 until the NFL subtree pull `01b09555`, which brought NFL#356. That pull's deploy is green, and `/front-office/nfl/teams/KC/` now loads with no React errors in the console.

## 5. Environment and tooling notes

### Merge script

```
MERGE_WHEN_GREEN_POLL_SEC=30 bash /tmp/mwg.sh <pr> <sha> --timeout-min N
```

`/tmp/mwg.sh` is a copy of `tools/merge_when_green.sh`.

- **Run it from inside any worktree of the target repo.**
- **Failure output:** on a failed check or a timeout it prints `refused: …`. Read its last line.
- **False failure:** it can say "PR is , not OPEN" when GitHub's reply is empty. Run it again.

### Drift check (`check-drift`) is required on every aggregator PR

`node tools/sync-fo-shared-ui.mjs --mirrors mlb/web nba/web nfl/web wnba/web` fails whenever the four sport mirrors disagree with each other.

- **While a shared-UI release is half-merged across sports, every new aggregator PR is red.** That is why #372 is red now: MLB and NFL have the toggle, NBA and WNBA don't.
- **It clears itself** once the widen release's NBA and WNBA copies merge and are subtree-pulled. Don't "fix" it by editing the mirrors.
- **The strict check** is test 8 in `tools/test_sync_fo_shared_ui.mjs`: run it with `SHARED_UI_STRICT=1`. It also compares the mirrors against `shared-ui/`. Run it before merging any `shared-ui/` PR.

### Shared-UI release order (from `tools/sync-fo-shared-ui.mjs`)

1. Open the `shared-ui/` PR.
2. Copy it into each sport: from the sport worktree root, run `node <agg-worktree>/tools/sync-fo-shared-ui.mjs web`. This writes `web/components/fo-shared/`, `web/lib/fo-shared.json` and `web/tests/unit/foShared.test.ts`. Open a sport PR for each.
3. Subtree-pull.
4. Merge the `shared-ui/` PR last.

### Hydration rule

Shared components must render CSS with `<style dangerouslySetInnerHTML={{ __html: CSS }} />`, never as `<style>{CSS}</style>`. React's server render HTML-escapes text children, so `"` becomes `&quot;` and the static-export pages throw #418/#425.

A test in `shared-ui/_test/foShared.test.ts` enforces this: the "style blocks" describe, added by #370.

### Flaky CI under load

These Playwright tests time out when the desktop runner is busy:

- NFL nav smoke.
- The NBA and WNBA player panels: `player-panel.spec.ts`, the axe check with the panel open.

Each passed locally and on a quiet re-run. Use `gh run rerun <id> --failed`, and only after other CI finishes.

**Logs:**

```
gh api --allow-escape-sequences repos/<owner>/<repo>/actions/jobs/<id>/logs | sed 's/\x1b\[[0-9;]*m//g'
```

### MLB R suite

`.github/scripts/run-tests.R` runs every test file in **one R session**. A test that asserts something about the global environment must compare before and after; MLB#242 learned this the hard way.

**Running it locally:**

- Use `Rscript --vanilla`, or renv's autoloader fails to find testthat.
- Use `"/c/Program Files/R/R-4.5.2/bin/Rscript.exe"`.

**Elo errors:** `test-elo-ship-231.R` errors in CI with `sport_id not found` because CI's team table comes from the statsapi fallback.

- MLB#240, owned by the MLB research session, fixes it.
- A follow-up branch, `mlb-ci-fail-on-errors`, will make the R job fail on errors. After it lands, a red R job is a real failure.

**MLB data:** the owner's MLB pipeline run rewrites `data_manifest.json`. On a conflict, take `main` and keep both entries.

**Protected lines:** in `PlayoffSeriesClient.tsx`, leave the `hfaElo = 20` and 3.5 blend lines exactly as they are. `test-elo-ship-231.R` reads them from the file.

### Deploy

`front-office-deploy` skill:

```
powershell -ExecutionPolicy Bypass -File <workspace>\.claude\skills\front-office-deploy\scripts\fo_deploy.ps1 -Action sync [-Sports nfl]
```

- **What every merge does:** each merge into aggregator `main` deploys the site.
- **What `verify` really compares:** it compares production against the *local primary* checkouts. A `differs` verdict usually means a primary checkout is behind origin, not that the deploy failed.

### Worktrees made by this workstream

All are under `<workspace>\`:

| Worktree | Status |
|---|---|
| `.agg-worktrees/mt1-hydration-fix` | #370. Has local, **unpushed** merges of `main`, made to run the mirror checks. Push them only when you're merging #370 |
| `.agg-worktrees/status-note-2` | #372, and this file |
| `.agg-worktrees/ss1-search-317` | merged |
| `.agg-worktrees/mt1-my-teams-312` | merged |
| `.nba-worktrees/mt2-my-teams-313` | merged |
| `.nba-worktrees/mb4-schedule-328` | merged |
| `.wnba-worktrees/mt4-my-teams-315` | merged |
| `.mlb-worktrees/mt5-my-teams-316` | merged |
| `.mlb-worktrees/sync-370` | merged |
| `.nfl-worktrees/sync-370` | NFL#359; closed, replaced by NFL#356 |

Removing any of them needs the owner's OK. Use `cleanup_worktrees.py remove-merged` from the subagent-brief skill.

## 6. The workflow that worked

1. **Write a brief.** Write it in `_worktrees/_lane-briefs/<lane>.md`. Embed `_common_context.md`, and adapt the closest earlier brief with an asserting replace script. That script once tripped on `NFL_CACHE_DIR`, which lives in the common context; that line is excluded now.
   - Then run `validate_brief.py` and `runlog.py new-run --label <x> --worktree <wt>`.
   - Dispatch one background agent per brief, at most 3 at once.
2. **Verify the report.** Re-run at least one cited test yourself, and diff the protected paths against `origin/main`. Then run `runlog.py set-status --status verified`.
3. **Merge.** Merge `main` into the branch, run the affected tests locally, push, then run the merge script in the background.
   - **CI slots:** chain the merges so no more than 2 of your PRs are in CI at once.
   - **When CI is red:** read the job log first. A load timeout gets one quiet re-run. A real failure gets a fix commit.
4. **After a sport PR merges,** subtree-pull it.
5. **After an aggregator merge,** check the live site: the payload, not just the status code.
6. **Update the status note** after each merge, but merge it once at the end, because each aggregator merge redeploys.

## 7. Next step

**Finish #370, the shared hydration fix in `shared-ui/`. The owner approved merging it on green.**

1. **Wait for the widen release:** NBA#451 and WNBA#341 must merge and the other session must run its subtree sync. Until then the drift check is red on every aggregator PR. The owner said merging #370 while MLB still differs is fine, but CI's required `check-drift` decides in practice.
2. **Confirm the mirrors:** in `.agg-worktrees/mt1-hydration-fix`, run `git fetch` and `git merge origin/main`, then:
   ```
   node tools/sync-fo-shared-ui.mjs --mirrors mlb/web nba/web nfl/web wnba/web
   ```
   - **Expected:** the four mirrors agree with each other, and differ from `shared-ui/` only by the widen toggle, which #373 adds.
3. **Push and merge:**
   - Run `node --test tools/test_sync_fo_shared_ui.mjs`.
   - Push and get the head SHA.
   - Run `bash /tmp/mwg.sh 370 <sha>`.
   - #373 then rebases onto `main`; that is the other session's job.
4. **Then the status note:** update #372 with #370's merge SHA, merge `main` into it, and merge it. It needs the owner's approval, already given for the status note.
5. **Before stopping:**
   - Run `python ~/.claude/skills/subagent-brief/scripts/check_storage.py`.
   - Ask the owner about removing the merged worktrees listed in §5.

**Owner decisions still open:** the list is in the status note under "Waiting on the owner": My Teams naming and pickers, the Momentum Board parameters, site-search ordering, and the earlier study decisions.
