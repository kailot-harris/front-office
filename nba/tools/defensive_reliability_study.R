# ==============================================================================
# tools/defensive_reliability_study.R
#
# front-office#335 (RS-1): extends the NBA leader reliability study
# (NBA_analytics#253, tools/leader_reliability_study.R) to the defensive
# measures of the deterrence epic (front-office#332). RESEARCH ONLY: not wired
# into the pipeline, changes no production setting and sets no minimum. The
# minimums it reports are recommendations for the owner to confirm.
#
# SAME METHOD AS #253 (unchanged):
#   - Halves: each player-season's (or team-season's) games are numbered in
#     schedule order; odd-numbered games form half A, even-numbered games half B.
#     NBA Stats data (possessions, shots) carries no game date, so schedule order
#     is the NBA game id, exactly as the #253 RAPM part orders games. The ESPN
#     based rim proxies are ordered by game date as in the #253 box-score part.
#   - At sample size n each half's value is computed from the shortest run of
#     whole games whose cumulative units reach n; Pearson r across
#     player-seasons; Spearman-Brown 2r / (1 + r) for a 2n sample; rest-of-season
#     check (first n units vs all remaining games, remainder >= n units).
#   - Seasons 2017, 2018, 2019, 2021-2026 (hoopR end-year numbering); seed 253;
#     1,000 player-season block-bootstrap resamples; bars 0.5 / 0.6 / 0.7 / 0.8;
#     points need >= 30 player-seasons.
#   - Grids: minutes use the #253 minutes grid. Opponent shots use the #253
#     attempts grid (10 to 800) extended in the same style up to 3,500, because
#     a regular's half-season holds about 2,000 on-floor opponent shots and a
#     team's about 3,600.
#
# MEASURES
#   Player, sample = opponent shots faced while on the floor (all zones):
#     deterrence (raw): on-floor share of opponent shots in the zone minus the
#       off-floor share (same games, his team's defence without him);
#     contest (raw): on-floor opponent accuracy in the zone minus off-floor.
#   Team, sample = opponent shots faced: the defence's share (accuracy) in the
#     zone minus the league's that season.
#   Zones: rim, paint (non-rim), mid-range, corner 3, above-the-break 3.
#   rimDeterrenceIndex and rimDfgDelta as build_defense_dataset.R built them
#     before front-office#336 (box-score blocks and defensive rebounds per 36
#     plus matchup shares from play-by-play), sample = minutes, because they are
#     box-score formulas. The ESPN ids CAN be joined to on-floor opponent shots
#     (the current season's stints carry ESPN ids, and earlier seasons join by
#     name; DS-0 in #336 did both); this study did not. Since #336 the
#     published rimDeterrenceIndex is the measured shift (det_player_rim).
#   Pending (listed, not built): adjusted deterrence / contest (front-office#338)
#     and the two parts of defensive Win Probability Added (front-office#343).
#
# EARLIER-SEASON STARTING ESTIMATE (test only, nothing displayed): for every
#   measure whose split-half curve does not reach 0.7 inside the grid, the
#   player's value from his previous study season is blended with his first n
#   units, (n x + K prior) / (n + K), with K fitted to the measure's own
#   split-half curve (r = n / (n + K)). The blend and the raw first-n value are
#   each correlated with the rest of that season (which the prior never
#   touches). A split-half check with the prior would put the same prior in
#   both halves and overstate agreement, so the rest-of-season curve is used.
#
# Data: hoopR::load_nba_stats_shots / load_nba_stats_possessions (NBA Stats
# ids, lineups per possession) and hoopR::load_nba_player_box / load_nba_pbp
# (ESPN), cached under cache/drs_*.rds in the checkout that runs the script.
#
# Run from the project root:
#   Rscript tools/defensive_reliability_study.R              # full run (1,000)
#   DRS_N_BOOT=50 Rscript tools/defensive_reliability_study.R  # reduced run
# Output: docs/research/defensive_reliability_study_results.json
# ==============================================================================

SEASONS       <- c(2017L, 2018L, 2019L, 2021L, 2022L, 2023L, 2024L, 2025L, 2026L)
SEED          <- 253L
N_BOOT        <- as.integer(Sys.getenv("DRS_N_BOOT", "1000"))
GRID_ATTEMPTS <- c(seq(10, 100, 10), seq(125, 500, 25), seq(550, 800, 50))   # #253 grid
GRID_SHOTS    <- c(GRID_ATTEMPTS, seq(900, 1500, 100), seq(1750, 3500, 250))
GRID_MINUTES  <- c(seq(25, 200, 25), seq(250, 1500, 50))                       # #253 grid
REF_BARS      <- c(0.5, 0.6, 0.7, 0.8)
MIN_PLAYERS   <- 30L
RUN_KIND      <- if (N_BOOT >= 1000L) "full" else "reduced"

