# ==============================================================================
# tools/clutch_defense_reliability_study.R - split-half reliability of the clutch
# and defensive figures (kailot-harris/front-office#384)
#
# Rules (committed first): docs/research/clutch_defense_reliability_rules.md and .json.
# Reads only the files the rules list, checks their size and md5, fetches nothing.
# Writes docs/research/clutch_defense_reliability_study_results.json, the curve CSV
# and the hand-check list. Per-game tables are kept in CDR_CACHE.
#
# Usage: Rscript tools/clutch_defense_reliability_study.R
#   CDR_ROOT    workspace folder with the data (default ../..)
#   CDR_CACHE   folder for the per-game tables (default <root>/audit/rel-384)
#   CDR_N_BOOT  resamples (default 1000)
#   CDR_BUILD_ONLY=1  build and check the per-game tables, score nothing
#   CDR_REHEARSAL=1   walk through the whole script with every measured total
#               replaced by random numbers; writes to CDR_CACHE/rehearsal
# ==============================================================================
suppressMessages({library(jsonlite); library(dplyr); library(Matrix)})
T0 <- Sys.time()
OUT <- "docs/research"
RULES <- fromJSON(file.path(OUT, "clutch_defense_reliability_rules.json"), simplifyVector = FALSE)
ROOT <- Sys.getenv("CDR_ROOT", "../..")
CACHE <- Sys.getenv("CDR_CACHE", file.path(ROOT, "audit/rel-384"))
N_BOOT <- as.integer(Sys.getenv("CDR_N_BOOT", RULES$n_boot))
BUILD_ONLY <- identical(Sys.getenv("CDR_BUILD_ONLY"), "1")
REHEARSAL <- identical(Sys.getenv("CDR_REHEARSAL"), "1")
SEASONS <- unlist(RULES$seasons); LEFT_OUT <- 2020L; IN_PROGRESS <- 2026L   # as the rules, season_left_out and season_in_progress
OUT_WRITE <- if (REHEARSAL) file.path(CACHE, "rehearsal") else OUT
dir.create(OUT_WRITE, showWarnings = FALSE)
GRIDS <- lapply(RULES$grids, unlist)
MIN_PTS <- RULES$min_players_per_point

git <- function(...) system2("git", c(...), stdout = TRUE)
dirty <- git("status", "--porcelain", "--untracked-files=no")
if (length(dirty)) stop("Uncommitted changes to tracked files: ", paste(dirty, collapse = "; "))
SHA <- git("rev-parse", "HEAD")
audit_files <- lapply(RULES$data_files, function(f) {
  p <- file.path(ROOT, f$file)
  if (!file.exists(p)) stop("Missing data file ", f$file)
  if (file.size(p) != f$bytes || !identical(unname(tools::md5sum(p)), f$md5)) stop("Size or md5 differs from the rules for ", f$file)
  f[c("file", "bytes", "md5")]
})
DATA <- setNames(file.path(ROOT, vapply(RULES$data_files, `[[`, "", "file")), basename(vapply(RULES$data_files, `[[`, "", "file")))
source("R/clutch_defense_reliability.R"); source("R/atomic_write.R")
cfg <- new.env(); suppressMessages(sys.source("config.R", cfg))
TEAMS <- cdr_team(names(cfg$WNBA_TEAMS))

# ---- RAPM: the site's own model functions, sourced without running its fit -----
STUDY_WD <- getwd()
rapm_env <- new.env(); rapm_env$interactive <- function() TRUE; rapm_env$PROJECT_DIR <- STUDY_WD
suppressMessages(source("rapm_engine.R", local = rapm_env)); setwd(STUDY_WD)
fit_drapm <- function(poss) {
  dm <- rapm_env$build_possession_design_matrix(poss)
  beta <- rapm_env$solve_ridge_rapm(dm$X, dm$y, weights = dm$weights, lambda = cfg$RAPM_LAMBDA)
  np <- dm$n_players; ids <- as.character(dm$all_players); d <- -beta[(np + 1):(2 * np)] * 100
  n <- function(v) { v <- as.integer(v[ids]); v[is.na(v)] <- 0L; v }
  data.frame(pid = ids, drapm = d - mean(d), off = n(dm$off_counts), def = n(dm$def_counts), stringsAsFactors = FALSE)
}

