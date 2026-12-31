# Matching check (NBA_analytics#637, step 2): rebuild each logged batch with the code live on its date.
# Usage, from the repo root: Rscript tools/matching_check_run.R --out <dir outside git> [--rosters games|best] [--only YYYY-MM-DD,...]
# Reads the main cache read-only. No network, no results. Rules: docs/research/matching_check_rules.md
suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })
source("tools/matching_check_lib.R")
a <- commandArgs(TRUE); opt <- function(k, d = NULL) { i <- match(paste0("--", k), a); if (is.na(i)) d else a[i + 1] }
OUT <- opt("out"); ROS <- opt("rosters", "games"); ONLY <- opt("only")
stopifnot(!is.null(OUT), ROS %in% c("games", "best"))
PRIMARY <- mc_folder("NBA_STUDY_PRIMARY")   # read-only: the checkout whose cache/ and data/ hold the listed inputs
BACKFILL <- mc_folder("NBA_STUDY_ROSTERS")  # read-only: the recorded roster files
REPO <- normalizePath(getwd(), winslash = "/")
R <- fromJSON("docs/research/matching_check_rules.json", simplifyDataFrame = TRUE)
dir.create(OUT, recursive = TRUE, showWarnings = FALSE); OUT <- normalizePath(OUT, winslash = "/")
if (suppressWarnings(system2("git", c("-C", shQuote(OUT), "rev-parse", "--show-toplevel"), stdout = FALSE, stderr = FALSE)) == 0) stop("--out is inside a git work tree")

md5 <- function() unname(tools::md5sum(file.path(PRIMARY, R$data_files$file)))
if (!identical(md5(), R$data_files$md5)) stop("a listed data file is missing or changed: ", paste(R$data_files$file[!(md5() %in% R$data_files$md5)], collapse = ", "))
P <- function(f) file.path(PRIMARY, "cache", f)
hash_main <- function() { f <- list.files(file.path(PRIMARY, "cache"), full.names = TRUE); f <- f[!dir.exists(f) & grepl("\\.(rds|csv|json)$", f)]; tools::md5sum(f) }
h0 <- hash_main()
Sys.setenv(http_proxy = "http://127.0.0.1:9", https_proxy = "http://127.0.0.1:9", HTTP_PROXY = "http://127.0.0.1:9",
           HTTPS_PROXY = "http://127.0.0.1:9", no_proxy = "", NO_PROXY = "", NBA_DATA_BACKUP_ROOT = file.path(OUT, "none"))

log <- as.data.frame(readRDS(P("prediction_accuracy_log.rds")))
log0 <- log[0, ]; log <- log[log$log_source == "LOGGED_PREGAME", setdiff(names(log), MC_OUTCOMES)]
log$batch <- format(as.POSIXct(log$prediction_timestamp), "%Y-%m-%d", tz = "America/New_York")
stopifnot(identical(as.integer(table(log$batch)[R$batches$date]), as.integer(R$batches$n)), nrow(log) == sum(R$batches$n))
box <- readRDS(P("nba_player_box_2027.rds")); prev <- as.data.frame(readRDS(P("player_box_scores_cache.rds")))
sched <- readRDS(P("matchups_schedule_2027.rds"))
sday <- as.Date(format(as.POSIXct(sched$start_date, tz = "UTC"), tz = "America/New_York"))
s26 <- readRDS(P("nba_shots_2026.rds")); s27 <- readRDS(P("nba_shots_2027.rds"))
hist <- read.csv(file.path(PRIMARY, "data/history/roster_history.csv"), colClasses = "character")

