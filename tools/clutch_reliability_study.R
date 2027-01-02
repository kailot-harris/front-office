# ==============================================================================
# tools/clutch_reliability_study.R - split-half reliability of the Clutch tab's
# statistics and the two matchup-defence statistics (kailot-harris/front-office#383)
#
# Rules (committed first): docs/research/clutch_reliability_rules.md and .json.
# Reads only the files the rules list, checks their size and md5, fetches nothing.
# Writes docs/research/clutch_reliability_study_results.json, the curve CSV and the
# hand-check list. Rebuilt per-game tables are kept in CLR_CACHE.
#
# Usage: Rscript tools/clutch_reliability_study.R
#   CLR_ROOT    workspace folder with the data (default ../..)
#   CLR_CACHE   folder for the per-game tables (default <root>/audit/clutch-rel-383)
#   CLR_N_BOOT  resamples (default 1000); CLR_CORES (default 6)
#   CLR_BUILD_ONLY=1  build and check the per-game tables, score nothing
# ==============================================================================
suppressMessages({library(dplyr); library(jsonlite)})
T0 <- Sys.time()
OUT <- "docs/research"
RULES <- fromJSON(file.path(OUT, "clutch_reliability_rules.json"), simplifyVector = FALSE)
ROOT <- Sys.getenv("CLR_ROOT", "../..")
CACHE <- Sys.getenv("CLR_CACHE", file.path(ROOT, "audit/clutch-rel-383"))
N_BOOT <- as.integer(Sys.getenv("CLR_N_BOOT", RULES$n_boot))
CORES <- as.integer(Sys.getenv("CLR_CORES", "6"))
BUILD_ONLY <- identical(Sys.getenv("CLR_BUILD_ONLY"), "1")
SEASONS <- unlist(RULES$seasons); EXTRA <- unlist(RULES$seasons_sensitivity)
GRIDS <- lapply(RULES$grids, unlist)
MIN_PTS <- RULES$min_players_per_point

git <- function(...) system2("git", c(...), stdout = TRUE)
dirty <- git("status", "--porcelain", "--untracked-files=no")
if (length(dirty)) stop("Uncommitted changes to tracked files: ", paste(dirty, collapse = "; "))
SHA <- git("rev-parse", "HEAD")

audit_files <- lapply(RULES$data_files, function(f) {
  p <- file.path(ROOT, f$file)
  if (!file.exists(p)) stop("Missing data file ", f$file)
  if (!identical(unname(tools::md5sum(p)), f$md5)) stop("md5 differs from the rules for ", f$file)
  list(file = f$file, bytes = f$bytes, md5 = f$md5)
})