t_start <- Sys.time()
PROJECT_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  if (length(f) == 1L) normalizePath(file.path(dirname(normalizePath(f)), ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(getwd(), winslash = "/", mustWork = FALSE)
})
setwd(PROJECT_ROOT)
if (!file.exists("rapm_engine.R")) stop("Run from the NBA Analytics project root.")
suppressPackageStartupMessages({ library(jsonlite); library(data.table) })
source(file.path("R", "defensive_onoff.R"))

CACHE   <- "cache"
OUT_DIR <- file.path("docs", "research")
dir.create(CACHE, showWarnings = FALSE, recursive = TRUE)
say <- function(...) message(sprintf("[%s] ", format(Sys.time(), "%H:%M:%S")), sprintf(...))
say("Defensive reliability study (%s run): seasons %s, %d bootstrap resamples, seed %d",
    RUN_KIND, paste(SEASONS, collapse = ","), N_BOOT, SEED)

cached <- function(path, fetch) {
  if (!file.exists(path)) { say("Downloading -> %s", path); saveRDS(fetch(), path) }
  readRDS(path)
}

# ==============================================================================
# 1. Data
# ==============================================================================
load_season <- function(s) {
  shots <- as.data.frame(cached(file.path(CACHE, sprintf("drs_shots_%d.rds", s)), function() {
    x <- hoopR::load_nba_stats_shots(seasons = s - 1L)
    as.data.frame(x)[, c("game_id", "season", "season_type_id", "period", "clock", "team_id",
                         "person_id", "shot_result", "shot_value", "x_legacy", "y_legacy")]
  }))
  poss_path <- file.path(CACHE, sprintf("drs_poss_%d.rds", s))
  poss <- as.data.frame(cached(poss_path, function() {
    x <- tryCatch(hoopR::load_nba_stats_possessions(seasons = s - 1L), error = function(e) NULL)
    if (is.null(x) || !nrow(x)) {
      alt <- file.path(CACHE, sprintf("nba_possessions_%d.rds", s))
      if (!file.exists(alt)) stop(sprintf("no possession table for %d", s))
      x <- readRDS(alt)$possessions
    }
    as.data.frame(x)[, c("game_id", "period", "offense_team_id", "defense_team_id",
                         "start_seconds_remaining", "end_seconds_remaining", "lineup_source",
                         paste0("def_player_", 1:5))]
  }))
  if (!all(unique(shots$season) == s)) stop(sprintf("shots season column drifted for %d", s))
  list(shots = shots, poss = poss)
}

audit <- list(); pg_list <- list(); tg_list <- list(); league_list <- list()
for (s in SEASONS) {
  d <- load_season(s)
  sh <- d$shots[substr(as.character(d$shots$game_id), 1, 3) == "002", , drop = FALSE]
  po <- d$poss[substr(as.character(d$poss$game_id), 1, 3) == "002", , drop = FALSE]
  sh$secs <- clock_to_seconds(sh$clock)
  sh$made <- sh$shot_result == "Made"
  sh$zone <- classify_shot_zone(sh$x_legacy, sh$y_legacy, sh$shot_value)
  js <- join_shots_to_lineups(sh, po)
  # the defence must be the shooting team's opponent and all five defenders known
  full5 <- Reduce(`&`, lapply(1:5, function(k) !is.na(js[[paste0("def_", k)]])))
  usable <- !is.na(js$defense_team_id) & full5 & !is.na(js$zone)
  n_nomatch <- sum(is.na(js$defense_team_id)); n_incomplete <- sum(!is.na(js$defense_team_id) & !full5)
  js <- js[usable, , drop = FALSE]
  pg <- player_game_onoff(js); pg$season <- s
  tg <- team_game_shots(js); tg$season <- s
  lg <- sapply(DEF_ZONES, function(z) c(share = mean(js$zone == z), acc = mean(js$made[js$zone == z])))
  league_list[[as.character(s)]] <- lg
  audit[[as.character(s)]] <- list(
    season = s, regular_season_shots = nrow(sh), shots_zone_missing = sum(is.na(sh$zone)),
    shots_without_possession_match = n_nomatch, shots_with_incomplete_lineup = n_incomplete,
    shots_used = nrow(js), share_used = round(nrow(js) / nrow(sh), 4),
    regular_season_games = length(unique(js$game_id)), possessions = nrow(po),
    lineup_sources = as.list(table(po$lineup_source)),
    player_games = nrow(pg), team_games = nrow(tg))
  pg_list[[as.character(s)]] <- pg; tg_list[[as.character(s)]] <- tg
  say("Season %d: %d shots, %d used (%.1f%%), %d player-games, %d team-games", s, nrow(sh), nrow(js),
      100 * nrow(js) / nrow(sh), nrow(pg), nrow(tg))
  rm(d, sh, po, js); invisible(gc())
}
pgames <- do.call(rbind, pg_list); tgames <- do.call(rbind, tg_list); rm(pg_list, tg_list)

