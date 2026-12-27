# ==============================================================================
# tools/arena_shot_location_study.R (NBA_analytics#627)
# Rules: docs/research/arena_shot_location_rules.md. Reads local files only, never fetches.
# Usage (repo root): Rscript tools/arena_shot_location_study.R
# ASL_N_BOOT shrinks resamples for a smoke run; FO_COMPUTE_LOCK is handled by the caller.
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R"); source("R/defensive_onoff.R"); source("R/team_shot_defence.R"); source("R/arena_shot_location.R")
OUT <- "docs/research/arena_shot_location"
rules <- fromJSON(paste0(OUT, "_rules.json"), simplifyVector = FALSE)
CODE <- c("R/defensive_onoff.R", "tools/arena_shot_location_study.R", "R/arena_shot_location.R", "R/team_shot_defence.R", paste0(OUT, "_rules.json"))
git <- function(...) suppressWarnings(system2("git", shQuote(c(...)), stdout = TRUE, stderr = TRUE))
for (f in CODE) if (!is.null(attr(git("ls-files", "--error-unmatch", f), "status"))) stop("not committed: ", f)
if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files")
for (f in rules$data_files) { if (!file.exists(f$path)) stop("missing ", f$path)
  if (!identical(unname(tools::md5sum(f$path)), f$md5)) stop("md5 differs: ", f$path) }
SEED <- rules$seed; NB <- as.integer(Sys.getenv("ASL_N_BOOT", rules$blocks$n_boot)); set.seed(SEED)
MAIN <- unlist(rules$main_seasons); SHOW <- rules$display_season; ST <- unlist(rules$stats_seasons)
PP <- rules$smallest_difference$pp; FT <- rules$smallest_difference$feet; RMIN <- rules$smallest_difference$r
smallest <- function(m) if (m %in% ASL_FEET) FT else PP
RECENT <- 2022:2026; LAST <- max(MAIN)
path_of <- function(s) if (s >= 2026) sprintf("cache/arena627/nba_pbp_%d.rds", s) else sprintf("cache/arena627/q4/pbp_%d.rds", s)

# ---- Load, fit, resample two-week runs ---------------------------------------
quality <- list(); squality <- list(); est <- list(); drawsA <- list(); half <- list(); sest <- list(); match_rows <- list(); abbr <- NULL; team_map <- NULL; home_games <- list(); sample_rows <- list()
BOOT_M <- c(ASL_ZONES, "rim_short", "beyond_arc", "left_share", "mean_x")
one_season <- function(s) {
  raw <- as.data.frame(readRDS(path_of(s))); e <- asl_espn_shots(raw, s); key <- as.character(s)
  if (s == LAST) { g <- raw[raw$season_type %in% 2 & raw$home_team_id %in% 1:30 & !duplicated(raw$game_id), ]
    abbr <<- setNames(g$home_team_abbrev[match(1:30, g$home_team_id)], 1:30) }
  rm(raw); quality[[key]] <<- e$quality; sample_rows[[key]] <<- e$shots[order(e$shots$game_id, e$shots$seq), ][sample.int(nrow(e$shots), 30), c("season", "game_id", "period", "clock", "x", "y", "zone", "made", "text")]
  x <- asl_team_games(e$shots); X <- asl_design(x$tg)
  f <- asl_fit(x, X = X); est[[key]] <<- f; h1 <- x$tg[x$tg$is_home, ]; home_games[[key]] <<- tabulate(h1$home, 30)
  # odd and even home games of each arena, in date order
  o <- h1[order(h1$date, h1$game_id), ]; o$odd <- ave(seq_len(nrow(o)), o$home, FUN = seq_along) %% 2 == 1
  odd <- o$odd[match(x$tg$game_id, o$game_id)]
  half[[key]] <<- lapply(list(odd, !odd), function(r) { z <- asl_fit(x, "rim", rows = r, X = X); (z$U + z$V)[, 1] / 2 })
  ix <- asl_blocks(as.integer(x$tg$date - min(x$tg$date)) %/% 14L, NB)
  drawsA[[key]] <<- list(A = simplify2array(lapply(ix, function(i) { z <- asl_fit(x, BOOT_M, mult = tabulate(i, nrow(X)), X = X); (z$U + z$V) / 2 })),
                         blocks = length(unique(as.integer(x$tg$date - min(x$tg$date)) %/% 14L)))
  if (s %in% ST) {
    t <- asl_stats_shots(readRDS(sprintf("cache/arena627/stats/drs_shots_%d.rds", s)), e$shots, team_map); team_map <<- t$map; squality[[key]] <<- t$quality
    sest[[key]] <<- asl_fit(asl_team_games(t$shots), setdiff(ASL_MEASURES, c("dunk_dist", "dunk_far")))
    ee <- e$shots[e$shots$game_id %in% t$shots$game_id, ]; m <- asl_match(ee, t$shots); m$season <- s; attr(m, "n") <- nrow(ee); match_rows[[key]] <<- m
  }
  message("season ", s, " fitted"); invisible(gc())
}
for (s in c(MAIN, SHOW)) one_season(s)
stack <- function(l, seasons, part) do.call(rbind, lapply(as.character(seasons), function(k) l[[k]][[part]]))
U <- stack(est, MAIN, "U"); V <- stack(est, MAIN, "V"); A <- (U + V) / 2; B <- (U - V) / 2
S <- rep(MAIN, each = 30); T <- rep(1:30, length(MAIN))

