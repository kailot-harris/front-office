# ==============================================================================
# tests/test_rotation_events.R
#
# NBA_analytics#299 (R2): play-by-play events joined to stints, and the per-team
# stint export of the C0 contract (docs/rotations_contract.md). Runs on a
# test-only fixture of two real 2026-27 games extracted from the play-by-play
# and player box caches, so CI needs no cache or network:
#   401909095  BOS (home) vs NYK (away), regulation
#   401910042  NOP (home) vs PHX (away), one overtime whose PHX starting five has
#              a player with no recorded event before his first substitution
#              (the period was dropped before the #299 inference fix)
#
# Checks: every event inside a stint maps to exactly ten players and its named
# player is in his side's five; away margins are flipped; the inference fix
# pins the overtime; per-player event totals match the box score; the exported
# file keeps the contract's invariants.
#
# Usage: Rscript tests/test_rotation_events.R
# CI does not install testthat: small helpers below, non-zero exit on failure.
# ==============================================================================

.n_checks <- 0L
.n_fails <- 0L
.check <- function(cond, label, info = NULL) {
  .n_checks <<- .n_checks + 1L
  if (isTRUE(cond)) {
    cat("  PASS", label, "\n")
  } else {
    .n_fails <<- .n_fails + 1L
    cat("  FAIL", label, "\n")
    if (!is.null(info)) cat(info, "\n")
  }
}
test_that <- function(desc, code) {
  cat("--", desc, "\n")
  tryCatch(code, error = function(e) {
    .n_fails <<- .n_fails + 1L
    cat("  FAIL (error)", conditionMessage(e), "\n")
  })
  invisible(NULL)
}
expect_true <- function(x, info = NULL)
  .check(isTRUE(all(x)), deparse(substitute(x))[1], info)
expect_equal <- function(object, expected, tolerance = 1.5e-8, info = NULL)
  .check(isTRUE(all.equal(object, expected, tolerance = tolerance,
                          check.attributes = FALSE)),
         deparse(substitute(object))[1], info)

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f))
          else if (file.exists("stint_clock_utils.R")) file.path(getwd(), "tests")
          else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "pbp_cache_utils.R"))
source(file.path(REPO_ROOT, "stint_clock_utils.R"))
source(file.path(REPO_ROOT, "build_rotation_events.R"))

fx_dir <- file.path(REPO_ROOT, "tests", "fixtures")
pbp <- read.csv(file.path(fx_dir, "rotation_events_pbp.csv"),
                colClasses = c(game_id = "character", athlete_id_1 = "character",
                               athlete_id_2 = "character", team_id = "character",
                               home_team_id = "character"),
                stringsAsFactors = FALSE)
box <- read.csv(file.path(fx_dir, "rotation_events_box.csv"),
                colClasses = c(game_id = "character", athlete_id = "character"),
                stringsAsFactors = FALSE)

NYK_GAME <- "401909095"   # NYK away at BOS
OT_GAME <- "401910042"    # PHX away at NOP, one overtime

# Stints exactly as build_stint_dataset.R builds them.
res_attr <- list()
stints <- do.call(rbind, lapply(split(pbp, pbp$game_id), function(g) {
  gid <- g$game_id[1]
  out <- extract_game_stints(g, box_roster(box[box$game_id == gid, ]))
  res_attr[[gid]] <<- attr(out, "resolution")
  out
}))
stints$stint_key <- paste(stints$game_id, stints$period, stints$local_stint, sep = "-")
inputs <- list(pbp = pbp, box = box, stints = stints, unresolved = NULL)

events <- lapply(split(pbp, pbp$game_id), function(g) {
  gid <- g$game_id[1]
  game_rotation_events(g, box[box$game_id == gid, ], stints[stints$game_id == gid, ])
})

