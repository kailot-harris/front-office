# ==============================================================================
# R/clutch_defense_reliability.R - per-game tables and split halves for the clutch
# and defensive figures (kailot-harris/front-office#384)
#
# Used by tools/clutch_defense_reliability_study.R. Reads no file. The formulas are
# those of pbp_engine.R (clutch) and build_defense_dataset.R (defense), written per
# game so that a player's games can be split into halves. The split-half functions are
# those of the NFL study (kailot-harris/front-office#386).
# ==============================================================================
cdr_ratio <- function(a, b) ifelse(b > 0, a / b, NA_real_)

# The site's team codes in the play-by-play and box scores (ESPN) and in the WNBA
# Stats shots, brought to one form.
CDR_TEAM_ALIAS <- c(CONN = "CON", NYL = "NY", LAS = "LA", LVA = "LV", WAS = "WSH", PHO = "PHX", GSV = "GS", PDX = "POR", WSH = "WSH")
cdr_team <- function(x) { x <- as.character(x); hit <- x %in% names(CDR_TEAM_ALIAS); x[hit] <- CDR_TEAM_ALIAS[x[hit]]; x }
cdr_name <- function(x) gsub("[^a-z]", "", tolower(iconv(x, to = "ASCII//TRANSLIT")))

# WNBA Stats team ids, in the box scores' codes.
CDR_TEAM_ID <- c("1611661321" = "DAL", "1611661330" = "ATL", "1611661313" = "NY", "1611661325" = "IND", "1611661328" = "SEA",
                 "1611661317" = "PHX", "1611661323" = "CON", "1611661322" = "WSH", "1611661324" = "MIN", "1611661329" = "CHI",
                 "1611661320" = "LA", "1611661319" = "LV", "1611661331" = "GS", "1611661332" = "TOR", "1611661327" = "POR")

# The WNBA Stats files hold surnames only. A player is matched to the box scores by
# surname, team and season: `seen` has pid, surname, team, season (one row each);
# `box` has athlete_id, name, team, season. A surname matches the whole end of the
# box-score name ("Walker-Kimbrough", "Van Lith"; "Jr." and "II" ignored). Two players
# with one surname on one team in one season are ambiguous and match nobody there; a
# player whose seasons point to two people matches nobody.
# Returns one row per pid: pid, athlete_id (NA if none), why.
cdr_match_names <- function(seen, box) {
  parts <- strsplit(gsub("\\s+(Jr\\.?|Sr\\.?|II|III|IV)$", "", box$name), "\\s+")
  ends <- do.call(rbind, lapply(seq_along(parts), function(i) { w <- parts[[i]]; k <- seq_along(w)
    data.frame(i = i, end = vapply(k, function(a) cdr_name(paste(w[a:length(w)], collapse = "")), ""), stringsAsFactors = FALSE) }))
  key <- paste(ends$end, box$team[ends$i], box$season[ends$i], sep = "\r"); ids <- split(as.character(box$athlete_id[ends$i]), key)
  hit <- ids[paste(cdr_name(gsub("\\s+(Jr\\.?|Sr\\.?|II|III|IV)$", "", seen$surname)), seen$team, seen$season, sep = "\r")]
  n <- vapply(hit, function(x) length(unique(x)), 0L); one <- ifelse(n == 1L, vapply(hit, function(x) if (length(x)) x[1] else NA_character_, ""), NA_character_)
  do.call(rbind, lapply(split(seq_along(one), seen$pid), function(r) {
    a <- unique(one[r][!is.na(one[r])])
    data.frame(pid = as.character(seen$pid[r[1]]), athlete_id = if (length(a) == 1) a else NA_character_,
               why = if (length(a) == 1) "matched" else if (length(a) > 1) "two people" else if (any(n[r] > 1)) "ambiguous" else "no match", stringsAsFactors = FALSE)
  }))
}