# ---- Pooled intervals: resample franchises or seasons --------------------------
boot_sum <- function(num, block, fin) {                   # num: matrix of per-row sums; whole blocks resampled
  R <- rowsum(num, block); n <- nrow(R)
  asl_ci(vapply(seq_len(NB), function(b) fin(colSums(R[sample.int(n, replace = TRUE), , drop = FALSE])), 0))
}
sd_fin <- function(v) asl_signed_sqrt(v[1] / (v[2] * 29 / 30))
shared <- function(u, v, s, t) { ok <- is.finite(u) & is.finite(v); u <- u[ok]; v <- v[ok]; s <- s[ok]; t <- t[ok]; n <- cbind(u * v, 1)
  list(est = asl_shared_sd(u, v, s), ci_franchise = boot_sum(n, t, sd_fin), ci_season = boot_sum(n, s, sd_fin)) }
cor_fin <- function(v) (v[3] - v[1] * v[2] / v[6]) / sqrt((v[4] - v[1]^2 / v[6]) * (v[5] - v[2]^2 / v[6]))
rr <- function(a, b, s, t) { ok <- is.finite(a) & is.finite(b); a <- a[ok]; b <- b[ok]; n <- cbind(a, b, a * b, a^2, b^2, 1)
  list(est = cor(a, b), n = length(a), ci_franchise = boot_sum(n, t[ok], cor_fin), ci_season = boot_sum(n, s[ok], cor_fin)) }
cis_of <- function(l) unlist(lapply(l, function(k) list(k$ci_franchise, k$ci_season)), recursive = FALSE)
half_width <- function(k) max(diff(k$ci_franchise), diff(k$ci_season)) / 2
drop_sets <- c(setNames(lapply(MAIN, function(s) S != s), paste0("without_", MAIN)))
dunk_ok <- MAIN[vapply(quality[as.character(MAIN)], function(q) q$dunk_one_point_share < 0.5, NA)]
use_rows <- function(m) if (m %in% c("dunk_dist", "dunk_far")) S %in% dunk_ok else rep(TRUE, length(S))