# The files carry extra classes that data.frame code trips on.
plain <- function(x) { attributes(x) <- attributes(x)["names"]; as.data.frame(x, stringsAsFactors = FALSE) }
most <- function(x) names(which.max(table(x)))
is_regular <- function(id) substr(as.character(id), 1, 3) == "102"   # WNBA Stats regular-season game ids

build <- function() {
  # clutch: play-by-play and box scores, one id scheme
  e <- plain(readRDS(DATA[["wnba_espn_pbp_cache.rds"]])); b <- plain(readRDS(DATA[["player_box_scores_cache.rds"]]))
  b$team <- cdr_team(b$team_abbreviation); b$athlete_id <- as.character(b$athlete_id)
  e$home <- cdr_team(e$home_team_abbrev); e$away <- cdr_team(e$away_team_abbrev)
  wnba <- e$home %in% TEAMS & e$away %in% TEAMS; prod_plays <- cdr_clutch_plays(e[e$season == IN_PROGRESS, ])
  audit_e <- list(plays = nrow(e), games_other_teams = length(unique(e$game_id[!wnba])), duplicate_plays = sum(duplicated(e[c("game_id", "sequence_number")])))
  r <- e[wnba & e$season_type == 2, ]; br <- b[b$season_type == 2 & b$team %in% TEAMS & !is.na(b$minutes) & b$minutes > 0, ]
  pos <- tapply(b$athlete_position_abbreviation[b$team %in% TEAMS], b$athlete_id[b$team %in% TEAMS], most)
  plays <- cdr_clutch_plays(r); cl <- cdr_sum(plays, CDR_CLUTCH_COLS)
  played <- unique(data.frame(pid = br$athlete_id, game_id = as.character(br$game_id), ord = as.numeric(br$game_date), season = br$season, stringsAsFactors = FALSE))
  played <- played[played$game_id %in% r$game_id, ]; played$games <- 1
  i <- match(paste(played$pid, played$game_id), paste(cl$pid, cl$game_id)); played$pts <- cl$pts[i]; played$pts[is.na(played$pts)] <- 0
  cl$grp <- unname(pos[cl$pid]); played$grp <- unname(pos[played$pid])
  seas <- sort(unique(r$season)); shoot <- r$shooting_play %in% TRUE
  audit_c <- lapply(seas, function(s) { w <- r$season == s; z <- plays$season == s
    list(season = s, games = length(unique(r$game_id[w])), shooting_plays = sum(w & shoot), shooting_plays_without_player = sum(w & shoot & is.na(r$athlete_id_1)),
         clock_or_score_missing = sum(w & (is.na(r$period) | is.na(r$clock_minutes) | is.na(r$clock_seconds) | is.na(r$home_score) | is.na(r$away_score))),
         clutch_plays = sum(z), clutch_free_throws = sum(z) - sum(plays$fga[z]), clutch_free_throw_points_missing_in_feed = sum(plays$pts[z] - plays$raw_pts[z]),
         clutch_players = length(unique(plays$pid[z])), player_games = sum(played$season == s),
         clutch_player_games_without_box_score = sum(!paste(cl$pid, cl$game_id)[cl$season == s] %in% paste(played$pid, played$game_id)),
         clutch_player_games_without_position = sum(is.na(cl$grp[cl$season == s])),
         games_without_box_score = length(setdiff(unique(r$game_id[w]), br$game_id))) })
  late <- r[shoot & !is.na(r$athlete_id_1) & r$period >= 4, ]; late$clutch <- cdr_is_clutch(late)

  # defense: WNBA Stats possessions and shots, all seasons, playoffs too (the site pools them); split later
  z <- readRDS(DATA[["wnba_pbp_cache.rds"]]); q <- plain(z$possessions); pn <- plain(z$player_names)
  s <- plain(readRDS(DATA[["wnba_shots_cache.rds"]])); cw <- plain(readRDS(DATA[["player_id_crosswalk.rds"]]))
  box <- unique(data.frame(athlete_id = b$athlete_id, name = b$athlete_display_name, team = b$team, season = b$season, stringsAsFactors = FALSE))
  a <- unique(data.frame(pid = s$person_id, surname = s$player_name, tid = s$team_id, season = s$season, stringsAsFactors = FALSE))
  d <- unique(do.call(rbind, lapply(CDR_DEF, function(v) data.frame(pid = q[[v]], tid = q$defense_team_id, season = q$season)))); d <- d[!is.na(d$pid), ]
  d$surname <- pn$player_name[match(d$pid, pn$person_id)]
  seen <- unique(rbind(a, d[names(a)])); seen$team <- unname(CDR_TEAM_ID[as.character(seen$tid)]); seen <- seen[!is.na(seen$team) & !is.na(seen$surname), ]
  names_m <- cdr_match_names(seen, box)
  both <- merge(names_m[!is.na(names_m$athlete_id), ], data.frame(pid = as.character(cw$wnba_player_id), cw = as.character(cw$espn_athlete_id)), by = "pid"); both <- both[!is.na(both$cw), ]
  # five shooter positions from the box scores, as build_defense_dataset.R
  id <- b$athlete_id; p1 <- tapply(b$athlete_position_abbreviation, id, most); ast <- tapply(b$assists, id, mean, na.rm = TRUE); reb <- tapply(b$rebounds, id, mean, na.rm = TRUE)
  five <- ifelse(p1 == "G", ifelse(ast >= 3, "PG", "SG"), ifelse(p1 == "F", ifelse(reb <= 5, "SF", "PF"), "C"))
  s$season <- NULL; q$season.p <- q$season
  m <- cdr_match_shots(s, q); m$season <- m$season.p; sh <- as.character(m$person_id)
  m$spos <- unname(five[as.character(cw$espn_athlete_id)[match(sh, as.character(cw$wnba_player_id))]]); by_cw <- !is.na(m$spos); m$spos[!by_cw] <- "SF"
  m$npos <- unname(five[names_m$athlete_id[match(sh, names_m$pid)]])
  q$season <- q$season.p; g <- cdr_defense_games(m, q)
  g$grp <- unname(pos[names_m$athlete_id[match(g$pid, names_m$pid)]])
  tg <- cdr_team_games(m, q); tg$season <- q$season[match(tg$game_id, as.character(q$game_id))]
  rg <- is_regular(q$game_id); rm <- is_regular(m$game_id); miss5 <- rowSums(is.na(q[CDR_DEF])) > 0
  ss <- as.integer(paste0("20", substr(as.character(m$game_id), 4, 5)))
  audit_d <- lapply(sort(unique(q$season)), function(y) { w <- rg & q$season == y; v <- rm & ss == y
    list(season = y, games = length(unique(q$game_id[w])), possessions = sum(w), possessions_with_a_defender_missing = sum(w & miss5), shots = sum(v),
         shots_without_possession = sum(v & is.na(m$defense_team_id)), rim_shots = sum(v & m$shot_distance <= 4),
         shots_by_players_outside_crosswalk = sum(v & !by_cw), shots_without_name_match = sum(v & is.na(m$npos)),
         defender_games = sum(is_regular(g$game_id) & g$season == y), defender_games_without_position = sum(is_regular(g$game_id) & g$season == y & is.na(g$grp))) })
  fit_cols <- c("game_id", "season", paste0("off_player_", 1:5), CDR_DEF, setdiff(intersect(c("points", "count_as_possession", "offense_team_id", "defense_team_id"), names(q)), character(0)))
  shots_list <- m[rm & !is.na(m$defense_team_id), c("season", "game_id", "period", "clock", "sec_start", "start_sec", "end_sec", "person_id", "player_name", "shot_distance", "shot_result", "spos", "npos")]
  prod <- check_production(prod_plays, g, tg, m, q, cw)
  list(clutch = cl, played = played, defense = g[is_regular(g$game_id), ], team_games = tg[is_regular(tg$game_id), ], poss = q[rg, fit_cols],
       names = names_m, pos = pos, late = late[c("season", "game_id", "period", "clock_minutes", "clock_seconds", "home_score", "away_score", "type_text", "scoring_play", "score_value", "text", "clutch")],
       shots_list = shots_list, check = prod,
       audit = list(play_by_play = audit_e, clutch = audit_c, defense = audit_d, player_matching = c(list(players = nrow(names_m)), as.list(table(names_m$why)), list(also_in_crosswalk = nrow(both), agree = sum(both$athlete_id == both$cw)))))
}

