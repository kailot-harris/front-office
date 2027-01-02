# ==============================================================================
# tools/clutch_defense_reliability_second.R - second derivation of the clutch and
# defense reliability figures (kailot-harris/front-office#384).
#
# Path 1 is tools/clutch_defense_reliability_study.R with
# R/clutch_defense_reliability.R and the model functions of rapm_engine.R. This script
# sources none of them. It reads the data files again, finds each shot's possession with
# a search inside its period, matches names by the end of the written name, walks every
# player's games one by one, and solves the defensive RAPM from a table of who shared the
# floor with whom. Shared with path 1: the data files and the atomic CSV writer.
# Checks each curve at its highest point, its crossings and the grid step before.
# Writes docs/research/clutch_defense_reliability_second_derivation.csv and _second_checks.json.
# Usage: Rscript tools/clutch_defense_reliability_second.R   (CDR_ROOT as in the study)
#   CDR_PLANT=1  adds one point to one clutch shot and one rim make first, to show the
#                check failing; writes nothing
#   CDR_DROP_OWN=1  exploratory (rules Amendment 3): leaves out the shots given to a possession in
#                which the shooter's own team defends; writes only _own_team_check.csv
# ==============================================================================
suppressMessages(library(jsonlite)); source("R/atomic_write.R")
ROOT <- Sys.getenv("CDR_ROOT", "../.."); PLANT <- identical(Sys.getenv("CDR_PLANT"), "1"); DROP <- identical(Sys.getenv("CDR_DROP_OWN"), "1")
S <- fromJSON("docs/research/clutch_defense_reliability_study_results.json", simplifyVector = FALSE)
rd <- function(f) { a <- Filter(function(x) basename(x$file) == f, S$audit$files)[[1]]; p <- file.path(ROOT, a$file)
  if (!identical(unname(tools::md5sum(p)), a$md5)) stop("md5 differs: ", f); readRDS(p) }
bare <- function(x) { attributes(x) <- attributes(x)["names"]; x }
SEAS <- unlist(S$settings$seasons)
modal <- function(v) { u <- sort(unique(v)); u[which.max(vapply(u, function(a) sum(v == a, na.rm = TRUE), 0))] }

# ---- clutch: one row per shooting play, then games in date order ---------------
e <- bare(rd("wnba_espn_pbp_cache.rds")); b <- bare(rd("player_box_scores_cache.rds"))
code <- function(t) { t[t == "CONN"] <- "CON"; t[t == "NYL"] <- "NY"; t[t == "LAS"] <- "LA"; t[t == "LVA"] <- "LV"; t[t == "WAS"] <- "WSH"; t[t == "PHO"] <- "PHX"; t[t == "GSV"] <- "GS"; t[t == "PDX"] <- "POR"; t }
CLUBS <- c("ATL", "CHI", "CON", "DAL", "GS", "IND", "LA", "LV", "MIN", "NY", "PHX", "POR", "SEA", "TOR", "WSH")
bt <- code(as.character(b$team_abbreviation)); club <- bt %in% CLUBS
role <- tapply(b$athlete_position_abbreviation[club], b$athlete_id[club], modal)
ok <- which(e$season_type == 2 & e$season %in% SEAS & code(as.character(e$home_team_abbrev)) %in% CLUBS & code(as.character(e$away_team_abbrev)) %in% CLUBS)
games_held <- unique(e$game_id[ok])
k <- ok[e$shooting_play[ok] %in% TRUE & !is.na(e$athlete_id_1[ok]) & e$period[ok] > 3]
k <- k[which(60 * e$clock_minutes[k] + e$clock_seconds[k] < 300.0001 & e$home_score[k] - e$away_score[k] < 5.5 & e$away_score[k] - e$home_score[k] < 5.5)]
free <- startsWith(tolower(e$type_text[k]), "free throw") | grepl("free throw", tolower(e$type_text[k])); went_in <- !is.na(e$scoring_play[k]) & e$scoring_play[k]
C <- data.frame(pid = as.character(e$athlete_id_1[k]), game = as.character(e$game_id[k]), day = as.numeric(e$game_date[k]), y = e$season[k],
  A = 1, M = went_in * 1, P = went_in * ifelse(free, 1, e$score_value[k]), Q = 1 * !free, QM = went_in * (!free), QP = went_in * (!free) * e$score_value[k])
if (PLANT) { big <- names(which.max(table(C$pid))); C$P[C$pid == big] <- C$P[C$pid == big] + 1 }
pl <- which(club & b$season_type == 2 & b$season %in% SEAS & !is.na(b$minutes) & b$minutes > 0 & b$game_id %in% games_held)
G <- unique(data.frame(pid = as.character(b$athlete_id[pl]), game = as.character(b$game_id[pl]), day = as.numeric(b$game_date[pl]), y = b$season[pl]))
pts <- tapply(C$P, paste(C$pid, C$game), sum); G$P <- pts[paste(G$pid, G$game)]; G$P[is.na(G$P)] <- 0; G$G <- 1
C$grp <- unname(role[C$pid]); G$grp <- unname(role[G$pid])