# Sum the named columns per player and game.
cdr_sum <- function(d, cols, by = c("pid", "game_id", "ord", "season")) {
  key <- do.call(paste, c(d[by], sep = "\r"))
  s <- rowsum(as.matrix(d[cols]), key, reorder = FALSE)
  cbind(d[!duplicated(key), by, drop = FALSE], as.data.frame(s), row.names = NULL)
}
# Game number k within each `seq` (player, or player-season), in `ord` then game id order.
cdr_number_games <- function(d) {
  d <- d[order(d$seq, d$ord, d$game_id), ]
  d$k <- ave(seq_len(nrow(d)), d$seq, FUN = seq_along)
  d
}

# ---- clutch --------------------------------------------------------------------
# e: play-by-play rows of the WNBA regular season. Clutch time as pbp_engine.R.
cdr_is_clutch <- function(e) !is.na(e$period) & e$period >= 4 & (e$clock_minutes * 60 + e$clock_seconds) <= 300 &
  abs(e$home_score - e$away_score) <= 5
cdr_clutch_plays <- function(e) {
  s <- e[e$shooting_play %in% TRUE & !is.na(e$athlete_id_1) & cdr_is_clutch(e), ]
  ft <- grepl("free throw", tolower(s$type_text), fixed = TRUE); made <- s$scoring_play %in% TRUE
  data.frame(pid = as.character(s$athlete_id_1), game_id = as.character(s$game_id), ord = as.numeric(s$game_date), season = s$season,
             att = 1, made = as.numeric(made), pts = ifelse(made, ifelse(ft, 1, s$score_value), 0), raw_pts = ifelse(made, s$score_value, 0),
             fga = as.numeric(!ft), fgm = as.numeric(made & !ft), fg_pts = ifelse(made & !ft, s$score_value, 0),
             period = s$period, clock = s$clock_minutes * 60 + s$clock_seconds, margin = abs(s$home_score - s$away_score),
             text = s$text, stringsAsFactors = FALSE)
}
CDR_CLUTCH_COLS <- c("att", "made", "pts", "fga", "fgm", "fg_pts")

# ---- defense -------------------------------------------------------------------
# Shots matched to possessions as build_defense_dataset.R: same game and period, the
# shot's second inside the possession, first match in start order.
cdr_match_shots <- function(shots, poss) {
  s <- data.table::as.data.table(shots); p <- data.table::as.data.table(poss)
  num <- function(re) { m <- regmatches(s$clock, regexec(re, s$clock)); v <- as.numeric(vapply(m, function(x) if (length(x) > 1) x[2] else NA_character_, "")); v[is.na(v)] <- 0; v }
  sec <- round(num("PT([0-9]+)M") * 60 + num("M([0-9]+(\\.[0-9]+)?)S"))
  s$sec_start <- sec; s$sec_end <- sec
  p$start_sec <- round(pmax(p$start_seconds_remaining, p$end_seconds_remaining))
  p$end_sec <- round(pmin(p$start_seconds_remaining, p$end_seconds_remaining))
  s$game_id <- as.character(s$game_id); p$game_id <- as.character(p$game_id)
  s$period <- as.integer(s$period); p$period <- as.integer(p$period)
  data.table::setkeyv(p, c("game_id", "period", "end_sec", "start_sec"))
  as.data.frame(data.table::foverlaps(s, p, by.x = c("game_id", "period", "sec_start", "sec_end"), type = "within", mult = "first"))
}
CDR_POS5 <- c("PG", "SG", "SF", "PF", "C")
CDR_DEF <- paste0("def_player_", 1:5)
cdr_five <- function(d, cols) do.call(rbind, lapply(CDR_DEF, function(v) { x <- cbind(pid = as.character(d[[v]]), d[cols]); x[!is.na(x$pid), ] }))

