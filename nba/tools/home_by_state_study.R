# ==============================================================================
# tools/home_by_state_study.R - where in a game does NBA home advantage show up?
# By quarter, by margin at the start of a quarter, and close and late.
# (NBA_analytics#564; skill stat-study v1.2; rules docs/research/home_by_state_rules.md)
#
# Research only. Reads play-by-play read-only; writes only cache/hbs/ (gitignored)
# and docs/research/home_by_state_*. Nothing here feeds the pipeline or the site.
#
# Seed 564. Data: #556's download (HBS_Q4_CACHE, default the fourth-quarter-556
# worktree's cache/q4, read with readRDS only, md5 checked against its manifest)
# and the project cache for 2025-26 and 2026-27 (HBS_SHARED_CACHE). No download.
#
# Usage: Rscript tools/home_by_state_study.R      (from the repo root)
#   HBS_N_BOOT        resamples (default 1000)
#   HBS_SEASONS       comma list of end years to limit a smoke run
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
source("pbp_cache_utils.R")
source("R/live_possession.R")
source("R/fourth_quarter.R")
source("R/home_by_state.R")

SEED <- 564L
N_BOOT <- as.integer(Sys.getenv("HBS_N_BOOT", "1000"))
Q4_CACHE <- Sys.getenv("HBS_Q4_CACHE", file.path("..", "fourth-quarter-556", "cache", "q4"))
SHARED <- Sys.getenv("HBS_SHARED_CACHE", file.path("..", "..", "cache"))
WORK <- file.path("cache", "hbs")
OUT <- file.path("docs", "research")
dir.create(WORK, recursive = TRUE, showWarnings = FALSE)
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
t_start <- Sys.time()

OLDER <- c(2007:2012, 2014L, 2018L, 2019L, 2021:2024)   # the 13 usable #556 fit seasons (end years)
HOLDOUT <- c(2025L, 2026L)
CURRENT <- 2027L
SEASONS <- c(OLDER, HOLDOUT, CURRENT)
lim <- Sys.getenv("HBS_SEASONS", "")
if (nzchar(lim)) SEASONS <- intersect(SEASONS, as.integer(strsplit(lim, ",")[[1]]))
GARBAGE_MAIN <- c(25, 20, 15)
BUCKET_EDGES <- FQ_BUCKET_EDGES           # 5, 10, 15 -> 0-5, 6-10, 11-15, 16+
SMALL_GAMES <- 300L
# HBS_PLAY_ASSIGN=literal: sensitivity run (rules-literal play assignment, margin fix only);
# writes only docs/research/home_by_state_sensitivity_literal.json.
PLAY_ASSIGN <- Sys.getenv("HBS_PLAY_ASSIGN", "final")
stopifnot(PLAY_ASSIGN %in% c("final", "literal"))
MIN_UNITS <- 30L; BAR_RANK <- 0.7; BAR_EARLY <- 0.5
stopifnot(identical(BUCKET_EDGES, c(5, 10, 15)))

# ---- Loading (read-only) -------------------------------------------------------------
manifest <- local({
  p <- file.path(Q4_CACHE, "manifest.csv")
  if (!file.exists(p)) stop("missing ", p)
  read.csv(p, stringsAsFactors = FALSE)
})
rules556 <- fromJSON(Sys.getenv("HBS_556_RULES", file.path("..", "fourth-quarter-556", "docs", "research",
                                                         "fourth_quarter_rules.json")), simplifyVector = FALSE)