abbr <- unique(as.data.frame(box)[box$team_id %in% 1:30, c("team_abbreviation", "team_id", "team_name")])
best_roster <- function(key) {
  if (startsWith(key, "published ")) {  # each team's main players in the projections file published after that run
    j <- fromJSON(paste(system2("git", c("show", paste0(sub("published ", "", key), ":web/public/data/projections_season_players.json")), stdout = TRUE), collapse = ""), flatten = TRUE)
    if (!is.data.frame(j)) j <- j[[which(vapply(j, is.data.frame, TRUE))[1]]]
    espn <- c(UTA = "UTAH", GSW = "GS", NYK = "NY", SAS = "SA", NOP = "NO", WAS = "WSH")  # box scores use ESPN's short forms
    k <- match(ifelse(j$team %in% names(espn), espn[j$team], j$team), abbr$team_abbreviation); stopifnot(!anyNA(k))
    return(data.frame(team_name = abbr$team_name[k], team_id = as.integer(abbr$team_id[k]), player_id = as.integer(j$player_id),
                      player_name = j$player_name, position = j$position, jersey = NA_character_))
  }
  if (startsWith(key, "recorded ")) {
    h <- hist[hist$date == sub("recorded ", "", key), ]; h <- h[h$saved_at == max(h$saved_at), ]
    stopifnot(nrow(h) > 400)
    r <- data.frame(team_name = h$team_name, team_id = h$team_id, player_id = h$player_id, player_name = h$player_name, position = h$position, jersey = NA_character_)
  } else r <- as.data.frame(readRDS(file.path(BACKFILL, paste0(key, ".rds"))))
  r$team_id <- as.integer(r$team_id); r$player_id <- as.integer(r$player_id); r
}