# The tables summed over everything the site pools, against the site's published files.
check_production <- function(plays, g, tg, m, q, cw) {
  rd <- function(f) fromJSON(file.path("web/public/data", f), simplifyDataFrame = TRUE)
  cp <- rd("clutch_leverage_metrics.json"); cp <- cp[cp$provenance %in% "REAL_CURRENT_SEASON", ]
  k <- rowsum(as.matrix(plays[c("att", "made", "raw_pts")]), plays$pid); i <- match(as.character(cp$playerId), rownames(k)); gap <- function(a, b) max(abs(a - b))
  cgap <- list(players = nrow(cp), unmatched = sum(is.na(i)), clutchFga = gap(cp$clutchFga, k[i, "att"]), clutchFgPct = gap(cp$clutchFgPct, round(100 * k[i, "made"] / k[i, "att"], 1)),
               clutchPpp = gap(cp$clutchPpp, round(k[i, "raw_pts"] / k[i, "att"], 2)), clutchPoints = gap(cp$clutchPoints, k[i, "raw_pts"]))
  dp <- rd("defensive_metrics.json"); dp$wid <- as.character(cw$wnba_player_id)[match(as.character(dp$playerId), as.character(cw$espn_athlete_id))]
  v <- c("poss", "shot", "rim", "rim_made", paste0("s_", CDR_POS5)); t <- as.data.frame(rowsum(as.matrix(g[v]), g$pid))
  tt <- rowsum(as.matrix(g["shot"]), paste(g$pid, g$defense_team_id)); tt <- data.frame(pid = sub(" .*", "", rownames(tt)), tid = sub(".* ", "", rownames(tt)), n = tt[, 1])
  tt <- tt[order(-tt$n, tt$tid), ]; tt <- tt[!duplicated(tt$pid), ]; ts <- rowsum(as.matrix(tg[c("t_poss", "t_rim")]), tg$defense_team_id); tid <- tt$tid[match(rownames(t), tt$pid)]
  t$det <- round(cdr_deterrence(t$rim, t$poss, ts[tid, "t_rim"], ts[tid, "t_poss"]), 1)
  rim <- m$shot_distance <= 4 & !is.na(m$defense_team_id); lg <- 100 * mean(m$shot_result[rim] == "Made")
  t$delta <- round(100 * t$rim_made / t$rim - lg, 1); t$vers <- round(cdr_versatility(t, "s_"), 1)
  real <- dp[dp$rimDefenseSource %in% "wehoop_shots_lineups", ]; j <- match(real$wid, rownames(t)); ok <- !is.na(j); vs <- real$matchupSource %in% "wehoop_possession_lineups"
  f <- fit_drapm(q); r <- dp[grepl("ridge", dp$dRapmSource), ]; fd <- f$drapm[match(r$wid, f$pid)]; in_fit <- !is.na(fd)
  list(clutch = cgap, defense = list(players = nrow(real), not_in_crosswalk = sum(!ok), rim_sample = gap(real$rimDefenseSample[ok], t$rim[j[ok]]), shot_sample = gap(real$matchupSample[ok & vs], t$shot[j[ok & vs]]),
       rimDfgDelta = gap(real$rimDfgDelta[ok], t$delta[j[ok]]), rimDeterrenceIndex = gap(real$rimDeterrenceIndex[ok], t$det[j[ok]]), versatilityScore = gap(real$versatilityScore[ok & vs], t$vers[j[ok & vs]])),
       dRapm = list(players = nrow(r), not_matched = sum(!in_fit), largest_gap = gap(r$dRapm[in_fit], round(fd[in_fit], 2)), share_within_0.01 = mean(abs(r$dRapm[in_fit] - round(fd[in_fit], 2)) < 0.0101)))
}

