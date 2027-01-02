# ==============================================================================
# R/clutch_reliability.R - per-game tables and split-half helpers for the clutch
# and matchup-defence reliability study (kailot-harris/front-office#383).
#
# Used by tools/clutch_reliability_study.R and tests/test_clutch_reliability.R.
# Nothing here reads or writes a file. Needs dplyr, config.R, stint_clock_utils.R,
# R/clutch_dwpa.R and build_clutch_dataset.R (NBA_SKIP_STAGE_AUTORUN=1) loaded, and
# boot_cor(), sb(), q95() and cross_summary() from R/defensive_onoff.R.
# Rules: docs/research/clutch_reliability_rules.md.
# ==============================================================================

CLR_RIM_TYPES <- "layup|dunk|tip|hook|putback"
CLR_THREE_TEXT <- "three point|3-point|three-point|3pt"
CLR_HOOP_X <- 41.75       # feet from centre court, ESPN coordinates
CLR_ARC_FT <- 23.7
CLR_CORNER_FT <- 21.9
# Production's 15 prior events per position group (build_defense_dataset.R).
CLR_PRIOR <- rbind(G = c(6.0, 6.0, 2.0, 0.8, 0.2), F = c(2.5, 3.5, 5.0, 3.0, 1.0), C = c(0.8, 1.2, 3.0, 4.0, 6.0))
CLR_POS5 <- c("PG", "SG", "SF", "PF", "C")
CLR_DETAIL_AST <- 3.8
CLR_DETAIL_REB <- 5.8
CLR_MIN_DEF_MINUTES <- 40

clr_num <- function(x) suppressWarnings(as.numeric(x))

# Three-point attempts: score_value on makes, play text or location on misses.
clr_is_three <- function(made, score_value, text, x, y) {
  by_text <- grepl(CLR_THREE_TEXT, ifelse(is.na(text), "", text), ignore.case = TRUE)
  by_loc <- !is.na(x) & !is.na(y) & (sqrt((CLR_HOOP_X - abs(x))^2 + y^2) >= CLR_ARC_FT | abs(y) >= CLR_CORNER_FT)
  ifelse(made, !is.na(score_value) & score_value == 3, by_text | by_loc)
}

# One row per player-game played: box baseline, position, game order k.
clr_box_games <- function(box, season) {
  b <- box[!is.na(box$athlete_id) & !is.na(box$minutes) & clr_num(box$minutes) > 0, ]
  d <- data.frame(season = season, game_id = as.character(b$game_id), pid = as.character(b$athlete_id),
                  name = as.character(b$athlete_display_name), date = as.character(b$game_date),
                  group = cd_ss_position_group(b$athlete_position_abbreviation),
                  min = clr_num(b$minutes), b_pts = clr_num(b$points), b_fga = clr_num(b$field_goals_attempted),
                  b_fta = clr_num(b$free_throws_attempted), b_tov = clr_num(b$turnovers), b_stl = clr_num(b$steals),
                  ast = clr_num(b$assists), reb = clr_num(b$rebounds), stringsAsFactors = FALSE)
  d <- d[!duplicated(paste(d$game_id, d$pid)), ]
  d <- d[order(d$pid, d$date, d$game_id), ]
  d$k <- ave(seq_len(nrow(d)), d$pid, FUN = seq_along)
  modal <- tapply(d$group, d$pid, function(v) if (all(is.na(v))) NA_character_ else names(which.max(table(v))))
  d$pos <- unname(modal[d$pid])
  apg <- ave(ifelse(is.na(d$ast), 0, d$ast), d$pid); rpg <- ave(ifelse(is.na(d$reb), 0, d$reb), d$pid)
  d$detail <- ifelse(d$pos == "G", ifelse(apg >= CLR_DETAIL_AST, "PG", "SG"),
                     ifelse(d$pos == "F", ifelse(rpg >= CLR_DETAIL_REB, "PF", "SF"), d$pos))
  d
}