stS <- rep(ST, each = 30); stT <- rep(1:30, length(ST)); sU <- stack(sest, ST, "U"); sV <- stack(sest, ST, "V"); sA <- (sU + sV) / 2
measures <- setNames(lapply(ASL_MEASURES, function(m) {
  k <- use_rows(m); main <- shared(U[k, m], V[k, m], S[k], T[k])
  chk <- lapply(drop_sets, function(d) if (all(d[k])) NULL else shared(U[k & d, m], V[k & d, m], S[k & d], T[k & d])); chk <- chk[!vapply(chk, is.null, NA)]
  if (m %in% colnames(sU)) chk$nba_stats <- shared(sU[, m], sV[, m], stS, stT)
  uv <- rr(U[k, m], V[k, m], S[k], T[k]); nx <- match(paste(S + 1, T), paste(S, T)); p <- k & !is.na(nx) & k[nx] %in% TRUE
  lag_sd <- function(M) list(est = asl_signed_sqrt(sum(M[p, m] * M[nx[p], m]) / (sum(p) * 29 / 30)), ci = boot_sum(cbind(M[p, m] * M[nx[p], m], 1), T[p], sd_fin))
  list(shared_sd = main, checks = chk, home_visitor_r = uv, lasting_home_sd = lag_sd(B), lasting_arena_sd = lag_sd(A), arena_seasons = sum(k),
       range_checks = range(vapply(chk, `[[`, 0, "est")), smallest = smallest(m), detectable = half_width(main), verdict = asl_verdict(cis_of(c(list(main), chk)), smallest(m)))
}), ASL_MEASURES)
primary <- measures$rim

# ---- Persistence ----------------------------------------------------------------
lag_pairs <- function(m, L, keep = rep(TRUE, length(S))) { nx <- match(paste(S + L, T), paste(S, T)); p <- which(keep & use_rows(m) & !is.na(nx) & keep[nx] & use_rows(m)[nx]); list(p = p, q = nx[p]) }
lag_r <- function(m, L, keep = rep(TRUE, length(S))) { i <- lag_pairs(m, L, keep); if (length(i$p) < 30) return(NULL); rr(A[i$p, m], A[i$q, m], S[i$p], T[i$p]) }
lags <- setNames(lapply(1:10, function(L) lag_r("rim", L)), paste0("lag", 1:10))
persist <- setNames(lapply(ASL_MEASURES, function(m) {
  main <- lag_r(m, 1); chk <- lapply(drop_sets, function(d) lag_r(m, 1, d)); chk <- chk[!vapply(chk, is.null, NA)]
  lo <- vapply(cis_of(c(list(main), chk)), function(v) round(v[1], 2), 0)
  list(lag1 = main, verdict = if (all(lo > RMIN)) "persists" else if (all(lo > 0)) "persists, weakly" else asl_verdict(cis_of(c(list(main), chk)), RMIN)) }), ASL_MEASURES)
se_of <- function(s, m) apply(drawsA[[as.character(s)]]$A[, m, ], 1, sd, na.rm = TRUE)
SE <- vapply(MAIN, se_of, numeric(30), m = "rim"); Amat <- matrix(A[, "rim"], 30)
pen <- asl_penalty(SE, SEED)
steps <- do.call(rbind, lapply(1:30, function(t) { k <- asl_segment(Amat[t, ], SE[t, ], pen); if (!length(k)) return(NULL)
  b <- c(1, k, length(MAIN) + 1); lev <- vapply(seq_len(length(b) - 1), function(j) { i <- b[j]:(b[j + 1] - 1); weighted.mean(Amat[t, i], 1 / SE[t, i]^2) }, 0)
  data.frame(team = unname(abbr[t]), first_season = MAIN[k], before = lev[-length(lev)], after = lev[-1], change = diff(lev)) }))
steps <- steps[order(steps$team, steps$first_season), ]; n_steps <- table(factor(steps$team, levels = abbr))

# ---- Trade between zones ----------------------------------------------------------
trade <- function(from) setNames(lapply(setdiff(ASL_ZONES, from), function(z) { n <- cbind((U[, from] * V[, z] + V[, from] * U[, z]) / 2, U[, from] * V[, from]); fin <- function(v) v[1] / v[2]
  list(est = fin(colSums(n)), ci_franchise = boot_sum(n, T, fin), ci_season = boot_sum(n, S, fin)) }), setdiff(ASL_ZONES, from))