cache_file <- file.path(CACHE, "cdr_player_games.rds")
stamp <- list(unname(tools::md5sum(c("R/clutch_defense_reliability.R", "rapm_engine.R"))), deparse(build), deparse(check_production), deparse(fit_drapm))
B <- if (file.exists(cache_file)) readRDS(cache_file) else NULL
if (is.null(B) || !identical(B$stamp, stamp)) { B <- c(list(stamp = stamp), build()); saveRDS(B, cache_file) }
print(bind_rows(lapply(B$audit$clutch, as.data.frame))); print(bind_rows(lapply(B$audit$defense, as.data.frame))); str(B$audit$player_matching); str(B$check)
chk <- B$check
if (any(unlist(chk$clutch[-1]) > 1e-9) || any(unlist(chk$defense[c("rim_sample", "shot_sample")]) > 0) || any(unlist(chk$defense[5:7]) > 0.1001)) {
  if (BUILD_ONLY) cat("NOT EQUAL to the published files, see above\n") else stop("The per-game tables do not add up to the site's published figures")
}
if (BUILD_ONLY) { cat("Build only; nothing scored.\n"); quit(save = "no") }
if (REHEARSAL) { set.seed(1); for (t in c("clutch", "played", "defense")) for (v in intersect(c("made", "pts", "fgm", "fg_pts", "rim_made", paste0("s_", CDR_POS5), paste0("n_", CDR_POS5)), names(B[[t]])))
  B[[t]][[v]] <- abs(rnorm(nrow(B[[t]]))) + 1
  B$defense$t_rim <- B$defense$rim + 10 * abs(rnorm(nrow(B$defense))); B$defense$n_all <- B$defense$shot; real_fit <- fit_drapm; fit_drapm <- function(p) { f <- real_fit(p); f$drapm <- rnorm(nrow(f)); f } }