# Clutch shooting, turnovers and usage per player-game.
clr_clutch_offence <- function(clutch) {
  tt <- ifelse(is.na(clutch$type_text), "", clutch$type_text)
  a1 <- as.character(clutch$athlete_id_1); a2 <- as.character(clutch$athlete_id_2)
  ft <- grepl("free throw", tt, ignore.case = TRUE)
  fg <- !is.na(clutch$shooting_play) & clutch$shooting_play & !ft
  made <- !is.na(clutch$scoring_play) & clutch$scoring_play
  three <- clr_is_three(made, clr_num(clutch$score_value), clutch$text, clr_num(clutch$coordinate_x), clr_num(clutch$coordinate_y))
  x <- clr_num(clutch$coordinate_x); y <- clr_num(clutch$coordinate_y)
  dist <- sqrt(x^2 + y^2); dist[is.na(dist)] <- 15
  rim <- !three & (dist <= 4.5 | grepl(CLR_RIM_TYPES, tt, ignore.case = TRUE))
  tov <- grepl("turnover", tt, ignore.case = TRUE) |
    grepl("turnover", ifelse(is.na(clutch$text), "", clutch$text), ignore.case = TRUE)
  una <- fg & made & (is.na(a2) | a2 %in% c("", "0"))
  ev <- data.frame(game_id = as.character(clutch$game_id), pid = a1, team = as.character(clutch$team_id),
                   play = clutch$game_play_number, type = tt, text = clutch$text, fg = fg, made = made, three = three,
                   rim = rim, una = una, c_fga = +fg, c_fta = +ft, c_tov = +tov,
                   c_pts = ifelse(fg & made, ifelse(three, 3, 2), 0) + (ft & made), c_fgm = +(fg & made), c_una = +una,
                   rim_a = +(fg & rim), rim_m = +(fg & rim & made), mid_a = +(fg & !rim & !three),
                   mid_m = +(fg & !rim & !three & made), thr_a = +(fg & three), thr_m = +(fg & three & made),
                   stringsAsFactors = FALSE)
  cols <- c("c_fga", "c_fta", "c_tov", "c_pts", "c_fgm", "c_una", "rim_a", "rim_m", "mid_a", "mid_m", "thr_a", "thr_m")
  has <- ev[!is.na(ev$pid) & !is.na(ev$team), ]
  pg <- dplyr::summarise(dplyr::group_by(has, .data$game_id, .data$pid),
                         dplyr::across(dplyr::all_of(cols), sum), team = .data$team[1], .groups = "drop")
  tm <- dplyr::summarise(dplyr::group_by(ev[!is.na(ev$team), ], .data$game_id, .data$team),
                         t_poss = sum(.data$c_fga + 0.44 * .data$c_fta + .data$c_tov), .groups = "drop")
  pg <- as.data.frame(dplyr::left_join(pg, tm, by = c("game_id", "team")))
  list(player_games = pg[, c("game_id", "pid", cols, "t_poss")], events = ev)
}