trades <- list(rim = trade("rim"), near3 = trade("near3"), deep3 = trade("deep3"))

# ---- Sources ------------------------------------------------------------------------
mm <- do.call(rbind, match_rows); nE <- sum(vapply(match_rows, attr, 0L, "n")); src_rows <- S %in% ST
src <- lapply(c(rim = "rim", short_lane = "short_lane", near3 = "near3", deep3 = "deep3", dist_all = "dist_all"), function(m) {
  c(rr(A[src_rows, m], sA[, m], stS, stT), slope = unname(coef(lm(sA[, m] ~ A[src_rows, m]))[2]), espn_sd = asl_shared_sd(U[src_rows, m], V[src_rows, m], stS), stats_sd = asl_shared_sd(sU[, m], sV[, m], stS)) })
by_arena <- tapply(mm$gap <= 1, mm$home, mean)
sources <- list(espn_shots = nE, matched = nrow(mm), matched_pct = 100 * nrow(mm) / nE, median_gap_ft = median(mm$gap), within_1ft_pct = 100 * mean(mm$gap <= 1), within_2ft_pct = 100 * mean(mm$gap <= 2),
  median_dx = median(mm$dx), median_dy = median(mm$dy), same_zone_pct = 100 * mean(mm$ze == mm$zs), rim_espn_pct = 100 * mean(mm$ze == "rim"), rim_stats_pct = 100 * mean(mm$zs == "rim"),
  within_1ft_by_arena_pct = 100 * range(by_arena), arena = src)

# ---- Home behaviour, dunks, make rate, moves, shared building, reliability --------------
dk <- S %in% dunk_ok
checks5 <- list(dunk_seasons = length(dunk_ok), rim_vs_dunk_dist = rr(A[dk, "rim"], A[dk, "dunk_dist"], S[dk], T[dk]), rim_vs_dist_all = rr(A[, "rim"], A[, "dist_all"], S, T),
  rim_vs_short_make = rr(A[, "rim"], A[, "fg_short"], S, T), rim_vs_rim_make = rr(A[, "rim"], A[, "fg_rim"], S, T))
idx <- function(s, t) which(S == s & T == t); id_of <- function(a) { al <- c(GSW = "GS", NOP = "NO", NYK = "NY", SAS = "SA", UTA = "UTAH", WAS = "WSH"); if (a %in% names(al)) a <- al[[a]]; as.integer(names(abbr)[abbr == a]) }
prev <- function(s) max(MAIN[MAIN < s])
mv <- do.call(rbind, lapply(rules$moves, function(m) { t <- id_of(m$team); s <- m$first_season; p <- prev(s)
  data.frame(team = m$team, to = m$to, before_season = p, first_season = s, before = A[idx(p, t), "rim"], after = A[idx(s, t), "rim"], change = A[idx(s, t), "rim"] - A[idx(p, t), "rim"],
             se = sqrt(SE[t, match(p, MAIN)]^2 + SE[t, match(s, MAIN)]^2), key = paste(s, t)) }))
later <- which(S > min(MAIN)); chg <- abs(A[later, "rim"] - A[match(paste(vapply(S[later], prev, 0), T[later]), paste(S, T)), "rim"]); is_mv <- paste(S[later], T[later]) %in% mv$key
share_s <- S >= 2011 & S <= 2024; W <- matrix(A[share_s, "rim"], 30); pr <- combn(30, 2); gap <- apply(pr, 2, function(p) mean(abs(W[p[1], ] - W[p[2], ])))
la <- c(id_of("LAL"), id_of("LAC")); la_gap <- gap[pr[1, ] == min(la) & pr[2, ] == max(la)]
rel <- rr(unlist(lapply(half[as.character(MAIN)], `[[`, 1)), unlist(lapply(half[as.character(MAIN)], `[[`, 2)), S, T)
rel$home_games_per_half <- median(unlist(home_games[as.character(MAIN)])) / 2
rel$tier <- if (rel$est >= 0.7) "0.7 or above" else if (rel$est >= 0.5) "0.5 to 0.7" else "below 0.5"

