# ==============================================================================
# tests/test_live_possession.R - R/live_possession.R against the cases shared
# with web/lib/live/possession.ts (tests/fixtures/live/possession_cases.json),
# so the derivation and the browser read possession the same way.
#
# Usage: Rscript tests/test_live_possession.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L
checks   <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

source(file.path(REPO_ROOT, "R", "live_possession.R"))
fx <- jsonlite::fromJSON(file.path(REPO_ROOT, "tests", "fixtures", "live", "possession_cases.json"), simplifyVector = FALSE)

ok("fixture has cases", length(fx$cases) > 0L)
for (cs in fx$cases) {
  side <- vapply(cs$plays, function(p) if (is.null(p$side)) NA_character_ else p$side, "")
  got <- possession_states(
    vapply(cs$plays, `[[`, "", "type"), side,
    vapply(cs$plays, `[[`, TRUE, "shooting"), vapply(cs$plays, `[[`, TRUE, "scoring")
  )
  ok(cs$name, identical(got, unlist(cs$expect)))
}

V <- 1.2
p <- 0.25
pts <- possession_points(POSSESSION_STATES, V, p)
names(pts) <- POSSESSION_STATES
ok("with the ball is +V/2, without is -V/2", isTRUE(all.equal(pts[["home"]], V / 2)) && isTRUE(all.equal(pts[["away"]], -V / 2)))
ok("after a miss the shooter's side is worth (2p - 1) V/2",
   isTRUE(all.equal(pts[["loose_home"]], (2 * p - 1) * V / 2)) && isTRUE(all.equal(pts[["loose_away"]], -(2 * p - 1) * V / 2)))
ok("unknown possession is worth 0", pts[["none"]] == 0)

cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L) quit(status = 1L)
cat("ALL CHECKS PASSED\n")
