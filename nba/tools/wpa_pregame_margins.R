# ==============================================================================
# tools/wpa_pregame_margins.R - 2025-26 pregame margins from earlier games only, and
# the checks on them, for the win probability added change-board study
# (NBA_analytics#676). Rules: docs/research/wpa_change_board_rules.json, "margins".
# Reads local files only; fetches nothing; writes only to WPM_OUT_DIR.
#   WPM_DATA_DIR  folder with the files listed in the rules (sizes and md5 checked)
#   WPM_OUT_DIR   output folder (not under web/public/data)
#   WPM_PHASE     data  = data counts only, no margin built or scored
#                 score = margins, look-ahead test, calibration, comparison
# Usage: WPM_PHASE=score WPM_DATA_DIR=... WPM_OUT_DIR=... Rscript tools/wpa_pregame_margins.R
# The caller holds the shared compute lock.
# ==============================================================================
suppressWarnings(suppressMessages(library(jsonlite)))
source("pbp_cache_utils.R"); source("R/live_possession.R"); source("R/fourth_quarter.R")
source("R/q13_forecast.R"); source("R/prior_season.R"); source("R/wpa_pregame_margins.R")

RULES <- fromJSON("docs/research/wpa_change_board_rules.json", simplifyVector = TRUE)
MR <- RULES$margins
PHASE <- Sys.getenv("WPM_PHASE"); DATA <- Sys.getenv("WPM_DATA_DIR"); OUT <- Sys.getenv("WPM_OUT_DIR")
if (!PHASE %in% c("data", "score")) stop("Set WPM_PHASE to data or score")
if (!dir.exists(DATA) || !nzchar(OUT) || grepl("public/data", gsub("\\\\", "/", OUT), fixed = TRUE)) stop("Set WPM_DATA_DIR and WPM_OUT_DIR")
if (length(system2("git", c("status", "--porcelain", "--untracked-files=no"), stdout = TRUE))) stop("tracked files have uncommitted changes")
tracked <- system2("git", c("ls-files", "docs/research/wpa_change_board_rules.json", "tools/wpa_pregame_margins.R", "R/wpa_pregame_margins.R"), stdout = TRUE)
if (length(tracked) != 3L) stop("the rules or the code are not committed")
COMMIT <- system2("git", c("rev-parse", "HEAD"), stdout = TRUE)
FF <- MR$data_files
for (i in seq_len(nrow(FF))) {
  f <- file.path(DATA, FF$file[i])
  if (!file.exists(f) || file.size(f) != FF$bytes[i] || unname(tools::md5sum(f)) != FF$md5[i]) stop("missing or changed file: ", FF$file[i])
}
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
SEASON <- as.integer(MR$season)
frozen <- fromJSON(MR$constants_file)$constants$b
CONST <- c(rho = frozen$rho, m = frozen$m, intercept = frozen$intercept, slope = frozen$slope)
SIGMA <- MR$sigma; HOME_PTS <- MR$production_home_points