# ---- pairs of halves -----------------------------------------------------------
STATS <- CDR_STATS
STATS$dRapm <- cdr_stat("dRapm", "rapm", "min_side", "possessions_per_side", character(0), NULL)
# by: "season" one unit per player-season, "pooled" one per player over the seasons used.
table_for <- function(st, seasons, by = if (st$table == "defense") "pooled" else "season") {
  d <- B[[st$table]]; d <- d[d$season %in% seasons, ]
  if (by == "pooled") { d$ps <- d$pid; d$season <- "pooled" } else d$ps <- paste(d$season, d$pid)
  d$seq <- d$ps; cdr_number_games(d)
}
halves_by_game <- function(ids) { u <- sort(unique(as.character(ids))); setNames(seq_along(u) %% 2L, u) }
rapm_pairs <- function(seasons, grid) {
  p <- B$poss[B$poss$season %in% seasons, ]; h <- halves_by_game(p$game_id)[as.character(p$game_id)]
  j <- merge(fit_drapm(p[h == 1, ]), fit_drapm(p[h == 0, ]), by = "pid", suffixes = c("_a", "_b"))
  j$u <- pmin(j$off_a, j$def_a, j$off_b, j$def_b); grp <- unname(B$pos[B$names$athlete_id[match(j$pid, B$names$pid)]])
  at_least(grid, j$u, j$u, j$pid, grp, j$drapm_a, j$drapm_b)
}
at_least <- function(grid, ua, ub, ps, grp, x, y) do.call(rbind, lapply(grid, function(n) { i <- which(pmin(ua, ub) >= n); if (!length(i)) return(NULL)
  data.frame(n = n, ps = ps[i], season = "pooled", grp = grp[i], x = x[i], y = y[i], ux = ua[i], uy = ub[i], stringsAsFactors = FALSE) }))