build_season <- function(season, root, wd) {
  setwd(wd); Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
  suppressMessages(suppressWarnings({
    library(dplyr); source("config.R"); source("stint_clock_utils.R"); source("pbp_cache_utils.R")
    source("R/standard_scores.R"); source("R/clutch_defense_standard_scores.R")
    source("R/clutch_dwpa.R"); source("build_clutch_dataset.R"); source("R/clutch_reliability.R")
  }))
  pbp <- as.data.frame(readRDS(file.path(root, sprintf("backtest_637/data/pbp/pbp_%d.rds", season))))
  box <- as.data.frame(readRDS(file.path(root, sprintf("backtest_637/data/box/player_box_%d.rds", season))))
  pbp <- pbp[pbp$season_type == 2, ]; box <- box[box$season_type == 2, ]
  pbp$game_id <- as.character(pbp$game_id)
  # play order as production reads it (NBA_analytics#525); game_play_number alone is
  # out of order in 2019-20, 2024-25 and 2025-26
  raw <- if (season == 2026) pbp[setdiff(names(pbp), "order_index")] else NULL
  pbp <- suppressMessages(pbp_apply_play_order(pbp))
  dup <- sum(duplicated(pbp[c("game_id", "game_play_number")]))
  pbp <- pbp[order(pbp$game_id, pbp$game_play_number), ]
  g <- clr_box_games(box, season)
  clutch <- filter_clutch_pbp(pbp)
  off <- clr_clutch_offence(clutch)
  detail <- tapply(g$detail, g$pid, function(v) v[1])
  mu <- clr_matchups(pbp, detail)

  cg <- unique(as.character(clutch$game_id))
  pc <- pbp[pbp$game_id %in% cg & !is.na(pbp$period_number), ]
  b <- box[!is.na(box$athlete_id) & !is.na(box$team_abbreviation), ]
  roster <- data.frame(game_id = as.character(b$game_id), player_id = as.character(b$athlete_id), team = fix_abbr(b$team_abbreviation),
                       is_home = tolower(as.character(b$home_away)) == "home", starter = as.logical(b$starter))
  roster <- roster[!duplicated(roster[c("game_id", "player_id")]), ]
  rg <- split(roster, roster$game_id)
  st <- dplyr::bind_rows(lapply(split(pc, pc$game_id), function(x)
    tryCatch(extract_game_stints(x, rg[[x$game_id[1]]]), error = function(e) NULL)))

  pc$credit_play <- ft_credit_play_number(pc)
  corrected <- compute_clutch_pbp_dwp(pc)   # production, with the margin's sign (NBA_analytics#739)
  # the same function given the margin without its sign: the site's figures before the fix
  old_fn <- compute_clutch_pbp_dwp
  env <- new.env(parent = globalenv())
  env$compute_pre_play_margin <- function(p) { q <- compute_pre_play_margin(p); q$pre_home_score <- q$margin; q$pre_away_score <- 0; q }
  environment(old_fn) <- env
  before_fix <- old_fn(pc)
  dp <- clr_clutch_defence(before_fix, st, "_pub"); dc <- clr_clutch_defence(corrected, st, "")
  prod <- compute_clutch_defensive_wpa(pc, box, st)$by_player

  # check 1: per-game sums against production's own season output
  s <- dc |> group_by(pid) |> summarise(cg = n(), ev = sum(ev), no = sum(!is.na(oc)), oc = sum(oc, na.rm = TRUE), hy = sum(hy, na.rm = TRUE),
                                        .groups = "drop")
  k <- CLUTCH_DWPA_EB_PRIOR_GAMES
  est <- function(v, f) vapply(v, function(x) { e <- x[[f]]$est; if (is.null(e)) NA_real_ else e }, 0)
  pr <- prod[s$pid]
  cmp <- data.frame(pid = s$pid, games = s$cg == vapply(pr, `[[`, 0L, "clutchGames"),
                    d_ev = est(pr, "cDwpaEvent") - s$ev / (s$cg + k), d_oc = est(pr, "cDwpaOnCourt") - s$oc / (s$no + k),
                    d_hy = est(pr, "cDwpaHybrid") - s$hy / (s$no + k))
  chk <- list(season = season, players = nrow(cmp), game_count_differs = sum(!cmp$games),
              compared = c(ev = sum(!is.na(cmp$d_ev)), oc = sum(!is.na(cmp$d_oc)), hy = sum(!is.na(cmp$d_hy))),
              max_abs = c(ev = max(abs(cmp$d_ev), na.rm = TRUE), oc = max(abs(cmp$d_oc), na.rm = TRUE), hy = max(abs(cmp$d_hy), na.rm = TRUE)))

  join <- function(x, y) dplyr::left_join(x, y, by = c("game_id", "pid"))
  key <- paste(g$game_id, g$pid)
  lost <- function(t) sum(!paste(t$game_id, t$pid) %in% key)
  d <- g |> join(off$player_games) |> join(dc) |> join(dp[setdiff(names(dp), "c_game")]) |> join(mu$player_games)
  d$oc_n <- +!is.na(d$oc)
  fill <- setdiff(names(d)[vapply(d, is.numeric, TRUE)], c("season", "k"))
  miss_box <- colSums(is.na(d[c("min", "b_pts", "b_fga", "b_fta", "b_tov", "b_stl")]))
  for (v in fill) d[[v]][is.na(d[[v]])] <- 0
  sm <- tapply(d$b_stl, d$pid, sum); mm <- tapply(d$min, d$pid, sum)
  d$max_stl <- max(36 * sm / pmax(mm, CLR_MIN_DEF_MINUTES))
  d$ps <- paste(season, d$pid)
  cl5 <- corrected$period_number >= 4 & corrected$sec_remaining <= 300 & abs(corrected$margin) <= 5 & !is.na(corrected$def_is_home)
  audit <- list(season = season, games = length(unique(pbp$game_id)), box_games = length(unique(g$game_id)), player_seasons = length(unique(d$pid)),
                player_games = nrow(d), clutch_games = length(cg), clutch_plays = nrow(clutch), clutch_fga = sum(off$events$c_fga),
                clutch_fga_no_shooter = sum(off$events$fg & is.na(off$events$pid)), duplicate_play_numbers = dup,
                clock_missing = sum(is.na(pbp$clock_minutes) | is.na(pbp$clock_seconds)), score_missing = sum(is.na(pbp$home_score) | is.na(pbp$away_score)),
                location_missing = sum(off$events$fg & is.na(clr_num(clutch$coordinate_x))),
                box_values_missing = sum(miss_box), no_position = sum(is.na(d$pos)),
                rows_without_box_game = lost(off$player_games) + lost(dc) + lost(mu$player_games),
                matchup_events = nrow(mu$events), matchup_events_no_position = mu$n_dropped,
                games_with_lineups = length(unique(st$game_id)),
                clutch_defensive_plays = sum(cl5, na.rm = TRUE), lineup_player_games = sum(dc$oc[!is.na(dc$oc)] * 0 + 1))
  # check 2: 2025-26 line-ups against the production file. That file was built before the
  # free-throw crediting rule (NBA_analytics#525), so the same function is given the feed as
  # it was then, without order_index; rows then have to agree one for one.
  lc <- NULL
  if (season == 2026) {
    raw <- raw[order(raw$game_id, raw$game_play_number), ]
    raw <- raw[raw$game_id %in% cg & !is.na(raw$period_number), ]
    old <- dplyr::bind_rows(lapply(split(raw, raw$game_id), function(x)
      tryCatch(extract_game_stints(x, rg[[x$game_id[1]]]), error = function(e) NULL)))
    p26 <- readRDS(file.path(root, "audit/clutch-rel-383/stints_2026_production.rds"))
    p26 <- p26[as.character(p26$game_id) %in% cg, ]
    ky <- function(z) paste(z$game_id, z$player_id, z$first_play, z$last_play)
    lc <- list(rows_rebuilt = nrow(old), rows_production = nrow(p26), in_both = length(intersect(ky(old), ky(p26))),
               rows_with_crediting_rule = nrow(st))
  }
  ev <- off$events[off$events$fg, c("game_id", "play", "pid", "type", "text", "made", "three", "rim", "una")]; ev$season <- season
  list(d = d, audit = audit, check = chk, lineups = lc, shots = ev)
}