# Per-game win probability added, the three lenses, and the clutch game count.
# Written apart from compute_clutch_defensive_wpa() so the two can be compared.
clr_clutch_defence <- function(dwp, stints, suffix) {
  cl <- dwp[!is.na(dwp$period_number) & dwp$period_number >= 4 & !is.na(dwp$sec_remaining) & dwp$sec_remaining <= 300 &
              !is.na(dwp$margin) & abs(dwp$margin) <= 5 & !is.na(dwp$def_is_home), ]
  cl <- as.data.frame(cl); a1 <- as.character(cl$athlete_id_1); a2 <- as.character(cl$athlete_id_2)
  cred <- rep(NA_character_, nrow(cl))
  foul <- cl$is_foul & !cl$is_off_foul & !is.na(a1); cred[foul] <- a1[foul]
  for (v in list(cl$is_blk & !is.na(a2), cl$is_stl & !is.na(a2))) cred[v] <- a2[v]
  reb <- cl$is_dreb & !is.na(a1); cred[reb] <- a1[reb]
  # event lens: every credit a play carries
  e <- rbind(data.frame(g = cl$game_id[reb], p = a1[reb], v = cl$event_dwp_pp[reb]),
             data.frame(g = cl$game_id[cl$is_stl], p = a2[cl$is_stl], v = cl$event_dwp_pp[cl$is_stl]),
             data.frame(g = cl$game_id[cl$is_blk], p = a2[cl$is_blk], v = cl$event_dwp_pp[cl$is_blk]),
             data.frame(g = cl$game_id[foul], p = a1[foul], v = cl$event_dwp_pp[foul]))
  e <- e[!is.na(e$p), ]
  ev <- tapply(ifelse(is.na(e$v), 0, e$v), paste(e$g, e$p), sum)
  # line-ups: the five defenders whose stint holds the play
  st <- split(stints[c("player_id", "first_play", "last_play")], paste(stints$game_id, stints$is_home))
  key <- paste(cl$game_id, cl$def_is_home)
  rows <- lapply(unique(key), function(u) {
    s <- st[[u]]; if (is.null(s)) return(NULL)
    i <- which(key == u); cp <- cl$credit_play[i]
    on <- outer(cp, s$first_play, `>=`) & outer(cp, s$last_play, `<=`)
    on[is.na(on)] <- FALSE
    ok <- rowSums(on) == 5
    if (!any(ok)) return(NULL)
    w <- which(on & ok, arr.ind = TRUE)
    data.frame(r = i[w[, 1]], p = s$player_id[w[, 2]])
  })
  j <- do.call(rbind, rows)
  tot <- cl$dwp_def_pp[j$r]; cr <- cred[j$r]
  oc <- tot / 5
  hy <- ifelse(is.na(cr), oc, 0.5 * tot / 5 + ifelse(!is.na(cr) & cr == j$p, 0.5 * cl$event_dwp_pp[j$r], 0))
  jk <- paste(cl$game_id[j$r], j$p)
  oc <- tapply(ifelse(is.na(oc), 0, oc), jk, sum); hy <- tapply(ifelse(is.na(hy), 0, hy), jk, sum)
  all <- unique(c(names(oc), paste(cl$game_id, a1)[!is.na(a1)], paste(cl$game_id, a2)[!is.na(a2)]))
  out <- data.frame(game_id = sub(" .*", "", all), pid = sub(".* ", "", all), c_game = 1,
                    ev = ifelse(is.na(ev[all]), 0, ev[all]), oc = unname(oc[all]), hy = unname(hy[all]), stringsAsFactors = FALSE)
  names(out)[4:6] <- paste0(c("ev", "oc", "hy"), suffix)
  rownames(out) <- NULL
  out
}

# Blocks, steals and shooting fouls against each detailed position, per player-game.
clr_matchups <- function(pbp, detail) {
  a1 <- as.character(pbp$athlete_id_1); a2 <- as.character(pbp$athlete_id_2)
  tx <- ifelse(is.na(pbp$text), "", pbp$text); g <- as.character(pbp$game_id)
  blk <- grepl("block", tx, ignore.case = TRUE) & !is.na(a1) & !is.na(a2)
  stl <- grepl("steal", tx, ignore.case = TRUE) & !is.na(a1) & !is.na(a2)
  nxt <- c(a1[-1], NA)
  fl <- grepl("Shooting Foul", pbp$type_text) & !is.na(a1) & !is.na(nxt)
  e <- data.frame(game_id = c(g[blk], g[stl], g[fl]), pid = c(a2[blk], a2[stl], a1[fl]), opp = c(a1[blk], a1[stl], nxt[fl]),
                  kind = rep(c("block", "steal", "foul"), c(sum(blk), sum(stl), sum(fl))), stringsAsFactors = FALSE)
  e$opp_pos <- unname(detail[e$opp])
  n_all <- nrow(e); e <- e[!is.na(e$opp_pos), ]
  m <- as.data.frame(dplyr::summarise(dplyr::group_by(e, .data$game_id, .data$pid), m_pg = sum(.data$opp_pos == "PG"),
    m_sg = sum(.data$opp_pos == "SG"), m_sf = sum(.data$opp_pos == "SF"), m_pf = sum(.data$opp_pos == "PF"),
    m_c = sum(.data$opp_pos == "C"), .groups = "drop"))
  m$m_all <- m$m_pg + m$m_sg + m$m_sf + m$m_pf + m$m_c
  list(player_games = m, events = e, n_dropped = n_all - nrow(e))
}

