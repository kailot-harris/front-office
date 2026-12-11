# ==============================================================================
# tests/test_refresh_track_blocks.R  (NFL_analytics#392)
#
# A results refresh that marks a game completed must keep BFP-7f true:
#   genuine_pregame.n_games + historical_backtest.n_games == completed matchups
# and each block's accuracy / Brier / log loss must equal a from-scratch
# computation over that block's completed games. The block a game belongs to is
# the `kind` export_forecast_ledger.R committed in forecast_ledger.json; a game
# with no ledger row is backtest.
#
# Offline: fixture files in a temp dir, injected csv reader, no ESPN fetches.
# Run: Rscript tests/test_refresh_track_blocks.R
# ==============================================================================

suppressWarnings(suppressPackageStartupMessages(library(jsonlite)))
source("config.R")
source("tools/refresh_live_results.R")

failures <- 0L
ok <- function(label, cond, detail = NULL) {
  cat(sprintf("[%s] %s%s\n", if (isTRUE(cond)) "PASS" else "FAIL", label,
              if (!is.null(detail)) paste0("  -- ", detail) else ""))
  if (!isTRUE(cond)) failures <<- failures + 1L
}

cat("=== NFL refresh: genuine/backtest track blocks (#392) ===\n\n")

tmp <- file.path(tempdir(), "test_nfl_392_track_blocks")
if (dir.exists(tmp)) unlink(tmp, recursive = TRUE)
dir.create(file.path(tmp, "games"), recursive = TRUE)

mk <- function(id, week, home, away, p, hs = NA_integer_, as_ = NA_integer_) {
  done <- !is.na(hs)
  list(game_id = id, season = 2026L, week = week, gameday = "2026-11-15",
       weekday = "Sunday", gametime = "13:00", home_team = home,
       home_team_name = home, away_team = away, away_team_name = away,
       has_projection = TRUE, projected_margin = 0, home_win_prob = p,
       away_win_prob = 1 - p, is_completed = done, has_box_score = FALSE,
       has_game_detail = FALSE, home_score = hs, away_score = as_,
       actual_winner = if (done) (if (hs > as_) home else away) else NA_character_,
       prediction_correct = if (done) ((p > 0.5) == (hs > as_)) else NA)
}

# Three games already graded (2 genuine, 1 backtest), three pending in the active week.
matchups <- list(
  generated_at = "2026-11-15T12:00:00Z", active_week = 10L,
  available_weeks = list(9L, 10L), total_games = 6L,
  matchups = list(
    mk("2026_09_AAA_BBB", 9L, "BBB", "AAA", 0.62, 24L, 17L),
    mk("2026_09_CCC_DDD", 9L, "DDD", "CCC", 0.55, 10L, 20L),
    mk("2026_09_EEE_FFF", 9L, "FFF", "EEE", 0.40, 13L, 27L),
    mk("2026_10_GGG_HHH", 10L, "HHH", "GGG", 0.71),
    mk("2026_10_III_JJJ", 10L, "JJJ", "III", 0.48),
    mk("2026_10_KKK_LLL", 10L, "LLL", "KKK", 0.52)
  )
)
ledger_row <- function(id, kind) list(game_id = id, kind = kind, home_win_probability = 0.5)
ledger <- list(schema_version = 1L, sport = "nfl", season = 2026L,
               rows = list(ledger_row("2026_09_AAA_BBB", "genuine"),
                           ledger_row("2026_09_CCC_DDD", "genuine"),
                           ledger_row("2026_09_EEE_FFF", "backtest"),
                           ledger_row("2026_10_GGG_HHH", "genuine")))
# GGG_HHH: genuine row (logged inside the pre-kickoff window). III_JJJ: backtest row.
# KKK_LLL: no ledger row at all -> backtest.
ledger$rows <- c(ledger$rows, list(ledger_row("2026_10_III_JJJ", "backtest")))

diag <- list(
  season = 2026L, last_evaluated = list("2026-11-15 09:00:00"),
  n_games_graded = list(3L), overall_accuracy = list(100), overall_brier = list(0.1),
  overall_logloss = list(0.5), brier_baseline = list(0.25), brier_improvement = list(60),
  calibration_curve = list(),
  genuine_pregame = list(n_games = 2L, accuracy = 100, brier = 0.15, logloss = 0.5),
  historical_backtest = list(n_games = 1L, accuracy = 100, brier = 0.16, logloss = 0.51)
)

paths <- list(m = file.path(tmp, "matchups_current_week.json"),
              d = file.path(tmp, "model_diagnostics.json"),
              l = file.path(tmp, "forecast_ledger.json"))
write_json(matchups, paths$m, auto_unbox = TRUE, pretty = TRUE, na = "null", null = "null")
write_json(diag, paths$d, auto_unbox = TRUE, pretty = TRUE, na = "null", null = "null")
write_json(ledger, paths$l, auto_unbox = TRUE, pretty = TRUE, null = "null")

finals <- data.frame(game_id = character(0), season = integer(0),
                     home_score = integer(0), away_score = integer(0))