# Halves (schedule order = NBA game id; odd/even as #253)
assign_halves <- function(g, id_col) {
  g$ps_id <- paste(g$season, g[[id_col]], sep = "_")
  g <- g[order(g$ps_id, g$game_id), ]
  g$k <- ave(seq_len(nrow(g)), g$ps_id, FUN = seq_along)
  g$half <- ifelse(g$k %% 2L == 1L, "A", "B")
  lv <- sort(unique(g$ps_id)); g$ps <- match(g$ps_id, lv)
  attr(g, "levels") <- lv
  g
}
pgames <- assign_halves(pgames, "player_id")
tgames <- assign_halves(tgames, "team_id")
for (z in DEF_ZONES) {
  li <- match(as.character(tgames$season), names(league_list))
  tgames[[paste0("lg_share_", z)]] <- vapply(li, function(i) league_list[[i]]["share", z], 0)
  tgames[[paste0("lg_acc_", z)]]   <- vapply(li, function(i) league_list[[i]]["acc", z], 0)
}

# ---- ESPN data for the rim proxies ----
load_espn <- function(s) {
  box <- as.data.frame(cached(file.path(CACHE, sprintf("drs_player_box_%d.rds", s)), function() {
    as.data.frame(hoopR::load_nba_player_box(seasons = s))[, c("game_id", "game_date", "season_type",
      "athlete_id", "team_id", "did_not_play", "minutes", "blocks", "defensive_rebounds", "assists",
      "rebounds", "athlete_position_abbreviation")]
  }))
  pbp <- as.data.frame(cached(file.path(CACHE, sprintf("drs_pbp_%d.rds", s)), function() {
    x <- as.data.frame(hoopR::load_nba_pbp(seasons = s))
    x[, c("game_id", "season_type", "sequence_number", "text", "type_text", "athlete_id_1", "athlete_id_2")]
  }))
  list(box = box, pbp = pbp)
}
rim_list <- list(); rim_audit <- list(); max_blk_by_season <- c()
for (s in SEASONS) {
  e <- load_espn(s)
  b <- e$box[e$box$season_type == 2L, , drop = FALSE]
  dnp <- !is.na(b$did_not_play) & b$did_not_play
  b <- b[!dnp & !is.na(b$minutes) & as.numeric(b$minutes) > 0, , drop = FALSE]
  b$athlete_id <- as.character(b$athlete_id); b$game_id <- as.character(b$game_id)
  b$pos <- normalise_espn_position(b$athlete_position_abbreviation)
  # producer's detailed position map (build_defense_dataset.R section 1)
  b$one <- 1; b$ast_n <- as.numeric(b$assists); b$reb_n <- as.numeric(b$rebounds)
  ps <- aggregate(cbind(games = one, ast = ast_n, reb = reb_n) ~ athlete_id,
                  data = b, FUN = function(v) sum(v, na.rm = TRUE), na.action = na.pass)
  pos_mode <- tapply(b$pos, b$athlete_id, function(p) { p <- p[!is.na(p)]; if (!length(p)) NA_character_ else names(which.max(table(p))) })
  ps$pos <- pos_mode[ps$athlete_id]
  ps$detailed <- with(ps, ifelse(pos == "G" & ast / games >= 3.8, "PG", ifelse(pos == "G", "SG",
                       ifelse(pos == "F" & reb / games >= 5.8, "PF", ifelse(pos == "F", "SF", "C")))))
  ps$detailed[is.na(ps$pos)] <- "C"
  pos_map <- setNames(ps$detailed, ps$athlete_id)
  # matchup events (blocks, steals, shooting fouls) per game and defender
  p <- e$pbp[e$pbp$season_type == 2L, , drop = FALSE]
  p <- p[order(p$game_id, p$sequence_number), , drop = FALSE]
  nxt <- c(as.character(p$athlete_id_1[-1]), NA)
  nxt[c(as.character(p$game_id[-1]), NA) != as.character(p$game_id)] <- NA
  a1 <- as.character(p$athlete_id_1); a2 <- as.character(p$athlete_id_2); gid <- as.character(p$game_id)
  blk <- grepl("block", p$text, ignore.case = TRUE) & !is.na(a1) & !is.na(a2)
  stl <- grepl("steal", p$text, ignore.case = TRUE) & !is.na(a1) & !is.na(a2)
  fl  <- grepl("Shooting Foul", p$type_text) & !is.na(a1) & !is.na(nxt)
  ev <- rbind(data.frame(game_id = gid[blk], def = a2[blk], opp = a1[blk]),
              data.frame(game_id = gid[stl], def = a2[stl], opp = a1[stl]),
              data.frame(game_id = gid[fl],  def = a1[fl],  opp = nxt[fl]))
  ev$opp_pos <- pos_map[ev$opp]; ev <- ev[!is.na(ev$opp_pos), ]
  key_b <- paste(b$game_id, b$athlete_id); key_e <- paste(ev$game_id, ev$def)
  for (pp in c("PG", "SG", "SF", "PF", "C")) {
    b[[paste0("n_", tolower(pp))]] <- tabulate(match(key_e[ev$opp_pos == pp], key_b), nrow(b))
  }
  b$min <- as.numeric(b$minutes); b$blk <- as.numeric(b$blocks); b$dreb <- as.numeric(b$defensive_rebounds)
  # producer's normaliser: league max blocks per 36 (minutes floored at 40), full season
  tot <- aggregate(cbind(min, blk) ~ athlete_id, data = b, FUN = sum)
  max_blk_by_season[as.character(s)] <- max(tot$blk / pmax(tot$min, 40) * 36)
  b$pos[is.na(b$pos)] <- pos_mode[b$athlete_id[is.na(b$pos)]]
  b$season <- s; b$game_date <- as.Date(b$game_date)
  keep <- c("season", "game_id", "game_date", "athlete_id", "pos", "min", "blk", "dreb",
            "n_pg", "n_sg", "n_sf", "n_pf", "n_c")
  rim_list[[as.character(s)]] <- b[, keep]
  rim_audit[[as.character(s)]] <- list(season = s, player_games = nrow(b), matchup_events = nrow(ev),
    player_games_missing_box_stat = sum(!complete.cases(b[, c("min", "blk", "dreb")])),
    max_blk_per36 = round(max_blk_by_season[[as.character(s)]], 3))
  say("ESPN season %d: %d player-games, %d matchup events", s, nrow(b), nrow(ev))
  rm(e, p, b); invisible(gc())
}
rgames <- do.call(rbind, rim_list); rm(rim_list)
rgames$ps_id <- paste(rgames$season, rgames$athlete_id, sep = "_")
rgames <- rgames[order(rgames$ps_id, rgames$game_date, rgames$game_id), ]
rgames$k <- ave(seq_len(nrow(rgames)), rgames$ps_id, FUN = seq_along)
rgames$half <- ifelse(rgames$k %% 2L == 1L, "A", "B")
rgames$ps <- match(rgames$ps_id, sort(unique(rgames$ps_id)))
rgames$pos[is.na(rgames$pos)] <- "C"

