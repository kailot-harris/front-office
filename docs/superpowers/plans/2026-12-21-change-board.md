# NBA Change Board Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Change board listing NBA players whose per-minute level over their last 9 or 18 games differs from their earlier games this season by more than chance explains, each with an estimated start date.

**Architecture:** Pure R functions (`R/change_board.R`) run a shuffle test per player, stat and window, apply Benjamini-Hochberg per view, and date each listed change. A study (`tools/change_board_study.R`, stat-study v1.3) checks the method on 9 past seasons and must be shown to the owner before Task 4 starts. A builder writes `change_board.json` in its own isolated pipeline stage; a Next.js page shows it.

**Tech Stack:** R (base + jsonlite), Next.js/TypeScript, vitest, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-21-change-board-design.md` (owner approved 2026-12-21).

## Global Constraints

- Base: branch `feat/change-board` cut from `feat/hot-players-board` (kailot-harris/NBA_analytics#611, unmerged). Rebase onto `main` once #611 merges; do not open this PR's merge before #611 lands.
- Work in a worktree under `.nba-worktrees/change-board`; never in the primary checkout; never link to another checkout.
- Stats: `pra`, `pts`, `reb`, `ast`, `fg3m`, `stl`, `blk` (reuse `HP_STATS`). Windows: 9 and 18; default 18; default stat `pra`.
- Eligibility: ≥ 15 min per game over the recent window AND over the earlier games; a game in the last 14 days; ≥ 10 earlier games; board empty below 150 league games (reuse `HP_MIN_LEAGUE_GAMES`).
- Test: rate = sum(stat)/sum(min); change = recent − earlier, shown per 36; two-sided shuffle p = (1 + #|shuffled| ≥ |observed|)/(1 + B); B = 2,000, then 200,000 when p < 0.01; BH at q = 0.10 per view (one stat × one window).
- Dating: candidate starts 3 to 40 games back, never leaving < 10 earlier games; minutes-weighted least squares two-level split; same sign as the listed change; range = 10th–90th percentile over 1,000 within-side resamples.
- Seeds: nightly seed = as.integer(format(through_date, "%Y%m%d")); study seed = the study's issue number.
- Atomic writes via `R/atomic_write.R`. No betting words. Descriptive wording only ("compared with his earlier games this season"); never "because", "will", "breakout".
- Before every push: `cd web && npm run prepush`. Merge only with `tools/merge_when_green.sh <pr> <sha>` after the owner approves.

## Review Focus

1. A player traded mid-season: earlier and recent games on two teams — test uses all his games; team shown is the latest. Test in Task 1.
2. A player with exactly 10 earlier games and a 40-game look-back: dating range must stop at 10 earlier games, not error. Test in Task 2.
3. A stat with zero in every game for a player (blocks for a guard): change 0, p = 1, never listed, no division warning. Test in Task 1.
4. A view where BH lists nobody: empty list with the page's exact sentence, not a missing key. Tests in Tasks 4 and 5.
5. Change board stage fails while Hot Players succeeds: publish continues with the last good `change_board.json`, a `[CHANGE-BOARD-FAILED]` marker, never `[FAILED]`. Test in Task 4.

---

### Task 1: Shuffle test and false-alarm limit

**Files:**
- Create: `R/change_board.R`
- Test: `tests/test_change_board.R` (same `ok()` style as `tests/test_hot_players.R`)

**Interfaces:**
- Consumes: `hp_clean_box()` output (columns `season, game_id, date, id, name, team, position, min, pts, reb, ast, fg3m, stl, blk, pra`).
- Produces:
  - `cb_rates(stat, min, recent) -> list(earlier, recent, change)` per-minute, numeric.
  - `cb_shuffle_p(stat, min, n_recent, seed, b = 2000L, b_more = 200000L, more_below = 0.01) -> numeric`.
  - `cb_eligible(d, n, through) -> character` player ids.
  - `cb_test_view(d, stat, n, through, seed) -> data.frame(id, change36, earlier36, recent36, min_earlier, min_recent, p, listed)`; `listed` = BH at 0.10 within this call.

- [ ] **Step 1: Write failing tests**

```r
ok("rates are per minute", all.equal(cb_rates(c(10,10,20,20), c(20,20,20,20), c(F,F,T,T))$change, 0.5))
ok("a planted jump is found", cb_shuffle_p(c(rep(5,30), rep(15,18)), rep(30,48), 18L, seed = 1L) < 0.001)
ok("no change gives a large p", cb_shuffle_p(rep(c(8,12),24), rep(30,48), 18L, seed = 1L) > 0.5)
ok("all zeros: p is 1", cb_shuffle_p(rep(0,40), rep(25,40), 9L, seed = 1L) == 1)
ok("same seed, same p", identical(cb_shuffle_p(x, m, 9L, seed = 7L), cb_shuffle_p(x, m, 9L, seed = 7L)))
ok("extra shuffles only under 0.01", <count of shuffles run, via an attribute "b" on the result, is 2000 for p>=0.01 and 202000 otherwise>)
ok("BH at 0.10 lists the planted player only", <fixture: 40 flat players + 1 planted jump> )
ok("under 15 recent minutes: not eligible"); ok("under 10 earlier games: not eligible"); ok("no game in 14 days: not eligible")
ok("a traded player keeps all his games; team is his latest")
```

- [ ] **Step 2:** `Rscript tests/test_change_board.R` → fails (`cb_rates` not found).
- [ ] **Step 3:** Implement the four functions. Shuffles: draw `b` random subsets of size `n_recent` from the player's games (vectorise with a b × games 0/1 matrix and `%*%`); keep each game's stat and minutes together. `listed` uses `p.adjust(p, "BH") <= 0.10`.
- [ ] **Step 4:** Tests pass; time `cb_test_view` on today's real box for `pra`, 18 (must be < 10 s).
- [ ] **Step 5:** Commit `feat: change board shuffle test and per-view false-alarm limit`.

### Task 2: Dating the change

**Files:** Modify `R/change_board.R`; test `tests/test_change_board.R`.

**Interfaces:**
- Produces: `cb_start(stat, min, dates, sign, seed, max_back = 40L, min_back = 3L, min_earlier = 10L, b = 1000L) -> list(start_date, low_date, high_date, games_since)`.

- [ ] **Step 1: Failing tests**

```r
ok("planted start found within 2 games", abs(<games since from cb_start on rep(5,30)+rep(15,18)> - 18) <= 2)
ok("start never leaves fewer than 10 earlier games", <22 games total -> earliest candidate is game 11>)
ok("start agrees with the sign", <a dip then a rise; sign = +1 picks the rise>)
ok("range contains the start", low_date <= start_date && start_date <= high_date)
```

- [ ] **Step 2:** Run → fails. **Step 3:** Implement (minutes-weighted residual sum of squares for each candidate split of per-game rates; pick the minimum among candidates whose after-minus-before has `sign`; resample games within each side for the range). **Step 4:** Pass. **Step 5:** Commit `feat: estimate when a listed change started`.

### Task 3: The study (owner sees results before Task 4)

**Files:**
- Create: `docs/research/change_board_rules.md`, `change_board_rules.json` (rules commit FIRST, `git add -f`), `tools/change_board_study.R`, `tools/change_board_render.R`, `docs/research/change_board_results.json`, `docs/research/change_board.md`, `docs/research/change_board_handcheck.csv`, `docs/research/change_board_review.md`; one line in `docs/research/STUDIES.md`.

**Interfaces:** Consumes Tasks 1–2 functions only (the second derivation must not).

- [ ] **Step 1:** Open a GitHub issue for the study (its number is the seed). Write and commit the rules per stat-study v1.3 section 1: primary = mean listed players per view per night under no change (bar ≤ 1); secondary = real-order listed counts by month, dating error in games (median, 90th pct); checks = single-game and 3-game-run shuffles, each season left out; data files = the seven `player_box_*.rds` with md5s from `tools/hot_players_reliability.R`; `known_scores` = none.
- [ ] **Step 2:** Study script: for each past season, every 7 days from the day the season reaches 150 games, run every view on (a) shuffled order, (b) 3-game-run shuffled order, (c) real order; plant changes of the median real listed size at known games for the dating check. `<PREFIX>_N_BOOT` env var shrinks B for a smoke run. Refuses uncommitted tracked changes; writes `audit.source_commit`.
- [ ] **Step 3:** Second derivation of one night's lists by an independent script (no `cb_*` calls); hand-check 30 listed player-stats; independent reviewer; render write-up from JSON with `--check`.
- [ ] **Step 4:** Report to the owner: verdict, no-change rate, typical real counts, dating error and the resulting date display rule (date / week / month). **Stop until the owner answers.**
- [ ] **Step 5:** Commit the results and write-up.

### Task 4: Builder, pipeline stage, publish gate, manifest

**Files:**
- Create: `build_change_board.R`, test cases in `tests/test_change_board.R`.
- Modify: `run_full_pipeline.R` (stage after Hot Players, own `tryCatch`, marker `>>> [CHANGE-BOARD-FAILED]`), `tools/publish_web.R` (keep last good `change_board.json` like `hot_players.json`: same-season keep, `[WARN]` after 3 days, `[WARN] WRONG SEASON` never fatal, no readable board fatal), `tools/write_data_manifest.R` (entry, `max_lag_days = 2L`, `not_game_dated`), `tests/test_publish_log_scan.R`.

**Interfaces:**
- Produces `change_board.json`:
  `{ season, generated_at, through_date|null, league_games, date_display: "date"|"week"|"month", rules: {min_minutes, active_days, earlier_min_games, min_league_games, q: 0.10, windows: [9,18]}, windows: [{ n, stats: [{ key, label, tested, improved: [Row], slumped: [Row] }] }] }`,
  `Row = { id, name, team, position, conference, rookie, earlier36, recent36, change36, min_earlier, min_recent, since, since_low, since_high, games_since }`.
- `date_display` is the constant set from Task 3's result.

- [ ] **Step 1:** Failing tests: under 150 games → empty board with `through_date` null; a partial input never empties an open board (reuse `hp_may_write_empty` logic); a view with nobody listed has `improved: []`, `slumped: []`; the stage marker; the publish-gate cases above.
- [ ] **Step 2–4:** Implement, run R tests, run the stage on today's cache read-only (`/tmp/trend/run.R` pattern), record list counts.
- [ ] **Step 5:** Commit.

### Task 5: Page

**Files:** Create `web/app/change/page.tsx`, `web/components/ChangeBoardClient.tsx`, `web/lib/changeBoardTypes.ts`, `web/tests/components/ChangeBoardClient.test.tsx`, `web/tests/contracts/change_board.contract.test.ts`. Modify `web/lib/foSportConfig.ts` (tab "Change" after "Hot Players"), `web/lib/dataSources.ts` (`changeBoard` credit = the `hotPlayers` one), `web/tests/e2e/routes.ts` (marker `Season 20`), `web/tests/helpers/datasets.ts`.

- [ ] **Step 1:** Failing component tests: two lists with the columns in the spec; "Since" shows per `date_display`; empty list sentence exactly "No player's {stat label lower-case} per minute changed by more than chance explains over the last {n} games."; under 150 games, "the board opens after 150 league games ({N} played so far)"; filters (position, conference, all/rookies) as on Hot Players; phones stack the lists.
- [ ] **Step 2–4:** Implement; contract test checks every listed row has `change36` sign matching its list and `since_low <= since <= since_high`.
- [ ] **Step 5:** Commit. Aggregator: switcher entry `/change` → draft PR onto `sync/nav-hold-nba` only, as with kailot-harris/front-office#509.

### Task 6: Checks and PR

- [ ] `npm run prepush`, `npx next build`, Playwright (axe light/dark, smoke, routes-200, hubs, layout, mobile) one after the other; remove stray `web/public/media/test_shot_evolution.*`.
- [ ] PR with the front-office-pr skill: owner quotes ("only show when significant", "Who's genuinely improved or slumped, not just noise", "Per minute, show minutes change beside it", "A lists, B dates the change", "Approve"), study verdict, Checks with times.