load_season <- function(s) {
  if (s %in% c(2026L, 2027L)) {
    path <- file.path(SHARED, sprintf("nba_pbp_%d.rds", s))
    if (!file.exists(path)) stop("missing project cache file ", path)
    return(list(df = as.data.frame(readRDS(path)), source = sprintf("project cache nba_pbp_%d.rds (read-only)", s),
                md5 = unname(tools::md5sum(path)), md5_manifest = NA_character_))
  }
  path <- file.path(Q4_CACHE, sprintf("pbp_%d.rds", s))
  if (!file.exists(path)) stop("missing ", path)
  # The manifest holds the download-time md5; #556's loader then re-saved each file in
  # play order, and recorded that as-checked md5 in fourth_quarter_rules.json (#559 checks
  # the same). Fit seasons must equal it; 2024-25 has no recorded as-checked md5.
  md5 <- unname(tools::md5sum(path))
  want <- rules556$data_checks[[as.character(s)]]$md5
  if (s %in% OLDER && (is.null(want) || !identical(md5, want))) stop(sprintf("md5 of %s differs from #556 rules", path))
  list(df = as.data.frame(readRDS(path)), source = sprintf("#556 cache/q4/pbp_%d.rds (read-only)", s),
       md5 = md5, md5_as_checked_in_556 = if (is.null(want)) NA_character_ else want,
       md5_download_manifest = manifest$md5[manifest$season == s])
}

NEED <- c("game_id", "game_date", "season_type", "period_number", "clock_display_value", "home_score",
          "away_score", "type_text", "team_id", "home_team_id", "away_team_id", "home_team_abbrev",
          "away_team_abbrev", "shooting_play", "scoring_play", "score_value", "game_play_number")
NO_ACTOR <- c("End Period", "End Game", "Timeout", "Official Timeout", "Short Timeout", "Full Timeout",
              "Start Period", "Start Game", "")
VARS <- c("n", "hp", "ap", "hpo", "apo", "hf", "af", "hpf", "apf")

