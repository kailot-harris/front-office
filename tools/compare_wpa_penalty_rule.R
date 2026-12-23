# ==============================================================================
# tools/compare_wpa_penalty_rule.R - comparison harness, step 2 of 2
# (NFL_analytics#464). Read-only: writes nothing but its report.
#
#   Rscript tools/compare_wpa_penalty_rule.R <augmentedFlowDir> [report.json]
#
# <augmentedFlowDir> comes from web/scripts/nfl-wpa-penalty-augment.mjs (the
# archives with the structured penalty fields of NFL_analytics#463 added). Every
# final game is credited twice with R/wpa.R: "old" = the sentence rule (fields
# removed, so the fall-back runs), "new" = the structured rule. Player credit
# (per player, per part, value and neutral) is diffed per game, and every play
# whose class differs is listed by game id and play order with the field values
# behind it. Never prints a play's sentence.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))
args <- commandArgs(trailingOnly = TRUE)
if (!length(args)) stop("usage: Rscript tools/compare_wpa_penalty_rule.R <augmentedFlowDir> [report.json]")
flow_dir <- args[1]
out_path <- if (length(args) >= 2) args[2] else NA_character_
flow_dir <- normalizePath(flow_dir, winslash = "/", mustWork = TRUE)
if (!is.na(out_path)) out_path <- file.path(normalizePath(dirname(out_path), winslash = "/", mustWork = TRUE), basename(out_path))
local({
  root <- Sys.getenv("NFL_PROJECT_DIR", "")
  if (!nzchar(root)) {
    f <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])
    root <- if (!is.na(f)) dirname(dirname(normalizePath(f, winslash = "/"))) else getwd()
  }
  if (!file.exists(file.path(root, "config.R"))) stop("compare_wpa_penalty_rule: no config.R under ", root)
  setwd(root)
})
source("config.R")
source("build_wpa_dataset.R")

team_map <- as.list(NFL_ESPN_TEAM_CROSSWALK$nflverse_abbr)
names(team_map) <- NFL_ESPN_TEAM_CROSSWALK$espn_abbr

old_rule <- function(g) { for (i in seq_along(g$plays)) g$plays[[i]]["fields"] <- list(NULL); g }

files <- sort(list.files(flow_dir, pattern = "^[0-9]+\\.json$", full.names = TRUE))
games_new <- Filter(Negate(is.null), lapply(files, wpa_read_game, team_map = team_map))
games_old <- lapply(games_new, old_rule)
rep <- list(files = length(files), games = length(games_new), plays = 0L, flaggedPlays = 0L,
            flaggedWithFields = 0L, flaggedFallBack = 0L, playsClassDiffer = 0L,
            gamesWithCreditDiff = 0L, playerRowsDiffer = 0L, seasonRowsDiffer = 0L,
            biggestSwingDiffer = 0L, maxAbsTotalDiff = 0, textDecidesPassOutcome = 0L, plays_list = list(), fallback_list = list())
b_new <- wpa_build(games_new, generated_at = "harness")
b_old <- wpa_build(games_old, generated_at = "harness")
for (k in seq_along(games_new)) {
  g <- games_new[[k]]
  cls_new <- vapply(g$plays, function(p) wpa_play_class(p$type, p$text, p$penalty, p$fields), character(1))
  cls_old <- vapply(g$plays, function(p) wpa_play_class(p$type, p$text, p$penalty, NULL), character(1))
  rep$plays <- rep$plays + length(g$plays)
  for (p in g$plays) if (isTRUE(p$penalty)) {
    rep$flaggedPlays <- rep$flaggedPlays + 1L
    if (is.null(p$fields)) {
      rep$flaggedFallBack <- rep$flaggedFallBack + 1L
      rep$fallback_list[[length(rep$fallback_list) + 1L]] <- list(game_id = g$game_id, order = p$order, type = p$type,
        class = wpa_play_class(p$type, p$text, p$penalty, NULL))
    } else rep$flaggedWithFields <- rep$flaggedWithFields + 1L
  }
  for (i in which(cls_new != cls_old)) {
    p <- g$plays[[i]]
    rep$plays_list[[length(rep$plays_list) + 1L]] <- list(
      game_id = g$game_id, order = p$order, type = p$type, old_class = cls_old[i], new_class = cls_new[i],
      noPlay = isTRUE(p$fields$noPlay), penaltyOmitted = isTRUE(p$fields$penaltyOmitted),
      entries = lapply(p$fields$penalties %||% list(), function(e) list(
        enforcement = e$enforcement %||% NA, declined = e$declined %||% NA, offsetting = e$offsetting %||% NA,
        yards = e$yards %||% NA, foul = e$foul %||% NA)))
  }
  rep$playsClassDiffer <- rep$playsClassDiffer + sum(cls_new != cls_old)
  for (p in g$plays) {
    if (length(p$ids) && "passer" %in% p$roles && !grepl("Interception|Sack", p$type) && grepl("INTERCEPTED|sacked", p$text))
      rep$textDecidesPassOutcome <- rep$textDecidesPassOutcome + 1L
  }
  pn <- b_new$games[[g$game_id]]; po <- b_old$games[[g$game_id]]
  if (is.null(pn) || is.null(po)) next
  tot <- function(pl) setNames(vapply(pl$players, function(r) r$wpa_total, numeric(1)), vapply(pl$players, `[[`, character(1), "player_id"))
  tn <- tot(pn); to <- tot(po); ids <- union(names(tn), names(to))
  a <- tn[ids]; b <- to[ids]; a[is.na(a)] <- 0; b[is.na(b)] <- 0
  # Whole player rows (every published field), not only the total.
  rows_n <- vapply(pn$players, function(r) as.character(jsonlite::toJSON(r, auto_unbox = TRUE, null = "null")), character(1))
  rows_o <- vapply(po$players, function(r) as.character(jsonlite::toJSON(r, auto_unbox = TRUE, null = "null")), character(1))
  nd <- length(union(setdiff(rows_n, rows_o), setdiff(rows_o, rows_n)))
  if (nd || !identical(pn$teams, po$teams)) rep$gamesWithCreditDiff <- rep$gamesWithCreditDiff + 1L
  rep$playerRowsDiffer <- rep$playerRowsDiffer + nd
  if (!identical(pn$biggest_swing, po$biggest_swing)) rep$biggestSwingDiffer <- rep$biggestSwingDiffer + 1L
  rep$maxAbsTotalDiff <- max(rep$maxAbsTotalDiff, if (length(ids)) max(abs(a - b)) else 0)
}
sj <- function(x) vapply(x$season$players, function(r) as.character(jsonlite::toJSON(r, auto_unbox = TRUE, null = "null")), character(1))
rep$seasonRowsDiffer <- length(setdiff(sj(b_new), sj(b_old)))
txt <- jsonlite::toJSON(rep, auto_unbox = TRUE, pretty = TRUE, na = "null", digits = 8)
if (!is.na(out_path)) writeLines(txt, out_path)
cat(jsonlite::toJSON(rep[setdiff(names(rep), c("plays_list", "fallback_list"))], auto_unbox = TRUE, digits = 8), "\n")