run <- function(add) {
  finals <<- rbind(finals, add)
  refresh_live_results(season = 2026L, matchups_path = paths$m, diagnostics_path = paths$d,
                       csv_reader = function(u) finals, games_dir = file.path(tmp, "games"),
                       digest_path = file.path(tmp, "none_digest.json"),
                       leaders_path = file.path(tmp, "none_leaders.json"),
                       crosswalk_path = file.path(tmp, "none_crosswalk.json"),
                       summary_fetcher = function(id) NULL, ledger_path = paths$l)
}

# Independent from-scratch grading of one block (no package code).
scratch <- function(rows) {
  hw <- as.integer(rows$home_score > rows$away_score)
  p <- rows$home_win_prob
  pc <- pmin(pmax(p, 1e-6), 1 - 1e-6)
  list(n = nrow(rows), acc = round(mean((p > 0.5) == (hw == 1L)) * 100, 1),
       brier = round(mean((p - hw)^2), 4),
       ll = round(-mean(hw * log(pc) + (1 - hw) * log(1 - pc)), 4))
}
check <- function(tag, genuine_ids, regraded) {
  m <- fromJSON(paths$m)$matchups
  d <- fromJSON(paths$d, simplifyVector = TRUE)
  done <- m[m$is_completed %in% TRUE, , drop = FALSE]
  g <- d$genuine_pregame; h <- d$historical_backtest
  ok(sprintf("%s BFP-7f genuine + backtest n_games == completed matchups", tag),
     g$n_games + h$n_games == nrow(done),
     sprintf("genuine %d + backtest %d vs completed %d", g$n_games, h$n_games, nrow(done)))
  ok(sprintf("%s n_games_graded tail == completed matchups", tag),
     tail(unlist(d$n_games_graded), 1) == nrow(done))
  # Only a block whose game count changed is regraded; the other keeps the pipeline's
  # own (log-based) figures untouched until the next full run.
  for (blk in regraded) {
    sel <- if (blk == "genuine") done$game_id %in% genuine_ids else !(done$game_id %in% genuine_ids)
    s <- scratch(done[sel, , drop = FALSE]); b <- if (blk == "genuine") g else h
    ok(sprintf("%s %s block matches from-scratch grading", tag, blk),
       b$n_games == s$n && isTRUE(all.equal(b$accuracy, s$acc)) &&
         isTRUE(all.equal(b$brier, s$brier)) && isTRUE(all.equal(b$logloss, s$ll)),
       sprintf("n %d/%d acc %s/%s brier %s/%s ll %s/%s", b$n_games, s$n, b$accuracy, s$acc,
               b$brier, s$brier, b$logloss, s$ll))
    ok(sprintf("%s %s classification games + excluded == n_games", tag, blk),
       b$classification$games + b$classification$excluded == b$n_games)
  }
}

genuine_ids <- c("2026_09_AAA_BBB", "2026_09_CCC_DDD", "2026_10_GGG_HHH")

orig_backtest <- fromJSON(paths$d)$historical_backtest

# 1. A game with a genuine ledger row finishes -> genuine block grows.
r1 <- run(data.frame(game_id = "2026_10_GGG_HHH", season = 2026L, home_score = 17L, away_score = 20L))
ok("R1 one game newly completed", identical(r1$n_changed, 1L))
check("R1", genuine_ids, "genuine")
ok("R1 backtest block untouched (count unchanged)",
   identical(fromJSON(paths$d)$historical_backtest, orig_backtest))
ok("R1 genuine n_games 2 -> 3", fromJSON(paths$d)$genuine_pregame$n_games == 3L)

# 2. A game with no ledger row finishes -> backtest block grows.
invisible(run(data.frame(game_id = "2026_10_KKK_LLL", season = 2026L, home_score = 30L, away_score = 3L)))
check("R2", genuine_ids, "backtest")
ok("R2 backtest n_games 1 -> 2", fromJSON(paths$d)$historical_backtest$n_games == 2L)

# 3. Re-run with nothing new: no file rewritten.
before <- readLines(paths$d)
r3 <- run(finals[0, ])
ok("R3 idempotent re-run leaves model_diagnostics.json byte-identical",
   identical(readLines(paths$d), before) && !(paths$d %in% r3$files))

# 4. Pure helpers: zero-game genuine block keeps null metrics.
rows <- fromJSON(paths$m)$matchups
tb <- recompute_track_blocks(rows, c("2026_09_EEE_FFF" = "backtest"))
ok("R4 genuine block with 0 games keeps NA accuracy/brier/logloss",
   tb$genuine_pregame$n_games == 0L && is.na(tb$genuine_pregame$accuracy) &&
     is.na(tb$genuine_pregame$brier) && is.na(tb$genuine_pregame$logloss))
d0 <- reconcile_track_blocks(list(genuine_pregame = list(n_games = 5L),
                                  historical_backtest = list(n_games = 0L)), tb)$diag
txt <- .rlr_json_text(d0)
ok("R4 zero-game accuracy serialises as JSON null",
   grepl('"genuine_pregame": \\{\\s*"n_games": 0,\\s*"accuracy": null', txt))
ok("R5 missing ledger -> blocks left untouched",
   is.null(recompute_track_blocks(rows, read_ledger_kinds(file.path(tmp, "nope.json")))))

unlink(tmp, recursive = TRUE)
cat(sprintf("\n=== Summary: %d failure(s) ===\n", failures))
if (failures > 0L) quit(status = 1L)
