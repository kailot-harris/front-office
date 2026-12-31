# Rebuild one past season's forecasts with today's forecast code (NBA_analytics#637, step 1). Research only.
# Usage, from the repo root: Rscript tools/season_rebuild_run.R --season 2019 --data <dir> --out <dir> --commit <sha> [--possessions <file>] [--timing-only] [--only YYYY-MM-DD,...] [--until "YYYY-MM-DD HH:MM"]
# Every game day (daily schedule) and every week start (weekly schedule). Never compares a forecast with a result.
# --timing-only: inputs may break the "known beforehand" rule, so forecasts are deleted and only time and size are kept.
suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })
source("tools/matching_check_lib.R"); source("tools/season_rebuild_lib.R")
a <- commandArgs(TRUE); opt <- function(k, d = NULL) { i <- match(paste0("--", k), a); if (is.na(i)) d else a[i + 1] }
SE <- as.integer(opt("season")); DATA <- normalizePath(opt("data"), winslash = "/"); OUT <- opt("out"); SHA <- opt("commit"); TIMING <- "--timing-only" %in% a
stopifnot(length(SE) == 1, !is.null(OUT), !is.null(SHA))
dir.create(OUT, recursive = TRUE, showWarnings = FALSE); OUT <- normalizePath(OUT, winslash = "/"); REPO <- normalizePath(getwd(), winslash = "/")
if (suppressWarnings(system2("git", c("-C", shQuote(OUT), "rev-parse", "--show-toplevel"), stdout = FALSE, stderr = FALSE)) == 0) stop("--out is inside a git work tree")
off <- "http://127.0.0.1:9"
Sys.setenv(http_proxy = off, https_proxy = off, HTTP_PROXY = off, HTTPS_PROXY = off, no_proxy = "", NO_PROXY = "",
           NBA_DATA_BACKUP_ROOT = file.path(OUT, "none"), RAPM_SEASON = SE - 1L, NBA_MATCHUPS_SEASON = SE)
t_all <- Sys.time(); secs <- function(t0) as.numeric(difftime(Sys.time(), t0, units = "secs"))

# ---- inputs, each checked against the committed list ----
L <- fromJSON("docs/research/season_rebuild_inputs.json"); used <- character()
D_ <- function(f) {
  k <- match(f, L$file); p <- file.path(DATA, f)
  if (is.na(k) || !file.exists(p) || unname(tools::md5sum(p)) != L$md5[k]) stop("input missing, changed or not listed: ", f)
  used <<- c(used, f); p
}
sched <- function(y) as.data.frame(arrow::read_parquet(D_(sprintf("schedule/nba_schedule_%d.parquet", y))))
boxes <- function(y) as.data.frame(readRDS(D_(sprintf("box/player_box_%d.rds", y))))
S0 <- sched(SE); S <- sr_season_games(sr_regular(S0), SE); opener <- min(as.Date(S$game_date))
past <- lapply(sr_profile_seasons(SE), sched)
SHOT <- c("game_id", "season", "period_number", "clock_display_value", "team_id", "athlete_id_1", "athlete_id_2", "type_id", "type_text", "scoring_play", "score_value",
          "coordinate_x", "coordinate_y", "coordinate_x_raw", "coordinate_y_raw", "athlete_name_1", "athlete_name_2", "team_name", "team_mascot", "team_abbrev")
shots <- function(y, s) {
  x <- as.data.frame(readRDS(D_(sprintf("pbp/pbp_%d.rds", y)))); x <- x[x$shooting_play %in% TRUE & as.character(x$game_id) %in% as.character(s$game_id), ]
  t <- unique(rbind(setNames(s[, c("home_id", "home_location", "home_name", "home_abbreviation")], c("i", "l", "m", "a")),
                    setNames(s[, c("away_id", "away_location", "away_name", "away_abbreviation")], c("i", "l", "m", "a"))))
  k <- match(x$team_id, t$i); if (anyNA(k)) cat("  shots with no team, dropped:", sum(is.na(k)), "\n")
  x$team_name <- t$l[k]; x$team_mascot <- t$m[k]; x$team_abbrev <- t$a[k]
  x$game_date <- as.Date(s$game_date)[match(as.character(x$game_id), as.character(s$game_id))]
  x <- x[!is.na(k), ]; stopifnot(!anyNA(x$game_date), length(unique(x$team_abbrev[x$team_id %in% 1:30])) == 30)
  x[, c(intersect(SHOT, names(x)), "game_date")]
}
have <- Filter(function(y) file.exists(file.path(DATA, sprintf("box/player_box_%d.rds", y))), (SE - 3):(SE - 1))
if (length(have) < 3) { if (!TIMING) stop("player box scores need all three earlier seasons"); cat("  earlier box seasons present:", have, "\n") }
box <- boxes(SE); box <- box[box$season_type %in% 2 & as.character(box$game_id) %in% as.character(S$game_id), ]
src <- list(schedule = S, box = box, prev = bind_rows(lapply(have, boxes)), shots = shots(SE, S), shots_prev = shots(SE - 1, past[[length(past)]]),
            cold_until = opener + 13, last_season = SE - 1, regular_minutes = 1200)  # live: 2026-10-20 opener, cold until 2026-11-02
