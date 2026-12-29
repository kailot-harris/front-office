# ==============================================================================
# tests/test_regular_season_accountability.R - graded-row counts outside the main
# track record hold regular-season games only (NFL_analytics#518). Offline;
# synthetic schedule, log and model in tempdir().
#   1. live_accountability.json          3. the ops alert's fallback line
#   2. governance classification         4. the secondary model's record
# Every playoff pick in the fixture is wrong and every regular-season pick is right,
# so counting one playoff game changes the figures.
# Run: Rscript tests/test_regular_season_accountability.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages({ library(jsonlite); library(dplyr); source("config.R") })

tmp <- tempfile("nfl_reg_acct_")
dir.create(tmp)

# ---- fixture ----
teams <- names(NFL_TEAMS)
start <- as.Date(LIVE_ACCOUNTABILITY_START_DATE)
game <- function(week, type, i) {
  home <- teams[2L * i - 1L]; away <- teams[2L * i]
  home_wins <- i %% 2L == 1L
  p <- if (home_wins) 0.7 else 0.3
  # Regular season: the pick is right. Postseason: the same pick, the other result.
  if (type != "REG") home_wins <- !home_wins
  data.frame(season = CURRENT_SEASON, week = week, game_type = type,
             game_id = sprintf("%d_%02d_%s_%s", CURRENT_SEASON, week, away, home),
             gameday = as.character(start + 7L * week), home_team = home, away_team = away,
             home_score = if (home_wins) 24L else 10L, away_score = if (home_wins) 10L else 24L,
             home_win_prob = p, stringsAsFactors = FALSE)
}
reg_games <- do.call(rbind, lapply(seq_len(length(teams) / 2L), function(i) game(1L, "REG", i)))
post_types <- c("WC", "DIV", "CON", "SB")
post_games <- do.call(rbind, lapply(seq_along(post_types), function(i) game(NFL_SEASON_GAMES + 1L + i, post_types[i], i)))
games <- rbind(reg_games, post_games)
sch <- games[, setdiff(names(games), "home_win_prob")]
winner <- ifelse(games$home_score > games$away_score, games$home_team, games$away_team)
pick <- ifelse(games$home_win_prob > 0.5, games$home_team, games$away_team)
log_df <- cbind(games, log_source = "LOGGED_PREGAME", predicted_winner = pick,
                actual_winner = winner, prediction_correct = pick == winner)
stopifnot(all(log_df$prediction_correct[log_df$game_type == "REG"]),
          !any(log_df$prediction_correct[log_df$game_type != "REG"]))
n_reg <- nrow(reg_games)
stray <- log_df[1, ]
stray$game_id <- sprintf("%d_%02d_XXX_YYY", CURRENT_SEASON, 1L)

CACHE_DIR <- tmp
CACHE_SCHEDULES <- file.path(tmp, "schedules.rds")
CACHE_PREDICTION_ACCURACY_LOG <- file.path(tmp, "log.rds")
CACHE_ACCURACY_HISTORY <- file.path(tmp, "history.rds")
CACHE_INJURIES <- file.path(tmp, "none.rds")
saveRDS(sch, CACHE_SCHEDULES)
saveRDS(log_df, CACHE_PREDICTION_ACCURACY_LOG)
# Each sourced script re-reads config.R, so these temp paths are put back after every source().
keep <- mget(ls(globalenv(), pattern = "^CACHE_"), envir = globalenv())

cat("--- live accountability ---\n")
source("export_live_accountability.R")
list2env(keep, globalenv())
out <- file.path(tmp, "live_accountability.json")
export <- function() tryCatch({
  suppressMessages(run_export_live_accountability(out_file = out, log_file = CACHE_PREDICTION_ACCURACY_LOG))
  ""
}, error = conditionMessage)
err <- export()
j <- if (file.exists(out)) fromJSON(out) else list(game_count = NA, games = data.frame())
ok("RSA-01 exports the regular-season games and no others",
   err == "" && setequal(j$games$game_id, reg_games$game_id),
   sprintf("game_count=%s, expected %d %s", j$game_count, n_reg, err))