# ==============================================================================
# 2. Measures: components summed over a sample, value from the sums
# ==============================================================================
MEASURES <- list()
for (z in DEF_ZONES) {
  zl <- DEF_ZONE_LABELS[[z]]
  MEASURES[[paste0("det_player_", z)]] <- list(pool = "player", family = "deterrence", level = "player", zone = z,
    label = sprintf("Deterrence, raw, player: %s", zl), group = "deterrence_player",
    unit = "opp_shots_on_floor", grid = "shots",
    comps = c(a = paste0("on_att_", z), b = "on_all", c = paste0("off_att_", z), d = "off_all"),
    value = function(x) onoff_deterrence(x$a, x$b, x$c, x$d))
  MEASURES[[paste0("con_player_", z)]] <- list(pool = "player", family = "contest", level = "player", zone = z,
    label = sprintf("Contest, raw, player: %s", zl), group = "contest_player",
    unit = "opp_shots_on_floor", grid = "shots",
    comps = c(a = paste0("on_made_", z), b = paste0("on_att_", z), c = paste0("off_made_", z), d = paste0("off_att_", z)),
    value = function(x) onoff_contest(x$a, x$b, x$c, x$d))
}
for (z in DEF_ZONES) {
  zl <- DEF_ZONE_LABELS[[z]]
  MEASURES[[paste0("det_team_", z)]] <- local({ zz <- z; list(pool = "team", family = "deterrence", level = "team", zone = zz,
    label = sprintf("Deterrence, raw, team: %s", zl), group = "deterrence_team",
    unit = "opp_shots", grid = "shots",
    comps = c(a = paste0("att_", zz), b = "att_all", l = paste0("lg_share_", zz)),
    value = function(x) safe_div(x$a, x$b) - x$l) })
  MEASURES[[paste0("con_team_", z)]] <- local({ zz <- z; list(pool = "team", family = "contest", level = "team", zone = zz,
    label = sprintf("Contest, raw, team: %s", zl), group = "contest_team",
    unit = "opp_shots", grid = "shots",
    comps = c(a = paste0("made_", zz), b = paste0("att_", zz), l = paste0("lg_acc_", zz)),
    value = function(x) safe_div(x$a, x$b) - x$l) })
}
MEASURES[["rim_dfg_delta"]] <- list(pool = "rim", family = "rim_proxy", level = "player", zone = "rim",
  label = "rimDfgDelta (defensive_metrics.json formula)", group = "rim_proxy", unit = "minutes", grid = "minutes",
  comps = c(min = "min", blk = "blk", dreb = "dreb", n_pg = "n_pg", n_sg = "n_sg", n_sf = "n_sf", n_pf = "n_pf", n_c = "n_c"),
  value = function(x) rim_proxy_values(x$min, x$blk, x$dreb, x$pos, x$n_pg, x$n_sg, x$n_sf, x$n_pf, x$n_c, x$max_blk)$rim_dfg_delta)