# ---- Per-arena table --------------------------------------------------------------------
TAB <- c("rim", "short_lane", "near3", "deep3"); ci_s <- function(s, m) t(apply(drawsA[[as.character(s)]]$A[, m, ], 1, asl_ci))
arena <- do.call(rbind, lapply(TAB, function(m) { r <- S %in% RECENT; avg <- rowMeans(matrix(A[r, m], 30)); d <- Reduce(`+`, lapply(as.character(RECENT), function(k) drawsA[[k]]$A[, m, ])) / length(RECENT); ca <- t(apply(d, 1, asl_ci))
  l <- S == LAST; cl <- ci_s(LAST, m); cs <- ci_s(SHOW, m); now <- (est[[as.character(SHOW)]]$U[, m] + est[[as.character(SHOW)]]$V[, m]) / 2
  data.frame(team = abbr, measure = m, home_games_last = home_games[[as.character(LAST)]], recent = avg, recent_lo = ca[, 1], recent_hi = ca[, 2], last_home = U[l, m], last_visitor = V[l, m], last = A[l, m], last_lo = cl[, 1], last_hi = cl[, 2],
             home_games_now = home_games[[as.character(SHOW)]], now = now, now_lo = cs[, 1], now_hi = cs[, 2]) }))
arena <- arena[order(match(arena$measure, TAB), arena$team), ]
long <- do.call(rbind, lapply(c(MAIN, SHOW), function(s) { f <- est[[as.character(s)]]; data.frame(season = s, team = rep(abbr, length(ASL_MEASURES)), measure = rep(ASL_MEASURES, each = 30), home_shots = c(f$U), visitor_shots = c(f$V), arena = c(f$U + f$V) / 2, home_part = c(f$U - f$V) / 2) }))
nowA <- (est[[as.character(SHOW)]]$U[, "rim"] + est[[as.character(SHOW)]]$V[, "rim"]) / 2
ra <- arena[arena$measure == "rim", ]; out0 <- function(lo, hi) sum(lo > 0 | hi < 0)
counts <- list(arenas = 30, last_excluding_zero = out0(ra$last_lo, ra$last_hi), recent_excluding_zero = out0(ra$recent_lo, ra$recent_hi), recent_over_1pp = sum(abs(ra$recent) > PP), last_min = min(ra$last), last_max = max(ra$last), recent_min = min(ra$recent), recent_max = max(ra$recent),
  last_vs_now_r = cor(A[S == LAST, "rim"], nowA), now_excluding_zero = out0(ra$now_lo, ra$now_hi), typical_abs_last = mean(abs(ra$last)))
by_season <- lapply(setNames(MAIN, MAIN), function(s) { k <- S == s; list(sd = asl_shared_sd(U[k, "rim"], V[k, "rim"], S[k]), r = cor(U[k, "rim"], V[k, "rim"])) })
two_week <- range(vapply(drawsA, `[[`, 0L, "blocks"))

# ---- Exploratory (amendment 3) ---------------------------------------------------------------
near_end <- function(m) { x <- measures[[m]]; min(vapply(cis_of(c(list(x$shared_sd), x$checks)), `[`, 0, 1)) }
half_of <- function(k) asl_shared_sd(U[k, "rim"], V[k, "rim"], S[k])
sac <- id_of("SAC"); ex <- function(M, s) M[idx(s, sac), "rim"]
explore <- list(rim_sd_through_2019 = half_of(S <= 2019), rim_sd_since_2021 = half_of(S >= 2021),
  steps_by_season = as.list(table(steps$first_season)), steps_2021 = sum(steps$first_season == 2021),
  sac = list(home_before = ex(U, 2024), home_after = ex(U, 2025), visitor_before = ex(V, 2024), visitor_after = ex(V, 2025)))
hc <- do.call(rbind, lapply(sample_rows, identity)); hc <- rbind(hc[sample(which(hc$season %in% MAIN), 30), ], hc[hc$season == SHOW, ])