# ---- One season: #556 game checks, then per-game cell sums --------------------------
derive_season <- function(s) {
  ld <- load_season(s)
  d <- ld$df
  chk <- list(season = s, source = ld$source, md5 = ld$md5, md5_as_checked_in_556 = ld$md5_as_checked_in_556,
              md5_download_manifest = ld$md5_download_manifest, rows_in = nrow(d))
  miss_cols <- setdiff(NEED, names(d))
  if (length(miss_cols)) stop(sprintf("season %d missing columns: %s", s, paste(miss_cols, collapse = ",")))
  if (!"text" %in% names(d)) d$text <- NA_character_
  d <- pbp_apply_play_order(d, tag = sprintf("HBS %d", s))
  for (cl in c("game_id", "team_id", "home_team_id", "away_team_id")) d[[cl]] <- .pbp_as_character(d[[cl]])
  d$type_text <- as.character(d$type_text); d$type_text[is.na(d$type_text)] <- ""
  d$season_type <- as.integer(d$season_type)
  gst <- d[!duplicated(d$game_id), c("game_id", "season_type")]
  chk$games_by_season_type <- as.list(table(gst$season_type))
  d <- d[d$season_type %in% c(2L, 3L), , drop = FALSE]
  exact_dup <- duplicated(d[, NEED])
  chk$duplicate_rows_exact_dropped <- sum(exact_dup)
  d <- d[!exact_dup, , drop = FALSE]
  chk$duplicate_keys_not_exact <- sum(duplicated(paste(d$game_id, d$game_play_number)))
  d <- d[order(d$game_id, d$game_play_number), , drop = FALSE]
  rownames(d) <- NULL
  for (cl in c("game_id", "game_date", "period_number", "home_score", "away_score", "clock_display_value",
               "home_team_id", "away_team_id", "home_team_abbrev", "away_team_abbrev"))
    chk[[paste0("na_", cl)]] <- sum(is.na(d[[cl]]))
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
  last <- !duplicated(d$game_id, fromLast = TRUE)
  ftp <- startsWith(d$type_text, "Free Throw")
  sv <- ifelse(d$scoring_play & ftp, 1, ifelse(d$scoring_play & !is.na(d$score_value), d$score_value, 0))
  sp <- rowsum(cbind(h = sv * (d$side %in% "home"), a = sv * (d$side %in% "away")), d$game_id)
  fin <- data.frame(game_id = d$game_id[last], fh = d$home_score[last], fa = d$away_score[last], stringsAsFactors = FALSE)
  fin$sh <- sp[fin$game_id, "h"]; fin$sa <- sp[fin$game_id, "a"]
  fin$mismatch <- is.na(fin$fh) | is.na(fin$fa) | fin$fh != fin$sh | fin$fa != fin$sa
  side_share <- tapply(!is.na(d$side[actor]), d$game_id[actor], mean)
  low_side <- names(side_share)[side_share < 0.9]
  per_max <- tapply(d$period_number, d$game_id, max)
  per_min <- tapply(d$period_number, d$game_id, function(p) length(intersect(1:4, p)))
  short <- names(per_min)[per_min < 4]
  bad <- data.frame(game_id = fin$game_id, finals = fin$mismatch, score_decrease = fin$game_id %in% d$game_id[dec],
                    team_ids = fin$game_id %in% low_side, short = fin$game_id %in% short, stringsAsFactors = FALSE)
  gm <- d[newg, c("game_id", "game_date", "season_type", "home_team_abbrev", "away_team_abbrev")]
  bad <- merge(bad, gm, by = "game_id")
  # non-league sides (All-Star, Rising Stars): fewer than 20 regular-season games
  reg_g <- gm[gm$season_type == 2L, ]
  cnt <- table(c(reg_g$home_team_abbrev, reg_g$away_team_abbrev))
  league <- names(cnt)[cnt >= 20]
  bad$non_league <- !(bad$home_team_abbrev %in% league & bad$away_team_abbrev %in% league)
  bad$any <- bad$finals | bad$score_decrease | bad$team_ids | bad$short | bad$non_league
  for (k in c("finals", "score_decrease", "team_ids", "short", "non_league", "any")) {
    chk[[paste0("regular_games_bad_", k)]] <- sum(bad[[k]] & bad$season_type == 2L)
    chk[[paste0("post_games_bad_", k)]] <- sum(bad[[k]] & bad$season_type == 3L)
  }
  chk$regular_games <- sum(gm$season_type == 2L); chk$post_games <- sum(gm$season_type == 3L)
  chk$dropped_regular_games_listed <- paste(head(with(bad[bad$any & bad$season_type == 2L, ],
    sprintf("%s %s %s@%s", game_id, game_date, away_team_abbrev, home_team_abbrev)), 25), collapse = "; ")
  chk$non_league_games <- paste(with(bad[bad$non_league, ], sprintf("%s %s %s@%s", game_id, game_date,
    away_team_abbrev, home_team_abbrev)), collapse = "; ")
  # comparability per regular-season game (fouls and free throws added for this study)
  reg <- d$season_type == 2L
  ng <- max(1, chk$regular_games)
  pf <- hbs_is_personal_foul(d$type_text)
  chk$per_game <- list(plays = sum(reg) / ng, free_throws = sum(reg & ftp) / ng,
                       personal_fouls = sum(reg & pf) / ng,
                       fouls_without_side = sum(reg & pf & is.na(d$side)) / ng,
                       free_throws_without_side = sum(reg & ftp & is.na(d$side)) / ng,
                       technical_plays = sum(reg & grepl("Technical", d$type_text)) / ng)
  ft_types <- table(d$type_text[reg & pf])
  chk$foul_types <- as.list(ft_types[order(-ft_types)])
  chk$ot_games_regular <- sum(per_max[gm$game_id[gm$season_type == 2L]] > 4, na.rm = TRUE)

  keep <- !d$game_id %in% bad$game_id[bad$any]
  d <- d[keep, , drop = FALSE]; dh <- dh[keep]; da <- da[keep]
  rownames(d) <- NULL
  n <- nrow(d)
  ftp <- startsWith(d$type_text, "Free Throw")
  newg <- c(TRUE, d$game_id[-1] != d$game_id[-n])
  dh[is.na(dh)] <- 0; da[is.na(da)] <- 0
  d$margin_before <- c(0, d$home_score[-n] - d$away_score[-n]); d$margin_before[newg] <- 0
  d$secs <- fq_clock_secs(d$clock_display_value)
  chk$na_clock_parse_q4_ot <- sum(is.na(d$secs) & d$period_number >= 4)
  d$state <- fq_states(d$game_id, d$type_text, d$side, d$shooting_play, d$scoring_play)
  q4 <- d$period_number == 4
  gt <- rep(FALSE, n)
  gt[q4] <- fq_garbage(d$game_id[q4], abs(d$margin_before[q4]), d$secs[q4], GARBAGE_MAIN)
  ps <- fq_possessions(d$game_id, d$period_number, d$state, d$type_text, d$side)
  ip <- hbs_in_progress(d$game_id, d$period_number, ps$row)
  chk$plays_before_first_possession_in_period <- sum(is.na(ip))
  # A handover row (non-implicit possession start) is the last play of the previous
  # possession: its points, free throws and fouls go there (hbs_play_row). Fixed with
  # the margin after the round-1 hand-check; see the write-up.
  handover <- seq_len(n) %in% ps$row[!ps$implicit]
  implicit_row <- seq_len(n) %in% ps$row[ps$implicit]
  pr <- if (PLAY_ASSIGN == "literal") ip else hbs_play_row(d$game_id, d$period_number, ip, handover & !implicit_row)
  chk$handover_rows_without_earlier_possession <- sum(handover & !implicit_row & is.na(pr))
  r <- ifelse(is.na(pr), seq_len(n), pr)          # row that classifies each play
  margin_after <- d$home_score - d$away_score
  # margin before the possession's first play: after its start row (see hbs_start_margin);
  # a play with no possession row classifies itself from the margin before it.
  m_cls <- if (PLAY_ASSIGN == "literal") {
    # SENSITIVITY (added after the third look): the rules' literal play assignment (a play,
    # its start row included, belongs to the possession in progress) with the margin fix only.
    ifelse(is.na(pr), d$margin_before, hbs_start_margin(d$margin_before[r], margin_after[r], implicit_row[r]))
  } else ifelse(is.na(pr) | implicit_row, d$margin_before, hbs_start_margin(d$margin_before[r], margin_after[r], implicit_row[r] & !handover[r]))
  qs <- hbs_quarter_start_margin(d$game_id, d$period_number, d$home_score, d$away_score)
  qkey <- paste(qs$game_id, qs$period)
  qmar <- qs$margin[match(paste(d$game_id, d$period_number), qkey)]
  cls <- data.frame(game_id = d$game_id, period = d$period_number,
                    q = hbs_quarter_label(d$period_number),
                    cl = hbs_is_close_late(d$period_number[r], d$secs[r], m_cls),
                    gt = gt[r], qmar = qmar, mcls = m_cls, stringsAsFactors = FALSE)
  pf2 <- hbs_is_personal_foul(d$type_text) & !d$type_text %in% c("Offensive Foul Turnover", "No Foul")
  # play-level values and possession-start values, in one long table
  E <- cbind(cls,
             hp = dh, ap = da,
             hpo = 0, apo = 0,
             hf = as.numeric(ftp & d$side %in% "home"), af = as.numeric(ftp & d$side %in% "away"),
             hpf = as.numeric(hbs_is_personal_foul(d$type_text) & d$side %in% "home"),
             apf = as.numeric(hbs_is_personal_foul(d$type_text) & d$side %in% "away"),
             # ADDED AFTER THE RULES (decides nothing): the rules' foul test also counts
             # "Offensive Foul Turnover" (the turnover row ESPN logs beside an "Offensive Foul"
             # row) and "No Foul". pf2 drops those two types.
             hpf2 = as.numeric(pf2 & d$side %in% "home"), apf2 = as.numeric(pf2 & d$side %in% "away"))
  P <- E[ps$row, , drop = FALSE]
  P$mcls <- hbs_start_margin(d$margin_before[ps$row], margin_after[ps$row], ps$implicit)
  P$cl <- hbs_is_close_late(d$period_number[ps$row], d$secs[ps$row], P$mcls)
  P$gt <- gt[ps$row]
  P[, c("hp", "ap", "hf", "af", "hpf", "apf", "hpf2", "apf2")] <- 0
  P$hpo <- as.numeric(ps$side == "home"); P$apo <- as.numeric(ps$side == "away")
  E <- rbind(E, P)
  games <- gm[gm$game_id %in% unique(d$game_id), ]
  games$season <- s
  games$game_date <- as.character(as.Date(games$game_date))
  ids <- games$game_id
  vals <- c("hp", "ap", "hpo", "apo", "hf", "af", "hpf", "apf", "hpf2", "apf2")
  cell <- function(mask) {
    m <- rowsum(as.matrix(E[mask, vals]), E$game_id[mask])
    out <- matrix(0, length(ids), length(vals), dimnames = list(ids, vals))
    out[rownames(m), ] <- m
    cbind(n = as.numeric(out[, "hpo"] + out[, "apo"] > 0), out)
  }
  cells <- list()
  absb <- fq_bucket(E$qmar, BUCKET_EDGES)
  sideb <- ifelse(E$qmar > 0, "home_ahead", ifelse(E$qmar < 0, "road_ahead", "tied"))
  for (mode in c("drop", "keep")) {
    use <- if (mode == "drop") !E$gt else rep(TRUE, nrow(E))
    for (q in c("Q1", "Q2", "Q3", "Q4", "OT")) cells[[paste0(q, "|", mode)]] <- cell(use & E$q == q)
    cells[[paste0("GAME|", mode)]] <- cell(use)
    cells[[paste0("CL|", mode)]] <- cell(use & E$cl)
    cells[[paste0("REST|", mode)]] <- cell(use & !E$cl)
    # ADDED AFTER THE RULES (decides nothing): close and late split by who led when the
    # possession started, to show how much of the close-and-late figure is the leader's.
    for (sb in c("home_ahead", "road_ahead", "tied"))
      cells[[sprintf("CLL %s|%s", sb, mode)]] <- cell(use & E$cl & sign(E$mcls) == c(home_ahead = 1, road_ahead = -1, tied = 0)[[sb]])
    for (q in c("Q2", "Q3", "Q4")) for (b in c("0-5", "6-10", "11-15", "16+")) {
      cells[[sprintf("B%s %s|%s", q, b, mode)]] <- cell(use & E$q == q & absb == b)
      for (sb in c("home_ahead", "road_ahead", "tied")) {
        if (sb == "tied" && b != "0-5") next
        cells[[sprintf("B%s %s %s|%s", q, b, sb, mode)]] <- cell(use & E$q == q & absb == b & sideb == sb)
      }
    }
  }
  X <- do.call(cbind, lapply(names(cells), function(k) { m <- cells[[k]]; colnames(m) <- paste0(k, "::", colnames(m)); m }))
  X <- cbind(X, "ALL::n" = 1)
  chk$games_kept_regular <- sum(games$season_type == 2L); chk$games_kept_post <- sum(games$season_type == 3L)
  chk$possessions_total <- nrow(ps)
  chk$cl_possessions <- sum(P$cl); chk$garbage_possessions <- sum(P$gt)
  chk$q4_na_secs_possession_starts <- sum(is.na(d$secs[ps$row]) & d$period_number[ps$row] == 4)
  # hand-check pool: close-and-late window plays (Q4 from 5:30 left, and OT)
  win <- (d$period_number == 4 & !is.na(d$secs) & d$secs <= 330) | d$period_number > 4
  hp_cols <- c("game_id", "game_date", "away_team_abbrev", "home_team_abbrev", "period_number", "game_play_number",
               "clock_display_value", "home_score", "away_score", "type_text", "text", "side", "state")
  hpool <- d[win & d$season_type == 2L, hp_cols]
  hpool$cl_possession <- cls$cl[win & d$season_type == 2L]
  st_h <- tabulate(ps$row[ps$side == "home"], n); st_a <- tabulate(ps$row[ps$side == "away"], n)
  hpool$poss_start_home <- st_h[win & d$season_type == 2L]; hpool$poss_start_away <- st_a[win & d$season_type == 2L]
  hpool$season <- s
  list(check = chk, games = games, X = X, hpool = hpool)
}