# Rim deterrence as the site counts it: every game of her main team, played or not.
site_deterrence_pairs <- function(seasons, grid) {
  d <- B$defense[B$defense$season %in% seasons, ]; tg <- B$team_games[B$team_games$season %in% seasons, ]; h <- halves_by_game(tg$game_id)
  tt <- aggregate(shot ~ pid + defense_team_id, d, sum); tt <- tt[order(-tt$shot, tt$defense_team_id), ]; tt <- tt[!duplicated(tt$pid), ]
  one <- function(k) { a <- d[h[d$game_id] == k, ]; s <- as.data.frame(rowsum(as.matrix(a[c("rim", "poss")]), a$pid)); b <- tg[h[tg$game_id] == k, ]
    t <- rowsum(as.matrix(b[c("t_rim", "t_poss")]), b$defense_team_id); tid <- as.character(tt$defense_team_id[match(rownames(s), tt$pid)])
    data.frame(pid = rownames(s), poss = s$poss, v = cdr_deterrence(s$rim, s$poss, t[tid, "t_rim"], t[tid, "t_poss"]), stringsAsFactors = FALSE) }
  j <- merge(one(1L), one(0L), by = "pid", suffixes = c("_a", "_b")); at_least(grid, j$poss_a, j$poss_b, j$pid, d$grp[match(j$pid, d$pid)], j$v_a, j$v_b)
}
pairs_for <- function(st, seasons, mode = "halves", ...) if (st$table == "rapm") (if (mode == "halves") rapm_pairs(seasons, GRIDS[[st$grid]])) else cdr_pairs(table_for(st, seasons, ...), st, GRIDS[[st$grid]], mode)

label <- setNames(lapply(RULES$stats, `[[`, "label"), vapply(RULES$stats, `[[`, "", "key"))
UNIT_LABEL <- c(att = "clutch attempts", fga = "clutch field-goal attempts", games = "games", rim = "rim shots while on the floor", poss = "defensive possessions",
                shot = "opponent shots while on the floor", n_all = "opponent shots while on the floor", min_side = "possessions per side")