test_that("the inference fix pins the overtime with a silent starter", {
  r <- res_attr[[OT_GAME]]
  expect_true(any(r$period == 5 & r$team == "PHX" & r$how == "carried"),
              info = paste(capture.output(print(r[r$how != "evidence", ])), collapse = "\n"))
  # Evidence alone finds four PHX starters for the overtime; the fifth is
  # carried over from the end of regulation, and without that the period
  # (and five of the game's 53 minutes) would be dropped.
  g <- pbp[pbp$game_id == OT_GAME, ]
  g <- g[order(g$game_play_number), ]
  side_of <- game_side_map(g, box_roster(box[box$game_id == OT_GAME, ]))
  idx <- which(g$period_number == 5)
  ev <- period_start_evidence(idx, g$type_text, g$type_text == "Substitution",
                              as.character(g$athlete_id_1), as.character(g$athlete_id_2), side_of)
  phx <- ev$ev[!side_of[ev$ev]]
  expect_equal(length(phx), 4)
  expect_true(is.null(resolve_side_starters(phx, ev$kind, ev$first_in, NULL)$five))
  res <- check_stint_minutes(stints)
  expect_true(all(res$ok), info = paste(capture.output(print(res)), collapse = "\n"))
  expect_equal(res$minutes[res$game_id == OT_GAME], c(53, 53), tolerance = 1e-9)
  expect_equal(res$minutes[res$game_id == NYK_GAME], c(48, 48), tolerance = 1e-9)
})

test_that("resolve_side_starters: carry over one, drop a sixth, refuse to guess", {
  five <- c("a", "b", "c", "d", "e")
  r <- resolve_side_starters(c("a", "b", "c", "d"), c(a = "event", b = "event", c = "event", d = "event"),
                             character(0), five)
  expect_equal(sort(r$five), five)
  expect_equal(r$how, "carried")
  # "e" checks in during the period, so he cannot be the missing starter
  r2 <- resolve_side_starters(c("a", "b", "c", "d"), c(a = "event", b = "event", c = "event", d = "event"),
                              "e", five)
  expect_true(is.null(r2$five))
  # six from evidence: the one not on the floor at the end of the last period goes
  r3 <- resolve_side_starters(c(five, "x"), setNames(rep("event", 6), c(five, "x")), character(0), five)
  expect_equal(sort(r3$five), five)
  # six, none carried: the one whose only evidence is being substituted out goes
  r4 <- resolve_side_starters(c(five, "x"), setNames(c(rep("event", 5), "sub_out"), c(five, "x")),
                              character(0), NULL)
  expect_equal(sort(r4$five), five)
})

test_that("every event inside a stint maps to exactly ten players", {
  for (gid in names(events)) {
    ev <- events[[gid]]
    expect_true(all(!is.na(ev$stint_key)), info = gid)
    expect_true(all(ev$n_on_floor == 10), info = gid)
    counted <- ev$kind %in% c("fga", "fta", "oreb", "dreb", "tov") & !is.na(ev$player_id)
    expect_true(all(ev$actor_on_floor[counted]), info = gid)
    expect_true(all(ev$assist_on_floor[!is.na(ev$assist_id)]), info = gid)
  }
  # each stint's two fives are ten distinct players
  per <- tapply(stints$player_id, stints$stint_key, function(p) length(unique(p)))
  expect_true(all(per == 10))
})

test_that("events follow the boundary rule start_clock < t <= end_clock", {
  for (gid in names(events)) {
    ev <- events[[gid]]
    sk <- unique(stints[stints$game_id == gid, c("stint_key", "start_clock", "end_clock")])
    m <- sk[match(ev$stint_key, sk$stint_key), ]
    # inside the span; an event exactly at start_clock is either the period's
    # opening or one logged after the substitution that opened the stint
    expect_true(all(m$start_clock <= ev$t & ev$t <= m$end_clock), info = gid)
    at_start <- ev$t == m$start_clock & ev$t > period_start_seconds(ev$period)
    g <- pbp[pbp$game_id == gid, ]
    sub_at <- function(t, play) any(g$type_text == "Substitution" & g$game_play_number < play &
                                      abs(event_elapsed_seconds(g) - t) < 1e-9)
    # ...or a miss that the pair rule moved into the stint of its rebound
    with_rebound <- function(play, key) any(ev$rebound_of %in% play & ev$stint_key %in% key)
    expect_true(all(mapply(sub_at, ev$t[at_start], ev$play[at_start]) |
                      mapply(with_rebound, ev$play[at_start], ev$stint_key[at_start])), info = gid)
    # an event sharing a boundary clock is in the stint play order puts it in
    expect_true(all(!ev$boundary_moved | ev$t %in% c(m$start_clock, m$end_clock)))
  }
})