# ---- data -----------------------------------------------------------------------------
load_season <- function(file, season) {
  x <- qf_team_games(readRDS(file.path(DATA, file)), tag = paste0("WPM", season))
  list(rows = wpm_team_rows(x$tg, season), counts = x$counts, tg = x$tg)
}
P0 <- load_season(MR$pbp_prior, SEASON - 1L); P1 <- load_season(MR$pbp_season, SEASON)
tr <- rbind(P0$rows, P1$rows)
box <- as.data.frame(readRDS(file.path(DATA, MR$box_season)))
box <- box[box$season == SEASON & box$season_type == 2L, ]
box$game_id <- as.character(box$game_id)
short <- unique(box[c("team_short_display_name", "team_abbreviation")])
league <- unique(P1$rows$team)
short <- short[short$team_abbreviation %in% league, ]
stopifnot(length(league) == 30L, nrow(short) == 30L)
log <- as.data.frame(readRDS(file.path(DATA, MR$hindsight_log)))
log <- log[log$season == SEASON & log$log_source == MR$hindsight_source, ]
log$game_id <- as.character(log$game_id)
pbp <- as.data.frame(readRDS(file.path(DATA, MR$pbp_season)))
g <- pbp[!duplicated(pbp$game_id), c("game_id", "game_date", "season_type", "home_team_abbrev", "away_team_abbrev")]; rm(pbp)
g$game_id <- as.character(g$game_id)
sched <- g[g$season_type == 2L & g$home_team_abbrev %in% league & g$away_team_abbrev %in% league, ]
sched <- data.frame(game_id = sched$game_id, date = as.Date(sched$game_date), home = sched$home_team_abbrev, away = sched$away_team_abbrev, stringsAsFactors = FALSE)
# scheduled games the play-by-play file does not hold, from the prediction log's schedule columns
ms <- log[!log$game_id %in% g$game_id, ]
ab <- function(x) short$team_abbreviation[match(x, short$team_short_display_name)]
if (nrow(ms)) sched <- rbind(sched, data.frame(game_id = ms$game_id, date = as.Date(ms$game_date), home = ab(ms$home_team), away = ab(ms$away_team), stringsAsFactors = FALSE))
sched <- sched[!sched$game_id %in% MR$excluded_games$game_id, ]
sched <- sched[order(sched$date, sched$game_id), ]; rownames(sched) <- NULL
if (anyNA(sched)) stop("a scheduled game lacks a team or a date")
bx <- unique(box[c("game_id", "team_abbreviation", "team_score")])
if (anyDuplicated(bx[c("game_id", "team_abbreviation")])) stop("two scores for one team-game")
sc <- function(id, tm) as.numeric(bx$team_score[match(paste(id, tm), paste(bx$game_id, bx$team_abbreviation))])
sched$result <- sc(sched$game_id, sched$home) - sc(sched$game_id, sched$away)
hp <- P1$tg[P1$tg$home, ]
pr <- (hp$final_for - hp$final_against)[match(sched$game_id, hp$game_id)]
quality <- list(games_scheduled = nrow(sched), dates = length(unique(sched$date)), first = as.character(min(sched$date)), last = as.character(max(sched$date)),
  games_per_team = as.list(range(table(c(sched$home, sched$away)))),
  without_play_by_play = setdiff(sched$game_id, g$game_id), dropped_by_game_checks = setdiff(intersect(sched$game_id, g$game_id), P1$rows$game_id),
  without_box_result = sched$game_id[is.na(sched$result)], tied_results = sum(sched$result == 0, na.rm = TRUE),
  results_box_vs_play_by_play = list(compared = sum(!is.na(pr) & !is.na(sched$result)), differ = sum(pr != sched$result, na.rm = TRUE)),
  hindsight_margins_found = sum(sched$game_id %in% log$game_id), hindsight_dates_differ = sum(as.Date(log$game_date)[match(sched$game_id, log$game_id)] != sched$date, na.rm = TRUE),
  hindsight_home_team_differs = sum(ab(log$home_team)[match(sched$game_id, log$game_id)] != sched$home, na.rm = TRUE),
  counts_prior = P0$counts, counts_season = P1$counts)
stamp <- list(issue = RULES$issue, skill = RULES$skill, source_commit = COMMIT, generated_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), phase = PHASE)
save_json <- function(x, f) write_json(x, file.path(OUT, f), auto_unbox = TRUE, digits = NA, pretty = TRUE, na = "null", dataframe = "rows")
save_json(c(stamp, quality), "margins_data_quality.json")
if (PHASE == "data") { cat(toJSON(quality, auto_unbox = TRUE, pretty = TRUE), "\n"); quit(status = 0) }