opt <- function(v) if (is.null(v) || !is.finite(v)) NULL else v
boot_cor <- function(Wm, idx, x, y) {
  Wq <- Wm[idx, , drop = FALSE]; x <- x - mean(x); y <- y - mean(y); sw <- colSums(Wq)
  sx <- drop(crossprod(Wq, x)); sy <- drop(crossprod(Wq, y)); sxx <- drop(crossprod(Wq, x * x)); syy <- drop(crossprod(Wq, y * y))
  den <- sqrt(pmax(sw * sxx - sx^2, 0) * pmax(sw * syy - sy^2, 0))
  ifelse(den > 0, (sw * drop(crossprod(Wq, x * y)) - sx * sy) / den, NA_real_)
}
q95 <- function(v) { v <- v[is.finite(v)]; if (length(v) < 10) c(NA_real_, NA_real_) else unname(quantile(v, c(0.025, 0.975))) }
first_cross <- function(grid, v, bar) { i <- which(!is.na(v) & v >= bar); if (length(i)) grid[i[1]] else Inf }
cross <- function(grid, curve, m) lapply(c(0.5, 0.7), function(bar) {
  bc <- apply(m, 2, function(v) first_cross(grid, v, bar)); qs <- unname(quantile(bc, c(0.025, 0.975), type = 1))
  list(bar = bar, point = opt(first_cross(grid, curve, bar)), lo = opt(qs[1]), hi = opt(qs[2]), share_not_reached = mean(!is.finite(bc)))
})
measure <- function(st) {
  grid <- GRIDS[[st$grid]]
  raw <- pairs_for(st, SEASONS); p <- cdr_centre(raw); rs <- pairs_for(st, SEASONS, "rest"); rest_of <- !is.null(rs); rs <- if (rest_of) cdr_centre(rs)
  ps_all <- sort(unique(c(raw$ps, rs$ps))); n_ps <- length(ps_all)
  set.seed(RULES$seed)
  W <- matrix(0, n_ps, N_BOOT); for (b in seq_len(N_BOOT)) W[, b] <- tabulate(sample.int(n_ps, n_ps, TRUE), n_ps)
  cv <- function(q) cdr_curve(q, grid, MIN_PTS)
  boot <- function(q, curve) t(vapply(seq_along(grid), function(i) { z <- q[q$n == grid[i] & is.finite(q$x) & is.finite(q$y), ]
    if (is.na(curve[i])) rep(NA_real_, N_BOOT) else boot_cor(W, match(z$ps, ps_all), z$x, z$y) }, numeric(N_BOOT)))
  rows <- function(q, curve, m, full) lapply(seq_along(grid), function(i) {
    z <- q[q$n == grid[i], ]; z <- z[is.finite(z$x) & is.finite(z$y), ]; ci <- q95(m[i, ])
    list(n = grid[i], n_players = length(unique(z$ps)), n_missing = sum(full$n == grid[i]) - nrow(z),
         mean_realised_units = if (nrow(z)) mean(c(z$ux, z$uy)) else NULL, r = opt(curve[i]), r_lo = opt(ci[1]), r_hi = opt(ci[2]))
  })
  curve <- cv(p); plain_r <- cv(raw); bm <- boot(p, curve); sh <- rows(p, curve, bm, raw)
  for (i in seq_along(grid)) { sh[[i]]$r_uncentred <- opt(plain_r[i]); sh[[i]]$sb_sample <- 2 * grid[i]; sh[[i]]$r_sb <- opt(2 * curve[i] / (1 + curve[i])) }
  tier <- function(v) list(status = cdr_status(v), max_r = opt(suppressWarnings(max(v, na.rm = TRUE))), max_r_n = if (any(!is.na(v))) grid[which.max(v)],
                           ranked_n = opt(first_cross(grid, v, 0.7)), early_n = opt(first_cross(grid, v, 0.5)))
  again <- function(seasons, ...) tier(cv(cdr_centre(pairs_for(st, seasons, ...))))
  leave <- lapply(SEASONS, function(s) c(list(left_out = s), again(setdiff(SEASONS, s))))
  alone <- lapply(setNames(nm = sort(unique(p$grp))), function(g) { v <- cv(p[p$grp == g, ]); c(tier(v), list(last_n = opt(suppressWarnings(max(grid[!is.na(v)]))))) })
  checks <- list(uncentred = tier(plain_r), leave_one_season_out = leave, leave_one_statuses = paste(sort(unique(vapply(leave, `[[`, "", "status"))), collapse = ", "),
                 with_2020 = again(c(SEASONS, LEFT_OUT)), with_2026 = again(c(SEASONS, IN_PROGRESS)), each_position_alone = alone)
  if (st$table == "defense") checks$by_player_season <- again(SEASONS, by = "season")
  if (st$key == "rimDeterrenceIndex") checks$site_team_totals <- tier(cv(cdr_centre(site_deterrence_pairs(SEASONS, grid))))
  out <- list(label = label[[st$key]], group = if (st$table %in% c("clutch", "played")) "Clutch" else "Defense", unit = st$grid, unit_label = UNIT_LABEL[[st$unit]],
       grid_setting = paste0("grid_", st$grid), level = if (st$table %in% c("defense", "rapm")) "player, seasons pooled" else "player-season", status = "measured", centred = TRUE, split_half = sh)
  out$crossings <- list(split_half = cross(grid, curve, bm))
  if (rest_of) { rest <- cv(rs); br <- boot(rs, rest); out$rest_of_season <- rows(rs, rest, br, rs); out$crossings$rest_of_season <- cross(grid, rest, br); checks$rest_of_season <- tier(rest) }
  seen <- which(!is.na(curve)); if (!length(seen)) stop("No grid point of ", st$key, " has ", MIN_PTS, " players"); stays <- function(bar) { i <- which(curve >= bar); if (!length(i)) NULL else all(curve[seen[seen >= i[1]]] >= bar) }
  c(out, list(verdict = cdr_status(curve), ranked_minimum = opt(first_cross(grid, curve, 0.7)), early_read_minimum = opt(first_cross(grid, curve, 0.5)),
       stays_above_ranked = stays(0.7), stays_above_early = stays(0.5), max_r = max(curve, na.rm = TRUE), max_r_n = grid[which.max(curve)],
       last_n = grid[max(seen)], last_n_players = sh[[max(seen)]]$n_players, checks = checks))
}
stats <- list()
for (k in names(STATS)) {
  s <- stats[[k]] <- measure(STATS[[k]])
  cat(sprintf("%-26s %-10s max r %.3f at %d; ranked from %s, early read from %s (%.0f s)\n", k, s$verdict, s$max_r, as.integer(s$max_r_n),
              format(s$ranked_minimum), format(s$early_read_minimum), as.numeric(difftime(Sys.time(), T0, units = "secs"))))
}