test_that("per-player event totals match the box score", {
  for (gid in names(events)) {
    m <- compare_events_to_box(events[[gid]], box[box$game_id == gid, ])
    for (k in names(BOX_STATS))
      expect_true(all(m[[k]] == m[[paste0("box_", k)]]),
                  info = paste(gid, k, paste(capture.output(print(m[m[[k]] != m[[paste0("box_", k)]], ])), collapse = "\n")))
  }
})

out_dir <- file.path(tempdir(), "rotation_events_test")
exp_nyk <- export_rotation_stints("NYK", 2027, out_dir, inputs = inputs,
                                  generated_at = as.POSIXct("2026-12-01 12:00:00", tz = "UTC"))
exp_bos <- export_rotation_stints("BOS", 2027, out_dir, inputs = inputs)
exp_phx <- export_rotation_stints("PHX", 2027, out_dir, inputs = inputs)
nyk <- jsonlite::fromJSON(exp_nyk$path, simplifyVector = FALSE)
bos <- jsonlite::fromJSON(exp_bos$path, simplifyVector = FALSE)
phx <- jsonlite::fromJSON(exp_phx$path, simplifyVector = FALSE)

test_that("the export writes the contract's file", {
  expect_equal(basename(exp_nyk$path), "nyk_stints_2026-27.json")
  expect_equal(nyk$team, "NYK")
  expect_equal(nyk$season, "2026-27")
  expect_equal(nyk$generated_at, "2026-12-01T12:00:00Z")
  expect_equal(nrow(exp_nyk$excluded), 0)
  expect_equal(length(nyk$games), 1)
  g <- nyk$games[[1]]
  expect_equal(g$game_id, NYK_GAME)
  expect_equal(g$opponent, "BOS")
  expect_true(identical(g$is_home, FALSE))
  expect_equal(g$periods, 4)
  expect_true(all(grepl(paste0("^", NYK_GAME, "-[1-4]-[0-9]+$"), vapply(nyk$stints, `[[`, "", "stint_id"))))
  expect_equal(sum(vapply(nyk$stints, `[[`, 0, "minutes")), 48, tolerance = 1e-9)
  expect_equal(sum(vapply(phx$stints, `[[`, 0, "minutes")), 53, tolerance = 1e-9)
  # stint ids count from 1 within each period, without gaps
  ids <- vapply(nyk$stints, `[[`, "", "stint_id")
  per <- split(as.integer(sub(".*-", "", ids)), sub("^[0-9]+-([0-9]+)-.*", "\\1", ids))
  expect_true(all(vapply(per, function(n) identical(n, seq_along(n)), TRUE)))
  # R3 reads exactly this shape
  if (file.exists(file.path(REPO_ROOT, "rotation_models.R"))) {
    rm_env <- new.env()
    sys.source(file.path(REPO_ROOT, "rotation_models.R"), envir = rm_env)
    d <- rm_env$load_rotation_stints(exp_nyk$path)
    expect_equal(nrow(d$stints), length(nyk$stints))
  }
})

test_that("away margins are flipped; home margins are not", {
  sk <- unique(stints[stints$game_id == NYK_GAME, c("stint_key", "net_points", "start_clock", "end_clock")])
  sk <- sk[sk$end_clock > sk$start_clock & sk$net_points != 0, ]
  expect_true(nrow(sk) > 0)
  by_clock <- function(f) setNames(vapply(f$stints, `[[`, 0, "team_margin"),
                                   vapply(f$stints, function(s) paste(s$start_clock, s$end_clock), ""))
  m_nyk <- by_clock(nyk); m_bos <- by_clock(bos)
  key <- paste(sk$start_clock, sk$end_clock)
  # cache net_points is the home (BOS) margin: NYK (away) gets it negated
  expect_equal(unname(m_bos[key]), sk$net_points)
  expect_equal(unname(m_nyk[key]), -sk$net_points)
  # and on both sides the margin is that team's points minus its opponent's
  for (s in c(nyk$stints, bos$stints)) expect_equal(s$team_margin, s$team_points - s$opponent_points)
  expect_equal(sum(unlist(m_nyk)), nyk$games[[1]]$team_points - nyk$games[[1]]$opponent_points)
})