# ---- the figures, each a function of summed game rows --------------------------
clr_ratio <- function(a, b) ifelse(b > 0, a / b, NA_real_)
clr_ts <- function(p, a, f) 100 * clr_ratio(p, 2 * (a + 0.44 * f))
clr_tovr <- function(t, a, f) 100 * clr_ratio(t, a + 0.44 * f + t)
clr_entropy <- function(m) {
  p <- m / rowSums(m)
  h <- 100 * -rowSums(ifelse(p > 0, p * log(p), 0)) / log(5)
  ifelse(rowSums(m) > 0, h, NA_real_)
}
clr_mat <- function(s, prior) {
  m <- as.matrix(s[c("m_pg", "m_sg", "m_sf", "m_pf", "m_c")])
  if (prior) m <- m + CLR_PRIOR[ifelse(is.na(s$pos), "F", s$pos), , drop = FALSE]
  m
}
clr_poa <- function(s, prior) {
  m <- clr_mat(s, prior)
  per36 <- 36 * s$b_stl / pmax(s$min, CLR_MIN_DEF_MINUTES)
  45 + 52 * (0.45 * per36 / s$max_stl + 0.35 * clr_ratio(m[, 1] + m[, 2], rowSums(m)))
}
clr_stat <- function(key, unit, grid, value, parts) list(key = key, unit = unit, grid = grid, value = value, parts = parts)
CLR_SHOT <- c("c_pts", "c_fga", "c_fta")
CLR_M <- c("m_pg", "m_sg", "m_sf", "m_pf", "m_c")
CLR_STATS <- list(
  clr_stat("clutchTsPct", "c_fga", "fga", function(s) clr_ts(s$c_pts, s$c_fga, s$c_fta), CLR_SHOT),
  clr_stat("tsDelta", "c_fga", "fga", function(s) clr_ts(s$c_pts, s$c_fga, s$c_fta) - clr_ts(s$b_pts, s$b_fga, s$b_fta),
           c(CLR_SHOT, "b_pts", "b_fga", "b_fta")),
  clr_stat("clutchPpp", "c_fga", "fga", function(s) clr_ratio(s$c_pts, s$c_fga + 0.44 * s$c_fta), CLR_SHOT),
  clr_stat("usciScore", "c_fga", "fga", function(s) pmin(150, pmax(0, 100 * ifelse(s$c_fgm > 0, s$c_una / s$c_fgm, 0) *
           clr_ratio(s$c_pts, s$c_fga + 0.44 * s$c_fta))), c(CLR_SHOT, "c_una", "c_fgm")),
  clr_stat("tovFragility", "c_fga", "fga", function(s) clr_tovr(s$c_tov, s$c_fga, s$c_fta) - clr_tovr(s$b_tov, s$b_fga, s$b_fta),
           c("c_tov", "c_fga", "c_fta", "b_tov", "b_fga", "b_fta")),
  clr_stat("clutchUsgPct", "c_game", "games", function(s) 100 * (s$c_fga + 0.44 * s$c_fta + s$c_tov) / pmax(1, s$t_poss),
           c("c_fga", "c_fta", "c_tov", "t_poss")),
  clr_stat("unassistedFgmPct", "c_fgm", "fgm", function(s) 100 * clr_ratio(s$c_una, s$c_fgm), c("c_una", "c_fgm")),
  clr_stat("shotBreakdownRimPct", "rim_a", "fga", function(s) 100 * clr_ratio(s$rim_m, s$rim_a), c("rim_m", "rim_a")),
  clr_stat("shotBreakdownMidPct", "mid_a", "fga", function(s) 100 * clr_ratio(s$mid_m, s$mid_a), c("mid_m", "mid_a")),
  clr_stat("shotBreakdownThreePct", "thr_a", "fga", function(s) 100 * clr_ratio(s$thr_m, s$thr_a), c("thr_m", "thr_a")),
  clr_stat("cDwpaHybrid", "c_game", "games", function(s) clr_ratio(s$hy, s$oc_n), c("hy", "oc_n")),
  clr_stat("cDwpaOnCourt", "c_game", "games", function(s) clr_ratio(s$oc, s$oc_n), c("oc", "oc_n")),
  clr_stat("cDwpaEvent", "c_game", "games", function(s) clr_ratio(s$ev, s$c_game), c("ev", "c_game")),
  clr_stat("cDwpaHybrid_as_published", "c_game", "games", function(s) clr_ratio(s$hy_pub, s$oc_n), c("hy_pub", "oc_n")),
  clr_stat("cDwpaOnCourt_as_published", "c_game", "games", function(s) clr_ratio(s$oc_pub, s$oc_n), c("oc_pub", "oc_n")),
  clr_stat("cDwpaEvent_as_published", "c_game", "games", function(s) clr_ratio(s$ev_pub, s$c_game), c("ev_pub", "c_game")),
  clr_stat("versatilityScore", "m_all", "events", function(s) clr_entropy(clr_mat(s, FALSE)), CLR_M),
  clr_stat("poaNavigation", "m_all", "events", function(s) clr_poa(s, FALSE), c(CLR_M, "b_stl", "min")),
  # secondary: with production's 15 prior events
  clr_stat("versatilityScore_with_prior", "m_all", "events", function(s) clr_entropy(clr_mat(s, TRUE)), CLR_M),
  clr_stat("poaNavigation_with_prior", "m_all", "events", function(s) clr_poa(s, TRUE), c(CLR_M, "b_stl", "min")))