games <- bind_rows(lapply(past, function(s) s[s$status_type_completed %in% TRUE & s$home_id %in% 1:30 & s$away_id %in% 1:30, c("game_date", "home_id", "away_id", "home_score", "away_score")]))
invisible({ sr_check_past(src$prev, opener, "earlier box scores"); sr_check_past(src$shots_prev, opener, "last season's shots"); sr_check_past(games, opener, "team-profile games") })
pf <- opt("possessions", sprintf("possessions/nba_possessions_%d.rds", SE - 1)); poss <- as.data.frame(readRDS(D_(pf)))
invisible(sr_check_possessions(poss, SE, TIMING))
live <- readRDS(D_("possessions/live_bundle_2026.rds"))
R <- sr_dates(S)
cat(sprintf("season %d: %d games, %d runs (%d game days, %d week starts)\n", SE, nrow(S), nrow(R), length(unique(S$game_date)), sum(R$weekly)))

# ---- one sandbox for the season ----
sb <- file.path(OUT, "_sandbox", paste0("season_", SE, if (TIMING) "_timing")); if (dir.exists(sb)) unlink(sb, recursive = TRUE); dir.create(sb, recursive = TRUE)
tar <- tempfile(fileext = ".tar"); stopifnot(system2("git", c("-C", shQuote(REPO), "archive", "-o", shQuote(tar), SHA)) == 0)
utils::untar(tar, exdir = sb); unlink(tar); unlink(file.path(sb, "cache"), recursive = TRUE); dir.create(file.path(sb, "cache"))
unlink(file.path(sb, c("team_similarity_matrix.csv", "team_embeddings.csv")))
for (f in list.files(sb, "\\.R$", recursive = TRUE, full.names = TRUE)) {
  x <- readLines(f, warn = FALSE); y <- mc_rewrite_paths(x, sb); r <- sub(paste0(sb, "/"), "", f, fixed = TRUE)
  if (r %in% c("config.R", "roster_bottom_up_engine.R")) y <- sr_shift_code(y, r, SE)
  if (r == "R/season_schedule.R") y <- sr_short_schedule(y, SE)
  if (!identical(x, y)) writeLines(y, f)
}
C <- function(f) file.path(sb, "cache", f)
call <- function(cmd, args, name) {
  old <- setwd(sb); on.exit(setwd(old)); f <- file.path(sb, paste0("log_", name, ".txt")); t0 <- Sys.time()
  rc <- system2(cmd, args, stdout = f, stderr = f); x <- readLines(f, warn = FALSE)
  if (rc != 0) { cat(tail(x, 15), sep = "\n"); stop(name, " failed") }
  if (any(grepl("SYNTHETIC|Fetching|SVD", x))) stop("simulated or fetched input in ", name, ": ", grep("SYNTHETIC|Fetching|SVD", x, value = TRUE)[1])
  secs(t0)
}
write.csv(data.frame(home_team = games$home_id, away_team = games$away_id, home_win = ifelse(as.integer(games$home_score) > as.integer(games$away_score), "True", "False")),
          C("games_for_embeddings.csv"), row.names = FALSE, quote = FALSE)
writeLines(c("import runpy, torch", "torch.manual_seed(637)", "runpy.run_path('team_embeddings.py', run_name='__main__')"), file.path(sb, "seeded_embeddings.py"))
te <- call("python", "seeded_embeddings.py", "embeddings"); stopifnot(file.exists(file.path(sb, "team_similarity_matrix.csv")))
cat(sprintf("team profiles from %d earlier games: %.0f s\n", nrow(games), te))
saveRDS(src$prev, C("player_box_scores_cache.rds"))
saveRDS(list(possessions = poss, team_map = live$team_map, full_names = live$full_names, surnames = live$surnames, season = unique(as.integer(poss$season)),
             season_label = sprintf("%d-%02d", unique(poss$season) - 1L, unique(poss$season) %% 100L), pulled_at = Sys.time()), C(sprintf("nba_possessions_%d.rds", SE - 1)))
setup <- secs(t_all); cat(sprintf("setup %.0f s\n", setup))
log0 <- sr_empty_log()

