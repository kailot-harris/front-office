# ==============================================================================
# tools/model_upgrade/fetch_game_inputs.R -- SB-8 (MLB-Analytics#218) inputs
#
# Fetches, for one season, everything the SB-8 candidate inputs are built from,
# from the public MLB Stats API, into cache/model_upgrade/ (git-ignored):
#
#   schedule_<S>.rds  one row per game (R + postseason): first pitch (UTC),
#                     teams, score, status
#   pitching_<S>.rds  one row per pitcher appearance: order of appearance
#                     (1 = starter), outs, K, BB, HBP, H, R, HR, pitches
#   batting_<S>.rds   one row per batter in the starting lineup (batting
#                     order slot 1-9) plus his game line (PA, AB, H, 2B, 3B,
#                     HR, BB, HBP, SF, SO)
#   people_<S>.rds    bat side / pitch hand for every player above
#
# Read-only on everything else; writes nothing outside cache/model_upgrade/.
# Resumable: boxscores already fetched are kept in a checkpoint file.
#
# Usage (repo root or worktree): Rscript --vanilla tools/model_upgrade/fetch_game_inputs.R 2025
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))

args <- commandArgs(trailingOnly = TRUE)
season <- as.integer(args[1])
if (is.na(season)) stop("usage: fetch_game_inputs.R <season>")
out_dir <- file.path("cache", "model_upgrade")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
API <- "https://statsapi.mlb.com/api/v1"
`%||%` <- function(a, b) if (is.null(a)) b else a

get_json <- function(url, tries = 4) {
  for (i in seq_len(tries)) {
    r <- tryCatch(jsonlite::fromJSON(url, simplifyVector = FALSE), error = function(e) NULL)
    if (!is.null(r)) return(r)
    Sys.sleep(2 * i)
  }
  NULL
}

# ---- schedule ----------------------------------------------------------------
sched_file <- file.path(out_dir, sprintf("schedule_%d.rds", season))
if (!file.exists(sched_file)) {
  sj <- get_json(sprintf("%s/schedule?sportId=1&season=%d&gameType=R,F,D,L,W&hydrate=team", API, season))
  if (is.null(sj)) stop("schedule fetch failed")
  rows <- list()
  for (d in sj$dates) for (g in d$games) {
    rows[[length(rows) + 1L]] <- data.frame(
      game_pk = as.integer(g$gamePk), season = season,
      game_type = g$gameType, official_date = g$officialDate %||% d$date,
      game_start = g$gameDate, status = g$status$detailedState,
      double_header = g$doubleHeader %||% "N", game_number = as.integer(g$gameNumber %||% 1L),
      home_team_id = as.integer(g$teams$home$team$id), away_team_id = as.integer(g$teams$away$team$id),
      home_team = g$teams$home$team$abbreviation %||% NA_character_,
      away_team = g$teams$away$team$abbreviation %||% NA_character_,
      home_team_name = g$teams$home$team$name, away_team_name = g$teams$away$team$name,
      home_score = as.integer(g$teams$home$score %||% NA_integer_),
      away_score = as.integer(g$teams$away$score %||% NA_integer_),
      venue_id = as.integer(g$venue$id %||% NA_integer_),
      stringsAsFactors = FALSE)
  }
  sched <- do.call(rbind, rows)
  saveRDS(sched, sched_file)
  cat(sprintf("[INFO] schedule %d: %d rows\n", season, nrow(sched)))
}
sched <- readRDS(sched_file)
final <- sched[sched$status %in% c("Final", "Completed Early", "Game Over") &
                 !is.na(sched$home_score) & !is.na(sched$away_score), ]
pks <- unique(final$game_pk)

# ---- boxscores ---------------------------------------------------------------
ckpt_file <- file.path(out_dir, sprintf("boxscores_ckpt_%d.rds", season))
store <- if (file.exists(ckpt_file)) readRDS(ckpt_file) else list()
num <- function(x) as.numeric(x %||% NA)

