# ==============================================================================
# tools/fourth_quarter_study.R - which NBA teams play well in the fourth quarter,
# and is it a stable team trait? (NBA_analytics#556; skill stat-study v1.2)
#
# Research only. Reads play-by-play; writes only cache/q4/ (gitignored) and
# docs/research/fourth_quarter_*. Nothing here feeds the pipeline or the site.
#
# Phases (Q4_PHASE):
#   rules    fit seasons only. Data checks, season usability, event-type
#            comparability, margin-bucket counts and merges, garbage-time removals,
#            possession-count check, hand-check sample. Writes
#            docs/research/fourth_quarter_rules.json. No points-per-possession
#            figure is computed in this phase.
#   fit      fit seasons only; needs the rules file. Every fit-season result.
#   holdout  needs the rules file and the fit results. Scores 2024-25 and 2025-26
#            once with the same rules; shows 2026-27 (in progress), never fitted.
#
# Seed 556 (issue number). Loader: load_pbp_season_cached() (pbp_cache_utils.R)
# reading cache/q4/pbp_<season>.rds, downloaded by tools/fourth_quarter_download.R;
# 2025-26 and 2026-27 come from the project cache read-only (Q4_SHARED_CACHE).
# The fetch function given to the loader refuses to download.
#
# Usage: Q4_PHASE=rules|fit|holdout Rscript tools/fourth_quarter_study.R
#   Q4_N_BOOT        bootstrap resamples (default 1000; smaller for a smoke run)
#   Q4_SHARED_CACHE  project cache folder (default ../../cache from a worktree)
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
source("pbp_cache_utils.R")
source("R/live_possession.R")
source("R/fourth_quarter.R")

PHASE <- Sys.getenv("Q4_PHASE", "")
if (!PHASE %in% c("rules", "fit", "holdout")) stop("Set Q4_PHASE to rules, fit or holdout")
SEED <- 556L
N_BOOT <- as.integer(Sys.getenv("Q4_N_BOOT", "1000"))
Q4_DIR <- file.path("cache", "q4")
SHARED <- Sys.getenv("Q4_SHARED_CACHE", file.path("..", "..", "cache"))
OUT <- file.path("docs", "research")
RULES_JSON <- file.path(OUT, "fourth_quarter_rules.json")
RES_JSON <- file.path(OUT, "fourth_quarter_study_results.json")
HOLD_JSON <- file.path(OUT, "fourth_quarter_holdout_results.json")
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
t_start <- Sys.time()

CANDIDATE_FIT <- c(2002:2019, 2021:2024)   # end years; 2020 (2019-20 bubble) dropped by rule
HOLDOUT <- c(2025L, 2026L)
CURRENT <- 2027L

# ---- Rules fixed before any rate is read --------------------------------------------
GARBAGE_RULES <- list(main = c(25, 20, 15), wider = c(20, 15, 10), narrower = c(30, 25, 20))
MIN_GAMES_HALF <- 3L      # a team-season enters a full-half correlation with >= 3 games per half
MIN_UNITS <- 30L          # skill: >= 30 team-seasons per correlation or grid point
GRID <- 1:41              # games per half for the reliability curve
BAR_RANK <- 0.7; BAR_EARLY <- 0.5
USABLE_MIN_GAMES <- 900L  # regular-season games with play-by-play (2011-12 lockout season had 990 scheduled)
USABLE_MAX_BAD <- 0.02    # share of regular-season games dropped by the checks
PROPOSED_EDGES <- c(5, 10, 15)
CUTS <- c("leading", "trailing", "all")

# ---- Loading -------------------------------------------------------------------------
no_fetch <- function(seasons) stop(sprintf("season %s not in cache/q4; refusing to download", seasons))
load_season <- function(s) {
  if (s %in% c(2026L, 2027L)) {
    path <- file.path(SHARED, sprintf("nba_pbp_%d.rds", s))
    if (!file.exists(path)) stop("missing project cache file ", path)
    return(list(df = as.data.frame(readRDS(path)), source = sprintf("project cache nba_pbp_%d.rds (read-only)", s),
                md5 = unname(tools::md5sum(path))))
  }
  path <- file.path(Q4_DIR, sprintf("pbp_%d.rds", s))
  if (!file.exists(path)) stop("missing ", path, "; run tools/fourth_quarter_download.R")
  md5 <- unname(tools::md5sum(path))   # before loading: the loader may re-save the file in play order
  d <- load_pbp_season_cached(s, Q4_DIR, CURRENT, no_fetch, tag = "Q4", prefix = "pbp")
  list(df = as.data.frame(d), source = sprintf("cache/q4/pbp_%d.rds", s), md5 = md5)
}

NEED <- c("game_id", "game_date", "season_type", "period_number", "clock_display_value", "home_score",
          "away_score", "type_text", "team_id", "home_team_id", "away_team_id", "home_team_abbrev",
          "away_team_abbrev", "shooting_play", "scoring_play", "score_value", "game_play_number")
NO_ACTOR <- c("End Period", "End Game", "Timeout", "Official Timeout", "Short Timeout", "Full Timeout",
              "Start Period", "Start Game", "")