names(CLR_STATS) <- vapply(CLR_STATS, `[[`, "", "key")

# ---- split halves --------------------------------------------------------------
# d: player-games with ps (player-season), k (game number), pos, season, max_stl.
# mode "halves": odd games against even games, each walked to n units.
# mode "rest": the first n units against the remaining games (n units or more).
# Returns one row per player-season and n: n, ps, x, y, ux, uy.
clr_pairs <- function(d, st, grid, mode = "halves") {
  parts <- unique(c(st$parts, st$unit))
  d <- d[order(d$ps, d$k), ]
  grp <- if (mode == "halves") paste(d$ps, d$k %% 2L) else as.character(d$ps)
  o <- order(grp, d$k); d <- d[o, ]; grp <- grp[o]
  cum <- lapply(d[parts], function(v) ave(v, grp, FUN = cumsum))
  cum <- as.data.frame(cum)
  info <- d[c("ps", "pos", "season", "max_stl")]
  at <- function(s, i) st$value(cbind(s, info[i, ]))
  last <- which(!duplicated(grp, fromLast = TRUE)); names(last) <- grp[last]
  res <- lapply(grid, function(n) {
    hit <- which(cum[[st$unit]] >= n); hit <- hit[!duplicated(grp[hit])]
    if (!length(hit)) return(NULL)
    if (mode == "halves") {
      a <- hit[d$k[hit] %% 2L == 1L]; b <- hit[d$k[hit] %% 2L == 0L]
      m <- match(d$ps[a], d$ps[b]); a <- a[!is.na(m)]; b <- b[m[!is.na(m)]]
      if (!length(a)) return(NULL)
      sa <- cum[a, , drop = FALSE]; sb <- cum[b, , drop = FALSE]; ib <- b
    } else {
      a <- hit; sa <- cum[a, , drop = FALSE]
      sb <- cum[last[grp[a]], , drop = FALSE] - sa; keep <- sb[[st$unit]] >= n
      a <- a[keep]; sa <- sa[keep, , drop = FALSE]; sb <- sb[keep, , drop = FALSE]; ib <- a
      if (!length(a)) return(NULL)
    }
    data.frame(n = n, ps = d$ps[a], season = d$season[a], pos = d$pos[a], x = at(sa, a), y = at(sb, ib),
               ux = sa[[st$unit]], uy = sb[[st$unit]], stringsAsFactors = FALSE)
  })
  do.call(rbind, res)
}

clr_r <- function(x, y, min_n) {
  ok <- is.finite(x) & is.finite(y)
  if (sum(ok) < min_n || stats::sd(x[ok]) == 0 || stats::sd(y[ok]) == 0) NA_real_ else stats::cor(x[ok], y[ok])
}
# Point curve over the grid, optionally centred on the season and position mean.
clr_curve <- function(p, grid, min_n = 30L, centre = FALSE) {
  vapply(grid, function(n) {
    q <- p[p$n == n & is.finite(p$x) & is.finite(p$y), ]
    if (centre) {
      q <- q[!is.na(q$pos), ]; g <- paste(q$season, q$pos)
      q$x <- q$x - ave(q$x, g); q$y <- q$y - ave(q$y, g)
    }
    clr_r(q$x, q$y, min_n)
  }, 0)
}
clr_status <- function(curve, ranked = 0.7, early = 0.5) {
  m <- suppressWarnings(max(curve, na.rm = TRUE))
  if (!is.finite(m)) "hidden" else if (m >= ranked) "ranked" else if (m >= early) "early_read" else "hidden"
}