parse_box <- function(pk, b) {
  pit <- list(); bat <- list()
  for (side in c("home", "away")) {
    t <- b$teams[[side]]
    tid <- as.integer(t$team$id)
    pids <- unlist(t$pitchers)
    for (j in seq_along(pids)) {
      p <- t$players[[paste0("ID", pids[j])]]
      s <- p$stats$pitching
      pit[[length(pit) + 1L]] <- data.frame(
        game_pk = pk, side = side, team_id = tid, pitcher_id = as.integer(pids[j]),
        appearance = j, outs = num(s$outs), k = num(s$strikeOuts), bb = num(s$baseOnBalls),
        hbp = num(s$hitBatsmen), h = num(s$hits), r = num(s$runs), er = num(s$earnedRuns),
        hr = num(s$homeRuns), bf = num(s$battersFaced),
        pitches = num(s$numberOfPitches %||% s$pitchesThrown))
    }
    for (pl in t$players) {
      bo <- suppressWarnings(as.integer(pl$battingOrder %||% NA))
      if (is.na(bo) || bo %% 100L != 0L) next  # starters only (100, 200, ... 900)
      s <- pl$stats$batting
      bat[[length(bat) + 1L]] <- data.frame(
        game_pk = pk, side = side, team_id = tid, batter_id = as.integer(pl$person$id),
        slot = bo %/% 100L, pa = num(s$plateAppearances), ab = num(s$atBats), h = num(s$hits),
        d2 = num(s$doubles), d3 = num(s$triples), hr = num(s$homeRuns), bb = num(s$baseOnBalls),
        hbp = num(s$hitByPitch), sf = num(s$sacFlies), so = num(s$strikeOuts))
    }
  }
  list(pit = do.call(rbind, pit), bat = do.call(rbind, bat))
}

todo <- setdiff(as.character(pks), names(store))
cat(sprintf("[INFO] %d: %d final games, %d to fetch\n", season, length(pks), length(todo)))
n <- 0L
for (pk in todo) {
  b <- get_json(sprintf("%s/game/%s/boxscore", API, pk))
  if (is.null(b)) { cat("[WARN] boxscore failed ", pk, "\n"); next }
  store[[pk]] <- tryCatch(parse_box(as.integer(pk), b), error = function(e) { cat("[WARN] parse ", pk, conditionMessage(e), "\n"); NULL })
  n <- n + 1L
  if (n %% 200L == 0L) { saveRDS(store, ckpt_file); cat(sprintf("[INFO] %d: %d/%d\n", season, n, length(todo))) }
}
saveRDS(store, ckpt_file)
store <- Filter(Negate(is.null), store)
pitching <- do.call(rbind, lapply(store, `[[`, "pit"))
batting  <- do.call(rbind, lapply(store, `[[`, "bat"))
rownames(pitching) <- NULL; rownames(batting) <- NULL
saveRDS(pitching, file.path(out_dir, sprintf("pitching_%d.rds", season)))
saveRDS(batting,  file.path(out_dir, sprintf("batting_%d.rds", season)))

# ---- handedness --------------------------------------------------------------
ids <- unique(c(pitching$pitcher_id, batting$batter_id))
chunks <- split(ids, ceiling(seq_along(ids) / 150))
ppl <- do.call(rbind, lapply(chunks, function(ch) {
  j <- get_json(sprintf("%s/people?personIds=%s", API, paste(ch, collapse = ",")))
  if (is.null(j)) return(NULL)
  do.call(rbind, lapply(j$people, function(p) data.frame(
    player_id = as.integer(p$id), bat_side = p$batSide$code %||% NA_character_,
    pitch_hand = p$pitchHand$code %||% NA_character_, stringsAsFactors = FALSE)))
}))
saveRDS(ppl, file.path(out_dir, sprintf("people_%d.rds", season)))
cat(sprintf("[INFO] %d done: %d games, %d pitching rows, %d lineup rows, %d people\n",
            season, length(store), nrow(pitching), nrow(batting), nrow(ppl)))