test_that("exported stints keep the contract invariants", {
  for (f in list(nyk, bos, phx)) {
    roster <- vapply(f$players, `[[`, "", "player_id")
    tp <- 0; op <- 0
    for (s in f$stints) {
      expect_equal(s$minutes, (s$end_clock - s$start_clock) / 60)
      expect_true(s$minutes > 0)
      lu <- unlist(s$lineup)
      expect_true(length(unique(lu)) == 5 && all(lu %in% roster))
      expect_true(identical(vapply(s$player_counts, `[[`, "", "player_id"), lu))
      pts <- sum(vapply(s$player_counts, function(c) 2 * (c$fgm_rim + c$fgm_mid) + 3 * c$fgm_three + c$ftm, 0))
      expect_equal(pts, s$team_points)
      o <- s$opponent_shooting
      expect_equal(2 * (o$fgm - o$fg3m) + 3 * o$fg3m + o$ftm, s$opponent_points)
      misses <- sum(vapply(s$player_counts, function(c) c$fga_rim - c$fgm_rim + c$fga_mid - c$fgm_mid + c$fga_three - c$fgm_three, 0))
      oreb <- sum(vapply(s$player_counts, `[[`, 0, "oreb")); dreb <- sum(vapply(s$player_counts, `[[`, 0, "dreb"))
      expect_true(oreb <= s$oreb_chances && s$oreb_chances <= misses)
      expect_true(dreb <= s$dreb_chances && s$dreb_chances <= o$fga - o$fgm)
      tp <- tp + s$team_points; op <- op + s$opponent_points
    }
    expect_equal(c(tp, op), c(f$games[[1]]$team_points, f$games[[1]]$opponent_points))
  }
})

test_that("exported counts agree with the box score (rebounds: field-goal misses only)", {
  for (f in list(nyk, phx)) {
    gid <- f$games[[1]]$game_id
    tot <- list()
    for (s in f$stints) for (c in s$player_counts) {
      cur <- tot[[c$player_id]]
      v <- unlist(c[-1])
      tot[[c$player_id]] <- if (is.null(cur)) v else cur + v
    }
    b <- box[box$game_id == gid & box$team_abbreviation == f$team, ]
    ev <- events[[gid]]
    for (i in seq_len(nrow(b))) {
      pid <- b$athlete_id[i]
      t <- tot[[pid]]
      if (is.null(t)) t <- setNames(rep(0, 12), .count_fields)
      fgm <- t[["fgm_rim"]] + t[["fgm_mid"]] + t[["fgm_three"]]
      fga <- t[["fga_rim"]] + t[["fga_mid"]] + t[["fga_three"]]
      box_v <- function(k) { x <- b[[BOX_STATS[[k]]]][i]; if (is.na(x)) 0 else x }
      ok <- fgm == box_v("fgm") && fga == box_v("fga") && t[["fgm_three"]] == box_v("fg3m") &&
        t[["fga_three"]] == box_v("fg3a") && t[["ftm"]] == box_v("ftm") && t[["fta"]] == box_v("fta") &&
        t[["ast"]] == box_v("ast") && t[["tov"]] == box_v("tov")
      ft_oreb <- sum(ev$player_id %in% pid & ev$kind == "oreb" & ev$rebound_follows %in% "ft")
      ft_dreb <- sum(ev$player_id %in% pid & ev$kind == "dreb" & ev$rebound_follows %in% "ft")
      ok <- ok && t[["oreb"]] == box_v("oreb") - ft_oreb && t[["dreb"]] == box_v("dreb") - ft_dreb
      .check(ok, sprintf("%s %s counts match the box score", gid, pid))
    }
  }
})

cat(sprintf("%d checks, %d failure(s)\n", .n_checks, .n_fails))
if (.n_fails > 0L) quit(status = 1L)
