# ==============================================================================
# tools/compare_wpa_pass_outcome_rule.R - comparison harness (NFL_analytics#474).
# Read-only: writes nothing but its report.
#
#   Rscript tools/compare_wpa_pass_outcome_rule.R [flowDir] [report.json]
#
# flowDir defaults to web/public/data/flow (the archives as committed; the
# participant roles the new rule reads are already in them). Every final game is
# credited twice with R/wpa.R: "new" = wpa_pass_outcome (type and roles, the
# sentence only as a provider-text fall-back), "old" = the rule before #474 (type
# or the sentence's interception/sack words). Every pass play whose offence
# outcome differs is listed by game id and play order with the field values
# behind it, and the published per-game player rows and season rows are diffed.
# Never prints a play's sentence (only whether the old rule's words matched).
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))
args <- commandArgs(trailingOnly = TRUE)
local({
  root <- Sys.getenv("NFL_PROJECT_DIR", "")
  if (!nzchar(root)) {
    f <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])
    root <- if (!is.na(f)) dirname(dirname(normalizePath(f, winslash = "/"))) else getwd()
  }
  if (!file.exists(file.path(root, "config.R"))) stop("compare_wpa_pass_outcome_rule: no config.R under ", root)
  assign(".root", root, envir = globalenv())
})
flow_dir <- normalizePath(if (length(args) >= 1) args[1] else file.path(.root, "web/public/data/flow"), winslash = "/", mustWork = TRUE)
out_path <- if (length(args) >= 2) args[2] else NA_character_
if (!is.na(out_path)) out_path <- file.path(normalizePath(dirname(out_path), winslash = "/", mustWork = TRUE), basename(out_path))
setwd(.root)
source("config.R")
source("build_wpa_dataset.R")

team_map <- as.list(NFL_ESPN_TEAM_CROSSWALK$nflverse_abbr)
names(team_map) <- NFL_ESPN_TEAM_CROSSWALK$espn_abbr

new_rule <- wpa_pass_outcome
old_rule <- function(p, ball, player_side)
  if (grepl("Interception|Sack", p$type) || wpa_pass_outcome_from_text(p$text)) "passer" else "split"

files <- sort(list.files(flow_dir, pattern = "^[0-9]+\\.json$", full.names = TRUE))
games <- Filter(Negate(is.null), lapply(files, wpa_read_game, team_map = team_map))
rep <- list(files = length(files), games = length(games), passPlays = 0L, agree = 0L, differ = 0L,
            textDecidesPassOutcome = 0L, fallBackUsed = 0L, siteTextGames = 0L,
            gamesWithCreditDiff = 0L, playerRowsDiffer = 0L, seasonRowsDiffer = 0L,
            biggestSwingDiffer = 0L, maxAbsTotalDiff = 0, maxAbsSeasonTotalDiff = 0, plays_list = list())
for (g in games) {
  if (isTRUE(g$site_text)) rep$siteTextGames <- rep$siteTextGames + 1L
  for (p in g$plays) {
    ball <- p$side
    if (is.na(ball) || wpa_play_class(p$type, p$text, p$penalty, p$fields, p$site_text) != "scrimmage") next
    if (!length(wpa_named(p, ball, "passer", g$player_side))) next
    rep$passPlays <- rep$passPlays + 1L
    o <- old_rule(p, ball, g$player_side); n <- new_rule(p, ball, g$player_side)
    words <- wpa_pass_outcome_from_text(p$text)
    if (!grepl("Interception|Sack", p$type) && words) rep$textDecidesPassOutcome <- rep$textDecidesPassOutcome + 1L
    if (isTRUE(attr(n, "fallback"))) rep$fallBackUsed <- rep$fallBackUsed + 1L  # from the function itself
    o <- as.character(o); n <- as.character(n)
    if (identical(o, n)) { rep$agree <- rep$agree + 1L; next }
    rep$differ <- rep$differ + 1L
    side_of <- function(id) { s <- g$player_side[id]; if (is.na(s)) "unknown" else if (s == ball) "offence" else "defence" }
    rep$plays_list[[length(rep$plays_list) + 1L]] <- list(
      game_id = g$game_id, order = p$order, type = p$type, old = o, new = n,
      oldWordsMatched = words, sackedBy = sum(p$roles == "sackedBy", na.rm = TRUE),
      roles = paste(sprintf("%s:%s", p$roles, vapply(p$ids, side_of, character(1))), collapse = ","))
  }
}
b_new <- wpa_build(games, generated_at = "harness")
wpa_pass_outcome <- old_rule
b_old <- wpa_build(games, generated_at = "harness")
wpa_pass_outcome <- new_rule
rowj <- function(r) as.character(jsonlite::toJSON(r, auto_unbox = TRUE, null = "null", digits = NA))
tot <- function(pl) setNames(vapply(pl, function(r) r$wpa_total, numeric(1)), vapply(pl, `[[`, character(1), "player_id"))
for (g in games) {
  pn <- b_new$games[[g$game_id]]; po <- b_old$games[[g$game_id]]
  if (is.null(pn) || is.null(po)) next
  tn <- tot(pn$players); to <- tot(po$players); ids <- union(names(tn), names(to))
  a <- tn[ids]; b <- to[ids]; a[is.na(a)] <- 0; b[is.na(b)] <- 0
  rn <- vapply(pn$players, rowj, character(1)); ro <- vapply(po$players, rowj, character(1))
  nd <- length(union(setdiff(rn, ro), setdiff(ro, rn)))
  if (nd || !identical(pn$teams, po$teams)) rep$gamesWithCreditDiff <- rep$gamesWithCreditDiff + 1L
  rep$playerRowsDiffer <- rep$playerRowsDiffer + nd
  if (!identical(pn$biggest_swing, po$biggest_swing)) rep$biggestSwingDiffer <- rep$biggestSwingDiffer + 1L
  rep$maxAbsTotalDiff <- max(rep$maxAbsTotalDiff, if (length(ids)) max(abs(a - b)) else 0)
}
sn <- vapply(b_new$season$players, rowj, character(1)); so <- vapply(b_old$season$players, rowj, character(1))
rep$seasonRowsDiffer <- length(union(setdiff(sn, so), setdiff(so, sn)))
stn <- tot(b_new$season$players); sto <- tot(b_old$season$players); sid <- union(names(stn), names(sto))
a <- stn[sid]; b <- sto[sid]; a[is.na(a)] <- 0; b[is.na(b)] <- 0
rep$maxAbsSeasonTotalDiff <- if (length(sid)) max(abs(a - b)) else 0
txt <- jsonlite::toJSON(rep, auto_unbox = TRUE, pretty = TRUE, na = "null", digits = 8)
if (!is.na(out_path)) writeLines(txt, out_path)
cat(jsonlite::toJSON(rep[setdiff(names(rep), "plays_list")], auto_unbox = TRUE, digits = 8), "\n")
for (d in rep$plays_list) cat(jsonlite::toJSON(d, auto_unbox = TRUE), "\n")