# ---- Ready-made table text (every figure from the objects above) ----------------------------
f1 <- function(v) sprintf("%+.1f", v); ci1 <- function(lo, hi) sprintf("(%+.1f to %+.1f)", lo, hi); wide <- function(m, c3) { r <- arena[arena$measure == m, ]; c3(r) }
LAB <- c(rim = "Rim, within 4 ft (%)", short_lane = "Lane, 4 to 9 ft (%)", long_lane = "Lane, past 9 ft (%)", mid = "Mid-range (%)", corner3 = "Corner 3 area (%)", near3 = "Other 3 area, under 27 ft (%)", deep3 = "3 area, 27 to 40 ft (%)", far = "Past 40 ft (%)",
  rim_short = "Rim plus lane to 9 ft (%)", beyond_arc = "All beyond the arc (%)", dist_all = "Average distance (ft)", dist_3 = "Average distance, 3s past the corners (ft)", top_share = "3s within 25 degrees of centre (%)", left_share = "Shots left of the hoop (%)", mean_x = "Average side-to-side position (ft)",
  dunk_dist = "Average dunk distance (ft)", dunk_far = "Dunks recorded past 2 ft (%)", fg_rim = "Make rate at the rim (%)", fg_short = "Make rate, lane 4 to 9 ft (%)")
rows <- function(h, r) paste(c(h, paste0("|", strrep("---|", lengths(regmatches(h, gregexpr("|", h, fixed = TRUE))) - 1)), r), collapse = "\n")
tables <- list(
  arena_rim_lane = local({ a <- ra; b <- arena[arena$measure == "short_lane", ]; rows("| Home team | Rim, five-season average | Rim, last season | Lane 4 to 9 ft, five-season average | Lane 4 to 9 ft, last season |",
    sprintf("| %s | %s %s | %s %s | %s %s | %s %s |", a$team, f1(a$recent), ci1(a$recent_lo, a$recent_hi), f1(a$last), ci1(a$last_lo, a$last_hi), f1(b$recent), ci1(b$recent_lo, b$recent_hi), f1(b$last), ci1(b$last_lo, b$last_hi))) }),
  measures = rows("| Measure | Shared arena shift, typical size | 95% interval, by team | 95% interval, by season | Home vs visitor r | Lasting home part | Next-season r | NBA Stats, shared shift | Verdict |", vapply(ASL_MEASURES, function(m) { x <- measures[[m]]; q <- x$shared_sd
    sprintf("| %s | %.2f | %.2f to %.2f | %.2f to %.2f | %.2f | %.2f | %.2f | %s | %s%s |", LAB[m], q$est, q$ci_franchise[1], q$ci_franchise[2], q$ci_season[1], q$ci_season[2], x$home_visitor_r$est, x$lasting_home_sd$est, persist[[m]]$lag1$est, if (is.null(x$checks$nba_stats)) "not held" else sprintf("%.2f", x$checks$nba_stats$est), x$verdict,
            if (grepl("^cannot", x$verdict)) sprintf("; detectable size %.2f", x$detectable) else "") }, "")),
  lags = rows("| Seasons apart | Pairs | r | 95% interval, by team |", vapply(1:10, function(L) with(lags[[L]], sprintf("| %d | %d | %.2f | %.2f to %.2f |", L, n, est, ci_franchise[1], ci_franchise[2])), "")),
  steps = if (is.null(steps)) "None found." else rows("| Home team | First season at the new level | Before | After |", sprintf("| %s | %d-%02d | %s | %s |", steps$team, steps$first_season - 1, steps$first_season %% 100, f1(steps$before), f1(steps$after))),
  trade = rows("| Zone | Change per 1 point more at the rim | 95% interval, by team |", vapply(names(trades$rim), function(z) with(trades$rim[[z]], sprintf("| %s | %+.2f | %+.2f to %+.2f |", LAB[z], est, ci_franchise[1], ci_franchise[2])), "")),
  moves = rows("| Home team | Move | Season before | Season after | Before | After | Change |", sprintf("| %s | %s | %d-%02d | %d-%02d | %s | %s | %s |", mv$team, mv$to, mv$before_season - 1, mv$before_season %% 100, mv$first_season - 1, mv$first_season %% 100, f1(mv$before), f1(mv$after), f1(mv$change))),
  seasons = rows("| Season | Games | Shots | Dropped shots | Dropped games | Rim, shared shift | Home vs visitor r |", vapply(MAIN, function(s) { q <- quality[[as.character(s)]]; b <- by_season[[as.character(s)]]; sprintf("| %d-%02d | %d | %d | %d | %d | %.2f | %.2f |", s - 1, s %% 100, q$games, q$shots, q$dropped_shots, q$dropped_games, b$sd, b$r) }, "")))

