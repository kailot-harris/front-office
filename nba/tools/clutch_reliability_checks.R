# tools/clutch_reliability_checks.R - three checks asked for by the independent review of
# the clutch reliability study (front-office#383; docs/research/clutch_reliability_review.md).
# Added after the results were known, so none of them sets a status (rules, Amendment 3):
#   scored_group  clutch usage among players the site publishes it for (MIN_CLUTCH_FGA)
#   exhibition    the three figures with a bar, without games of All-Star-type teams
#   fixed_scale   navigation without the league's season-high steal rate in the figure
# Reads the per-game tables saved by the study run (CLR_CACHE) and the box scores (CLR_ROOT).
# Writes docs/research/clutch_reliability_checks.json.
suppressMessages({library(jsonlite); source("R/clutch_reliability.R"); source("R/atomic_write.R")})
if (length(system2("git", c("status", "--porcelain", "--untracked-files=no"), stdout = TRUE))) stop("Uncommitted changes to tracked files")
RULES <- fromJSON("docs/research/clutch_reliability_rules.json", simplifyVector = FALSE)
ROOT <- Sys.getenv("CLR_ROOT", "../.."); CACHE <- Sys.getenv("CLR_CACHE", file.path(ROOT, "audit/clutch-rel-383"))
SEASONS <- unlist(RULES$seasons); GRIDS <- lapply(RULES$grids, unlist)
MIN_TEAM_GAMES <- 20L   # a league team plays far more; All-Star-type teams play one to three
md5 <- setNames(vapply(RULES$data_files, `[[`, "", "md5"), vapply(RULES$data_files, `[[`, "", "file"))
fga_min <- as.integer(sub("L.*", "", sub("^MIN_CLUTCH_FGA *<- *", "", grep("^MIN_CLUTCH_FGA *<-", readLines("build_clutch_dataset.R", warn = FALSE), value = TRUE))))
stopifnot(length(fga_min) == 1L, is.finite(fga_min))

built <- readRDS(file.path(CACHE, "clr_player_games.rds"))
if (!identical(built$code_md5[1], unname(tools::md5sum("R/clutch_reliability.R")))) stop("per-game tables were built with other code")
D <- do.call(rbind, lapply(built$res, function(z) as.data.frame(lapply(unclass(z$d), as.vector), stringsAsFactors = FALSE)))
D <- D[D$season %in% SEASONS, ]
st <- setNames(CLR_STATS, vapply(CLR_STATS, `[[`, "", "key"))

curve <- function(d, s) {
  grid <- GRIDS[[s$grid]]; p <- clr_pairs(d, s, grid); r <- clr_curve(p, grid); w <- clr_curve(p, grid, 30L, TRUE)
  n <- vapply(grid, function(g) sum(p$n == g & is.finite(p$x) & is.finite(p$y)), 0L)
  first <- function(v, b) { i <- which(v >= b)[1]; if (is.na(i)) NULL else i }
  pt <- function(i) if (is.null(i)) NULL else list(n = grid[i], r = round(r[i], 4), within = round(w[i], 4), players = n[i])
  i7 <- first(r, 0.7); i5 <- first(r, 0.5)
  list(ranked = pt(i7), before_ranked = pt(if (is.null(i7) || i7 == 1) NULL else i7 - 1L), early = pt(i5),
       within_ranked_n = if (is.null(j <- first(w, 0.7))) NULL else grid[j],
       within_low_after = if (is.null(j)) NULL else { k <- seq_along(w) > j & !is.na(w); m <- which(k)[which.min(w[k])]; list(n = grid[m], r = round(w[m], 4), players = n[m]) })
}
ps_fga <- tapply(D$c_fga, D$ps, sum); keep <- names(ps_fga)[ps_fga >= fga_min]

odd <- unlist(lapply(SEASONS, function(y) {
  f <- sprintf("backtest_637/data/box/player_box_%d.rds", y); p <- file.path(ROOT, f)
  if (!identical(unname(tools::md5sum(p)), md5[[f]])) stop("md5 differs: ", f)
  b <- as.data.frame(readRDS(p)); b <- b[b$season_type == 2, ]
  g <- unique(data.frame(game = as.character(b$game_id), team = b$team_abbreviation)); t <- table(g$team)
  unique(g$game[g$team %in% names(t)[t < MIN_TEAM_GAMES]])
}))
ex <- as.character(D$game_id) %in% odd
E <- D[!ex, ]; E <- E[order(E$ps, E$k), ]; E$k <- ave(E$k, E$ps, FUN = seq_along)
fixed <- st$poaNavigation; fixed$value <- function(s) { s$max_stl <- stats::median(D$max_stl); clr_poa(s, FALSE) }

out <- list(source_commit = system2("git", c("rev-parse", "HEAD"), stdout = TRUE),
  scored_group = c(list(min_shots = fga_min, player_seasons = length(keep)), curve(D[D$ps %in% keep, ], st$clutchUsgPct)),
  exhibition = list(games = length(odd), clutch_games = length(unique(D$game_id[ex & D$c_game == 1])), clutch_fga = sum(D$c_fga[ex]), events = sum(D$m_all[ex]),
    stats = lapply(st[c("clutchUsgPct", "poaNavigation", "unassistedFgmPct")], function(s) curve(E, s))),
  fixed_scale = curve(D, fixed), navigation = curve(D, st$poaNavigation),
  production = list(compared_low = min(vapply(built$res, function(z) min(unlist(z$check$compared)), 0)), compared_high = max(vapply(built$res, function(z) max(unlist(z$check$compared)), 0)),
                    players_low = min(vapply(built$res, function(z) as.numeric(z$check$players), 0)), players_high = max(vapply(built$res, function(z) as.numeric(z$check$players), 0))))
write_json_atomic(out, "docs/research/clutch_reliability_checks.json", auto_unbox = TRUE, pretty = TRUE, digits = NA)
cat(toJSON(out, auto_unbox = TRUE, pretty = TRUE), "\n")