MEASURES[["rim_deterrence_index"]] <- MEASURES[["rim_dfg_delta"]]
MEASURES[["rim_deterrence_index"]]$label <- "rimDeterrenceIndex (defensive_metrics.json formula)"
MEASURES[["rim_deterrence_index"]]$value <- function(x)
  rim_proxy_values(x$min, x$blk, x$dreb, x$pos, x$n_pg, x$n_sg, x$n_sf, x$n_pf, x$n_c, x$max_blk)$rim_deterrence_index

UNIT_LABEL <- c(opp_shots_on_floor = "opponent shots faced while on the floor",
                opp_shots = "opponent shots faced", minutes = "minutes")
POOLS <- list(
  player = list(g = pgames, unit = "on_all", id = "player_id"),
  team   = list(g = tgames, unit = "att_all", id = "team_id"),
  rim    = list(g = rgames, unit = "min", id = "athlete_id"))
GRIDS <- list(shots = GRID_SHOTS, minutes = GRID_MINUTES)

# Per-ps constants carried into value functions (league baselines are per-game
# columns but constant within a season; rim proxies need position and max_blk).
ps_const <- function(pool) {
  g <- POOLS[[pool]]$g
  f <- g[!duplicated(g$ps), ]
  out <- data.frame(ps = f$ps, season = f$season)
  if (pool == "rim") { out$pos <- f$pos; out$max_blk <- unname(max_blk_by_season[as.character(f$season)]) }
  out
}

# ==============================================================================
# 3. Curves (method of #253)
# ==============================================================================
make_W <- function(n_ps) {
  set.seed(SEED)
  W <- matrix(0, nrow = n_ps, ncol = N_BOOT)
  for (b in seq_len(N_BOOT)) W[, b] <- tabulate(sample.int(n_ps, n_ps, replace = TRUE), n_ps)
  W
}
W_by_pool <- lapply(POOLS, function(p) make_W(max(p$g$ps)))

with_const <- function(df, const, comp_names, suffix = "") {
  x <- list()
  for (nm in comp_names) x[[nm]] <- df[[paste0(nm, suffix)]]
  cc <- const[match(df$ps, const$ps), ]
  # league baselines are means of a per-game constant: divide sums back out
  if ("l" %in% comp_names) x$l <- df[[paste0("l", suffix)]] / df[[paste0("ngames", suffix)]]
  x$pos <- cc$pos; x$max_blk <- cc$max_blk
  x
}

