# tools/arena_effect_previous_gap.R - EXPLORATORY (Amendment 1, NBA_analytics#626).
# Repeats the arena adjustment with the previous season's own home-minus-road gap,
# so the adjustment shares no game with the figures it is tested on.
# Reads the committed team-season CSV; writes docs/research/arena_effect_previous_gap.json.
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R")
if (length(system("git status --porcelain --untracked-files=no", intern = TRUE))) stop("uncommitted changes to tracked files")
SEED <- 626; N_BOOT <- 1000; LAST <- 2025   # last completed season in the rules' pool
d <- read.csv("docs/research/arena_effect_team_seasons.csv", colClasses = c(team = "character"))
d <- d[d$source == "ESPN" & d$season <= LAST, ]
centre <- function(v, s) v - ave(v, s)
one <- function(m) {
  x <- d[d$measure == m, ]
  x$prev <- x$own_gap[match(paste(x$season - 1, x$team), paste(x$season, x$team))]
  x <- x[!is.na(x$prev), ]
  for (v in c("opp_home", "opp_road", "own_gap", "prev")) x[[v]] <- centre(x[[v]], x$season)
  # slope from the other seasons only; opponents' shots are never used
  slope <- function(s) { o <- x[x$season != s, ]; sum(o$prev * o$own_gap) / sum(o$prev^2) }
  k <- sapply(split(x$season, x$season), function(s) slope(s[1]))
  x$adj <- x$opp_home - k[as.character(x$season)] * x$prev
  st <- function(z) { h <- cor(z$opp_home, z$opp_road); a <- cor(z$adj, z$opp_road); c(before = h, after = a, gain = a - h) }
  set.seed(SEED); idx <- split(seq_len(nrow(x)), x$team)
  b <- replicate(N_BOOT, st(x[unlist(idx[sample.int(length(idx), replace = TRUE)]), ]))
  ci <- apply(b, 1, quantile, c(0.025, 0.975), names = FALSE); e <- st(x)
  c(list(team_seasons = nrow(x), blocks_team = length(idx), slope_low = min(k), slope_high = max(k)),
    setNames(lapply(names(e), function(n) list(est = e[[n]], ci_team = ci[, n])), names(e)))
}
ms <- unique(d$measure)
res <- list(label = "exploratory", source_commit = system("git rev-parse HEAD", intern = TRUE), n_boot = N_BOOT, seed = SEED, measures = setNames(lapply(ms, one), ms))
write_json_atomic(res, "docs/research/arena_effect_previous_gap.json", auto_unbox = TRUE, digits = 4, pretty = TRUE)
for (m in ms) with(res$measures[[m]], cat(sprintf("%-20s n %d  %.2f -> %.2f (%.2f to %.2f)  gain %+.2f (%.2f to %.2f)\n", m, team_seasons, before$est, after$est, after$ci_team[1], after$ci_team[2], gain$est, gain$ci_team[1], gain$ci_team[2])))
