# ==============================================================================
# tools/clutch_reliability_second.R - second derivation of the clutch and matchup
# reliability figures (kailot-harris/front-office#383).
#
# Path 1 is tools/clutch_reliability_study.R with R/clutch_reliability.R. This script
# sources neither: it counts clutch shots, turnovers and matchup events from the raw
# play-by-play again and walks each player's games one at a time. Shared: the
# play-order step pbp_apply_play_order() and, for the three win probability
# statistics only, the per-game values in clr_player_games.rds (their season sums
# were compared with production's own function in the study run).
# Checks each curve at its highest point, its crossings and the grid step before them.
# Writes docs/research/clutch_reliability_second_derivation.csv.
# Usage: Rscript tools/clutch_reliability_second.R   (CLR_ROOT, CLR_CACHE as in the study)
# ==============================================================================
suppressMessages({library(jsonlite); source("pbp_cache_utils.R"); source("R/atomic_write.R")})
ROOT <- Sys.getenv("CLR_ROOT", "../.."); CACHE <- Sys.getenv("CLR_CACHE", file.path(ROOT, "audit/clutch-rel-383"))
S <- fromJSON("docs/research/clutch_reliability_study_results.json", simplifyVector = FALSE)
rules <- fromJSON("docs/research/clutch_reliability_rules.json", simplifyVector = FALSE)
md5 <- setNames(vapply(rules$data_files, `[[`, "", "md5"), vapply(rules$data_files, `[[`, "", "file"))
rd <- function(f) { p <- file.path(ROOT, f); if (!identical(unname(tools::md5sum(p)), md5[[f]])) stop("md5 differs: ", f); as.data.frame(readRDS(p)) }
num <- function(v) suppressWarnings(as.numeric(v)); low <- function(v) tolower(ifelse(is.na(v), "", v))