# ---- Run seasons ----------------------------------------------------------------------
set.seed(SEED)
checks <- list(); Gs <- list(); Xs <- list(); pools <- list()
for (s in SEASONS) {
  t0 <- Sys.time()
  r <- derive_season(s)
  checks[[as.character(s)]] <- r$check
  Gs[[as.character(s)]] <- r$games; Xs[[as.character(s)]] <- r$X
  if (s != CURRENT) pools[[as.character(s)]] <- r$hpool
  message(sprintf("%d: regular kept %d, post kept %d, dropped %d (%.0fs)", s, r$check$games_kept_regular,
                  r$check$games_kept_post, r$check$regular_games_bad_any, as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  rm(r); invisible(gc())
}
cols <- Reduce(intersect, lapply(Xs, colnames))
if (any(vapply(Xs, function(x) ncol(x) != length(cols), TRUE))) stop("cell columns differ across seasons")
G <- do.call(rbind, Gs); X <- do.call(rbind, lapply(Xs, function(x) x[, cols]))
rownames(G) <- NULL
if (anyDuplicated(G$game_id)) stop("duplicate game ids across seasons")
if (PLAY_ASSIGN == "final") saveRDS(list(G = G, X = X), file.path(WORK, "games_cells.rds"))
pool <- do.call(rbind, pools)

# ---- Statistics from summed columns ------------------------------------------------------
cell_names <- unique(sub("::.*$", "", cols)); cell_names <- setdiff(cell_names, "ALL")
# The statistics path lives in R/home_by_state.R (hbs_stat_fun, hbs_boot_draws,
# hbs_summarise_group, hbs_compare, hbs_team_rel) so tests/test_home_by_state.R can run it.
summarise_group <- function(rows, label, dates = TRUE)
  hbs_summarise_group(X, G, rows, label, cell_names, N_BOOT, SMALL_GAMES, dates)

reg <- G$season_type == 2L
groups <- list(
  older13 = which(reg & G$season %in% OLDER),
  older12_no_2020_21 = which(reg & G$season %in% setdiff(OLDER, 2021L)),
  s2020_21 = which(reg & G$season == 2021L),
  holdout = which(reg & G$season %in% HOLDOUT),
  s2024_25 = which(reg & G$season == 2025L),
  s2025_26 = which(reg & G$season == 2026L),
  s2026_27_in_progress = which(reg & G$season == CURRENT),
  post_older13 = which(!reg & G$season %in% OLDER),
  post_holdout = which(!reg & G$season %in% HOLDOUT))
res <- list()
for (k in names(groups)) {
  set.seed(SEED)
  message("bootstrap ", k)
  res[[k]] <- summarise_group(groups[[k]], k)
}
# per season (game bootstrap only)
per_season <- list()
for (s in intersect(SEASONS, c(OLDER, HOLDOUT, CURRENT))) {
  set.seed(SEED + s)
  rr <- summarise_group(which(reg & G$season == s), as.character(s), dates = FALSE)
  if (!is.null(rr)) per_season[[as.character(s)]] <- rr$table
}

# home win share per group (context; the home-advantage-561 study owns this figure)
home_win <- function(rows) hbs_home_win(X, rows)
# NB: GAME|keep sums points on plays; game totals equal final scores for kept games.

# ---- Season comparisons: holdout and 2026-27 minus older, per quarter and CL -------------
cmp_keys <- as.vector(outer(c("Q1", "Q2", "Q3", "Q4", "OT", "GAME", "CL", "REST", "CL_minus_REST"),
                            c("|drop::per100", "|keep::per100", "|drop::per_game", "|drop::fta_per_game",
                              "|drop::pf_per_game", "|drop::pf2_per_game"), paste0))
cmp_keys <- intersect(cmp_keys, colnames(res$older13$draws$game))
compare <- function(a, b) hbs_compare(res, a, b, cmp_keys)
comparisons <- rbind(compare("holdout", "older13"), compare("s2026_27_in_progress", "older13"),
                     compare("holdout", "older12_no_2020_21"), compare("s2020_21", "older12_no_2020_21"))
# ADDED AFTER THE THIRD LOOK (review of PR #577): quarters against each other, paired within a group
qpairs <- combn(paste0("Q", 1:4, "|drop::per100"), 2)
comparisons <- rbind(comparisons, do.call(rbind, lapply(c("older13", "holdout"), function(gname)
  do.call(rbind, lapply(seq_len(ncol(qpairs)), function(j) hbs_compare_within(res[[gname]], gname, qpairs[1, j], qpairs[2, j]))))))

if (PLAY_ASSIGN == "literal") {
  keys <- c("CL|drop::per100", "CL|keep::per100", "REST|drop::per100", "REST|keep::per100",
            "CL_minus_REST|drop::per100", "CL_minus_REST|keep::per100",
            "CL|drop::fta_per100", "CL|drop::pf_per100", "CL|drop::pf2_per100",
            "REST|drop::fta_per100", "REST|drop::pf_per100", "REST|drop::pf2_per100")
  # round-2 hand-check games: close-and-late points (garbage kept) under this assignment
  r2p_l <- file.path(OUT, "home_by_state_round2_handcheck_plays.csv")
  pick2_l <- sort(unique(as.character(read.csv(r2p_l, colClasses = "character")$game_id)))
  cl2_l <- X[match(pick2_l, G$game_id), c("CL|keep::hpo", "CL|keep::apo", "CL|keep::hp", "CL|keep::ap"), drop = FALSE]
  r2_lit <- data.frame(game_id = pick2_l, event_home_poss = cl2_l[, 1], event_road_poss = cl2_l[, 2],
                       event_home_pts = cl2_l[, 3], event_road_pts = cl2_l[, 4], stringsAsFactors = FALSE)
  sens <- list(settings = list(play_assign = "literal", seed = SEED, n_boot = N_BOOT,
                               source_commit = tryCatch(system("git rev-parse HEAD", intern = TRUE), error = function(e) NA)),
               groups = lapply(res[c("older13", "holdout", "s2026_27_in_progress")], function(r) r$table[r$table$key %in% keys, ]),
               comparisons = comparisons[comparisons$comparison %in% c("holdout minus older13", "holdout minus older12_no_2020_21") &
                                         comparisons$key %in% keys, ],
               round2_stretches = r2_lit)
  writeLines(toJSON(sens, auto_unbox = TRUE, digits = 6, na = "null", pretty = TRUE),
             file.path(OUT, "home_by_state_sensitivity_literal.json"))
  message("sensitivity done")
  quit(save = "no", status = 0)
}

# ---- Per-team reliability of close-and-late home-minus-road (skill section 5) -----------------
team_rel <- function(cellk, label)
  hbs_team_rel(X, G, which(reg & G$season %in% OLDER), cellk, label, SEED, MIN_UNITS, BAR_RANK, BAR_EARLY)
reliability <- list(close_late = team_rel("CL|drop", "close and late (garbage dropped)"),
                    whole_game = team_rel("GAME|drop", "whole game, for comparison (garbage dropped)"))

# ---- Hand-check sample -----------------------------------------------------------------------
set.seed(SEED)
elig <- unique(pool$game_id[pool$cl_possession])
elig <- intersect(elig, G$game_id[reg])
pick <- sort(sample(elig, 30))
hc <- pool[pool$game_id %in% pick, ]
hc <- hc[order(hc$game_id, hc$period_number, hc$game_play_number), ]
# round-1 files are frozen (home_by_state_round1_*); not rewritten
hcs <- do.call(rbind, lapply(pick, function(gid) {
  x <- hc[hc$game_id == gid & hc$cl_possession, ]
  data.frame(game_id = gid, season = x$season[1], game = paste(x$away_team_abbrev[1], "at", x$home_team_abbrev[1]),
             date = as.character(x$game_date[1]),
             event_home_poss = sum(x$poss_start_home), event_road_poss = sum(x$poss_start_away),
             stringsAsFactors = FALSE)
}))
cl_pts <- X[match(hcs$game_id, G$game_id), c("CL|drop::hp", "CL|drop::ap", "CL|drop::hpo", "CL|drop::apo")]
hcs$event_home_pts <- cl_pts[, 1]; hcs$event_road_pts <- cl_pts[, 2]
hcs$cells_home_poss <- cl_pts[, 3]; hcs$cells_road_poss <- cl_pts[, 4]


# Round 2 (after the margin fix): a fresh seeded sample, excluding round-1 games.
r1 <- file.path(OUT, "home_by_state_round1_handcheck_stretches.csv")
r1_ids <- if (file.exists(r1)) as.character(read.csv(r1, colClasses = "character")$game_id) else character(0)
r2p <- file.path(OUT, "home_by_state_round2_handcheck_plays.csv")
if (file.exists(r2p)) {
  # frozen: the round-2 sample was drawn (seed 5642) by the run before the play-row fix
  pick2 <- sort(unique(as.character(read.csv(r2p, colClasses = "character")$game_id)))
} else {
  set.seed(SEED * 10L + 2L)
  pick2 <- sort(sample(setdiff(elig, r1_ids), 30))
  hc2 <- pool[pool$game_id %in% pick2, ]
  hc2 <- hc2[order(hc2$game_id, hc2$period_number, hc2$game_play_number), ]
  write.csv(hc2, r2p, row.names = FALSE)
}
cl2 <- X[match(pick2, G$game_id), c("CL|keep::hpo", "CL|keep::apo", "CL|keep::hp", "CL|keep::ap"), drop = FALSE]
hcs2 <- data.frame(game_id = pick2, event_home_poss = cl2[, 1], event_road_poss = cl2[, 2],
                   event_home_pts = cl2[, 3], event_road_pts = cl2[, 4], stringsAsFactors = FALSE)
r2s <- file.path(OUT, "home_by_state_round2_handcheck_stretches.csv")
write.csv(hcs2, if (file.exists(r2s)) file.path(OUT, "home_by_state_round2_handcheck_stretches_final.csv") else r2s,
          row.names = FALSE)

# ---- Write -------------------------------------------------------------------------------------
all_tab <- do.call(rbind, lapply(res, function(r) r$table))
ps_tab <- do.call(rbind, per_season)
write.csv(all_tab, file.path(OUT, "home_by_state_cells.csv"), row.names = FALSE)
write.csv(ps_tab, file.path(OUT, "home_by_state_per_season.csv"), row.names = FALSE)
write.csv(comparisons, file.path(OUT, "home_by_state_comparisons.csv"), row.names = FALSE)
src_commit <- tryCatch(system("git rev-parse HEAD", intern = TRUE), error = function(e) NA)
out <- list(
  settings = list(issue = 564, seed = SEED, n_boot = N_BOOT, skill = "stat-study v1.2", source_commit = src_commit,
                  older = OLDER, holdout = HOLDOUT, current = CURRENT, garbage_rule = GARBAGE_MAIN,
                  bucket_edges = BUCKET_EDGES, close_late = list(secs = HBS_CL_SECS, margin = HBS_CL_MARGIN),
                  run_started = format(t_start), run_seconds = as.numeric(difftime(Sys.time(), t_start, units = "secs"))),
  audit = list(checks = checks),
  results = list(
    home_wins = lapply(groups, home_win),
    groups = lapply(res, function(r) r$table[r$table$cell %in% c("Q1|drop", "Q2|drop", "Q3|drop", "Q4|drop", "OT|drop",
      "Q4|keep", "GAME|drop", "GAME|keep", "CL|drop", "CL|keep", "REST|drop", "REST|keep", "CL_minus_REST|drop",
      "CL_minus_REST|keep", "CLL home_ahead|drop", "CLL road_ahead|drop", "CLL tied|drop"), ]),
    comparisons = comparisons,
    reliability = reliability,
    handcheck_round1_sample_same = identical(sort(pick), sort(r1_ids)),
    handcheck_round2_stretches = hcs2))
writeLines(toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE),
           file.path(OUT, "home_by_state_study_results.json"))
message(sprintf("done in %.0fs", as.numeric(difftime(Sys.time(), t_start, units = "secs"))))