# ---- defense: shots, possessions, names ----------------------------------------
z <- rd("wnba_pbp_cache.rds"); q <- bare(z$possessions); nm <- bare(z$player_names); s <- bare(rd("wnba_shots_cache.rds")); cw <- bare(rd("player_id_crosswalk.rds"))
q$gid <- as.character(q$game_id); five_def <- cbind(q$def_player_1, q$def_player_2, q$def_player_3, q$def_player_4, q$def_player_5)
mmss <- function(v) { v <- sub("^PT", "", sub("S$", "", v)); round(60 * as.numeric(sub("M.*", "", v)) + as.numeric(sub(".*M", "", v))) }
s$sec <- mmss(s$clock)
hi <- round(pmax(q$start_seconds_remaining, q$end_seconds_remaining)); lo <- round(pmin(q$start_seconds_remaining, q$end_seconds_remaining))
by_p <- split(seq_along(q$gid), paste(q$gid, q$period)); by_s <- split(seq_along(s$sec), paste(s$game_id, s$period))
hit <- rep(NA_integer_, length(s$sec))
for (g in intersect(names(by_s), names(by_p))) { r <- by_p[[g]]; r <- r[order(lo[r], hi[r])]
  for (i in by_s[[g]]) { w <- r[lo[r] <= s$sec[i] & hi[r] >= s$sec[i]]; if (length(w)) hit[i] <- w[1] } }
team_of <- tapply(code(as.character(s$team_tricode)), s$team_id, modal)
tidy <- function(x) { x <- gsub(" (Jr\\.?|Sr\\.?|II|III|IV)$", "", x); x <- tolower(iconv(x, to = "ASCII//TRANSLIT")); paste0(" ", trimws(gsub("[^a-z ]", "", x))) }
full <- unique(data.frame(id = as.character(b$athlete_id), nm = tidy(b$athlete_display_name), t = bt, y = b$season)); full_by <- split(full, paste(full$t, full$y))
seen <- unique(rbind(data.frame(pid = s$person_id, nm = s$player_name, t = s$team_id, y = s$season),
  data.frame(pid = as.vector(five_def), nm = nm$player_name[match(as.vector(five_def), nm$person_id)], t = rep(q$defense_team_id, 5), y = rep(q$season, 5))))
seen <- seen[!is.na(seen$pid) & !is.na(seen$nm), ]; seen$t <- unname(team_of[as.character(seen$t)]); seen <- seen[!is.na(seen$t), ]; seen$nm <- tidy(seen$nm)
found <- vapply(seq_len(nrow(seen)), function(i) { f <- full_by[[paste(seen$t[i], seen$y[i])]]; if (is.null(f)) return(NA_character_); a <- unique(f$id[endsWith(f$nm, seen$nm[i])]); if (length(a) == 1) a else NA_character_ }, "")
who <- tapply(found, seen$pid, function(v) { v <- unique(v[!is.na(v)]); if (length(v) == 1) v else NA_character_ }); who <- setNames(as.character(who), names(who))
spot <- tapply(seq_along(b$athlete_id), b$athlete_id, function(i) { p <- modal(b$athlete_position_abbreviation[i])
  if (p != "C" && all(is.na(if (p == "G") b$assists[i] else b$rebounds[i]))) return(NA_character_)   # listed, never played
  if (p == "G") (if (mean(b$assists[i], na.rm = TRUE) >= 3) "PG" else "SG") else if (p == "F") (if (mean(b$rebounds[i], na.rm = TRUE) <= 5) "SF" else "PF") else "C" })
