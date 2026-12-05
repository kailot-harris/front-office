# #171: the box cache is refreshed before the SHAP stage, with keep-on-failure semantics.
source("config.R")
source("tools/refresh_matchups_team_box.R")
fails <- 0L
chk <- function(l, ok) { cat(if (isTRUE(ok)) "[PASS] " else "[FAIL] ", l, "\n", sep = ""); if (!isTRUE(ok)) fails <<- fails + 1L }

p <- tempfile(fileext = ".rds"); old <- data.frame(game_id = "1", n = 1); saveRDS(old, p)
r <- refresh_matchups_team_box(2027L, p, function() data.frame(game_id = c("1", "2"), n = 1:2))
chk("successful pull overwrites cache", identical(r, "refreshed") && nrow(readRDS(p)) == 2L)
r <- refresh_matchups_team_box(2027L, p, function() stop("network down"))
chk("failed pull keeps cache", identical(r, "kept") && nrow(readRDS(p)) == 2L)
r <- refresh_matchups_team_box(2027L, p, function() data.frame())
chk("empty pull keeps cache", identical(r, "kept") && nrow(readRDS(p)) == 2L)
q <- tempfile(fileext = ".rds")
chk("failed pull with no cache reports missing, no throw", identical(refresh_matchups_team_box(2027L, q, function() stop("x")), "missing"))

# Per-game ESPN fallback (pbp_espn_fallback.R): a stalled release is topped up,
# and a failed pull still tops up the existing cache.
source("pbp_cache_utils.R"); source("pbp_espn_fallback.R")
tb_row <- function(g, d) data.frame(game_id = g, game_date = as.Date(d), team_id = c("1", "2"), stringsAsFactors = FALSE)
fb <- list(kind = "team_box",
           scoreboard_fn = function(season) data.frame(game_id = if (season == "20261203") "9" else character(0),
                                                       status_name = if (season == "20261203") "STATUS_FINAL" else character(0),
                                                       stringsAsFactors = FALSE),
           team_box_fn = function(g) tb_row(g, "2026-12-03"))
f <- tempfile(fileext = ".rds")
r <- suppressMessages(refresh_matchups_team_box(2027L, f, function() tb_row("8", "2026-12-01"), fallback = fb,
                                                today = as.Date("2026-12-05")))
got <- readRDS(f)
chk("stalled release is topped up per game", identical(r, "refreshed") && setequal(got$game_id, c("8", "9")) &&
      identical(espn_fallback_ids(got), "9"))
r <- suppressMessages(refresh_matchups_team_box(2027L, f, function() stop("403"), fallback = fb,
                                                today = as.Date("2026-12-05")))
got <- readRDS(f)
chk("failed pull keeps the fallback games", nrow(got) == 4L && identical(espn_fallback_ids(got), "9"))
r <- suppressMessages(refresh_matchups_team_box(2027L, f, function() rbind(tb_row("8", "2026-12-01"), tb_row("9", "2026-12-03")),
                                                fallback = fb, today = as.Date("2026-12-05")))
got <- readRDS(f)
chk("release rows replace fallback rows once published", nrow(got) == 4L && length(espn_fallback_ids(got)) == 0L)

# Wiring: the refresh stage must precede the SHAP stage in the pipeline.
pl <- readLines("run_full_pipeline.R", warn = FALSE)
rs <- grep('run_stage("tools/refresh_matchups_team_box.R"', pl, fixed = TRUE)
sh <- grep('run_stage("xgboost_shap_engine.R"', pl, fixed = TRUE)
mb <- grep('run_stage("build_matchups_dataset.R"', pl, fixed = TRUE)
chk("pipeline refreshes the box cache before SHAP, SHAP before matchups",
    length(rs) == 1L && length(sh) == 1L && length(mb) == 1L && rs < sh && sh < mb)
if (fails > 0L) quit(status = 1L)
cat("ALL PASSED\n")