# ---- margins --------------------------------------------------------------------------
build <- function(x) wpm_margins(x, sched[c("game_id", "date", "home", "away")], SEASON, CONST, SIGMA, HOME_PTS, as.integer(MR$min_prior_games))
M <- build(tr)
M$result <- sched$result
M$hindsight <- log$predicted_margin[match(M$game_id, log$game_id)]
write.csv(M, file.path(OUT, "margins_2025_26.csv"), row.names = FALSE)
write.csv(tr, file.path(OUT, "team_game_rows.csv"), row.names = FALSE)

# 1. look-ahead: every date; a planted leak; the season cut off at one date before any processing
cuts <- sort(unique(sched$date))
LA <- wpm_lookahead(tr, SEASON, cuts, build, RULES$seed)
write.csv(LA, file.path(OUT, "margins_lookahead.csv"), row.names = FALSE)
leak <- function(x) { x$date[x$season == SEASON] <- x$date[x$season == SEASON] - 1; build(x) }
LP <- wpm_lookahead(tr, SEASON, cuts, leak, RULES$seed)
cutoff <- as.Date(MR$lookahead$file_cut_date)
raw <- readRDS(file.path(DATA, MR$pbp_season)); raw <- raw[as.Date(raw$game_date) < cutoff, ]
T1 <- build(rbind(P0$rows, wpm_team_rows(qf_team_games(raw, tag = "WPMcut")$tg, SEASON))); rm(raw)
i <- M$date <= cutoff
look <- list(dates = nrow(LA), margins_checked = sum(LA$games_to_cut), moved_to_cut = sum(LA$moved_to_cut),
  dates_with_a_later_move = sum(LA$moved_later > 0), dates_with_later_games = sum(LA$games_later > 0),
  planted_leak = list(dates_caught = sum(LP$moved_to_cut > 0), margins_moved = sum(LP$moved_to_cut)),
  file_cut = list(date = as.character(cutoff), games_to_date = sum(i), moved = sum(T1$margin[i] != M$margin[i]), later_moved = sum(T1$margin[!i] != M$margin[!i])))

# 2. calibration, 3. comparison
s <- !is.na(M$result); X <- M[s, ]; wk <- format(X$date, "%G-%V"); NB <- as.integer(MR$calibration$resamples)
cal <- function(x, keep = rep(TRUE, nrow(X))) wpm_calibration(x[keep], X$result[keep], X$home[keep], X$away[keep], wk[keep], NB, RULES$seed)
early <- pmin(X$n_home, X$n_away) < as.integer(MR$early_games)
flat <- rep(SIGMA * qnorm(plogis(CONST[["intercept"]])), nrow(X))
miss <- function(x, k = TRUE) list(games = sum(rep(TRUE, nrow(X)) & k), mean_abs_miss = mean(abs(X$result - x)[k]), sd_miss = sd((X$result - x)[k]))
res <- c(stamp, list(constants = as.list(CONST), sigma = SIGMA, home_term_equal_teams = flat[1], quality = quality, lookahead = look,
  calibration = cal(X$margin), calibration_fixed_home = cal(X$margin_fixed_home),
  calibration_hindsight = cal(X$hindsight),
  first_20_games = cal(X$margin, early)$rows[6, ], after_20_games = cal(X$margin, !early)$rows[6, ],
  miss = list(margin = miss(X$margin), hindsight = miss(X$hindsight), home_only = miss(flat),
              margin_early = miss(X$margin, early), hindsight_early = miss(X$hindsight, early), home_only_early = miss(flat, early)),
  compare_hindsight = wpm_compare(M$margin, M$hindsight, M$date),
  compare_fixed_home = wpm_compare(M$margin, M$margin_fixed_home, M$date),
  start_probability_gap = list(mean_abs = mean(abs(pnorm(M$hindsight / SIGMA) - M$p_home)), largest = max(abs(pnorm(M$hindsight / SIGMA) - M$p_home)))))
save_json(res, "margins_results.json")
cat("done", COMMIT, nrow(M), "margins\n")