ver <- c(list(primary = primary$verdict), lapply(measures, `[[`, "verdict"), setNames(lapply(persist, `[[`, "verdict"), paste0("persist_", names(persist))))
Q <- c(quality); tot <- function(k) sum(vapply(Q[as.character(MAIN)], `[[`, 0, k))
res <- list(settings = list(issue = rules$issue, seed = SEED, n_boot = NB, level = 95, main_seasons = MAIN, display_season = SHOW, stats_seasons = ST, smallest_pp = PP, smallest_ft = FT, smallest_r = RMIN, franchise_blocks = 30, season_blocks = length(MAIN), two_week_blocks = two_week, zones = ASL_ZONES),
  audit = list(skill_version = "v1.3", source_commit = git("rev-parse", "HEAD"), rules_commit = tail(git("log", "--format=%H", "--", paste0(OUT, "_rules.md")), 1), run_at = format(Sys.time(), "%Y-%m-%d %H:%M"), r_version = R.version.string, data_files = rules$data_files),
  quality = list(espn = quality, stats = squality, totals = list(games = tot("games"), shots = tot("shots"), dropped_shots = tot("dropped_shots"), dropped_placeholder = tot("dropped_placeholder"), dropped_no_team = tot("dropped_no_team"), dropped_games = tot("dropped_games"), duplicate_rows = tot("duplicate_rows"), stats_games = sum(vapply(squality, `[[`, 0L, "stats_games")), stats_matched_games = sum(vapply(squality, `[[`, 0L, "matched_games")), display_games = quality[[as.character(SHOW)]]$games)),
  results = list(primary = primary, measures = measures, persistence = persist, lags = lags, step_penalty = pen, steps_total = sum(n_steps), arenas_with_step = sum(n_steps > 0), steps = steps, trade = trades, sources = sources, home_checks = checks5,
    moves = list(rows = mv, median_change_at_move = median(abs(mv$change)), median_change_other = median(chg[!is_mv]), n_moves = nrow(mv), n_other = sum(!is_mv), move_over_2se = sum(abs(mv$change) > 2 * mv$se)),
    shared_building = list(mean_gap = la_gap, median_other_pairs = median(gap), pairs = ncol(pr), pairs_closer = sum(gap < la_gap), r = cor(W[la[1], ], W[la[2], ]), seasons = ncol(W)), reliability = rel, counts = counts, near_end = list(rim = near_end("rim"), short_lane = near_end("short_lane")), exploratory = explore, by_season = by_season),
  verdicts = ver, tables = tables)
js <- toJSON(res, auto_unbox = TRUE, digits = 4, na = "null", null = "null", pretty = 1)
write_lines_atomic(js, paste0(OUT, "_study_results.json"))
write_csv_atomic(data.frame(row_id = seq_len(nrow(hc)), hc), "cache/arena627/handcheck_sample.csv"); write_csv_atomic(arena, paste0(OUT, "_per_arena.csv")); write_csv_atomic(long, paste0(OUT, "_arena_seasons.csv"))
cat("done:", primary$shared_sd$est, primary$shared_sd$ci_franchise, primary$shared_sd$ci_season, primary$verdict, "\n")