curve_rows <- list(); boot_store <- list(); full_values <- list()
for (key in names(MEASURES)) {
  M <- MEASURES[[key]]; P <- POOLS[[M$pool]]; g <- P$g; W <- W_by_pool[[M$pool]]
  const <- ps_const(M$pool); grid <- GRIDS[[M$grid]]
  comps <- lapply(M$comps, function(col) as.numeric(g[[col]]))
  comps$ngames <- rep(1, nrow(g))
  cnames <- c(names(M$comps))
  unit <- as.numeric(g[[P$unit]])
  cf_half <- cum_frame_multi(g, comps, unit, paste(g$ps, g$half)); cf_half$half <- sub("^.* ", "", cf_half$grp)
  cf_full <- cum_frame_multi(g, comps, unit, g$ps)
  tot <- cf_full[!duplicated(cf_full$grp, fromLast = TRUE), ]
  fv <- M$value(with_const(tot, const, cnames))
  full_values[[key]] <- data.frame(ps = tot$ps, value = fv, units = tot$cu)
  cA <- cf_half[cf_half$half == "A", ]; cB <- cf_half[cf_half$half == "B", ]
  sh_b <- matrix(NA_real_, length(grid), N_BOOT); ros_b <- sh_b
  for (gi in seq_along(grid)) {
    n <- grid[gi]
    a <- first_reach(cA, n); b <- first_reach(cB, n)
    m <- merge(a, b, by = "ps", suffixes = c("_a", "_b"))
    va <- M$value(with_const(m, const, cnames, "_a")); vb <- M$value(with_const(m, const, cnames, "_b"))
    ok <- is.finite(va) & is.finite(vb); n_ok <- sum(ok)
    r <- if (n_ok >= MIN_PLAYERS) cor(va[ok], vb[ok]) else NA_real_
    if (n_ok >= MIN_PLAYERS) sh_b[gi, ] <- boot_cor(W, m$ps[ok], va[ok], vb[ok])
    ci <- q95(sh_b[gi, ]); ci_sb <- q95(sb(sh_b[gi, ]))
    curve_rows[[length(curve_rows) + 1]] <- data.frame(stat = key, method = "split_half", n = n,
      n_players = n_ok, n_missing = sum(!ok),
      mean_realised_units = if (n_ok > 0) mean(c(m$cu_a[ok], m$cu_b[ok])) else NA_real_,
      r = r, r_lo = ci[1], r_hi = ci[2], sb_sample = 2 * n, r_sb = sb(r), r_sb_lo = ci_sb[1], r_sb_hi = ci_sb[2])
    # rest of season
    f <- first_reach(cf_full, n)
    f <- merge(f, tot, by = "ps", suffixes = c("", "_t"))
    f <- f[!is.na(f$cu_t) & (f$cu_t - f$cu) >= n, ]
    rem <- f; for (nm in c(cnames, "ngames")) rem[[nm]] <- f[[paste0(nm, "_t")]] - f[[nm]]
    ve <- M$value(with_const(f, const, cnames)); vr <- M$value(with_const(rem, const, cnames))
    ok2 <- is.finite(ve) & is.finite(vr); n_ok2 <- sum(ok2)
    r2 <- if (n_ok2 >= MIN_PLAYERS) cor(ve[ok2], vr[ok2]) else NA_real_
    if (n_ok2 >= MIN_PLAYERS) ros_b[gi, ] <- boot_cor(W, f$ps[ok2], ve[ok2], vr[ok2])
    ci2 <- q95(ros_b[gi, ])
    curve_rows[[length(curve_rows) + 1]] <- data.frame(stat = key, method = "rest_of_season", n = n,
      n_players = n_ok2, n_missing = sum(!ok2),
      mean_realised_units = if (n_ok2 > 0) mean(f$cu[ok2]) else NA_real_,
      r = r2, r_lo = ci2[1], r_hi = ci2[2], sb_sample = NA_real_, r_sb = NA_real_, r_sb_lo = NA_real_, r_sb_hi = NA_real_)
  }
  boot_store[[key]] <- list(grid = grid, sh = sh_b, ros = ros_b)
  say("Curves done: %s", key)
}
curves <- do.call(rbind, curve_rows)

crossings <- list()
for (key in names(MEASURES)) {
  bs <- boot_store[[key]]
  shc <- curves[curves$stat == key & curves$method == "split_half", ]
  roc <- curves[curves$stat == key & curves$method == "rest_of_season", ]
  crossings[[key]] <- list(
    split_half     = lapply(REF_BARS, function(b) cross_summary(bs$grid, shc$r, bs$sh, b)),
    spearman_brown = lapply(REF_BARS, function(b) cross_summary(bs$grid, shc$r_sb, sb(bs$sh), b, scale = 2)),
    rest_of_season = lapply(REF_BARS, function(b) cross_summary(bs$grid, roc$r, bs$ros, b)))
}

# ==============================================================================
# 4. Never crosses (split-half, one season) and the starting-estimate test
# ==============================================================================
cross_pt <- function(key, method, bar) {
  cx <- crossings[[key]][[method]][[which(REF_BARS == bar)]]; cx$point
}
never <- list()
for (key in names(MEASURES)) for (bar in c(0.5, 0.7)) {
  if (is.null(cross_pt(key, "split_half", bar))) {
    shc <- curves[curves$stat == key & curves$method == "split_half" & is.finite(curves$r), ]
    best <- if (nrow(shc)) shc[which.max(shc$r), ] else NULL
    last <- if (nrow(shc)) shc[nrow(shc), ] else NULL
    never[[length(never) + 1]] <- list(key = key, label = MEASURES[[key]]$label, bar = bar,
      max_split_half_r = if (!is.null(best)) round(best$r, 4) else NULL,
      at_n = if (!is.null(best)) best$n else NULL,
      largest_n_reported = if (!is.null(last)) last$n else NULL,
      r_at_largest_n = if (!is.null(last)) round(last$r, 4) else NULL)
  }
}