# ---- Derive one season: checks + team-game table ---------------------------------------
derive_season <- function(s, keep_plays = FALSE) {
  ld <- load_season(s)
  d <- ld$df
  chk <- list(season = s, source = ld$source, md5 = ld$md5, rows_in = nrow(d))
  miss_cols <- setdiff(NEED, names(d))
  chk$missing_columns <- paste(miss_cols, collapse = ",")
  if (length(miss_cols)) return(list(check = chk, usable = FALSE, reason = paste("missing columns:", chk$missing_columns)))
  if (!"text" %in% names(d)) d$text <- NA_character_
  d <- pbp_apply_play_order(d, tag = sprintf("Q4 %d", s))
  for (cl in c("game_id", "team_id", "home_team_id", "away_team_id")) d[[cl]] <- .pbp_as_character(d[[cl]])
  d$type_text <- as.character(d$type_text); d$type_text[is.na(d$type_text)] <- ""
  d$season_type <- as.integer(d$season_type)
  gst <- d[!duplicated(d$game_id), c("game_id", "season_type")]
  chk$games_by_season_type <- as.list(table(gst$season_type))
  d <- d[d$season_type %in% c(2L, 3L), , drop = FALSE]
  # duplicates
  exact_dup <- duplicated(d[, NEED])
  chk$duplicate_rows_exact_dropped <- sum(exact_dup)
  d <- d[!exact_dup, , drop = FALSE]
  chk$duplicate_keys_not_exact <- sum(duplicated(paste(d$game_id, d$game_play_number)))
  d <- d[order(d$game_id, d$game_play_number), , drop = FALSE]
  rownames(d) <- NULL
  # missing values in fields matched or divided by
  for (cl in c("game_id", "game_date", "period_number", "home_score", "away_score", "clock_display_value",
               "home_team_id", "away_team_id", "home_team_abbrev", "away_team_abbrev"))
    chk[[paste0("na_", cl)]] <- sum(is.na(d[[cl]]))
  chk$empty_type_text <- sum(d$type_text == "")
  actor <- !d$type_text %in% NO_ACTOR
  chk$na_team_id_on_action_plays <- sum(is.na(d$team_id) & actor)
  d$home_score <- as.numeric(d$home_score); d$away_score <- as.numeric(d$away_score)
  d$period_number <- as.integer(d$period_number)
  d$score_value <- suppressWarnings(as.numeric(d$score_value))
  d$scoring_play <- !is.na(d$scoring_play) & as.logical(d$scoring_play)
  d$shooting_play <- !is.na(d$shooting_play) & as.logical(d$shooting_play)
  d$side <- ifelse(!is.na(d$team_id) & d$team_id == d$home_team_id, "home",
                   ifelse(!is.na(d$team_id) & d$team_id == d$away_team_id, "away", NA_character_))
  n <- nrow(d)
  newg <- c(TRUE, d$game_id[-1] != d$game_id[-n])
  dh <- c(NA, diff(d$home_score)); da <- c(NA, diff(d$away_score))
  dh[newg] <- d$home_score[newg]; da[newg] <- d$away_score[newg]
  dec <- (!is.na(dh) & dh < 0) | (!is.na(da) & da < 0)
  chk$rows_score_decreases <- sum(dec)
  # finals check: points summed from scoring plays by side against the last running score
  last <- !duplicated(d$game_id, fromLast = TRUE)
  # made free throws count 1: the 2012-13 to 2018-19 release carries score_value 0 on them
  ftp <- startsWith(d$type_text, "Free Throw")
  chk$made_ft_score_value_not_1 <- sum(d$scoring_play & ftp & d$score_value %in% c(0, 2, 3))
  sv <- ifelse(d$scoring_play & ftp, 1, ifelse(d$scoring_play & !is.na(d$score_value), d$score_value, 0))
  sp <- rowsum(cbind(h = sv * (d$side %in% "home"), a = sv * (d$side %in% "away")), d$game_id)
  fin <- data.frame(game_id = d$game_id[last], fh = d$home_score[last], fa = d$away_score[last], stringsAsFactors = FALSE)
  fin$sh <- sp[fin$game_id, "h"]; fin$sa <- sp[fin$game_id, "a"]
  fin$mismatch <- is.na(fin$fh) | is.na(fin$fa) | fin$fh != fin$sh | fin$fa != fin$sa
  # games whose plays mostly lack a side
  side_share <- tapply(!is.na(d$side[actor]), d$game_id[actor], mean)
  low_side <- names(side_share)[side_share < 0.9]
  # games without all four quarters
  per_max <- tapply(d$period_number, d$game_id, max)
  short <- names(per_max)[per_max < 4]
  bad <- data.frame(game_id = fin$game_id, finals = fin$mismatch, score_decrease = fin$game_id %in% d$game_id[dec],
                    team_ids = fin$game_id %in% low_side, short = fin$game_id %in% short, stringsAsFactors = FALSE)
  bad$any <- bad$finals | bad$score_decrease | bad$team_ids | bad$short
  gm <- d[newg, c("game_id", "game_date", "season_type", "home_team_abbrev", "away_team_abbrev")]
  bad <- merge(bad, gm, by = "game_id")
  for (k in c("finals", "score_decrease", "team_ids", "short", "any")) {
    chk[[paste0("regular_games_bad_", k)]] <- sum(bad[[k]] & bad$season_type == 2L)
    chk[[paste0("post_games_bad_", k)]] <- sum(bad[[k]] & bad$season_type == 3L)
  }
  chk$regular_games <- sum(gm$season_type == 2L); chk$post_games <- sum(gm$season_type == 3L)
  chk$bad_regular_games_listed <- paste(head(sprintf("%s %s %s@%s", bad$game_id, bad$game_date, bad$away_team_abbrev,
                                                       bad$home_team_abbrev)[bad$any & bad$season_type == 2L], 25), collapse = "; ")
  # event-type comparability: per regular-season game
  reg <- d$season_type == 2L
  ng <- max(1, chk$regular_games)
  chk$per_game <- list(
    plays = sum(reg) / ng,
    shooting_plays = sum(reg & d$shooting_play & !startsWith(d$type_text, "Free Throw")) / ng,
    free_throws = sum(reg & startsWith(d$type_text, "Free Throw")) / ng,
    offensive_rebounds = sum(reg & d$type_text == "Offensive Rebound") / ng,
    defensive_rebounds = sum(reg & d$type_text == "Defensive Rebound") / ng,
    turnovers = sum(reg & .fq_is_turnover(d$type_text)) / ng,
    jump_balls = sum(reg & d$type_text %in% c("Jumpball", "Jump Ball")) / ng,
    end_period = sum(reg & d$type_text == "End Period") / ng)
  chk$ot_games_regular <- sum(per_max[gm$game_id[gm$season_type == 2L]] > 4, na.rm = TRUE)
  usable <- chk$regular_games >= USABLE_MIN_GAMES &&
    chk$regular_games_bad_any / max(1, chk$regular_games) <= USABLE_MAX_BAD
  chk$usable <- usable
  bad_ids <- bad$game_id[bad$any]
  keep <- !d$game_id %in% bad_ids
  d <- d[keep, , drop = FALSE]; dh <- dh[keep]; da <- da[keep]
  rownames(d) <- NULL
  n <- nrow(d)
  if (n == 0) { chk$usable <- FALSE; return(list(check = chk, usable = FALSE, reason = "no games left after checks")) }
  newg <- c(TRUE, d$game_id[-1] != d$game_id[-n])
  d$pts_home <- dh; d$pts_away <- da
  d$margin_before <- c(0, d$home_score[-n] - d$away_score[-n]); d$margin_before[newg] <- 0
  d$secs <- fq_clock_secs(d$clock_display_value)
  chk$na_clock_parse_q4 <- sum(is.na(d$secs) & d$period_number == 4)
  d$state <- fq_states(d$game_id, d$type_text, d$side, d$shooting_play, d$scoring_play)
  q4 <- d$period_number == 4
  for (nm in names(GARBAGE_RULES)) {
    g <- rep(FALSE, n)
    g[q4] <- fq_garbage(d$game_id[q4], abs(d$margin_before[q4]), d$secs[q4], GARBAGE_RULES[[nm]])
    d[[paste0("gt_", nm)]] <- g
  }
  ps <- fq_possessions(d$game_id, d$period_number, d$state, d$type_text, d$side)
  ps$game_id <- d$game_id[ps$row]; ps$period <- d$period_number[ps$row]
  for (nm in names(GARBAGE_RULES)) ps[[paste0("gt_", nm)]] <- d[[paste0("gt_", nm)]][ps$row]
  chk$ot_possessions_dropped <- sum(ps$period > 4)
  chk$possessions_regulation <- sum(ps$period <= 4)
  chk$implicit_possession_starts <- sum(ps$implicit & ps$period <= 4)
  d$poss_start_home <- 0L; d$poss_start_away <- 0L
  tb <- table(factor(ps$row[ps$side == "home"], levels = seq_len(n))); d$poss_start_home <- as.integer(tb)
  tb <- table(factor(ps$row[ps$side == "away"], levels = seq_len(n))); d$poss_start_away <- as.integer(tb)
  tg <- team_games(d)
  tg$season <- s
  # non-league teams (All-Star and exhibition sides): fewer than 20 regular-season games
  cnt <- table(tg$team[tg$season_type == 2L])
  league <- names(cnt)[cnt >= 20]
  odd <- tg$game_id[!tg$team %in% league]
  chk$non_league_games_dropped <- paste(unique(sprintf("%s %s v %s", tg$game_id, tg$team, tg$opp)[tg$game_id %in% odd & tg$home]), collapse = "; ")
  tg <- tg[!tg$game_id %in% odd, , drop = FALSE]
  chk$league_teams <- length(league)
  out <- list(check = chk, usable = usable, tg = tg, bad = bad)
  q4c <- c("game_id", "game_date", "away_team_abbrev", "home_team_abbrev", "game_play_number", "clock_display_value",
           "home_score", "away_score", "type_text", "text", "side", "state", "poss_start_home", "poss_start_away", "gt_main")
  out$q4plays <- d[d$period_number == 4, q4c]
  out
}