saveRDS(rbind(log_df, stray), CACHE_PREDICTION_ACCURACY_LOG)
unlink(out)
err <- export()
ok("RSA-02 an unknown game_id in a season on the schedule stops the export, naming it",
   grepl(stray$game_id, err, fixed = TRUE) && !file.exists(out), err)
saveRDS(log_df, CACHE_PREDICTION_ACCURACY_LOG)

cat("--- governance classification ---\n")
Sys.setenv(NFL_SKIP_STAGE_AUTORUN = "1")
gov_env <- new.env(parent = globalenv())
source("accuracy_governance.R", local = gov_env)   # source(), so the script finds its own folder
list2env(keep, globalenv())
list2env(keep, gov_env)
Sys.unsetenv("NFL_SKIP_STAGE_AUTORUN")
saveRDS(list(newly_graded_games = list(data.frame(
  game_key = paste(CURRENT_SEASON, reg_games$week, reg_games$away_team, reg_games$home_team, sep = "|"),
  predicted_win_prob = reg_games$home_win_prob,
  actual_winner = winner[games$game_type == "REG"], stringsAsFactors = FALSE))), CACHE_ACCURACY_HISTORY)
invisible(capture.output(gov <- gov_env$run_nfl_accuracy_governance()))
ok("RSA-03 counts the regular-season games only", identical(as.integer(gov$classification$games), n_reg),
   sprintf("games=%s, expected %d", gov$classification$games, n_reg))

cat("--- ops alert fallback ---\n")
NOTIFY_OPS_LIBRARY_ONLY <- TRUE
source("notify_pipeline_ops.R")
list2env(keep, globalenv())
CACHE_DIR <- tmp
Sys.setenv(DISCORD_OPS_WEBHOOK_URL = "http://localhost/test")
posted <- NULL
POST <- function(url, body, ...) { posted <<- body; list(status_code = 204) }   # nothing leaves the machine
gov$classification <- NULL
saveRDS(gov, file.path(tmp, "accuracy_governance.rds"))
invisible(capture.output(run_notify_pipeline_ops("NFL")))
Sys.unsetenv("DISCORD_OPS_WEBHOOK_URL")
line <- format_classification_line(gov_env$compute_genuine_classification(log_df[log_df$game_type == "REG", ]))
all_line <- format_classification_line(gov_env$compute_genuine_classification(log_df))
stopifnot(!identical(line, all_line))
text <- posted$embeds[[1]]$description
ok("RSA-04 the fallback line is the regular-season one", grepl(line, text, fixed = TRUE), text)

notify <- function(gov_in) {
  gov_file <- file.path(tmp, "accuracy_governance.rds")
  if (is.null(gov_in)) unlink(gov_file) else saveRDS(gov_in, gov_file)
  posted <<- NULL
  Sys.setenv(DISCORD_OPS_WEBHOOK_URL = "http://localhost/test")
  on.exit(Sys.unsetenv("DISCORD_OPS_WEBHOOK_URL"))
  tryCatch({ capture.output(run_notify_pipeline_ops("NFL")); "" }, error = conditionMessage)
}
alert_text <- function() paste(vapply(posted$embeds, function(e) e$description, character(1)), collapse = "\n")
class_label <- sub(":.*", "", line)

cat("--- ops alert with a game_id the schedule cannot place ---\n")
saveRDS(rbind(log_df, stray), CACHE_PREDICTION_ACCURACY_LOG)
for (case in list(list(id = "RSA-07", gov = gov, what = "with governance figures"),
                  list(id = "RSA-08", gov = NULL, what = "with no governance file"))) {
  err <- notify(case$gov)
  text <- if (is.null(posted)) "" else alert_text()
  ok(sprintf("%s the alert is still sent %s, names the game_id and has no classification line", case$id, case$what),
     err == "" && grepl(stray$game_id, text, fixed = TRUE) &&
       grepl("Classification line left out", text, fixed = TRUE) &&
       !grepl(class_label, sub("Classification line left out", "", text), fixed = TRUE) &&
       !grepl("Zero detected", text, fixed = TRUE),
     sprintf("error='%s', alert sent=%s", err, !is.null(posted)))
}