prev_season <- function(s) { i <- match(s, SEASONS); if (is.na(i) || i == 1L) NA_integer_ else SEASONS[i - 1L] }
prior_test <- list()
for (key in unique(vapply(never, `[[`, "", "key"))) {
  M <- MEASURES[[key]]; P <- POOLS[[M$pool]]; g <- P$g; W <- W_by_pool[[M$pool]]
  const <- ps_const(M$pool); grid <- GRIDS[[M$grid]]
  shc <- curves[curves$stat == key & curves$method == "split_half", ]
  K <- fit_shrinkage_k(shc$n, shc$r)
  first <- g[!duplicated(g$ps), c("ps", "season", P$id)]
  fvals <- full_values[[key]]
  first$value <- fvals$value[match(first$ps, fvals$ps)]
  first$prev_ps <- match(paste(vapply(first$season, prev_season, 0L), first[[P$id]]),
                         paste(first$season, first[[P$id]]))
  first$prior <- first$value[first$prev_ps]
  prior_by_ps <- setNames(first$prior, first$ps)
  comps <- lapply(M$comps, function(col) as.numeric(g[[col]])); comps$ngames <- rep(1, nrow(g))
  cnames <- names(M$comps); unit <- as.numeric(g[[P$unit]])
  cf_full <- cum_frame_multi(g, comps, unit, g$ps)
  tot <- cf_full[!duplicated(cf_full$grp, fromLast = TRUE), ]
  rows <- list(); raw_b <- matrix(NA_real_, length(grid), N_BOOT); bl_b <- raw_b
  for (gi in seq_along(grid)) {
    n <- grid[gi]
    f <- merge(first_reach(cf_full, n), tot, by = "ps", suffixes = c("", "_t"))
    f <- f[!is.na(f$cu_t) & (f$cu_t - f$cu) >= n, ]
    rem <- f; for (nm in c(cnames, "ngames")) rem[[nm]] <- f[[paste0(nm, "_t")]] - f[[nm]]
    ve <- M$value(with_const(f, const, cnames)); vr <- M$value(with_const(rem, const, cnames))
    pr <- unname(prior_by_ps[as.character(f$ps)])
    vbl <- blend_with_prior(ve, f$cu, pr, K)
    ok <- is.finite(ve) & is.finite(vr) & is.finite(pr) & is.finite(vbl); n_ok <- sum(ok)
    r_raw <- if (n_ok >= MIN_PLAYERS) cor(ve[ok], vr[ok]) else NA_real_
    r_bl  <- if (n_ok >= MIN_PLAYERS) cor(vbl[ok], vr[ok]) else NA_real_
    if (n_ok >= MIN_PLAYERS) { raw_b[gi, ] <- boot_cor(W, f$ps[ok], ve[ok], vr[ok]); bl_b[gi, ] <- boot_cor(W, f$ps[ok], vbl[ok], vr[ok]) }
    c1 <- q95(raw_b[gi, ]); c2 <- q95(bl_b[gi, ])
    rows[[gi]] <- data.frame(n = n, n_players = n_ok, r_raw = r_raw, r_raw_lo = c1[1], r_raw_hi = c1[2],
                             r_with_start = r_bl, r_with_start_lo = c2[1], r_with_start_hi = c2[2])
  }
  rt <- do.call(rbind, rows)
  cx <- function(v, B) lapply(c(0.5, 0.7), function(b) cross_summary(grid, v, B, b))
  bl_cx <- cx(rt$r_with_start, bl_b); raw_cx <- cx(rt$r_raw, raw_b)
  prior_test[[key]] <- list(
    key = key, label = M$label, shrinkage_k = round(K, 1),
    prior_source = "the same player's (team's) full value in his previous study season (2019 for 2021, because 2020 is not in the study)",
    compared_with = "rest of the same season (the prior never enters it)",
    curve = lapply(seq_len(nrow(rt)), function(i) as.list(rt[i, ])),
    crossings_raw = raw_cx, crossings_with_start = bl_cx,
    reaches_0_5_with_start = !is.null(bl_cx[[1]]$point),
    reaches_0_7_with_start = !is.null(bl_cx[[2]]$point))
  say("Starting-estimate test done: %s (K = %.0f)", key, K)
}