season_rows <- function(y) {
  box <- rd(sprintf("backtest_637/data/box/player_box_%d.rds", y)); box <- box[box$season_type == 2, ]
  box <- box[which(num(box$minutes) > 0 & !is.na(box$athlete_id)), ]
  id <- paste(box$game_id, box$athlete_id); box <- box[match(unique(id), id), ]; id <- unique(id)
  P <- rd(sprintf("backtest_637/data/pbp/pbp_%d.rds", y)); P <- P[P$season_type == 2, ]
  P$game_id <- as.character(P$game_id); P <- suppressMessages(pbp_apply_play_order(P))
  P <- P[order(P$game_id, P$game_play_number), ]; n <- nrow(P)
  new <- c(TRUE, P$game_id[-1] != P$game_id[-n])
  ph <- c(0, num(P$home_score)[-n]); pa <- c(0, num(P$away_score)[-n]); ph[new] <- 0; pa[new] <- 0
  left <- 60 * num(P$clock_minutes) + num(P$clock_seconds)
  C <- P[which(P$period_number > 3 & left <= 300 & abs(ph - pa) <= 5), ]
  tt <- low(C$type_text); tx <- low(C$text); k <- paste(C$game_id, C$athlete_id_1)
  ft <- grepl("free throw", tt); shot <- C$shooting_play %in% TRUE & !ft; good <- C$scoring_play %in% TRUE
  X <- num(C$coordinate_x); Y <- num(C$coordinate_y)
  far <- !is.na(X) & !is.na(Y) & (sqrt((41.75 - abs(X))^2 + Y^2) >= 23.7 | abs(Y) >= 21.9)
  words <- grepl("three point", tx) | grepl("3-point", tx) | grepl("three-point", tx) | grepl("3pt", tx)
  tri <- (good & num(C$score_value) %in% 3) | (!good & (words | far))
  near <- !is.na(X) & !is.na(Y) & sqrt(X^2 + Y^2) <= 4.5
  rim <- !tri & (near | grepl("layup", tt) | grepl("dunk", tt) | grepl("tip", tt) | grepl("hook", tt) | grepl("putback", tt))
  mid <- !tri & !rim; to <- grepl("turnover", tt) | grepl("turnover", tx)
  alone <- is.na(C$athlete_id_2) | as.character(C$athlete_id_2) %in% c("", "0")
  E <- cbind(fga = shot, fta = ft, tov = to, pts = ifelse(shot & good, 2 + tri, 0) + (ft & good), fgm = shot & good, una = shot & good & alone,
             ra = shot & rim, rm = shot & rim & good, ma = shot & mid, mm = shot & mid & good, ta = shot & tri, tm = shot & tri & good) * 1
  own <- !is.na(C$athlete_id_1) & !is.na(C$team_id)
  off <- rowsum(E[own, ], k[own])
  tk <- paste(C$game_id, C$team_id); has_team <- !is.na(C$team_id)
  team <- rowsum((E[, "fga"] + 0.44 * E[, "fta"] + E[, "tov"])[has_team], tk[has_team])
  first <- match(rownames(off), k[own]); team_use <- team[match(tk[own][first], rownames(team)), 1]
  # matchup events against each of five positions
  grp <- toupper(substr(ifelse(is.na(box$athlete_position_abbreviation), "", box$athlete_position_abbreviation), 1, 9))
  grp <- ifelse(grp %in% c("PG", "SG") | grepl("^G", grp), "G", ifelse(grp %in% c("SF", "PF") | grepl("^F", grp), "F", ifelse(grepl("^C", grp), "C", NA)))
  pid <- as.character(box$athlete_id); most <- vapply(split(grp, pid), function(v) { t <- table(v); if (length(t)) names(t)[which.max(t)] else NA_character_ }, "")
  a <- tapply(num(box$assists), pid, function(v) sum(v, na.rm = TRUE) / length(v)); r <- tapply(num(box$rebounds), pid, function(v) sum(v, na.rm = TRUE) / length(v))
  five <- most; g <- names(most)
  five[most %in% "G"] <- ifelse(a[g[most %in% "G"]] >= 3.8, "PG", "SG"); five[most %in% "F"] <- ifelse(r[g[most %in% "F"]] >= 5.8, "PF", "SF")
  A <- as.character(P$athlete_id_1); B <- as.character(P$athlete_id_2); t2 <- low(P$text); nx <- c(A[-1], NA)
  M <- NULL
  for (w in c("block", "steal")) { i <- which(grepl(w, t2) & !is.na(A) & !is.na(B)); M <- rbind(M, cbind(P$game_id[i], B[i], five[A[i]])) }
  i <- which(grepl("Shooting Foul", P$type_text) & !is.na(A) & !is.na(nx)); M <- rbind(M, cbind(P$game_id[i], A[i], five[nx[i]]))
  M <- M[!is.na(M[, 3]), ]; pos <- c("PG", "SG", "SF", "PF", "C")
  mu <- rowsum(outer(M[, 3], pos, `==`) * 1, paste(M[, 1], M[, 2])); colnames(mu) <- pos
  get0 <- function(m) { z <- m[match(id, rownames(m)), , drop = FALSE]; z[is.na(z)] <- 0; z }
  o <- get0(cbind(off, tp = ifelse(is.na(team_use), 0, team_use)))
  z0 <- function(v) ifelse(is.na(v), 0, v)
  stl <- z0(num(box$steals)); min <- num(box$minutes)
  lead <- max(36 * tapply(stl, pid, sum) / pmax(tapply(min, pid, sum), 40))
  data.frame(season = y, pid = pid, game_id = as.character(box$game_id), date = as.character(box$game_date), min = min, stl = stl, lead = lead,
             bp = z0(num(box$points)), ba = z0(num(box$field_goals_attempted)), bf = z0(num(box$free_throws_attempted)), bt = z0(num(box$turnovers)),
             o, get0(mu), five = five[pid], stringsAsFactors = FALSE)
}
R <- do.call(rbind, lapply(unlist(S$settings$seasons), season_rows))
T1 <- readRDS(file.path(CACHE, "clr_player_games.rds"))$res
W <- do.call(rbind, lapply(T1, function(x) x$d[c("season", "pid", "game_id", "c_game", "oc_n", "hy", "oc", "ev", "hy_pub", "oc_pub", "ev_pub")]))
m <- match(paste(R$season, R$pid, R$game_id), paste(W$season, W$pid, W$game_id)); stopifnot(!anyNA(m))
R <- cbind(R, W[m, -(1:3)])
R$events <- R$PG + R$SG + R$SF + R$PF + R$C

ts <- function(p, a, f) 100 * p / (2 * (a + 0.44 * f)); tr <- function(t, a, f) 100 * t / (a + 0.44 * f + t)
even <- function(s, add = 0) { v <- c(s[["PG"]], s[["SG"]], s[["SF"]], s[["PF"]], s[["C"]]) + add; v <- v / sum(v); v <- v[v > 0]; -100 * sum(v * log(v)) / log(5) }
prior <- list(G = c(6, 6, 2, .8, .2), F = c(2.5, 3.5, 5, 3, 1), C = c(.8, 1.2, 3, 4, 6))
grp3 <- function(five) { if (is.na(five)) "F" else if (five %in% c("PG", "SG")) "G" else if (five %in% c("SF", "PF")) "F" else "C" }
guard <- function(s, add = rep(0, 5)) { v <- c(s[["PG"]], s[["SG"]], s[["SF"]], s[["PF"]], s[["C"]]) + add
  45 + 52 * (0.45 * (36 * s[["stl"]] / max(s[["min"]], 40)) / s[["lead"]] + 0.35 * sum(v[1:2]) / sum(v)) }
