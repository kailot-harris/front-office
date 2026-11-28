# #273: the schedule cache is refreshed before every stage that reads it, with
# keep-on-failure semantics.
source("config.R")
source("tools/refresh_matchups_schedule.R")
fails <- 0L
chk <- function(l, ok) { cat(if (isTRUE(ok)) "[PASS] " else "[FAIL] ", l, "\n", sep = ""); if (!isTRUE(ok)) fails <<- fails + 1L }

p <- tempfile(fileext = ".rds"); old <- data.frame(game_id = "1", season_type = 2L); saveRDS(old, p)
r <- refresh_matchups_schedule(2027L, p, function() data.frame(game_id = c("1", "2"), season_type = 2L))
chk("successful pull overwrites cache", identical(r, "refreshed") && nrow(readRDS(p)) == 2L)
r <- refresh_matchups_schedule(2027L, p, function() stop("network down"))
chk("failed pull keeps cache", identical(r, "kept") && nrow(readRDS(p)) == 2L)
r <- refresh_matchups_schedule(2027L, p, function() data.frame())
chk("empty pull keeps cache", identical(r, "kept") && nrow(readRDS(p)) == 2L)
q <- tempfile(fileext = ".rds")
chk("failed pull with no cache reports missing, no throw", identical(refresh_matchups_schedule(2027L, q, function() stop("x")), "missing"))

# Wiring: the refresh stage must precede every stage that reads the schedule cache.
# A stage call may put the script name on the line after `run_stage(` (the
# simulator stage is wrapped in `if (!run_stage(`), so match either layout.
pl <- readLines("run_full_pipeline.R", warn = FALSE)
stage_line <- function(script) {
  same <- grep(sprintf('run_stage("%s"', script), pl, fixed = TRUE)
  nxt  <- grep(sprintf('^\\s*"%s",', gsub(".", "\\.", script, fixed = TRUE)), pl)
  nxt  <- nxt[nxt > 1L & grepl("run_stage\\($", trimws(pl[pmax(nxt - 1L, 1L)]))]
  sort(c(same, nxt))
}
rs <- stage_line("tools/refresh_matchups_schedule.R")
ss <- stage_line("season_simulator.R")
pa <- stage_line("prediction_accuracy_logger.R")
sh <- stage_line("xgboost_shap_engine.R")
mb <- stage_line("build_matchups_dataset.R")
chk("pipeline has exactly one schedule refresh stage", length(rs) == 1L)
chk("schedule refresh runs before the season simulator", length(ss) == 1L && length(rs) == 1L && rs < ss)
chk("schedule refresh runs before the prediction accuracy logger", length(pa) == 1L && length(rs) == 1L && rs < pa)
chk("schedule refresh runs before SHAP, SHAP before matchups",
    length(sh) == 1L && length(mb) == 1L && length(rs) == 1L && rs < sh && sh < mb)
if (fails > 0L) quit(status = 1L)
cat("ALL PASSED\n")