cache_file <- file.path(CACHE, "clr_player_games.rds")
code_md5 <- unname(tools::md5sum(c("R/clutch_reliability.R", "R/clutch_dwpa.R", "stint_clock_utils.R", "build_clutch_dataset.R", "tools/clutch_reliability_study.R")))
built <- if (file.exists(cache_file)) readRDS(cache_file) else NULL
if (is.null(built) || !identical(built$code_md5[1:4], code_md5[1:4]) || !identical(built$build_src, deparse(build_season))) {
  cl <- parallel::makeCluster(CORES)
  res <- parallel::parLapplyLB(cl, sort(c(SEASONS, EXTRA), decreasing = TRUE), build_season, root = normalizePath(ROOT), wd = getwd())
  parallel::stopCluster(cl)
  built <- list(code_md5 = code_md5, build_src = deparse(build_season), res = res)
  saveRDS(built, cache_file)
}
res <- built$res; names(res) <- vapply(res, function(x) as.character(x$audit$season), "")
res <- res[order(names(res))]
for (x in res) {
  c1 <- x$check
  cat(sprintf("%d: %d games, %d clutch plays, %d player-games; production sums: %d players, %d game counts differ, largest gap %.4f\n",
              x$audit$season, x$audit$games, x$audit$clutch_plays, x$audit$player_games, c1$players, c1$game_count_differs, max(unlist(c1$max_abs))))
  if (c1$game_count_differs > 0 || max(unlist(c1$max_abs)) > 0.00501) stop("Per-game tables do not sum to production for ", x$audit$season)
}
print(unlist(res[["2026"]]$lineups)); print(do.call(rbind, lapply(res, function(x) as.data.frame(x$audit)))[, -(1:4)])
lu <- res[["2026"]]$lineups
if (lu$in_both < 0.999 * max(lu$rows_rebuilt, lu$rows_production)) stop("2025-26 line-ups differ from the production file")
if (BUILD_ONLY) { cat("Build only; nothing scored.\n"); quit(save = "no") }