# ---- status: the lower of the primary and its companion (rules, "How the status is set") ----
TIERS <- c("hidden", "early_read", "ranked")
lower <- function(...) TIERS[min(match(c(...), TIERS))]
tier_of <- function(s) list(status = s$verdict, ranked_n = s$ranked_minimum, early_n = s$early_read_minimum)
companion <- list(clutchFgPct = tier_of(stats$clutchFgPct_fg), clutchPpp = tier_of(stats$clutchPpp_fg), versatilityScore = tier_of(stats$versatilityScore_named),
                  rimDeterrenceIndex = stats$rimDeterrenceIndex$checks$site_team_totals)
for (k in names(stats)) {
  s <- stats[[k]]; co <- companion[[k]]; f <- if (is.null(co)) s$verdict else lower(s$verdict, co$status)
  stats[[k]]$companion_status <- co$status; stats[[k]]$final_status <- f
  # Amendment 2: with a companion form, the first n at which both forms have reached the bar.
  stats[[k]]$final_minimum <- switch(f, ranked = max(s$ranked_minimum, co$ranked_n), early_read = max(s$early_read_minimum, co$early_n), hidden = NULL)
  stats[[k]]$primary_only_minimum <- if (!is.null(co)) switch(f, ranked = s$ranked_minimum, early_read = s$early_read_minimum, hidden = NULL)
}

set.seed(RULES$seed)
pick <- function(z, n) z[sample(nrow(z), n), ]
groups <- list(head(SEASONS, -1), tail(SEASONS, 1))
hc <- do.call(rbind, lapply(groups, function(ss) do.call(rbind, lapply(c(TRUE, FALSE), function(cl) pick(B$late[B$late$season %in% ss & B$late$clutch == cl, ], 15)))))
write_csv_atomic(hc, file.path(OUT_WRITE, "clutch_defense_reliability_handcheck_list.csv"), row.names = FALSE)
hs <- do.call(rbind, lapply(groups, function(ss) pick(B$shots_list[B$shots_list$season %in% ss, ], 15)))
write_csv_atomic(hs, file.path(OUT_WRITE, "clutch_defense_reliability_handcheck_shots_list.csv"), row.names = FALSE)
curves <- do.call(rbind, lapply(names(stats), function(k) do.call(rbind, lapply(stats[[k]]$split_half, function(x) data.frame(key = k, n = x$n, players = x$n_players, missing = x$n_missing,
  r = x$r %||% NA, lo = x$r_lo %||% NA, hi = x$r_hi %||% NA, uncentred = x$r_uncentred %||% NA)))))
write_csv_atomic(curves, file.path(OUT_WRITE, "clutch_defense_reliability_curves.csv"), row.names = FALSE)

settings <- c(list(seasons = SEASONS, seed = RULES$seed, n_boot = N_BOOT, reference_bars = c(0.5, 0.7), min_players_per_point = MIN_PTS, rapm_lambda = cfg$RAPM_LAMBDA,
                   skill = RULES$skill, n_stats = length(stats)), setNames(GRIDS, paste0("grid_", names(GRIDS))))
out <- list(issue = "kailot-harris/front-office#384", extends = "NBA_analytics#253", run = if (REHEARSAL) "rehearsal on random numbers" else if (N_BOOT == RULES$n_boot) "full" else "smoke", run_date = format(Sys.Date()),
            settings = settings, halving_method = RULES$halves,
            audit = list(source_commit = SHA, rules_commit = git("log", "--format=%H", "--diff-filter=A", "--", file.path(OUT, "clutch_defense_reliability_rules.json")),
                         files = audit_files, tables = B$audit, production_check = B$check),
            stats = stats, runtime_minutes = as.numeric(difftime(Sys.time(), T0, units = "mins")))
write_atomic(file.path(OUT_WRITE, "clutch_defense_reliability_study_results.json"), function(p)
  writeLines(toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", null = "null", pretty = TRUE), p))
cat(sprintf("Done in %.1f min\n", out$runtime_minutes))