shooter <- as.character(s$person_id); pub <- unname(spot[as.character(cw$espn_athlete_id)[match(shooter, as.character(cw$wnba_player_id))]]); pub[is.na(pub)] <- "SF"
real <- unname(spot[who[shooter]])
keep <- !is.na(hit) & substr(as.character(s$game_id), 1, 3) == "102" & q$season[hit] %in% SEAS; if (DROP) keep <- keep & q$defense_team_id[hit] != s$team_id
i <- which(keep); POS <- c("PG", "SG", "SF", "PF", "C")
near <- 1 * (s$shot_distance[i] < 4.5); inn <- near * (s$shot_result[i] == "Made")
if (PLANT) inn[which(near == 1 & inn == 0)[1:200]] <- 1
M <- cbind(shot = 1, rim = near, rmade = inn, sapply(POS, function(p) 1 * (pub[i] == p)), sapply(POS, function(p) 1 * (real[i] %in% p))); colnames(M)[9:13] <- paste0("n", POS)
r102 <- which(substr(q$gid, 1, 3) == "102" & q$season %in% SEAS)
D <- data.frame(pid = as.character(as.vector(five_def[r102, ])), game = rep(q$gid[r102], 5), t = rep(q$defense_team_id[r102], 5), poss = 1)
D <- D[!is.na(D$pid), ]; dk <- paste(D$pid, D$game, D$t); dn <- tapply(D$poss, dk, sum); D <- D[!duplicated(dk), ]; D$poss <- as.vector(dn[paste(D$pid, D$game, D$t)])
ds <- five_def[hit[i], ]; sk <- paste(as.vector(ds), rep(q$gid[hit[i]], 5), rep(q$defense_team_id[hit[i]], 5)); on <- !is.na(as.vector(ds)); MM <- M[rep(seq_along(i), 5), ]
for (v in colnames(M)) { a <- tapply(MM[on, v], sk[on], sum)[paste(D$pid, D$game, D$t)]; a[is.na(a)] <- 0; D[[v]] <- as.vector(a) }
tp <- table(paste(q$gid, q$defense_team_id)[r102]); D$tposs <- as.vector(tp[paste(D$game, D$t)])
tr <- tapply(near, paste(q$gid, q$defense_team_id)[hit[i]], sum); D$trim <- as.vector(tr[paste(D$game, D$t)]); D$trim[is.na(D$trim)] <- 0
D$nall <- rowSums(D[paste0("n", POS)]); D$day <- 0; D$y <- "all"; D$grp <- unname(role[who[D$pid]])

# ---- halves, one player at a time ----------------------------------------------
walk <- function(d, v) lapply(split(d, paste(d$y, d$pid)), function(x) {
  o <- unique(x[c("day", "game")]); o <- o$game[order(o$day, o$game)]
  m <- t(vapply(o, function(g) colSums(as.matrix(x[x$game == g, v, drop = FALSE])), numeric(length(v)))); if (length(v) == 1) m <- t(m)
  colnames(m) <- v; list(m = m, grp = paste(x$y[1], x$grp[1]), known = !is.na(x$grp[1])) })
half <- function(m, unit, n) { t <- 0; for (j in seq_len(nrow(m))) { t <- t + m[j, unit]; if (t >= n) return(colSums(m[seq_len(j), , drop = FALSE])) }; NULL }
mix <- function(n) { p <- round(100 * n / sum(n), 1); p[5] <- round(100 - sum(p[1:4]), 1); p <- p[p > 0] / 100; 100 * sum(p * log(1 / p)) / log(5) }
deter <- function(s) { off <- s[["tposs"]] - s[["poss"]]; on <- s[["rim"]] / s[["poss"]]; if (off <= 0) 0 else max(0, 100 * ((s[["trim"]] - s[["rim"]]) / off - on)) }
tab <- list(C = walk(C, c("A", "M", "P", "Q", "QM", "QP")), G = walk(G, c("G", "P")), D = walk(D, c("poss", colnames(M), "nall", "tposs", "trim")))
F <- list(clutchFgPct = list("C", "A", function(s) 100 * s[["M"]] / s[["A"]]), clutchPpp = list("C", "A", function(s) s[["P"]] / s[["A"]]), clutchPoints = list("G", "G", function(s) s[["P"]] / s[["G"]]),
  clutchFgPct_fg = list("C", "Q", function(s) 100 * s[["QM"]] / s[["Q"]]), clutchPpp_fg = list("C", "Q", function(s) s[["QP"]] / s[["Q"]]),
  rimDfgDelta = list("D", "rim", function(s) 100 * s[["rmade"]] / s[["rim"]]), rimDeterrenceIndex = list("D", "poss", deter),
  versatilityScore = list("D", "shot", function(s) mix(s[POS])), versatilityScore_named = list("D", "nall", function(s) mix(s[paste0("n", POS)])))
pearson <- function(x, y, g) { x <- x - tapply(x, g, mean)[g]; y <- y - tapply(y, g, mean)[g]; x <- x - mean(x); y <- y - mean(y); sum(x * y) / sqrt(sum(x^2) * sum(y^2)) }
at <- function(key, n) {
  f <- F[[key]]; x <- y <- numeric(); g <- character()
  for (p in tab[[f[[1]]]]) { if (!p$known) next
    odd <- seq_len(nrow(p$m)) %% 2 == 1
    a <- half(p$m[odd, , drop = FALSE], f[[2]], n); if (is.null(a)) next
    d <- half(p$m[!odd, , drop = FALSE], f[[2]], n); if (is.null(d)) next
    u <- f[[3]](a); w <- f[[3]](d); if (is.finite(u) && is.finite(w)) { x <- c(x, u); y <- c(y, w); g <- c(g, p$grp) } }
  c(pearson(x, y, g), length(x))
}

