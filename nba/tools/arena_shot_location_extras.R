# ==============================================================================
# tools/arena_shot_location_extras.R - follow-up checks for #627 asked for by the
# independent review (rules amendment 5). All exploratory. Run after the study:
#   Rscript tools/arena_shot_location_extras.R      (caller takes the compute lock)
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R"); source("R/defensive_onoff.R"); source("R/team_shot_defence.R"); source("R/arena_shot_location.R")
OUT <- "docs/research/arena_shot_location"
if (length(system2("git", c("status", "--porcelain", "--untracked-files=no"), stdout = TRUE))) stop("uncommitted changes to tracked files")
rules <- fromJSON(paste0(OUT, "_rules.json"), simplifyVector = FALSE)
for (f in rules$data_files) if (!identical(unname(tools::md5sum(f$path)), f$md5)) stop("missing or changed: ", f$path)
MAIN <- unlist(rules$main_seasons); ST <- unlist(rules$stats_seasons); set.seed(rules$seed)
NB <- as.integer(Sys.getenv("ASL_N_BOOT", rules$blocks$n_boot))
HOOP_SHIFT_FT <- 0.95   # median ESPN minus NBA Stats gap along the court, results JSON sources.median_dy

fits <- list(); dy <- list(); failed <- 0L; tried <- 0L; map <- NULL
for (s in MAIN) {
  path <- if (s >= 2026) sprintf("cache/arena627/nba_pbp_%d.rds", s) else sprintf("cache/arena627/q4/pbp_%d.rds", s)
  e <- asl_espn_shots(as.data.frame(readRDS(path)), s)$shots
  x <- asl_team_games(e); X <- asl_design(x$tg); f <- asl_fit(x, "rim", X = X)
  h <- x$tg[x$tg$is_home, ]; h <- h[order(h$date, h$game_id), ]; h$odd <- ave(seq_len(nrow(h)), h$home, FUN = seq_along) %% 2 == 1
  odd <- h$odd[match(x$tg$game_id, h$game_id)]; fo <- asl_fit(x, "rim", rows = odd, X = X); fe <- asl_fit(x, "rim", rows = !odd, X = X)
  e2 <- e; e2$y <- e2$y + HOOP_SHIFT_FT; e2$zone <- asl_zone(e2$x, e2$y); f2 <- asl_fit(asl_team_games(e2), c("rim", "rim_short"))
  fits[[as.character(s)]] <- data.frame(season = s, team = 1:30, u = f$U[, 1], v = f$V[, 1], uo = fo$U[, 1], vo = fo$V[, 1], ue = fe$U[, 1], ve = fe$V[, 1],
    mu = f2$U[, 1], mv = f2$V[, 1], su = f2$U[, 2], sv = f2$V[, 2])
  for (i in asl_blocks(as.integer(x$tg$date - min(x$tg$date)) %/% 14L, NB)) { tried <- tried + 1L
    failed <- failed + anyNA(asl_fit(x, "rim", mult = tabulate(i, nrow(X)), X = X)$U) }
  if (s %in% ST) { t <- asl_stats_shots(readRDS(sprintf("cache/arena627/stats/drs_shots_%d.rds", s)), e, map); map <- t$map
    m <- asl_match(e[e$game_id %in% t$shots$game_id, ], t$shots); dy[[as.character(s)]] <- tapply(m$dy, m$home, median) }
  message("season ", s)
}
d <- do.call(rbind, fits)
ci <- function(rows, block, fn) { ix <- split(rows, block[rows]); asl_ci(vapply(seq_len(NB), function(b) fn(unlist(ix[sample.int(length(ix), replace = TRUE)], use.names = FALSE)), 0)) }
both <- function(rows, fn) list(est = fn(rows), ci_franchise = ci(rows, d$team, fn), ci_season = ci(rows, d$season, fn))
# season sums are zero, so a plain mean product with the 30/29 correction equals the study's shared shift
sd_of <- function(a, b) function(i) asl_signed_sqrt(mean(a[i] * b[i]) * 30 / 29)
all_rows <- seq_len(nrow(d))

# Correlations from the committed arena-season table
a <- read.csv(paste0(OUT, "_arena_seasons.csv")); w <- function(m, col) { k <- a[a$measure == m & a$season %in% MAIN, ]; k[order(k$season, match(k$team, unique(a$team))), ] [[col]] }
key <- a[a$measure == "rim" & a$season %in% MAIN, ]; d2 <- data.frame(season = sort(key$season), team = rep(1:30, length(MAIN)))
stopifnot(identical(as.integer(d2$season), as.integer(d$season)))
cor_of <- function(m, early, seasons, col = "arena", col2 = "arena") { p <- w("rim", col); q <- w(m, col2); r <- which(d2$season %in% seasons & (if (early) d2$season <= 2019 else d2$season >= 2021)); both(r, function(i) cor(p[i], q[i])) }
q <- fromJSON(paste0(OUT, "_study_results.json"), simplifyVector = FALSE)$quality$espn
dunk <- MAIN[vapply(q[as.character(MAIN)], function(z) z$dunk_one_point_share < 0.5, NA)]
split2 <- function(m, seasons = MAIN) list(early = cor_of(m, TRUE, seasons), late = cor_of(m, FALSE, seasons))
offs <- unlist(dy)
moved <- list(rim = both(all_rows, sd_of(d$mu, d$mv)), rim_short = both(all_rows, sd_of(d$su, d$sv)),
  rim_arena_r = cor((d$u + d$v) / 2, (d$mu + d$mv) / 2))
res <- list(source_commit = system2("git", c("rev-parse", "HEAD"), stdout = TRUE), n_boot = NB, dunk_seasons_early = sum(dunk <= 2019), dunk_seasons_late = sum(dunk >= 2021),
  rim_same_games = sd_of(d$u, d$v)(all_rows), rim_other_games = list(home_odd = both(all_rows, sd_of(d$uo, d$ve)), home_even = both(all_rows, sd_of(d$ue, d$vo))),
  rim_vs_dunk = split2("dunk_dist", dunk), rim_vs_short_make = split2("fg_short"), rim_vs_rim_make = split2("fg_rim"),
  rim_vs_rim_make_opposite = list(home_rim = cor(w("rim", "home_shots"), w("fg_rim", "visitor_shots")), visitor_rim = cor(w("rim", "visitor_shots"), w("fg_rim", "home_shots"))),
  offset = list(arena_seasons = length(offs), lowest = min(offs), highest = max(offs), at_median = sum(abs(offs + HOOP_SHIFT_FT) < 0.0051)),
  hoop_moved = moved, refits = list(tried = tried, failed = failed))
write_json_atomic(res, paste0(OUT, "_extras.json"), auto_unbox = TRUE, digits = 4, pretty = TRUE)
