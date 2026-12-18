# ==============================================================================
# tests/test_fourth_quarter.R - R/fourth_quarter.R (NBA_analytics#556)
#
# Synthetic inputs only; no network, no cache. Checks that the vectorised
# possession states equal R/live_possession.R's possession_states() on the
# shared fixture cases and on random play streams, the possession starts, the
# clock parser, the garbage-time flag and the margin buckets.
#
# Usage: Rscript tests/test_fourth_quarter.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
suppressWarnings(suppressMessages(library(jsonlite)))
source(file.path(REPO_ROOT, "R", "live_possession.R"))
source(file.path(REPO_ROOT, "R", "fourth_quarter.R"))

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

# ---- fq_states equals possession_states on the shared fixture -------------------
fx <- fromJSON(file.path(REPO_ROOT, "tests", "fixtures", "live", "possession_cases.json"), simplifyVector = FALSE)
for (cs in fx$cases) {
  ty <- vapply(cs$plays, function(p) p$type, "")
  sd <- vapply(cs$plays, function(p) if (is.null(p$side)) NA_character_ else p$side, "")
  sh <- vapply(cs$plays, function(p) isTRUE(p$shooting), TRUE)
  sc <- vapply(cs$plays, function(p) isTRUE(p$scoring), TRUE)
  got <- fq_states(rep("g", length(ty)), ty, sd, sh, sc)
  ok(sprintf("fixture: %s", cs$name), identical(got, unlist(cs$expect)))
}

# ---- random streams, several games, against the per-play loop -------------------
set.seed(556)
types <- c("Jumpball", "Jump Shot", "Offensive Rebound", "Defensive Rebound", "Lost Ball Turnover",
           "Traveling", "Offensive Foul", "No Turnover", "Substitution", "Free Throw - 1 of 2",
           "Free Throw - 2 of 2", "Free Throw - 1 of 1", "Free Throw - Technical",
           "Free Throw - Flagrant 2 of 2", "End Period", "Timeout")
n <- 3000
g <- rep(sprintf("g%02d", 1:10), each = n / 10)
ty <- sample(types, n, TRUE)
sd <- sample(c("home", "away", NA), n, TRUE, prob = c(.45, .45, .1))
sh <- ty == "Jump Shot" | startsWith(ty, "Free Throw")
sc <- sh & runif(n) < .5
loop <- unlist(lapply(split(seq_len(n), g), function(r) possession_states(ty[r], sd[r], sh[r], sc[r])))
ok("random streams: vectorised states equal possession_states()", identical(fq_states(g, ty, sd, sh, sc), unname(loop)))

# ---- possession starts ------------------------------------------------------------
ty2 <- c("Jumpball", "Jump Shot", "Jump Shot", "Offensive Rebound", "Jump Shot", "End Period",
         "Jump Shot", "Defensive Rebound")
sd2 <- c("home", "home", "away", "away", "away", NA, "home", "away")
sh2 <- ty2 == "Jump Shot"
sc2 <- c(FALSE, TRUE, FALSE, FALSE, TRUE, FALSE, FALSE, FALSE)
per <- c(1, 1, 1, 1, 1, 1, 2, 2)
st2 <- fq_states(rep("g", 8), ty2, sd2, sh2, sc2)
ps <- fq_possessions(rep("g", 8), per, st2, ty2, sd2)
# home (tip), away (after make, keeps through offensive rebound), home (after make),
# period 2: home missed shot (loose_home -> home possession), away rebound
ok("possession starts: sides in order", identical(ps$side, c("home", "away", "home", "home", "away")))
ok("possession starts: offensive rebound does not start one", !(4 %in% ps$row))
ty3 <- c("End Period", "Jump Shot", "Jump Shot")
st3 <- fq_states(rep("g", 3), ty3, c(NA, "home", "away"), c(FALSE, TRUE, TRUE), c(FALSE, TRUE, TRUE))
ps3 <- fq_possessions(rep("g", 3), c(3, 4, 4), st3, ty3, c(NA, "home", "away"))
ok("period opening with a made shot counts the shooter's possession", sum(ps3$side == "home") == 2 && sum(ps3$implicit) == 1)

# ---- clock, garbage time, buckets ---------------------------------------------------
ok("clock M:SS", isTRUE(all.equal(fq_clock_secs(c("12:00", "5:07", "0:00")), c(720, 307, 0))))
ok("clock seconds only", isTRUE(all.equal(fq_clock_secs(c("45.3", "9")), c(45.3, 9))))
ok("clock junk is NA", is.na(fq_clock_secs("")))
rule <- c(25, 20, 15)
ok("trigger edges", identical(fq_trigger(c(25, 24, 20, 19, 15, 14), c(600, 600, 500, 500, 360, 360), rule),
                              c(TRUE, FALSE, TRUE, FALSE, TRUE, FALSE)))
gg <- fq_garbage(c(1, 1, 1, 2, 2), c(10, 16, 3, 3, 3), c(400, 300, 200, 300, 200), rule)
ok("garbage time stays on for the rest of the quarter, per game", identical(gg, c(FALSE, TRUE, TRUE, FALSE, FALSE)))
ok("buckets", identical(fq_bucket(c(0, -5, 6, -10, 11, 15, 16, -40)),
                        c("0-5", "0-5", "6-10", "6-10", "11-15", "11-15", "16+", "16+")))
ok("merged buckets", identical(fq_bucket(c(3, 8, 30), c(5, 10)), c("0-5", "6-10", "11+")))

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0) quit(status = 1)