# ---- one run per date; finished dates are skipped, so a stopped run can go on ----
KEEP <- file.path(OUT, sprintf("season_%d%s", SE, if (TIMING) "_timing" else "")); dir.create(KEEP, showWarnings = FALSE)
STEPS <- c(shots = "shot_quality_engine.R", players = "rapm_engine.R", rosters = "roster_bottom_up_engine.R", simulator = "season_simulator.R")
for (i in seq_len(nrow(R))) {
  D <- R$date[i]; f <- file.path(KEEP, paste0(D, ".rds"))
  if (file.exists(f) || (!is.null(opt("only")) && !format(D) %in% strsplit(opt("only"), ",")[[1]])) next
  if (!is.null(opt("until")) && Sys.time() > as.POSIXct(opt("until")) - 60) { cat("stop time reached before", format(D), "\n"); break }
  t0 <- Sys.time()
  unlink(c(list.files(file.path(sb, "cache"), "ratings|standings|shot_quality|prediction_accuracy", full.names = TRUE), list.files(sb, "prediction_accuracy.*csv$", full.names = TRUE)))
  x <- sr_inputs(src, D); if (length(unique(x$roster$team_id)) != 30 || nrow(x$roster) < 300) stop("incomplete rosters on ", D)
  saveRDS(x$schedule, C(sprintf("matchups_schedule_%d.rds", SE))); saveRDS(x$box, C(sprintf("nba_player_box_%d.rds", SE)))
  saveRDS(x$shots[, names(x$shots) != "game_date"], C("shot_locations.rds")); saveRDS(x$roster, C("active_rosters_cache.rds")); saveRDS(log0, C("prediction_accuracy_log.rds"))
  tm <- vapply(names(STEPS), function(n) call("Rscript", STEPS[[n]], n), 0)
  tm <- c(prepare = secs(t0) - sum(tm), tm, projector = call("Rscript", c("tools/project_week_predictions.R", "--write", "--slate", R$week[i]), "projector"))
  z <- as.data.frame(readRDS(C("prediction_accuracy_log.rds"))); wk <- S[as.integer(floor(as.numeric(as.Date(S$game_date) - opener) / 7) + 1) == R$week[i], ]
  if (!setequal(as.character(z$game_id), as.character(wk$game_id)) || anyNA(z$predicted_home_win_prob)) stop("games missing from the rebuild on ", D)
  z <- z[as.Date(z$game_date) == D | R$weekly[i], ]; z$schedule <- NULL; z$as_of <- D; z$weekly_run <- R$weekly[i]
  e <- as.data.frame(readRDS(C("ensemble_team_ratings.rds")))
  o <- list(date = D, week = R$week[i], daily_games = sum(as.Date(z$game_date) == D), weekly_games = if (R$weekly[i]) nrow(z) else 0L, players = nrow(x$roster),
            missing_ratings = sum(is.na(e[, c("rating_bottom_up", "rating_rapm", "rating_shot_fatigue", "rating_embeddings")])), seconds = tm)
  tmp <- tempfile(); saveRDS(c(o, list(forecasts = z, ratings = e)), tmp); o$bytes <- file.size(tmp); unlink(tmp)
  saveRDS(if (TIMING) o else c(o, list(forecasts = z, ratings = e)), f)
  cat(sprintf("%s  week %2d  daily %2d  weekly %2d  missing ratings %d  %.0f s\n", D, o$week, o$daily_games, o$weekly_games, o$missing_ratings, sum(tm)))
}
size <- function(d) sum(file.size(list.files(d, recursive = TRUE, full.names = TRUE, all.files = TRUE)))
sbs <- size(sb); if (!"--keep" %in% a) unlink(sb, recursive = TRUE)
o <- lapply(list.files(KEEP, "^\\d{4}-.*rds$", full.names = TRUE), readRDS); g <- function(k) vapply(o, function(z) as.numeric(z[[k]]), 0)
sec <- do.call(rbind, lapply(o, `[[`, "seconds"))
s <- list(season = SE, commit = SHA, timing_only = TIMING, possessions = pf, box_seasons = have, embedding_games = nrow(games), runs = length(o), runs_planned = nrow(R), daily_games = sum(g("daily_games")),
          weekly_games = sum(g("weekly_games")), games = nrow(S), first_days = as.list(setNames(c(sum(as.Date(S$game_date) < opener + 11), length(unique(S$game_date[as.Date(S$game_date) < opener + 11]))), c("games", "days"))),
          runs_with_missing_ratings = sum(g("missing_ratings") > 0), setup_seconds = setup, run_seconds = sum(sec), seconds_per_run = as.list(colMeans(sec)), slowest_run = max(rowSums(sec)),
          output_bytes = sum(g("bytes")), sandbox_bytes = sbs, input_bytes = sum(file.size(file.path(DATA, unique(used)))))
write_json(s, file.path(KEEP, "summary.json"), auto_unbox = TRUE, pretty = TRUE, digits = 4); cat(toJSON(s, auto_unbox = TRUE, pretty = TRUE, digits = 4), "\n")
