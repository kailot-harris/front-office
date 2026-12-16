# ==============================================================================
# tests/test_rotation_boundary.R
#
# The pair rule of build_rotation_events.R: a missed shot and the rebound of
# that miss land in the same stint. Runs on a test-only fixture of one real
# 2026-27 game extracted from the play-by-play and player box caches:
#   401909096  SAS (home) vs HOU (away)
# In the second period, at 4:13, the feed logs a timeout, an overturned coach's
# challenge and three substitutions (HOU takes the rebounder out), and only
# then the missed layup and the defensive rebound that happened before the
# stoppage. By play order both events follow the substitutions; the rebounder
# is no longer in the five there, so the boundary repair moves his rebound to
# the stint before. Without the pair rule the miss stayed behind and HOU's
# stint counted three defensive rebounds against two opponent misses.
#
# Usage: Rscript tests/test_rotation_boundary.R
# CI does not install testthat: PASS/FAIL lines, non-zero exit on failure.
# ==============================================================================

.n_checks <- 0L
.n_fails <- 0L
.check <- function(cond, label) {
  .n_checks <<- .n_checks + 1L
  if (isTRUE(cond)) cat("  PASS", label, "\n") else {
    .n_fails <<- .n_fails + 1L
    cat("  FAIL", label, "\n")
  }
}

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
pbp <- read.csv(file.path(fx_dir, "rotation_boundary_pbp.csv"),
                colClasses = c(game_id = "character", athlete_id_1 = "character",
                               athlete_id_2 = "character", team_id = "character",
                               home_team_id = "character"),
                stringsAsFactors = FALSE)
box <- read.csv(file.path(fx_dir, "rotation_boundary_box.csv"),
                colClasses = c(game_id = "character", athlete_id = "character"),
                stringsAsFactors = FALSE)
GAME <- "401909096"

stints <- extract_game_stints(pbp, box_roster(box))
stints$stint_key <- paste(stints$game_id, stints$period, stints$local_stint, sep = "-")
ev <- game_rotation_events(pbp, box, stints)

# The miss and its rebound, found by their fields rather than by row numbers.
q2 <- pbp[pbp$period_number == 2 & pbp$clock_display_value == "4:13", ]
miss_play <- q2$game_play_number[q2$type_text == "Layup Shot" & !q2$scoring_play]
reb_play <- q2$game_play_number[q2$type_text == "Defensive Rebound"]
sub_plays <- q2$game_play_number[q2$type_text == "Substitution"]

cat("-- boundary case: out-of-order same-clock miss and rebound after a substitution\n")
.check(length(miss_play) == 1L && length(reb_play) == 1L && length(sub_plays) == 3L,
       "boundary case: the fixture holds one miss, one rebound and three substitutions at 4:13")
.check(all(sub_plays < miss_play) && miss_play < reb_play,
       "boundary case: the feed logs the miss and the rebound after the substitutions")
m <- ev[ev$play == miss_play, ]
r <- ev[ev$play == reb_play, ]
.check(identical(r$rebound_of, as.numeric(miss_play)),
       "boundary case: the rebound is linked to the miss it follows")
.check(!is.na(r$stint_key) && identical(m$stint_key, r$stint_key),
       "boundary case: the rebound is in the same stint as its miss")
.check(identical(r$stint_key, paste(GAME, 2, 6, sep = "-")) && isTRUE(r$actor_on_floor),
       "boundary case: the pair sits in the stint whose five has the rebounder")
.check(isTRUE(m$actor_on_floor), "boundary case: the shooter is in that stint's five too")

cat("-- every rebound of a miss shares its miss's stint\n")
s_of <- ev$stint_key[match(ev$rebound_of, ev$play)]
pairs <- !is.na(ev$rebound_of)
.check(all(ev$stint_key[pairs] == s_of[pairs]), "every rebound of a miss shares its miss's stint")

cat("-- the export keeps rebounds within their chances\n")
inputs <- list(pbp = pbp, box = box, stints = stints, unresolved = NULL)
out_dir <- file.path(tempdir(), "rotation_boundary_test")
for (team in unique(stints$team)) {
  ex <- export_rotation_stints(team, 2027, out_dir, inputs = inputs)
  f <- jsonlite::fromJSON(ex$path, simplifyVector = FALSE)
  .check(nrow(ex$excluded) == 0L && length(f$games) == 1L, sprintf("%s: the game is exported", team))
  ok <- vapply(f$stints, function(s) {
    misses <- sum(vapply(s$player_counts, function(c) c$fga_rim - c$fgm_rim + c$fga_mid - c$fgm_mid + c$fga_three - c$fgm_three, 0))
    oreb <- sum(vapply(s$player_counts, `[[`, 0, "oreb"))
    dreb <- sum(vapply(s$player_counts, `[[`, 0, "dreb"))
    o <- s$opponent_shooting
    oreb <= s$oreb_chances && s$oreb_chances <= misses && dreb <= s$dreb_chances && s$dreb_chances <= o$fga - o$fgm
  }, logical(1))
  .check(all(ok), sprintf("%s: every stint has oreb <= oreb_chances and dreb <= dreb_chances", team))
  if (team == "HOU") {
    s6 <- Filter(function(s) s$stint_id == paste(GAME, 2, 6, sep = "-"), f$stints)[[1]]
    .check(s6$dreb_chances == s6$opponent_shooting$fga - s6$opponent_shooting$fgm &&
             sum(vapply(s6$player_counts, `[[`, 0, "dreb")) <= s6$dreb_chances,
           "boundary case: HOU stint 2-6 counts the miss with its rebound")
  }
}

cat("-- a pair that fits neither stint leaves the game out\n")
# Same game, with the miss credited to a SAS player who checked in at 4:13
# (in stint 2-7's five, not 2-6's) while the rebounder is only in 2-6's five:
# no stint holds both, so the pair stays split and the export must leave the
# game out rather than publish a rebound without its miss. A test-only edit of
# the fixture in memory; nothing is written outside the temporary directory.
sas_in <- function(n) stints$player_id[stints$stint_key == paste(GAME, 2, n, sep = "-") & stints$team == "SAS"]
entered <- setdiff(sas_in(7), sas_in(6))
.check(length(entered) >= 1L, "the fixture has a SAS player who checked in at 4:13")
pbp2 <- pbp
pbp2$athlete_id_1[pbp2$game_play_number == miss_play] <- entered[1]
inputs2 <- list(pbp = pbp2, box = box, stints = stints, unresolved = NULL)
ev2 <- game_rotation_events(pbp2, box, stints)
.check(ev2$stint_key[ev2$play == miss_play] != ev2$stint_key[ev2$play == reb_play],
       "an unplaceable pair stays split")
ex2 <- export_rotation_stints("HOU", 2027, file.path(tempdir(), "rotation_boundary_test2"), inputs = inputs2)
.check(nrow(ex2$excluded) == 1L && grepl("stint of the miss", ex2$excluded$reason),
       "an unplaceable pair leaves the game out of the export, naming the split pair")

cat(sprintf("%d checks, %d failure(s)\n", .n_checks, .n_fails))
if (.n_fails > 0L) quit(status = 1L)