F <- list(
  clutchTsPct = list("fga", function(s, q) ts(s[["pts"]], s[["fga"]], s[["fta"]])),
  tsDelta = list("fga", function(s, q) ts(s[["pts"]], s[["fga"]], s[["fta"]]) - ts(s[["bp"]], s[["ba"]], s[["bf"]])),
  clutchPpp = list("fga", function(s, q) s[["pts"]] / (s[["fga"]] + 0.44 * s[["fta"]])),
  usciScore = list("fga", function(s, q) max(0, min(150, 100 * (if (s[["fgm"]] > 0) s[["una"]] / s[["fgm"]] else 0) * s[["pts"]] / (s[["fga"]] + 0.44 * s[["fta"]])))),
  tovFragility = list("fga", function(s, q) tr(s[["tov"]], s[["fga"]], s[["fta"]]) - tr(s[["bt"]], s[["ba"]], s[["bf"]])),
  clutchUsgPct = list("c_game", function(s, q) 100 * (s[["fga"]] + 0.44 * s[["fta"]] + s[["tov"]]) / max(1, s[["tp"]])),
  unassistedFgmPct = list("fgm", function(s, q) 100 * s[["una"]] / s[["fgm"]]),
  shotBreakdownRimPct = list("ra", function(s, q) 100 * s[["rm"]] / s[["ra"]]),
  shotBreakdownMidPct = list("ma", function(s, q) 100 * s[["mm"]] / s[["ma"]]),
  shotBreakdownThreePct = list("ta", function(s, q) 100 * s[["tm"]] / s[["ta"]]),
  cDwpaHybrid = list("c_game", function(s, q) s[["hy"]] / s[["oc_n"]]), cDwpaOnCourt = list("c_game", function(s, q) s[["oc"]] / s[["oc_n"]]),
  cDwpaEvent = list("c_game", function(s, q) s[["ev"]] / s[["c_game"]]),
  cDwpaHybrid_as_published = list("c_game", function(s, q) s[["hy_pub"]] / s[["oc_n"]]), cDwpaOnCourt_as_published = list("c_game", function(s, q) s[["oc_pub"]] / s[["oc_n"]]),
  cDwpaEvent_as_published = list("c_game", function(s, q) s[["ev_pub"]] / s[["c_game"]]),
  versatilityScore = list("events", function(s, q) even(s)), poaNavigation = list("events", function(s, q) guard(s)),
  versatilityScore_with_prior = list("events", function(s, q) even(s, prior[[q]])), poaNavigation_with_prior = list("events", function(s, q) guard(s, prior[[q]])))
stopifnot(setequal(names(F), names(S$stats)))

R <- R[order(R$season, R$pid, R$date, R$game_id), ]
cols <- setdiff(names(R)[vapply(R, is.numeric, TRUE)], c("season", "lead"))
players <- lapply(split(seq_len(nrow(R)), paste(R$season, R$pid)), function(i) {
  X <- as.matrix(R[i, cols]); odd <- seq_along(i) %% 2 == 1
  list(a = apply(X[odd, , drop = FALSE], 2, cumsum, simplify = FALSE), b = apply(X[!odd, , drop = FALSE], 2, cumsum, simplify = FALSE), lead = R$lead[i[1]], q = grp3(R$five[i[1]]))
})
one <- function(h, unit, n, fn, lead, q) { j <- which(h[[unit]] >= n)[1]; if (is.na(j)) return(NULL); s <- lapply(h, `[`, j); s$lead <- lead; fn(s, q) }
at <- function(key, n) {
  f <- F[[key]]; v <- lapply(players, function(p) { x <- one(p$a, f[[1]], n, f[[2]], p$lead, p$q); y <- one(p$b, f[[1]], n, f[[2]], p$lead, p$q); if (is.null(x) || is.null(y)) NULL else c(x, y) })
  v <- do.call(rbind, v); v <- v[is.finite(v[, 1]) & is.finite(v[, 2]), ]
  mx <- v[, 1] - mean(v[, 1]); my <- v[, 2] - mean(v[, 2]); c(sum(mx * my) / sqrt(sum(mx^2) * sum(my^2)), nrow(v))
}
out <- do.call(rbind, lapply(names(S$stats), function(k) {
  s <- S$stats[[k]]; g <- vapply(s$split_half, function(x) as.numeric(x$n), 0)
  cr <- unlist(c(s$early_read_minimum, s$ranked_minimum)); i <- match(cr, g)
  ns <- sort(unique(c(s$max_r_n, cr, g[i[i > 1] - 1])))
  do.call(rbind, lapply(ns, function(n) { row <- s$split_half[[match(n, g)]]; z <- at(k, n)
    data.frame(key = k, n = n, r_study = row$r, r_second = round(z[1], 4), players_study = row$n_players, players_second = z[2], difference = round(z[1] - row$r, 4)) }))
}))
write_csv_atomic(out, "docs/research/clutch_reliability_second_derivation.csv", row.names = FALSE)
print(out, row.names = FALSE)
cat(sprintf("%d figures; largest difference %.4f; player counts differ in %d\n", nrow(out), max(abs(out$difference)), sum(out$players_study != out$players_second)))
if (max(abs(out$difference)) > 0.0006 || any(out$players_study != out$players_second)) { cat("SECOND DERIVATION DISAGREES\n"); quit(status = 1) }