# One row per defender and game: possessions, shots, rim shots, shooter positions
# (published and name-matched), and his team's possessions and rim shots that game.
# m: matched shots with spos (published shooter position) and npos (name-matched, NA if none).
cdr_defense_games <- function(m, poss) {
  m$shot <- 1; m$rim <- as.numeric(m$shot_distance <= 4); m$rim_made <- as.numeric(m$rim == 1 & m$shot_result == "Made")
  for (q in CDR_POS5) { m[[paste0("s_", q)]] <- as.numeric(m$spos == q); m[[paste0("n_", q)]] <- as.numeric(m$npos %in% q) }
  sc <- c("shot", "rim", "rim_made", paste0("s_", CDR_POS5), paste0("n_", CDR_POS5))
  m$season <- m$season.p; by <- c("pid", "game_id", "season", "defense_team_id")
  sh <- cdr_sum(cdr_five(m[!is.na(m$defense_team_id), ], c("game_id", "season", "defense_team_id", sc)), sc, by)
  poss$poss <- 1
  po <- cdr_sum(cdr_five(poss, c("game_id", "season", "defense_team_id", "poss")), "poss", by)
  id <- function(d, v = by) do.call(paste, c(d[v], sep = "\r"))
  i <- match(id(po), id(sh)); if (!all(id(sh) %in% id(po))) stop("A defender has shots but no possession in a game")
  out <- po; for (v in sc) { out[[v]] <- sh[[v]][i]; out[[v]][is.na(out[[v]])] <- 0 }
  tg <- cdr_team_games(m, poss); j <- match(id(out, c("game_id", "defense_team_id")), id(tg, c("game_id", "defense_team_id")))
  out$t_poss <- tg$t_poss[j]; out$t_rim <- tg$t_rim[j]; out$ord <- 0
  out$n_all <- rowSums(out[paste0("n_", CDR_POS5)])
  out
}
cdr_team_games <- function(m, poss) {
  k <- paste(poss$game_id, poss$defense_team_id, sep = "\r"); tp <- rowsum(rep(1, nrow(poss)), k)
  r <- m[!is.na(m$defense_team_id) & m$shot_distance <= 4, ]; tr <- rowsum(rep(1, nrow(r)), paste(r$game_id, r$defense_team_id, sep = "\r"))
  g <- do.call(rbind, strsplit(rownames(tp), "\r")); rim <- tr[match(rownames(tp), rownames(tr)), 1]; rim[is.na(rim)] <- 0
  data.frame(game_id = g[, 1], defense_team_id = g[, 2], t_poss = tp[, 1], t_rim = rim, row.names = NULL, stringsAsFactors = FALSE)
}
# Entropy of the five shooter-position shares, as the builder (shares rounded to one
# decimal, center the remainder).
cdr_versatility <- function(s, prefix) {
  n <- as.matrix(s[paste0(prefix, CDR_POS5)]); tot <- rowSums(n); p <- round(n / tot * 100, 1)
  p[, 5] <- round(100 - rowSums(p[, 1:4, drop = FALSE]), 1); p <- p / 100
  h <- -rowSums(ifelse(p > 0, p * log(ifelse(p > 0, p, 1)), 0)) / log(5) * 100
  ifelse(tot > 0, h, NA_real_)
}
# Rim attempts per 100 possessions with him off the floor minus the same with him on.
cdr_deterrence <- function(rim, poss, t_rim, t_poss) {
  off_p <- pmax(0, t_poss - poss); off_r <- pmax(0, t_rim - rim)
  ifelse(poss > 0, pmax(0, ifelse(off_p > 0, off_r / off_p, rim / poss) - rim / poss) * 100, NA_real_)
}

# ---- the figures, each a function of summed game rows --------------------------
cdr_stat <- function(key, table, unit, grid, parts, value) list(key = key, table = table, unit = unit, grid = grid, parts = parts, value = value)
CDR_STATS <- list(
  cdr_stat("clutchFgPct", "clutch", "att", "clutch_attempts", "made", function(s) 100 * cdr_ratio(s$made, s$att)),
  cdr_stat("clutchPpp", "clutch", "att", "clutch_attempts", "pts", function(s) cdr_ratio(s$pts, s$att)),
  cdr_stat("clutchPoints", "played", "games", "games", "pts", function(s) cdr_ratio(s$pts, s$games)),
  cdr_stat("clutchFgPct_fg", "clutch", "fga", "clutch_fga", "fgm", function(s) 100 * cdr_ratio(s$fgm, s$fga)),
  cdr_stat("clutchPpp_fg", "clutch", "fga", "clutch_fga", "fg_pts", function(s) cdr_ratio(s$fg_pts, s$fga)),
  cdr_stat("rimDfgDelta", "defense", "rim", "rim_shots", "rim_made", function(s) 100 * cdr_ratio(s$rim_made, s$rim)),
  cdr_stat("rimDeterrenceIndex", "defense", "poss", "defensive_possessions", c("rim", "t_rim", "t_poss"),
           function(s) cdr_deterrence(s$rim, s$poss, s$t_rim, s$t_poss)),
  cdr_stat("versatilityScore", "defense", "shot", "defended_shots", paste0("s_", CDR_POS5), function(s) cdr_versatility(s, "s_")),
  cdr_stat("versatilityScore_named", "defense", "n_all", "defended_shots", paste0("n_", CDR_POS5), function(s) cdr_versatility(s, "n_"))
)
names(CDR_STATS) <- vapply(CDR_STATS, `[[`, "", "key")