# One row per team per game: regulation only, offence and defence, Q1-3 and Q4.
team_games <- function(d) {
  reg <- d$period_number <= 4
  d <- d[reg, , drop = FALSE]
  q13 <- d$period_number <= 3; q4 <- d$period_number == 4
  fga <- d$shooting_play & !startsWith(d$type_text, "Free Throw")
  fta <- startsWith(d$type_text, "Free Throw")
  tov <- .fq_is_turnover(d$type_text)
  orb <- d$type_text == "Offensive Rebound"
  cols <- list()
  for (sd in c("home", "away")) {
    me <- d$side %in% sd
    pts <- if (sd == "home") d$pts_home else d$pts_away
    pts[is.na(pts)] <- 0
    pst <- if (sd == "home") d$poss_start_home else d$poss_start_away
    m <- cbind(
      pts_q13 = pts * q13, poss_q13 = pst * q13,
      pts_q4_all = pts * q4, poss_q4_all = pst * q4,
      pts_q4_main = pts * (q4 & !d$gt_main), poss_q4_main = pst * (q4 & !d$gt_main),
      pts_q4_wider = pts * (q4 & !d$gt_wider), poss_q4_wider = pst * (q4 & !d$gt_wider),
      pts_q4_narrower = pts * (q4 & !d$gt_narrower), poss_q4_narrower = pst * (q4 & !d$gt_narrower),
      est_fga_q4 = fga * me * q4, est_fta_q4 = fta * me * q4, est_tov_q4 = tov * me * q4, est_orb_q4 = orb * me * q4,
      est_fga_q13 = fga * me * q13, est_fta_q13 = fta * me * q13, est_tov_q13 = tov * me * q13, est_orb_q13 = orb * me * q13,
      sv_q4 = ifelse(d$scoring_play & me & q4 & !is.na(d$score_value), d$score_value, 0) * (!d$gt_main))
    cols[[sd]] <- rowsum(m, d$game_id)
  }
  ids <- rownames(cols$home)
  first <- d[!duplicated(d$game_id), ]
  rownames(first) <- first$game_id
  last3 <- d[q13, ]; last3 <- last3[!duplicated(last3$game_id, fromLast = TRUE), ]
  rownames(last3) <- last3$game_id
  gt_start <- tapply(ifelse(d$gt_main & q4, d$secs, NA), d$game_id, function(x) if (all(is.na(x))) NA else max(x, na.rm = TRUE))
  mk <- function(me, op, is_home) {
    a <- cols[[me]][ids, , drop = FALSE]; b <- cols[[op]][ids, , drop = FALSE]
    off <- a; colnames(off) <- paste0("off_", colnames(a))
    def <- b; colnames(def) <- paste0("def_", colnames(b))
    m3 <- last3[ids, "home_score"] - last3[ids, "away_score"]
    data.frame(game_id = ids, game_date = as.Date(first[ids, "game_date"]), season_type = first[ids, "season_type"],
               team = if (is_home) first[ids, "home_team_abbrev"] else first[ids, "away_team_abbrev"],
               opp = if (is_home) first[ids, "away_team_abbrev"] else first[ids, "home_team_abbrev"],
               home = is_home, margin_q4_start = if (is_home) m3 else -m3,
               gt_main_start_secs = as.numeric(gt_start[ids]),
               off, def, stringsAsFactors = FALSE, check.names = FALSE)
  }
  out <- rbind(mk("home", "away", TRUE), mk("away", "home", FALSE))
  rownames(out) <- NULL
  out
}

# ---- Cut / bucket assignment -----------------------------------------------------------
cut_of <- function(m) ifelse(m > 0, "leading", ifelse(m < 0, "trailing", "tied"))
assign_cells <- function(tg, edges) {
  b <- fq_bucket(tg$margin_q4_start, edges)
  c <- cut_of(tg$margin_q4_start)
  # one row per (team-game, cell): leading/trailing rows plus an "all" row
  lt <- tg[c != "tied", , drop = FALSE]
  lt$cut <- c[c != "tied"]; lt$bucket <- b[c != "tied"]
  al <- tg; al$cut <- "all"; al$bucket <- b
  rbind(lt, al)
}

# Halves: by date over the team-season's full regular-season schedule (owner), and
# odd/even in date order within the cell (skill).
add_halves <- function(tg) {
  tg <- tg[order(tg$season, tg$team, tg$game_date, tg$game_id), , drop = FALSE]
  key <- paste(tg$season, tg$team)
  k <- ave(seq_along(key), key, FUN = seq_along)
  nn <- ave(seq_along(key), key, FUN = length)
  tg$sched_k <- k; tg$half_date <- ifelse(k <= nn / 2, "A", "B")
  tg
}
add_oddeven <- function(cells) {
  cells <- cells[order(cells$season, cells$team, cells$cut, cells$bucket, cells$game_date, cells$game_id), , drop = FALSE]
  key <- paste(cells$season, cells$team, cells$cut, cells$bucket)
  k <- ave(seq_along(key), key, FUN = seq_along)
  cells$cell_k <- k
  cells$half_oddeven <- ifelse(k %% 2 == 1, "A", "B")
  cells
}