cat("--- governance with a game_id the schedule cannot place ---\n")
saveRDS("previous run", file.path(tmp, "accuracy_governance.rds"))
err <- tryCatch({ capture.output(gov_env$run_nfl_accuracy_governance()); "" }, error = conditionMessage)
ok("RSA-09 governance stops, naming it, and leaves the previous file in place",
   grepl(stray$game_id, err, fixed = TRUE) &&
     identical(readRDS(file.path(tmp, "accuracy_governance.rds")), "previous run"), err)
saveRDS(log_df, CACHE_PREDICTION_ACCURACY_LOG)

cat("--- no schedule cache: the game id decides ---\n")
source("R/regular_season.R")
kept <- regular_season_rows(log_df, data.frame())
ok("RSA-10 an empty, column-less schedule keeps the regular-season ids and drops the postseason ids",
   setequal(kept$game_id, reg_games$game_id), sprintf("kept %d of %d", nrow(kept), nrow(log_df)))
unparsed <- stray
unparsed$game_id <- "not_a_game_id"
err <- tryCatch({ regular_season_rows(rbind(log_df, unparsed), data.frame()); "" }, error = conditionMessage)
ok("RSA-11 with an empty schedule an id that names no season still stops",
   grepl(unparsed$game_id, err, fixed = TRUE), err)
CACHE_SCHEDULES <- file.path(tmp, "none.rds")
list2env(list(CACHE_SCHEDULES = CACHE_SCHEDULES), gov_env)
invisible(capture.output(gov_none <- gov_env$run_nfl_accuracy_governance()))
ok("RSA-12 governance without a schedule cache counts the regular-season games only",
   identical(as.integer(gov_none$classification$games), n_reg),
   sprintf("games=%s, expected %d", gov_none$classification$games, n_reg))
gov_none$classification <- NULL
err <- notify(gov_none)
ok("RSA-13 the ops alert without a schedule cache has the regular-season line",
   err == "" && grepl(line, alert_text(), fixed = TRUE), err)
list2env(keep, globalenv())
CACHE_DIR <- tmp

cat("--- secondary model record ---\n")
suppressPackageStartupMessages(source("xgboost_shap_engine.R"))
list2env(keep, globalenv())
CACHE_XGBOOST_MODEL <- file.path(tmp, "model.rds")
CACHE_XGBOOST_SHAP <- file.path(tmp, "shap.rds")
CACHE_EPA_METRICS <- file.path(tmp, "none.rds")
CACHE_FATIGUE_METRICS <- file.path(tmp, "none.rds")
set.seed(42)
x <- matrix(rnorm(60L * length(XGB_SHAP_FEATURE_NAMES)), nrow = 60L,
            dimnames = list(NULL, XGB_SHAP_FEATURE_NAMES))
saveRDS(train_deterministic_xgboost(x, rbinom(60L, 1, 0.5), seed = 42L), CACHE_XGBOOST_MODEL)
invisible(capture.output(run_xgboost_shap_engine(target_season = CURRENT_SEASON,
                                                 pred_log_path = CACHE_PREDICTION_ACCURACY_LOG,
                                                 schedules_path = CACHE_SCHEDULES)))
shap <- readRDS(CACHE_XGBOOST_SHAP)
ok("RSA-05 the record counts the regular-season games only",
   identical(shap$out_of_sample_record$n_games, n_reg),
   sprintf("n_games=%d, expected %d", shap$out_of_sample_record$n_games, n_reg))
ok("RSA-06 postseason games still get their per-game explanation",
   all(post_games$game_id %in% names(shap$games)))

unlink(tmp, recursive = TRUE)
cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0) quit(status = 1)
