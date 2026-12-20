# ==============================================================================
# tests/test_rest_travel_lookahead.R - look-ahead test of the study's own tuning and
# scoring path (NBA_analytics#570, added after review of PR 574).
#
# Sources tools/rest_travel_study.R with RT_PHASE=lib (functions only, nothing read or
# written), builds three synthetic fit seasons and one planted later season, and runs the
# script's own build_tables() and fit_core() (k by fold, leave-one-season-out forecasts,
# frozen fit, written to and read back from a frozen JSON as the real phases do) and the holdout's
# scoring call holdout_forecasts(). Then:
#   1. every outcome of the planted later season is changed: k, every fold forecast and
#      the frozen coefficients are identical;
#   2. outcomes after a cut date in the last fit season are changed: that season's own
#      fold k and its forecasts of games on or before the cut are identical;
#   3. outcomes after a cut date in the later season are changed: frozen-model forecasts
#      of that season's games on or before the cut are identical.
# A control (changing an earlier fit season) must move the forecasts, or the test is void.
# Also: lib mode creates no folder, and the holdout gate refuses here. No network, no cache; only temp files. Usage: Rscript tests/test_rest_travel_lookahead.R
# ==============================================================================
fails <- 0L; n <- 0L
check <- function(ok, what) { n <<- n + 1L; if (!isTRUE(ok)) { fails <<- fails + 1L; cat("FAIL:", what, "\n") } else cat("ok:", what, "\n") }

Sys.setenv(RT_PHASE = "lib", RT_OUT = file.path(tempdir(), "rt_lookahead_out"))
# dir.create is shadowed while the script is sourced: lib mode must create nothing (no cache/rt left behind)
SHIM <- new.env(); SHIM$made <- character(0)
SHIM$dir.create <- function(path, ...) { SHIM$made <- c(SHIM$made, path); invisible(FALSE) }
E <- new.env(parent = SHIM)
sys.source(file.path("tools", "rest_travel_study.R"), envir = E)
check(length(SHIM$made) == 0, "sourcing the script with RT_PHASE=lib creates no folder")

TEAMS <- c("BOS", "NYK", "PHI", "TOR", "CHI", "CLE", "DET", "MIL", "ATL", "MIA", "DEN", "UTA", "GSW", "LAL", "PHX", "DAL")

season_parts <- function(season, seed) {
  set.seed(seed)
  nt <- length(TEAMS); idx <- seq_len(nt)
  str <- setNames(rnorm(nt, 0, 4), TEAMS)
  rounds <- list()
  for (r in seq_len(nt - 1)) {                                  # circle method, twice (home and away)
    pr <- cbind(idx[1:(nt / 2)], rev(idx)[1:(nt / 2)])
    rounds[[r]] <- pr; rounds[[r + nt - 1]] <- pr[, 2:1]
    idx <- c(idx[1], idx[nt], idx[2:(nt - 1)])
  }
  d <- as.Date(sprintf("%d-10-25", season - 1L)); g <- list(); gid <- 0L
  for (r in seq_along(rounds)) {
    d <- d + 2
    for (j in seq_len(nrow(rounds[[r]]))) {
      gid <- gid + 1L; h <- TEAMS[rounds[[r]][j, 1]]; a <- TEAMS[rounds[[r]][j, 2]]
      ph <- rpois(1, 110 + (str[h] - str[a]) / 2 + 1.5); pa <- rpois(1, 110 - (str[h] - str[a]) / 2)
      if (ph == pa) ph <- ph + 1
      g[[gid]] <- data.frame(game_id = sprintf("%d%04d", season, gid), game_date = d + sample(0:1, 1), home = h, away = a, ph = ph, pa = pa)
    }
  }
  g <- do.call(rbind, g)
  side <- function(home) {
    f <- if (home) g$ph else g$pa; o <- if (home) g$pa else g$ph
    data.frame(season = season, game_id = g$game_id, game_date = g$game_date, season_type = 2L,
               team = if (home) g$home else g$away, home = home, final_for = f, final_against = o,
               off_pts_q13 = round(f * 0.75), off_pts_q4_all = f - round(f * 0.75), off_poss_q13 = 75, off_poss_q4_all = 25,
               def_pts_q13 = round(o * 0.75), def_pts_q4_all = o - round(o * 0.75), def_poss_q13 = 75, def_poss_q4_all = 25,
               stringsAsFactors = FALSE)
  }
  list(tg = rbind(side(TRUE), side(FALSE)),
       bad = data.frame(game_id = g$game_id, game_date = g$game_date, season_type = 2L,
                        home_team_abbrev = g$home, away_team_abbrev = g$away, any = FALSE, stringsAsFactors = FALSE))
}
# change outcomes of games of `season` after `cut` (all games when cut is NULL): swap the two sides' points
perturb <- function(parts, season, cut = NULL) {
  p <- parts[[as.character(season)]]; tg <- p$tg
  m <- if (is.null(cut)) rep(TRUE, nrow(tg)) else tg$game_date > cut
  sw <- c("final_for", "final_against"); tg[m, sw] <- tg[m, rev(sw)]
  for (q in c("q13", "q4_all")) { a <- paste0("off_pts_", q); b <- paste0("def_pts_", q); tg[m, c(a, b)] <- tg[m, c(b, a)] }
  p$tg <- tg; parts[[as.character(season)]] <- p; parts
}