source("config.R"); source("R/standard_scores.R"); source("R/clutch_defense_standard_scores.R")
source("R/defensive_onoff.R"); source("R/clutch_reliability.R"); source("R/atomic_write.R")
all_d <- bind_rows(lapply(res, `[[`, "d"))
D <- all_d[all_d$season %in% SEASONS, ]
label <- setNames(lapply(RULES$stats, `[[`, "label"), vapply(RULES$stats, `[[`, "", "key"))
unit_label <- c(c_fga = "clutch field-goal attempts", c_game = "clutch games", c_fgm = "clutch field goals made", rim_a = "clutch rim attempts",
                mid_a = "clutch mid-range attempts", thr_a = "clutch three-point attempts", m_all = "matchup events")
GRID_KEY <- c(fga = "grid_clutch_fga", games = "grid_clutch_games", fgm = "grid_clutch_fgm", events = "grid_matchup_events")
opt <- function(v) if (is.null(v) || !is.finite(v)) NULL else v

boot_curves <- function(p, grid, ps_all, W) {
  out <- matrix(NA_real_, length(grid), ncol(W))
  for (i in seq_along(grid)) {
    q <- p[p$n == grid[i] & is.finite(p$x) & is.finite(p$y), ]
    if (nrow(q) >= MIN_PTS) out[i, ] <- boot_cor(W, match(q$ps, ps_all), q$x, q$y)
  }
  out
}
measure <- function(st) {
  grid <- GRIDS[[st$grid]]
  base <- sub("_(as_published|with_prior)$", "", st$key)
  p <- clr_pairs(D, st, grid); rs <- clr_pairs(D, st, grid, "rest")
  ps_all <- sort(unique(D$ps)); n_ps <- length(ps_all)
  set.seed(RULES$seed)
  W <- matrix(0, n_ps, N_BOOT); for (b in seq_len(N_BOOT)) W[, b] <- tabulate(sample.int(n_ps, n_ps, TRUE), n_ps)
  curve <- clr_curve(p, grid, MIN_PTS); within <- clr_curve(p, grid, MIN_PTS, TRUE); rest <- clr_curve(rs, grid, MIN_PTS)
  bm <- boot_curves(p, grid, ps_all, W); br <- boot_curves(rs, grid, ps_all, W)
  rows <- function(q, cv, m) lapply(seq_along(grid), function(i) {
    z <- q[q$n == grid[i], ]; ok <- is.finite(z$x) & is.finite(z$y); ci <- q95(m[i, ])
    list(n = grid[i], n_players = sum(ok), n_missing = sum(!ok), mean_realised_units = if (any(ok)) mean(c(z$ux[ok], z$uy[ok])) else NULL,
         r = opt(cv[i]), r_lo = opt(ci[1]), r_hi = opt(ci[2]))
  })
  sh <- rows(p, curve, bm); rr <- rows(rs, rest, br)
  for (i in seq_along(grid)) { sh[[i]]$r_within_position <- opt(within[i]); sh[[i]]$sb_sample <- 2 * grid[i]; sh[[i]]$r_sb <- opt(sb(curve[i])) }
  cross <- function(cv, m) lapply(c(0.5, 0.7), function(b) cross_summary(grid, cv, m, b))
  seen <- which(!is.na(curve))
  # secondary seasons checks
  p20 <- clr_pairs(all_d, st, grid)
  leave <- lapply(SEASONS, function(s) { v <- clr_curve(p[p$season != s, ], grid, MIN_PTS)
    list(left_out = s, status = clr_status(v), max_r = max(v, na.rm = TRUE), ranked_n = opt(first_cross(grid, v, 0.7)), early_n = opt(first_cross(grid, v, 0.5))) })
  v20 <- clr_curve(p20, grid, MIN_PTS)
  tier <- function(v) list(status = clr_status(v), max_r = opt(suppressWarnings(max(v, na.rm = TRUE))), ranked_n = opt(first_cross(grid, v, 0.7)), early_n = opt(first_cross(grid, v, 0.5)))
  stays <- function(bar) { i <- which(curve >= bar); if (!length(i)) NULL else all(curve[seen[seen >= i[1]]] >= bar) }
  list(label = label[[base]], group = if (st$grid == "events") "Defense" else "Clutch", unit = st$grid, unit_label = unname(unit_label[st$unit]),
       grid_setting = unname(GRID_KEY[st$grid]), level = "player", status = "measured", split_half = sh, rest_of_season = rr,
       crossings = list(split_half = cross(curve, bm), rest_of_season = cross(rest, br)),
       verdict = clr_status(curve), ranked_minimum = opt(first_cross(grid, curve, 0.7)), early_read_minimum = opt(first_cross(grid, curve, 0.5)),
       stays_above_ranked = stays(0.7), stays_above_early = stays(0.5),
       max_r = max(curve, na.rm = TRUE), max_r_n = grid[which.max(curve)], last_n = grid[max(seen)], last_n_players = sh[[max(seen)]]$n_players,
       checks = list(rest_of_season = tier(rest), within_position = tier(within), with_2020 = tier(v20), leave_one_season_out = leave,
                     leave_one_statuses = paste(sort(unique(vapply(leave, `[[`, "", "status"))), collapse = ", ")))
}
stats <- list()
for (k in names(CLR_STATS)) {
  stats[[k]] <- measure(CLR_STATS[[k]])
  s <- stats[[k]]
  cat(sprintf("%-26s %-10s max r %.3f at %d; ranked from %s, early read from %s (%.0f s)\n", k, s$verdict, s$max_r, s$max_r_n,
              s$ranked_minimum %||% "-", s$early_read_minimum %||% "-", as.numeric(difftime(Sys.time(), T0, units = "secs"))))
}

