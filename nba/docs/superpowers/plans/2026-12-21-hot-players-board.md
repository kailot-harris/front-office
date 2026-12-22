# Hot Players Board Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans, inline in one session, one fresh reviewer at the end.

**Goal:** a `/hot-players` page ranking NBA players by the z-score of their last 5, 9 or 18 games against the league, with their usual z-score beside it.

**Architecture:** `R/hot_players.R` holds pure functions; `build_hot_players.R` is a nightly stage that writes `web/public/data/hot_players.json`; a Next.js page reads that file. A one-off reliability check on past seasons decides which stats and windows are shown, and the stage reads its committed result.

**Tech Stack:** base R + jsonlite, Next.js/TypeScript, vitest.

**Spec:** `docs/superpowers/specs/2026-12-21-hot-players-board-design.md`

## Global Constraints
- 15+ minutes a game over the window; a game in the last 14 days; usual needs 10 earlier games.
- Windows 5, 9, 18 (default 9). Default stat: points + rebounds + assists.
- Filters never change a z-score. Current season only. Descriptive wording, no betting terms.
- Reliability 0.7+ ranked, 0.5 to 0.7 greyed and unranked, below 0.5 hidden.
- Atomic writes. Never compute what any 2026-27 player did after his window.

## Review Focus
- Early season: no player has 10 earlier games; usual and difference are blank, not 0.
- A traded player: games for both teams count; the row shows the newest team.
- A stat whose status is not "ranked" is never given a z-score or sort order.
- Equal z-scores share a rank; blanks sort last in both directions.
- Missing or empty data file: the page says so instead of failing.

### Task 1: reliability check
Files: `docs/research/hot_players_reliability_rules.md`, `tools/hot_players_reliability.R`, `docs/research/hot_players_reliability.json`. Produces `status` per stat and window, and one fixed scale per stat (`plain` or `sqrt`).

### Task 2: data stage
Files: `R/hot_players.R`, `build_hot_players.R`, `tests/test_hot_players.R`, `config.R`, `run_full_pipeline.R`, `tools/write_data_manifest.R`, `data/nba_prior_player_ids.csv`.
Produces `hp_clean_box(raw)`, `hp_window_rows(d, n, as_of)`, `hp_score(now, usual, z_type)`, `build_hot_players(...)`.

### Task 3: page
Files: `web/lib/hotPlayersTypes.ts`, `web/components/HotPlayersClient.tsx`, `web/app/hot-players/page.tsx`, navigation, sources, tests (component, contract, routes).

### Task 4: verify
Browser check at desktop and phone width, a second calculation in Python, `npm run prepush`, independent review.