# ---- Rules phase --------------------------------------------------------------------------
if (PHASE == "rules") {
  set.seed(SEED)
  checks <- list(); tgs <- list(); handpool <- list()
  for (s in CANDIDATE_FIT) {
    t0 <- Sys.time()
    r <- derive_season(s)
    checks[[as.character(s)]] <- r$check
    if (!is.null(r$tg)) {
      saveRDS(list(tg = r$tg, bad = r$bad, check = r$check), file.path(Q4_DIR, sprintf("tg_%d.rds", s)))
      saveRDS(r$q4plays, file.path(Q4_DIR, sprintf("q4plays_%d.rds", s)))
    }
    if (isTRUE(r$usable)) tgs[[as.character(s)]] <- r$tg
    message(sprintf("%d: usable=%s regular=%s bad=%s (%.0fs)", s, r$usable, r$check$regular_games,
                    r$check$regular_games_bad_any, as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  }
  usable <- as.integer(names(tgs))
  if (length(usable) < 5) stop("fewer than 5 usable fit seasons; stopping")
  tg <- do.call(rbind, tgs)
  tg <- tg[tg$season_type == 2L, , drop = FALSE]
  tg <- add_halves(tg)
  # bucket counts and merges, from counts only
  edges <- PROPOSED_EDGES
  bucket_counts <- function(edges) {
    cells <- add_oddeven(assign_cells(tg, edges)); cells$n <- 1
    agg <- aggregate(n ~ season + team + cut + bucket + half_date, data = cells, FUN = sum)
    agg2 <- aggregate(n ~ season + team + cut + bucket + half_oddeven, data = cells, FUN = sum)
    w1 <- reshape(agg, idvar = c("season", "team", "cut", "bucket"), timevar = "half_date", direction = "wide")
    w2 <- reshape(agg2, idvar = c("season", "team", "cut", "bucket"), timevar = "half_oddeven", direction = "wide")
    w1[is.na(w1)] <- 0; w2[is.na(w2)] <- 0
    e1 <- aggregate(cbind(units_halfsplit = pmin(n.A, n.B) >= MIN_GAMES_HALF) ~ cut + bucket, data = w1, FUN = sum)
    e2 <- aggregate(cbind(units_oddeven = pmin(n.A, n.B) >= MIN_GAMES_HALF) ~ cut + bucket, data = w2, FUN = sum)
    tgc <- aggregate(cbind(team_games = n) ~ cut + bucket, data = cells, FUN = sum)
    out <- merge(merge(tgc, e1, all = TRUE), e2, all = TRUE)
    out[is.na(out)] <- 0
    out
  }
  history <- list()
  repeat {
    bc <- bucket_counts(edges)
    history[[length(history) + 1]] <- list(edges = edges, counts = bc)
    thin <- bc[pmin(bc$units_halfsplit, bc$units_oddeven) < MIN_UNITS, , drop = FALSE]
    if (!nrow(thin) || length(edges) == 0) break
    # merge the outermost thin bucket into its inner neighbour: drop its lower edge
    labs <- fq_bucket(c(0, edges + 1), edges)
    pos <- max(match(thin$bucket, labs))
    if (pos <= 1) break
    edges <- edges[-(pos - 1)]
  }
  final_edges <- edges
  # garbage-time removals per season and per team (possessions), each rule
  gt_season <- do.call(rbind, lapply(split(tg, tg$season), function(x) data.frame(
    season = x$season[1], q4_possessions = sum(x$off_poss_q4_all),
    removed_main = sum(x$off_poss_q4_all - x$off_poss_q4_main),
    removed_wider = sum(x$off_poss_q4_all - x$off_poss_q4_wider),
    removed_narrower = sum(x$off_poss_q4_all - x$off_poss_q4_narrower),
    games_with_garbage_main = sum(!is.na(x$gt_main_start_secs)) / 2)))
  gt_team <- aggregate(cbind(q4_possessions = off_poss_q4_all, removed_main = off_poss_q4_all - off_poss_q4_main) ~ season + team,
                       data = tg, FUN = sum)
  gt_team$share_removed <- gt_team$removed_main / gt_team$q4_possessions
  # possession count against the estimate (FGA + 0.44 FTA + TOV - OREB), Q4 and Q1-3
  est4 <- tg$off_est_fga_q4 + 0.44 * tg$off_est_fta_q4 + tg$off_est_tov_q4 - tg$off_est_orb_q4
  est13 <- tg$off_est_fga_q13 + 0.44 * tg$off_est_fta_q13 + tg$off_est_tov_q13 - tg$off_est_orb_q13
  smp <- sample(unique(tg$game_id), 200)
  inS <- tg$game_id %in% smp
  poss_check <- list(
    all_team_games = list(n = nrow(tg), q4_event_total = sum(tg$off_poss_q4_all), q4_estimate_total = round(sum(est4), 1),
                          q4_mean_abs_diff = mean(abs(tg$off_poss_q4_all - est4)), q4_share_within_2 = mean(abs(tg$off_poss_q4_all - est4) <= 2),
                          q13_event_total = sum(tg$off_poss_q13), q13_estimate_total = round(sum(est13), 1),
                          q13_mean_abs_diff = mean(abs(tg$off_poss_q13 - est13))),
    sample_200_games = list(team_games = sum(inS), q4_mean_abs_diff = mean(abs(tg$off_poss_q4_all[inS] - est4[inS])),
                            q4_share_within_2 = mean(abs(tg$off_poss_q4_all[inS] - est4[inS]) <= 2),
                            q4_event_vs_estimate_cor = cor(tg$off_poss_q4_all[inS], est4[inS])),
    by_season = do.call(rbind, lapply(split(seq_len(nrow(tg)), tg$season), function(i) data.frame(
      season = tg$season[i[1]], q4_event_per_team_game = mean(tg$off_poss_q4_all[i]), q4_estimate_per_team_game = mean(est4[i])))))
  # offence and defence possession counts in a game differ by at most one or two
  ge <- aggregate(cbind(off = off_poss_q4_all, def = def_poss_q4_all) ~ game_id, data = tg[tg$home, ], FUN = sum)
  poss_check$q4_home_minus_away_possessions <- as.list(table(pmin(abs(ge$off - ge$def), 3)))
  # hand-check sample: 30 fit-season fourth quarters, seeded, play text exported
  hc_games <- sample(unique(tg$game_id), 30)
  hc_seasons <- unique(tg$season[tg$game_id %in% hc_games])
  hc_rows <- list()
  for (s in hc_seasons) {
    p <- readRDS(file.path(Q4_DIR, sprintf("q4plays_%d.rds", s)))
    p <- p[p$game_id %in% hc_games, ]
    hc_rows[[as.character(s)]] <- data.frame(season = s, game_id = p$game_id, game_date = p$game_date,
      matchup = paste0(p$away_team_abbrev, "@", p$home_team_abbrev), play = p$game_play_number,
      clock = p$clock_display_value, home_score = p$home_score, away_score = p$away_score, type = p$type_text,
      text = p$text, side = p$side, state_after = p$state, poss_start_home = p$poss_start_home,
      poss_start_away = p$poss_start_away, garbage_main = p$gt_main, stringsAsFactors = FALSE)
  }
  hc <- do.call(rbind, hc_rows)
  write.csv(hc, file.path(OUT, "fourth_quarter_handcheck_plays.csv"), row.names = FALSE)
  hcs <- tg[tg$game_id %in% hc_games & tg$home, c("season", "game_id", "game_date", "team", "opp", "margin_q4_start",
                                                   "gt_main_start_secs", "off_poss_q4_all", "def_poss_q4_all")]
  names(hcs) <- c("season", "game_id", "game_date", "home", "away", "home_margin_q4_start", "garbage_main_from_secs",
                  "home_q4_possessions", "away_q4_possessions")
  hcs$bucket <- fq_bucket(hcs$home_margin_q4_start, final_edges)
  hcs$hand_home_possessions <- NA; hcs$hand_away_possessions <- NA; hcs$hand_bucket_ok <- NA
  hcs$hand_garbage_ok <- NA; hcs$hand_notes <- NA
  write.csv(hcs, file.path(OUT, "fourth_quarter_handcheck_games.csv"), row.names = FALSE)
  # postseason counts only
  rules <- list(
    issue = 556L, phase = "rules", skill = "stat-study v1.2", seed = SEED,
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
    seasons = list(candidates = CANDIDATE_FIT, usable_fit = usable, unusable = setdiff(CANDIDATE_FIT, usable),
                   dropped_by_rule = 2020L, holdout = HOLDOUT, in_progress = CURRENT),
    usability_rule = list(min_regular_games = USABLE_MIN_GAMES, max_share_bad_games = USABLE_MAX_BAD),
    possession_rule = "R/live_possession.R rules (vectorised in R/fourth_quarter.R): a possession starts when the side holding the ball changes; an offensive rebound continues it; a period's first play that hands the ball over also counts the acting side's possession. Regulation only.",
    garbage_time = list(main = GARBAGE_RULES$main, wider = GARBAGE_RULES$wider, narrower = GARBAGE_RULES$narrower,
                        definition = "Fourth quarter only. From the first play where, before the play, the margin is >= a with more than 9:00 left, >= b from 9:00 to more than 6:00, or >= c at 6:00 or less, the rest of that fourth quarter is dropped (possessions starting there and points scored there)."),
    margin_buckets = list(proposed_edges = PROPOSED_EDGES, final_edges = final_edges,
                          labels = unique(fq_bucket(c(0, final_edges + 1), final_edges)),
                          merge_rule = sprintf("A cut's bucket is thin when fewer than %d team-seasons have >= %d games in each half under either split; the outermost thin bucket is merged into its inner neighbour, repeated.", MIN_UNITS, MIN_GAMES_HALF),
                          history = history),
    thresholds = list(min_games_half = MIN_GAMES_HALF, min_units = MIN_UNITS, grid = range(GRID), bar_rank = BAR_RANK, bar_early = BAR_EARLY),
    measure = "points per possession, regulation fourth quarter, garbage time dropped (main rule); offence, defence and net (offence minus defence)",
    opponent_adjustment = "subtract the regular-season first-three-quarters points per possession the opponent allowed (for offence) or scored (for defence), minus the league's, possession-weighted over the team's games; built from quarters 1-3 only, so it holds none of the fourth-quarter outcome",
    verdict_rule = "Per cut and bucket, on net: tier of each split's full-half plain r (rank >= 0.7, early read 0.5 to < 0.7, do not rank < 0.5). If both splits give the same tier, that is the verdict. If they differ, both are shown and the stated verdict is the lower tier, labelled 'checks disagree'. Raw decides; opponent-adjusted is shown beside. Offence and defence tiers are shown separately. A cell with fewer than 30 team-seasons is 'too few to judge' (do not rank).",
    data_checks = checks,
    garbage_removed_by_season = gt_season,
    garbage_removed_by_team_summary = list(median_share = median(gt_team$share_removed), min_share = min(gt_team$share_removed),
                                           max_share = max(gt_team$share_removed), team_seasons = nrow(gt_team)),
    possession_check = poss_check,
    handcheck_sample = list(games = length(hc_games), seed = SEED, files = c("fourth_quarter_handcheck_games.csv", "fourth_quarter_handcheck_plays.csv")),
    runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  write(toJSON(rules, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), RULES_JSON)
  write.csv(gt_team, file.path(OUT, "fourth_quarter_garbage_by_team.csv"), row.names = FALSE)
  message("rules written: ", RULES_JSON)
  quit(status = 0)
}

# ---- Shared for fit and holdout ---------------------------------------------------------------
if (!file.exists(RULES_JSON)) stop("rules file missing; run Q4_PHASE=rules first and commit it")
RULES <- fromJSON(RULES_JSON, simplifyVector = TRUE)
EDGES <- as.numeric(RULES$margin_buckets$final_edges)
LABELS <- RULES$margin_buckets$labels

ppp <- function(p, n) ifelse(n > 0, p / n, NA_real_)
tier <- function(r) ifelse(is.na(r), "too few to judge", ifelse(r >= BAR_RANK, "rank", ifelse(r >= BAR_EARLY, "early read", "do not rank")))
tier_rank <- function(t) match(t, c("too few to judge", "do not rank", "early read", "rank"))
q95 <- function(x) { x <- x[is.finite(x)]; if (length(x) < 10) c(NA, NA) else unname(quantile(x, c(.025, .975))) }

# opponent first-three-quarters figures per team-season (regular season, all games)
opp_table <- function(tg) {
  r <- tg[tg$season_type == 2L, ]
  a <- aggregate(cbind(op = off_pts_q13, on = off_poss_q13, dp = def_pts_q13, dn = def_poss_q13) ~ season + team, data = r, FUN = sum)
  lg <- aggregate(cbind(op = off_pts_q13, on = off_poss_q13) ~ season, data = r, FUN = sum)
  a$q13_off <- a$op / a$on; a$q13_def <- a$dp / a$dn
  a$lg <- (lg$op / lg$on)[match(a$season, lg$season)]
  a[, c("season", "team", "q13_off", "q13_def", "lg")]
}
attach_opp <- function(tg, ot) {
  m <- match(paste(tg$season, tg$opp), paste(ot$season, ot$team))
  tg$exp_off <- ot$q13_def[m] - ot$lg[m]   # opponent allows more than league -> expect more
  tg$exp_def <- ot$q13_off[m] - ot$lg[m]
  tg
}

GT <- "main"
# per group: raw, adjusted, and same-games Q1-3 figures
summarise_units <- function(x, key, gt = GT) {
  po <- x[[paste0("off_pts_q4_", gt)]]; no <- x[[paste0("off_poss_q4_", gt)]]
  pd <- x[[paste0("def_pts_q4_", gt)]]; nd <- x[[paste0("def_poss_q4_", gt)]]
  m <- rowsum(cbind(po, no, pd, nd, eo = no * x$exp_off, ed = nd * x$exp_def,
                    p13o = x$off_pts_q13, n13o = x$off_poss_q13, p13d = x$def_pts_q13, n13d = x$def_poss_q13,
                    games = 1), key)
  off <- ppp(m[, "po"], m[, "no"]); def <- ppp(m[, "pd"], m[, "nd"])
  off_adj <- off - ppp(m[, "eo"], m[, "no"]); def_adj <- def - ppp(m[, "ed"], m[, "nd"])
  o13 <- ppp(m[, "p13o"], m[, "n13o"]); d13 <- ppp(m[, "p13d"], m[, "n13d"])
  data.frame(key = rownames(m), games = m[, "games"], off_poss = m[, "no"], def_poss = m[, "nd"],
             off_pts = m[, "po"], def_pts = m[, "pd"],
             off = off, def = def, net = off - def, off_adj = off_adj, def_adj = def_adj, net_adj = off_adj - def_adj,
             off_q13 = o13, def_q13 = d13, net_q13 = o13 - d13, lift = (off - def) - (o13 - d13),
             stringsAsFactors = FALSE)
}

MEASURES <- c("off", "def", "net", "off_adj", "def_adj", "net_adj", "off_q13", "def_q13", "net_q13", "lift")

# split-half correlation at full halves, for one cell's rows (already with half columns)
split_r <- function(x, half_col, gt = GT, boot = N_BOOT) {
  unit <- paste(x$season, x$team)
  A <- summarise_units(x[x[[half_col]] == "A", ], unit[x[[half_col]] == "A"], gt)
  B <- summarise_units(x[x[[half_col]] == "B", ], unit[x[[half_col]] == "B"], gt)
  j <- merge(A, B, by = "key", suffixes = c(".A", ".B"))
  j <- j[j$games.A >= MIN_GAMES_HALF & j$games.B >= MIN_GAMES_HALF, , drop = FALSE]
  res <- lapply(MEASURES, function(ms) {
    a <- j[[paste0(ms, ".A")]]; b <- j[[paste0(ms, ".B")]]
    ok <- is.finite(a) & is.finite(b); a <- a[ok]; b <- b[ok]
    nU <- length(a)
    if (nU < MIN_UNITS) return(data.frame(measure = ms, units = nU, r = NA, lo = NA, hi = NA, sb = NA,
                                          mean_games_half = NA))
    r <- cor(a, b)
    bs <- replicate(boot, { i <- sample.int(nU, nU, TRUE); suppressWarnings(cor(a[i], b[i])) })
    ci <- q95(bs)
    data.frame(measure = ms, units = nU, r = r, lo = ci[1], hi = ci[2], sb = 2 * r / (1 + r),
               mean_games_half = mean(c(j$games.A[ok], j$games.B[ok])))
  })
  do.call(rbind, res)
}

# reliability curve on net (raw): first n cell games of each half
curve_r <- function(x, half_col, order_col, measure = "net") {
  x <- x[order(x$season, x$team, x[[order_col]]), ]
  unit <- paste(x$season, x$team)
  kk <- ave(seq_len(nrow(x)), paste(unit, x[[half_col]]), FUN = seq_along)
  uu <- unique(unit)
  cA <- tapply(x[[half_col]] == "A", factor(unit, uu), sum); cB <- tapply(x[[half_col]] == "B", factor(unit, uu), sum)
  out <- lapply(GRID, function(n) {
    okU <- uu[pmin(cA, cB) >= n]
    if (length(okU) < MIN_UNITS) return(NULL)
    y <- x[unit %in% okU & kk <= n, ]
    u2 <- paste(y$season, y$team)
    A <- summarise_units(y[y[[half_col]] == "A", ], u2[y[[half_col]] == "A"])
    B <- summarise_units(y[y[[half_col]] == "B", ], u2[y[[half_col]] == "B"])
    j <- merge(A, B, by = "key", suffixes = c(".A", ".B"))
    a <- j[[paste0(measure, ".A")]]; b <- j[[paste0(measure, ".B")]]
    ok <- is.finite(a) & is.finite(b)
    if (sum(ok) < MIN_UNITS) return(NULL)
    data.frame(n = n, units = sum(ok), r = cor(a[ok], b[ok]))
  })
  do.call(rbind, out)
}

# variance split per cell (season-long figure): observed between-team variance vs
# chance, the chance part from a game bootstrap within each team-season
variance_split <- function(x, measure = "net", boot = 200) {
  unit <- paste(x$season, x$team)
  S <- summarise_units(x, unit)
  S <- S[S$games >= 2 * MIN_GAMES_HALF & is.finite(S[[measure]]), ]
  rows <- split(seq_len(nrow(x)), unit)
  noise <- vapply(S$key, function(u) {
    i <- rows[[u]]; k <- length(i)
    po <- x$off_pts_q4_main[i]; no <- x$off_poss_q4_main[i]; pd <- x$def_pts_q4_main[i]; nd <- x$def_poss_q4_main[i]
    W <- rmultinom(boot, k, rep(1 / k, k))
    v <- (colSums(po * W) / colSums(no * W)) - (colSums(pd * W) / colSums(nd * W))
    if (measure == "off") v <- colSums(po * W) / colSums(no * W)
    if (measure == "def") v <- colSums(pd * W) / colSums(nd * W)
    var(v[is.finite(v)])
  }, 0)
  # season-centred so league-wide changes across seasons are not counted as team differences
  cen <- S[[measure]] - ave(S[[measure]], sub(" .*", "", S$key))
  obs <- var(cen); ch <- mean(noise, na.rm = TRUE)
  list(team_seasons = nrow(S), mean_games = mean(S$games), observed_var = obs, chance_var = ch,
       real_var = max(0, obs - ch), share_real = max(0, obs - ch) / obs)
}

# team-season table with game-bootstrap intervals on net
team_table <- function(cells, boot = N_BOOT) {
  key <- paste(cells$season, cells$team, cells$cut, cells$bucket, sep = "|")
  S <- summarise_units(cells, key)
  rows <- split(seq_len(nrow(cells)), key)
  ci <- t(vapply(S$key, function(u) {
    i <- rows[[u]]; k <- length(i)
    W <- rmultinom(boot, k, rep(1 / k, k))
    v <- (colSums(cells$off_pts_q4_main[i] * W) / colSums(cells$off_poss_q4_main[i] * W)) -
      (colSums(cells$def_pts_q4_main[i] * W) / colSums(cells$def_poss_q4_main[i] * W))
    q95(v)
  }, c(0, 0)))
  p <- do.call(rbind, strsplit(S$key, "|", fixed = TRUE))
  data.frame(season = as.integer(p[, 1]), team = p[, 2], cut = p[, 3], bucket = p[, 4], S[, -1],
             net_lo = ci[, 1], net_hi = ci[, 2], stringsAsFactors = FALSE)
}

# league figures per cell with a game bootstrap
league_cells <- function(cells, boot = N_BOOT) {
  cellkey <- paste(cells$cut, cells$bucket, sep = "|")
  ck <- sort(unique(cellkey))
  gid <- factor(cells$game_id); G <- nlevels(gid)
  pm <- sapply(ck, function(c) rowsum(ifelse(cellkey == c, cells$off_pts_q4_main, 0), gid)[, 1])
  nm <- sapply(ck, function(c) rowsum(ifelse(cellkey == c, cells$off_poss_q4_main, 0), gid)[, 1])
  p13 <- sapply(ck, function(c) rowsum(ifelse(cellkey == c, cells$off_pts_q13, 0), gid)[, 1])
  n13 <- sapply(ck, function(c) rowsum(ifelse(cellkey == c, cells$off_poss_q13, 0), gid)[, 1])
  tgames <- sapply(ck, function(c) sum(cellkey == c))
  est <- colSums(pm) / colSums(nm); est13 <- colSums(p13) / colSums(n13)
  bs <- matrix(NA, 0, length(ck)); bs13 <- bs
  done <- 0
  while (done < boot) {
    b <- min(100, boot - done)
    W <- sapply(seq_len(b), function(i) tabulate(sample.int(G, G, TRUE), G))
    bs <- rbind(bs, t(crossprod(pm, W) / crossprod(nm, W)))
    bs13 <- rbind(bs13, t(crossprod(p13, W) / crossprod(n13, W)))
    done <- done + b
  }
  p <- do.call(rbind, strsplit(ck, "|", fixed = TRUE))
  data.frame(cut = p[, 1], bucket = p[, 2], team_games = tgames, possessions = colSums(nm), points = colSums(pm),
             q4_ppp = est, q4_lo = apply(bs, 2, function(v) q95(v)[1]), q4_hi = apply(bs, 2, function(v) q95(v)[2]),
             q13_same_games_ppp = est13, q13_lo = apply(bs13, 2, function(v) q95(v)[1]), q13_hi = apply(bs13, 2, function(v) q95(v)[2]),
             stringsAsFactors = FALSE)
}

analyse <- function(tg, label, curves = TRUE) {
  set.seed(SEED)
  reg <- tg[tg$season_type == 2L, , drop = FALSE]
  reg <- attach_opp(reg, opp_table(reg))
  reg <- add_halves(reg)
  cells <- add_oddeven(assign_cells(reg, EDGES))
  cellkey <- paste(cells$cut, cells$bucket, sep = "|")
  cell_list <- c(sort(unique(cellkey)), "all|ALL")
  stab <- list(); curv <- list(); vs <- list(); gts <- list(); est2 <- list()
  for (ck in cell_list) {
    x <- if (ck == "all|ALL") { y <- cells[cells$cut == "all", ]; y$bucket <- "ALL"; y } else cells[cellkey == ck, ]
    p <- strsplit(ck, "|", fixed = TRUE)[[1]]
    for (sp in c("half_date", "half_oddeven")) {
      if (ck == "all|ALL" && sp == "half_oddeven") {
        # odd/even must be recomputed over all of the team-season's games
        x$cell_k <- ave(seq_len(nrow(x)), paste(x$season, x$team), FUN = seq_along)
        x <- x[order(x$season, x$team, x$game_date, x$game_id), ]
        x$cell_k <- ave(seq_len(nrow(x)), paste(x$season, x$team), FUN = seq_along)
        x$half_oddeven <- ifelse(x$cell_k %% 2 == 1, "A", "B")
      }
      r <- split_r(x, sp)
      r$cut <- p[1]; r$bucket <- p[2]; r$split <- ifelse(sp == "half_date", "first_vs_second_half", "odd_vs_even")
      stab[[length(stab) + 1]] <- r
      if (curves) {
        cr <- curve_r(x, sp, if (sp == "half_date") "sched_k" else "cell_k")
        if (!is.null(cr)) { cr$cut <- p[1]; cr$bucket <- p[2]; cr$split <- r$split[1]; curv[[length(curv) + 1]] <- cr }
      }
      # garbage-time sensitivity on net
      for (g in c("wider", "narrower")) {
        rg <- split_r(x, sp, gt = g, boot = 200)
        rg <- rg[rg$measure %in% c("off", "def", "net"), ]
        rg$cut <- p[1]; rg$bucket <- p[2]; rg$split <- r$split[1]; rg$garbage_rule <- g
        gts[[length(gts) + 1]] <- rg
      }
    }
    v <- lapply(c("off", "def", "net"), function(ms) c(cut = p[1], bucket = p[2], measure = ms, variance_split(x, ms)))
    vs <- c(vs, v)
  }
  stab <- do.call(rbind, stab); stab$tier <- tier(stab$r)
  # second derivation: possessions from the estimate, net, full halves, all games pooled
  x <- cells[cells$cut == "all", ]; x$bucket <- "ALL"
  x$off_poss_q4_main <- x$off_est_fga_q4 + 0.44 * x$off_est_fta_q4 + x$off_est_tov_q4 - x$off_est_orb_q4
  x$def_poss_q4_main <- x$def_est_fga_q4 + 0.44 * x$def_est_fta_q4 + x$def_est_tov_q4 - x$def_est_orb_q4
  x$off_pts_q4_main <- x$off_pts_q4_all; x$def_pts_q4_main <- x$def_pts_q4_all   # estimate path ignores garbage time
  est2 <- rbind(cbind(split_r(x, "half_date", boot = 200), split = "first_vs_second_half"))
  # verdicts on net
  verd <- do.call(rbind, lapply(split(stab[stab$measure == "net", ], paste(stab$cut[stab$measure == "net"], stab$bucket[stab$measure == "net"])), function(z) {
    th <- z$tier[z$split == "first_vs_second_half"]; to <- z$tier[z$split == "odd_vs_even"]
    agree <- identical(th, to)
    low <- c(th, to)[which.min(tier_rank(c(th, to)))]
    data.frame(cut = z$cut[1], bucket = z$bucket[1],
               r_first_vs_second = z$r[z$split == "first_vs_second_half"], units_first_vs_second = z$units[z$split == "first_vs_second_half"],
               r_odd_even = z$r[z$split == "odd_vs_even"], units_odd_even = z$units[z$split == "odd_vs_even"],
               tier_first_vs_second = th, tier_odd_even = to,
               verdict = if (agree) th else paste0(low, " (checks disagree)"), stringsAsFactors = FALSE)
  }))
  list(label = label, seasons = sort(unique(reg$season)), team_games = nrow(reg),
       league = league_cells(cells), stability = stab, curves = if (length(curv)) do.call(rbind, curv) else NULL,
       variance_split = do.call(rbind, lapply(vs, as.data.frame)), garbage_sensitivity = do.call(rbind, gts),
       second_derivation_estimated_possessions = est2, verdicts = verd,
       teams = team_table(cells), cells = cells)
}

load_tg <- function(seasons) {
  do.call(rbind, lapply(seasons, function(s) {
    f <- file.path(Q4_DIR, sprintf("tg_%d.rds", s))
    if (!file.exists(f)) {
      r <- derive_season(s)
      saveRDS(list(tg = r$tg, bad = r$bad, check = r$check), f)
    }
    readRDS(f)$tg
  }))
}

if (PHASE == "fit") {
  FIT <- as.integer(RULES$seasons$usable_fit)
  if (any(FIT %in% c(HOLDOUT, CURRENT))) stop("holdout season in the fit list")
  tg <- load_tg(FIT)
  res <- analyse(tg, "fit")
  # postseason: league Q4 figures only
  post <- tg[tg$season_type == 3L, ]
  res$postseason <- list(team_games = nrow(post), games = nrow(post) / 2,
                         q4_ppp = sum(post$off_pts_q4_main) / sum(post$off_poss_q4_main),
                         possessions = sum(post$off_poss_q4_main),
                         note = "league-level only; per team-season the postseason has too few games for a split-half check")
  # sensitivity: 2019-20 is not in the fit set (dropped by rule); no with/without run
  saveRDS(res, file.path(Q4_DIR, "fit_objects.rds"))
  write.csv(res$teams, file.path(OUT, "fourth_quarter_team_seasons.csv"), row.names = FALSE)
  out <- list(issue = 556L, phase = "fit", skill = "stat-study v1.2", seed = SEED, n_boot = N_BOOT,
              rules_file = RULES_JSON, rules_generated_at = RULES$generated_at,
              generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
              settings = list(fit_seasons = FIT, edges = EDGES, garbage_main = GARBAGE_RULES$main,
                              min_games_half = MIN_GAMES_HALF, min_units = MIN_UNITS),
              audit = list(download_manifest = if (file.exists(file.path(Q4_DIR, "manifest.csv"))) read.csv(file.path(Q4_DIR, "manifest.csv")) else NULL,
                           data_checks = RULES$data_checks),
              results = res[c("seasons", "team_games", "league", "stability", "curves", "variance_split",
                              "garbage_sensitivity", "second_derivation_estimated_possessions", "verdicts", "postseason")],
              runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  write(toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), RES_JSON)
  message("fit results written")
  quit(status = 0)
}

if (PHASE == "holdout") {
  if (!file.exists(RES_JSON)) stop("fit results missing")
  if (file.exists(HOLD_JSON)) stop("holdout already scored; it is scored once. Remove nothing; report instead.")
  checks <- list()
  for (s in c(HOLDOUT, CURRENT)) {
    r <- derive_season(s)
    checks[[as.character(s)]] <- r$check
    saveRDS(list(tg = r$tg, bad = r$bad, check = r$check), file.path(Q4_DIR, sprintf("tg_%d.rds", s)))
    saveRDS(r$q4plays, file.path(Q4_DIR, sprintf("q4plays_%d.rds", s)))
  }
  tgH <- load_tg(HOLDOUT)
  # hand-check sample for the holdout seasons: 30 fourth quarters, seeded
  set.seed(SEED + 1L)
  hg <- sample(unique(tgH$game_id[tgH$season_type == 2L]), 30)
  hp <- do.call(rbind, lapply(HOLDOUT, function(s) { p <- readRDS(file.path(Q4_DIR, sprintf("q4plays_%d.rds", s))); p[p$game_id %in% hg, ] }))
  write.csv(hp, file.path(OUT, "fourth_quarter_handcheck_holdout_plays.csv"), row.names = FALSE)
  hs <- tgH[tgH$game_id %in% hg & tgH$home, c("season", "game_id", "game_date", "team", "opp", "margin_q4_start",
                                               "gt_main_start_secs", "off_poss_q4_all", "def_poss_q4_all")]
  names(hs) <- c("season", "game_id", "game_date", "home", "away", "home_margin_q4_start", "garbage_main_from_secs",
                 "home_q4_possessions", "away_q4_possessions")
  hs$bucket <- fq_bucket(hs$home_margin_q4_start, EDGES)
  write.csv(hs, file.path(OUT, "fourth_quarter_handcheck_holdout_games.csv"), row.names = FALSE)
  pooled <- analyse(tgH, "holdout_pooled", curves = FALSE)
  per <- lapply(HOLDOUT, function(s) analyse(tgH[tgH$season == s, ], sprintf("holdout_%d", s), curves = FALSE))
  # season in progress: descriptive only, all games, never fitted
  tgC <- load_tg(CURRENT)
  regC <- tgC[tgC$season_type == 2L, ]
  regC <- attach_opp(regC, opp_table(regC))
  cur <- summarise_units(regC, regC$team)
  names(cur)[1] <- "team"
  write.csv(rbind(cbind(set = "holdout", pooled$teams), do.call(rbind, lapply(per, function(p) cbind(set = p$label, p$teams)))),
            file.path(OUT, "fourth_quarter_holdout_team_seasons.csv"), row.names = FALSE)
  write.csv(cur, file.path(OUT, "fourth_quarter_2026_27_in_progress.csv"), row.names = FALSE)
  strip <- function(a) a[c("label", "seasons", "team_games", "league", "stability", "variance_split", "garbage_sensitivity",
                           "second_derivation_estimated_possessions", "verdicts")]
  out <- list(issue = 556L, phase = "holdout", skill = "stat-study v1.2", seed = SEED, n_boot = N_BOOT,
              rules_generated_at = RULES$generated_at, generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
              audit = list(data_checks = checks),
              pooled = strip(pooled), per_season = lapply(per, strip),
              in_progress = list(season = CURRENT, through = format(max(regC$game_date)), team_games = nrow(regC),
                                 note = "shown only; never fitted"),
              runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  write(toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), HOLD_JSON)
  message("holdout scored once")
}