# ---- split halves --------------------------------------------------------------
# d: player-games with ps (the resampling block: player-season or player), seq (the unit
# compared, here the same as ps), grp (the position group it is centred
# on, NA if unknown), season (the season, or "pooled"), k (game number) and the summed columns.
# mode "halves": odd games against even games, each walked in whole games to n units.
# mode "rest": the first n units against the remaining games (n units or more).
# Returns one row per unit and n: n, ps, season, grp, x, y, ux, uy.
cdr_pairs <- function(d, st, grid, mode = "halves") {
  parts <- unique(c(st$unit, st$parts))
  half <- if (mode == "halves") d$k %% 2L else 1L
  run <- paste(d$seq, half, sep = "\r")
  o <- order(run, d$k); d <- d[o, ]; run <- run[o]; half <- rep_len(half, length(o))[o]
  cum <- as.data.frame(lapply(d[parts], function(v) ave(v, run, FUN = cumsum)))
  last <- which(!duplicated(run, fromLast = TRUE)); names(last) <- run[last]
  do.call(rbind, lapply(grid, function(n) {
    hit <- which(cum[[st$unit]] >= n); hit <- hit[!duplicated(run[hit])]
    if (mode == "halves") {
      a <- hit[half[hit] == 1L]; b <- hit[half[hit] == 0L]
      m <- match(d$seq[a], d$seq[b]); a <- a[!is.na(m)]; b <- b[m[!is.na(m)]]
      sa <- cum[a, , drop = FALSE]; sb <- cum[b, , drop = FALSE]
    } else {
      a <- hit; sa <- cum[a, , drop = FALSE]; sb <- cum[last[run[a]], , drop = FALSE] - sa
      keep <- sb[[st$unit]] >= n; a <- a[keep]; sa <- sa[keep, , drop = FALSE]; sb <- sb[keep, , drop = FALSE]
    }
    if (!length(a)) return(NULL)
    data.frame(n = n, ps = d$ps[a], season = d$season[a], grp = d$grp[a], x = st$value(sa), y = st$value(sb),
               ux = sa[[st$unit]], uy = sb[[st$unit]], stringsAsFactors = FALSE)
  }))
}

# Players without a position group are left out. Subtract the season-and-group mean from each half, at each n.
cdr_centre <- function(p) {
  p <- p[is.finite(p$x) & is.finite(p$y) & !is.na(p$grp), ]
  g <- paste(p$n, p$season, p$grp, sep = "\r")
  p$x <- p$x - ave(p$x, g); p$y <- p$y - ave(p$y, g)
  p
}
# Pearson r at each n; empty under min_n different player-seasons.
cdr_curve <- function(p, grid, min_n = 30L) vapply(grid, function(n) {
  q <- p[p$n == n & is.finite(p$x) & is.finite(p$y), ]
  if (length(unique(q$ps)) < min_n || stats::sd(q$x) == 0 || stats::sd(q$y) == 0) NA_real_ else stats::cor(q$x, q$y)
}, 0)
cdr_status <- function(curve, ranked = 0.7, early = 0.5) {
  m <- suppressWarnings(max(curve, na.rm = TRUE))
  if (!is.finite(m)) "hidden" else if (m >= ranked) "ranked" else if (m >= early) "early_read" else "hidden"
}