run <- function(sb, script, args = character()) {
  old <- setwd(sb); on.exit(setwd(old))
  f <- file.path(sb, paste0("log_", gsub("[^a-z_]", "", basename(script)), ".txt"))
  t0 <- Sys.time(); rc <- system2("Rscript", c(shQuote(script), args), stdout = f, stderr = f)
  x <- readLines(f, warn = FALSE)
  cat(sprintf("    %-34s exit %d  %4.0f s\n", basename(script), rc, as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  if (rc != 0) { cat(tail(x, 15), sep = "\n"); stop(script, " failed") }
  x
}
fallback <- function(x, what) if (any(grepl("SYNTHETIC|Fetching", x))) stop("simulated or fetched input in ", what, ": ", grep("SYNTHETIC|Fetching", x, value = TRUE)[1])

for (i in seq_len(nrow(R$batches))) {
  b <- R$batches[i, ]; D <- as.Date(b$date)
  if (!is.null(ONLY) && !b$date %in% strsplit(ONLY, ",")[[1]]) next
  cat(sprintf("== %s  %s  %s  %s rosters\n", b$date, b$commit, b$mode, ROS))
  sb <- file.path(OUT, "_sandbox", paste0(ROS, "_", b$date)); if (dir.exists(sb)) unlink(sb, recursive = TRUE)
  dir.create(sb, recursive = TRUE)
  tar <- tempfile(fileext = ".tar")
  stopifnot(system2("git", c("-C", shQuote(REPO), "archive", "-o", shQuote(tar), b$commit)) == 0)
  utils::untar(tar, exdir = sb); unlink(tar)
  unlink(file.path(sb, "cache"), recursive = TRUE); dir.create(file.path(sb, "cache"))
  for (f in list.files(sb, "\\.R$", recursive = TRUE, full.names = TRUE)) {
    x <- readLines(f, warn = FALSE); y <- mc_rewrite_paths(x, sb); if (!identical(x, y)) writeLines(y, f)
  }
  C <- function(f) file.path(sb, "cache", f)
  file.copy(file.path(PRIMARY, "team_similarity_matrix.csv"), sb, overwrite = TRUE)
  for (f in c("player_box_scores_cache.rds", "nba_possessions_2026.rds", "nba_shots_2026.rds")) file.copy(P(f), C(f))
  s <- sched; late <- is.na(sday) | sday >= D
  s$status_type_completed[late] <- FALSE; for (k in c("home_score", "away_score", "home_winner", "away_winner")) s[[k]][late] <- NA
  bx <- box[as.Date(box$game_date) < D, ]
  saveRDS(s, C("matchups_schedule_2027.rds")); saveRDS(bx, C("nba_player_box_2027.rds")); saveRDS(log0, C("prediction_accuracy_log.rds"))
  if (!is.null(opt("shots"))) b$shots <- opt("shots")  # diagnosis only
  if (b$shots != "none") {
    cur <- s27[as.character(s27$game_id) %in% as.character(sched$id[!late]), ]
    saveRDS(if (b$shots == "both") bind_rows(as.data.frame(s26), as.data.frame(cur)) else as.data.frame(s26), C("shot_locations.rds"))
  }
  ro <- if (ROS == "games") mc_games_only_roster(as.data.frame(box), prev, D, as.Date(R$cold_until), R$last_season, R$regular_minutes) else best_roster(b$best)
  stopifnot(length(unique(ro$team_id)) == 30, nrow(ro) > 300)
  saveRDS(ro, C("active_rosters_cache.rds"))

  x <- run(sb, "shot_quality_engine.R"); if (b$shots != "none") fallback(x, "shots")
  L <- log[log$batch == b$date, ]
  if (b$mode == "slate") {
    fallback(run(sb, "roster_bottom_up_engine.R"), "bottom-up"); run(sb, "fatigue_travel_engine.R")
    writeLines(c('suppressPackageStartupMessages(library(dplyr)); source("config.R")',
      'for (e in parse("market_odds_engine.R")) if (is.call(e) && identical(e[[1]], as.name("<-")) && is.call(e[[3]]) && identical(e[[3]][[1]], as.name("function"))) eval(e)',
      'x <- readRDS("cache/slate_in.rds"); x$consensus_home_ml <- NA_real_; x$consensus_away_ml <- NA_real_',
      'saveRDS(as.data.frame(get_model_slate_probabilities(x)), "cache/slate_out.rds")'), file.path(sb, "price_slate.R"))
    saveRDS(L[, c("home_team", "away_team")], C("slate_in.rds")); fallback(run(sb, "price_slate.R"), "pricing")
    z <- readRDS(C("slate_out.rds")); stopifnot(identical(z$home_team, L$home_team))
    out <- data.frame(p = z$model_home_prob, gap = mc_implied_gap(z$model_home_prob))
  } else {
    fallback(run(sb, "rapm_engine.R"), "player ratings"); fallback(run(sb, "roster_bottom_up_engine.R"), "bottom-up")
    fallback(run(sb, "season_simulator.R"), "simulator")
    run(sb, "tools/project_week_predictions.R", c("--write", "--slate", b$week))
    z <- as.data.frame(readRDS(C("prediction_accuracy_log.rds"))); z <- z[match(as.character(L$game_id), as.character(z$game_id)), ]
    if (anyNA(z$game_id)) stop(sum(is.na(z$game_id)), " logged games were not rebuilt")
    hc <- if (is.null(z$comp_home_court) || all(is.na(z$comp_home_court))) MC_HOME_COURT else z$comp_home_court
    sc <- if (is.null(z$comp_schedule) || all(is.na(z$comp_schedule))) 0 else z$comp_schedule
    out <- data.frame(p = z$predicted_home_win_prob, gap = z$predicted_margin - hc - sc)
    file.copy(C("ensemble_team_ratings.rds"), file.path(OUT, sprintf("ratings_%s_%s.rds", ROS, b$date)), overwrite = TRUE)
  }
  stopifnot(!anyNA(out$p), !anyNA(out$gap))
  saveRDS(cbind(L[, c("batch", "game_id", "game_date", "home_team", "away_team")], out), file.path(OUT, sprintf("rebuilt_%s_%s.rds", ROS, b$date)))
  if (is.null(opt("keep"))) unlink(sb, recursive = TRUE)
}
if (!identical(h0, hash_main())) stop("the main cache changed during the run")
cat("done; main cache unchanged\n")