# ==============================================================================
# 5. Results JSON
# ==============================================================================
df_rows <- function(d) lapply(seq_len(nrow(d)), function(i) as.list(d[i, , drop = FALSE]))
stats_json <- lapply(names(MEASURES), function(key) {
  M <- MEASURES[[key]]
  list(label = M$label, group = M$group, unit = M$unit, unit_label = UNIT_LABEL[[M$unit]],
       level = M$level, family = M$family, zone = M$zone, status = "measured",
       split_half = df_rows(curves[curves$stat == key & curves$method == "split_half",
         c("n", "n_players", "n_missing", "mean_realised_units", "r", "r_lo", "r_hi", "sb_sample", "r_sb", "r_sb_lo", "r_sb_hi")]),
       rest_of_season = df_rows(curves[curves$stat == key & curves$method == "rest_of_season",
         c("n", "n_players", "n_missing", "mean_realised_units", "r", "r_lo", "r_hi")]),
       crossings = crossings[[key]])
})
names(stats_json) <- names(MEASURES)

pending <- c(
  lapply(DEF_ZONES, function(z) list(key = paste0("det_adj_player_", z), label = sprintf("Deterrence, adjusted, player: %s", DEF_ZONE_LABELS[[z]]), family = "deterrence", level = "player", zone = z, depends_on = "front-office#338 (DS-2)")),
  lapply(DEF_ZONES, function(z) list(key = paste0("con_adj_player_", z), label = sprintf("Contest, adjusted, player: %s", DEF_ZONE_LABELS[[z]]), family = "contest", level = "player", zone = z, depends_on = "front-office#338 (DS-2)")),
  lapply(DEF_ZONES, function(z) list(key = paste0("det_adj_team_", z), label = sprintf("Deterrence, adjusted, team: %s", DEF_ZONE_LABELS[[z]]), family = "deterrence", level = "team", zone = z, depends_on = "front-office#338 (DS-2)")),
  lapply(DEF_ZONES, function(z) list(key = paste0("con_adj_team_", z), label = sprintf("Contest, adjusted, team: %s", DEF_ZONE_LABELS[[z]]), family = "contest", level = "team", zone = z, depends_on = "front-office#338 (DS-2)")),
  list(list(key = "dwpa_named_events", label = "Defensive Win Probability Added: named events", family = "dwpa", level = "player", zone = NULL, depends_on = "front-office#343 (WP-1)"),
       list(key = "dwpa_shared_remainder", label = "Defensive Win Probability Added: shared remainder", family = "dwpa", level = "player", zone = NULL, depends_on = "front-office#343 (WP-1)")))

runtime_min <- as.numeric(difftime(Sys.time(), t_start, units = "mins"))
results <- list(
  issue = "front-office#335",
  extends = "NBA_analytics#253",
  note = "Reference points only. Recommended minimums derived from these curves are for the owner to confirm; nothing here is wired into any page tier.",
  run = RUN_KIND,
  run_date = format(Sys.Date()),
  settings = list(seasons = SEASONS, seed = SEED, n_boot = N_BOOT, grid_attempts_253 = GRID_ATTEMPTS,
                  grid_shots = GRID_SHOTS, grid_minutes = GRID_MINUTES, reference_bars = REF_BARS,
                  min_players_per_point = MIN_PLAYERS, zones = DEF_ZONES),
  halving_method = paste(
    "Odd/even games, unchanged from NBA_analytics#253 (tools/leader_reliability_study.R lines 194-198):",
    "each player-season's (team-season's) games are numbered in schedule order, odd-numbered games form half A",
    "and even-numbered games half B; not random. NBA Stats tables carry no game date, so schedule order is the",
    "NBA game id, as in the #253 RAPM part (lines 371-374); the ESPN-based rim proxies use game date as in the",
    "#253 box-score part."),
  zone_definitions = list(rim = "2-point shot within 4 ft of the hoop", paint = "other 2-point shot inside the lane",
    mid_range = "every other 2-point shot", corner_3 = "3-point shot within 14 ft of the baseline",
    above_break_3 = "every other 3-point shot"),
  data_audit = unname(audit), rim_proxy_audit = unname(rim_audit),
  player_seasons = max(pgames$ps), team_seasons = max(tgames$ps), rim_player_seasons = max(rgames$ps),
  stats = stats_json, pending = pending, never_crosses = never, prior_test = prior_test,
  runtime_minutes = round(runtime_min, 2))
out <- file.path(OUT_DIR, "defensive_reliability_study_results.json")
writeLines(toJSON(results, auto_unbox = TRUE, digits = 4, null = "null", na = "null", pretty = TRUE), out)
say("Done in %.1f minutes (%s run, %d resamples). Wrote %s", runtime_min, RUN_KIND, N_BOOT, out)