# ---- defensive RAPM: ridge solved from counts of who shared the floor ----------
off5 <- cbind(q$off_player_1, q$off_player_2, q$off_player_3, q$off_player_4, q$off_player_5)
ridge <- function(rows) {
  rows <- rows[rowSums(is.na(off5[rows, ])) + rowSums(is.na(five_def[rows, ])) == 0 & !is.na(q$points[rows]) & q$points[rows] >= 0 & q$points[rows] <= 8]
  ids <- sort(unique(c(off5[rows, ], five_def[rows, ]))); p <- length(ids); J <- cbind(matrix(match(off5[rows, ], ids), ncol = 5), matrix(match(five_def[rows, ], ids), ncol = 5) + p)
  y <- q$points[rows] - mean(q$points[rows]); XX <- matrix(0, 2 * p, 2 * p); Xy <- numeric(2 * p)
  for (a in 1:10) { Xy <- Xy + vapply(split(y, factor(J[, a], seq_len(2 * p))), sum, 0); for (d in 1:10) XX <- XX + matrix(tabulate((J[, d] - 1) * 2 * p + J[, a], 4 * p * p), 2 * p) }
  n <- diag(XX); diag(XX) <- n + S$settings$rapm_lambda; v <- -100 * solve(XX, Xy)[p + seq_len(p)]
  data.frame(pid = as.character(ids), v = v, n = pmin(n[seq_len(p)], n[p + seq_len(p)]))
}
gs <- sort(unique(q$gid[r102])); odd <- match(q$gid[r102], gs) %% 2 == 1; R1 <- ridge(r102[odd]); R0 <- ridge(r102[!odd]); R <- merge(R1, R0, by = "pid"); R$grp <- unname(role[who[R$pid]])
rapm_at <- function(n) { w <- R[R$n.x >= n & R$n.y >= n & !is.na(R$grp), ]; c(pearson(w$v.x, w$v.y, w$grp), nrow(w)) }

if (DROP) {
  w <- do.call(rbind, lapply(c("rimDfgDelta", "rimDeterrenceIndex", "versatilityScore", "versatilityScore_named"), function(k) do.call(rbind, lapply(S$stats[[k]]$split_half, function(x) {
    if (is.null(x$r)) return(NULL); z <- at(k, x$n); data.frame(key = k, n = x$n, r_study = x$r, r_without = round(z[1], 4), players_study = x$n_players, players_without = z[2]) }))))
  write_csv_atomic(w, "docs/research/clutch_defense_reliability_own_team_check.csv", row.names = FALSE); print(w, row.names = FALSE); quit(save = "no")
}
stopifnot(setequal(c(names(F), "dRapm"), names(S$stats)))
out <- do.call(rbind, lapply(names(S$stats), function(k) {
  s <- S$stats[[k]]; g <- vapply(s$split_half, function(x) as.numeric(x$n), 0)
  cr <- unlist(c(s$early_read_minimum, s$ranked_minimum)); i <- match(c(cr, s$max_r_n), g)
  do.call(rbind, lapply(sort(unique(g[c(i, i[i > 1] - 1)])), function(n) { row <- s$split_half[[match(n, g)]]; z <- if (k == "dRapm") rapm_at(n) else at(k, n)
    data.frame(key = k, n = n, r_study = row$r, r_second = round(z[1], 4), players_study = row$n_players, players_second = z[2], difference = round(z[1] - row$r, 4)) }))
}))
# Shots given to a possession in which the shooter's own team defends: the clocks are whole seconds, so a
# shot on the boundary of two possessions can land in the neighbour. The site's build has the same error.
own <- q$defense_team_id[hit[i]] == s$team_id[i]
side <- list(shots = length(i), shots_own_team = sum(own), rim_shots = sum(near), rim_shots_own_team = sum(near[own]), figures = nrow(out),
  largest_difference = max(abs(out$difference)), site_position_differs = sum(!is.na(real[i]) & real[i] != pub[i]), named_shooters_shots = sum(!is.na(real[i])))
if (!PLANT) write_json_atomic(side, "docs/research/clutch_defense_reliability_second_checks.json", auto_unbox = TRUE, pretty = TRUE)
if (!PLANT) write_csv_atomic(out, "docs/research/clutch_defense_reliability_second_derivation.csv", row.names = FALSE)
print(out, row.names = FALSE)
cat(sprintf("%d figures; largest difference %.4f; player counts differ in %d\n", nrow(out), max(abs(out$difference)), sum(out$players_study != out$players_second)))
if (max(abs(out$difference)) > 0.0002 || any(out$players_study != out$players_second)) { cat("SECOND DERIVATION DISAGREES\n"); quit(status = 1) }