shots <- bind_rows(lapply(res[as.character(SEASONS)], `[[`, "shots"))
set.seed(RULES$seed)
pick <- bind_rows(lapply(list(early = setdiff(SEASONS, 2026), latest = 2026), function(ss) { z <- shots[shots$season %in% ss, ]; z[sample(nrow(z), 30), ] }))
hc_file <- file.path(OUT, "clutch_reliability_handcheck_list.csv")
write_csv_atomic(pick[c("season", "game_id", "play", "pid", "type", "text", "made", "three", "rim", "una")], hc_file, row.names = FALSE)
curves <- bind_rows(lapply(names(stats), function(k) bind_rows(lapply(stats[[k]]$split_half, function(x) data.frame(key = k, n = x$n, players = x$n_players,
  r = x$r %||% NA, lo = x$r_lo %||% NA, hi = x$r_hi %||% NA, within_position = x$r_within_position %||% NA)))))
write_csv_atomic(curves, file.path(OUT, "clutch_reliability_curves.csv"), row.names = FALSE)

settings <- c(list(seasons = SEASONS, seasons_sensitivity = EXTRA, seed = RULES$seed, n_boot = N_BOOT, reference_bars = c(0.5, 0.7),
                   min_players_per_point = MIN_PTS, skill = RULES$skill, n_stats = length(RULES$stats)),
              setNames(GRIDS[names(GRID_KEY)], GRID_KEY))
out <- list(issue = "kailot-harris/front-office#383", extends = "NBA_analytics#253", run = "full", run_date = format(Sys.Date()),
            settings = settings, halving_method = RULES$halves,
            audit = list(source_commit = SHA, rules_commit = git("log", "--format=%H", "--diff-filter=A", "--", file.path(OUT, "clutch_reliability_rules.json")),
                         files = audit_files, seasons = unname(lapply(res, `[[`, "audit")), production_sums = unname(lapply(res, `[[`, "check")),
                         lineups_2026 = res[["2026"]]$lineups, n_player_seasons = length(unique(D$ps)), n_player_games = nrow(D)),
            stats = stats, runtime_minutes = as.numeric(difftime(Sys.time(), T0, units = "mins")))
write_atomic(file.path(OUT, "clutch_reliability_study_results.json"), function(p)
  writeLines(toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", null = "null", pretty = TRUE), p))
cat(sprintf("Done in %.1f min\n", out$runtime_minutes))