FIT <- c(2014L, 2018L, 2019L); LATER <- 2025L
parts <- lapply(c(FIT, LATER), function(s) season_parts(s, 570L + s))
names(parts) <- c(FIT, LATER)
run <- function(parts) {
  L <- E$build_tables(parts)
  FC <- E$fit_core(L, FIT)
  # the frozen fit goes through the JSON file, as in the real fit and holdout phases
  fz <- tempfile(fileext = ".json"); on.exit(unlink(fz))
  E$write_frozen(FC, sum(L$G$season %in% FIT), fz)
  FZ <- E$read_frozen(fz)
  G <- L$G[L$G$season == LATER, ]
  list(FC = FC, FZ = FZ, later = E$holdout_forecasts(G, FZ), G = L$G)
}
base <- run(parts)
check(all(is.finite(base$FC$K_fold)) && is.finite(base$FC$K_all), "k fitted on the synthetic fit seasons")
check(!anyNA(base$FC$P) && nrow(base$FC$P) == sum(base$G$season %in% FIT), "a forecast for every fit-season game")

# 1. planted later season, every outcome changed
r1 <- run(perturb(parts, LATER))
check(identical(r1$FC$K_all, base$FC$K_all) && identical(r1$FC$K_fold, base$FC$K_fold), "1: k unchanged by the later season's outcomes")
check(identical(r1$FC$P, base$FC$P), "1: leave-one-season-out forecasts unchanged")
check(identical(r1$FC$frozen, base$FC$frozen), "1: frozen coefficients unchanged")
check(identical(r1$FZ, base$FZ), "1: frozen k and coefficients read back from the JSON unchanged")
check(!identical(r1$later, base$later), "1: the change did reach the later season's own forecasts")

# 2. last fit season, outcomes after its median date changed
G19 <- base$G[base$G$season == 2019L, ]
cut <- sort(G19$game_date)[floor(nrow(G19) / 2)]
r2 <- run(perturb(parts, 2019L, cut))
f <- which(FIT == 2019L)
check(identical(r2$FC$K_fold[f], base$FC$K_fold[f]), "2: the 2019 fold's k unchanged")
i <- which(base$G$season[base$G$season %in% FIT] == 2019L & base$G$game_date[base$G$season %in% FIT] <= cut)
check(identical(r2$FC$P[i, ], base$FC$P[i, ]), sprintf("2: %d 2019 forecasts on or before the cut unchanged", length(i)))
j <- which(base$G$season[base$G$season %in% FIT] == 2019L & base$G$game_date[base$G$season %in% FIT] > cut)
check(!identical(r2$FC$P[j, ], base$FC$P[j, ]), "2: forecasts after the cut did change (control)")

# 3. later season, outcomes after its median date changed (frozen-model path)
GL <- base$G[base$G$season == LATER, ]
cutL <- sort(GL$game_date)[floor(nrow(GL) / 2)]
r3 <- run(perturb(parts, LATER, cutL))
k3 <- which(GL$game_date <= cutL)
check(identical(r3$later[k3, ], base$later[k3, ]), sprintf("3: %d later-season forecasts on or before the cut unchanged", length(k3)))

# control: changing an earlier fit season must move other folds' forecasts
rc <- run(perturb(parts, 2014L))
check(!identical(rc$FC$P, base$FC$P), "control: changing a fit season moves forecasts (test is not void)")

# the holdout gate refuses here: the committed holdout result exists, whatever RT_OUT says
g <- tryCatch(E$holdout_gate(out = file.path(tempdir(), "elsewhere")), error = function(e) conditionMessage(e))
check(is.character(g) && grepl("already scored", g), "holdout gate refuses with RT_OUT pointed elsewhere")
g2 <- tryCatch(E$holdout_gate(out = file.path(tempdir(), "elsewhere"), committed = file.path(tempdir(), "none")), error = function(e) conditionMessage(e))
check(is.character(g2) && grepl("not tracked by git", g2), "holdout gate refuses untracked frozen and fit files")

cat(sprintf("\n%d checks, %d failures\n", n, fails))
if (fails) quit(status = 1)
