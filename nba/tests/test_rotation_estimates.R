# ==============================================================================
# tests/test_rotation_estimates.R
# build_rotation_estimates.R (ranked-estimates spec, epic #294): every tested
# pairing per minutes option, its flags, the BH family and the file shape.
#
# Section 1 uses a hand-made fit table; section 2 exports the test-only NYK
# stints fixture (web/tests/fixtures/rotations/, made-up players) with a few
# bootstrap refits into a temporary directory. Nothing under web/public/data/
# is touched. Plain script (PASS/FAIL lines, non-zero exit on failure).
# ==============================================================================

REPO_ROOT <- normalizePath(".", winslash = "/", mustWork = TRUE)
if (!file.exists(file.path(REPO_ROOT, "build_rotation_estimates.R"))) {
  REPO_ROOT <- normalizePath(file.path(REPO_ROOT, ".."), winslash = "/", mustWork = TRUE)
}
setwd(REPO_ROOT)

checks <- 0L
failures <- 0L
ok <- function(desc, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", desc)) else {
    failures <<- failures + 1L
    cat(sprintf("  FAIL  %s\n", desc))
  }
}

source(file.path(REPO_ROOT, "config.R"))
CURRENT_SEASON <- 2027L
source(file.path(REPO_ROOT, "build_rotation_estimates.R"))
source(file.path(REPO_ROOT, "rotation_file_checks.R"))

# ------------------------------------------------------------------------------
cat("1. Selection on a hand-made fit\n")
fit <- data.frame(
  player_a_id = c("1", "1", "1", "2", "2", "3"), player_a_name = "A",
  player_b_id = c("2", "2", "2", "3", "3", "4"), player_b_name = "B",
  stat = c("net_rating", "usage", "def_rating", "net_rating", "ts_pct", "net_rating"),
  minutes = c(500, 500, 500, 260, 260, 120), possessions = 100,
  raw = c(5, 2, -3, 1, 9, 1),
  adjusted = c(4, 1.5, -2, 0.5, 8, 0.2),
  interval_low = c(1, -0.5, -3.5, -2, 9, -1),     # row 5: estimate below its interval
  interval_high = c(7, 3, -0.4, 3, 12, 1.5),
  se = 1, p_value = c(0.0001, 0.2, 0.01, 0.7, 0.001, 0.8),
  stringsAsFactors = FALSE)
s100 <- select_rotation_estimates(fit, 100)
s250 <- select_rotation_estimates(fit, 250)
s450 <- select_rotation_estimates(fit, 450)
ok("the minutes option filters the tested pairings",
   nrow(s100$rows) == 5L && nrow(s250$rows) == 4L && nrow(s450$rows) == 3L)
ok("a row with its estimate outside the interval is dropped and counted", s100$dropped == 1L && !any(s100$rows$stat == "ts_pct"))
ok("tests counts every Impact test of the option (Style excluded, dropped included)",
   s100$tests == 5L && s250$tests == 4L && s450$tests == 2L)
r <- s250$rows
ok("Style rows get no adjusted p and are never strong",
   all(is.na(r$p_adjusted[r$stat_category == "style"])) && !any(r$strong[r$stat_category == "style"]))
want <- p.adjust(c(0.0001, 0.01, 0.7, 0.001), "BH")
ok("BH is across the option's Impact tests, computed before the drop",
   isTRUE(all.equal(r$p_adjusted[r$stat == "net_rating" & r$minutes == 500], want[1])) &&
     isTRUE(all.equal(r$p_adjusted[r$stat == "def_rating"], want[2])))
ok("clear_of_zero is the interval excluding zero", identical(r$clear_of_zero, r$interval_low > 0 | r$interval_high < 0))
ok("strong is today's card rule and implies clear_of_zero",
   identical(r$strong, r$stat_category == "impact" & r$p_adjusted <= ROTATION_FDR_Q & r$clear_of_zero & !is.na(r$p_adjusted)) &&
     all(r$clear_of_zero[r$strong]))
ok("rows run in contract stat order, then adjusted effect largest first",
   identical(r$stat, c("net_rating", "net_rating", "def_rating", "usage")) && r$adjusted[1] >= r$adjusted[2])
ok("bad options are refused",
   inherits(try(rotation_estimate_options(c(250, 100), 250), silent = TRUE), "try-error") &&
     inherits(try(rotation_estimate_options(c(100, 250), 300), silent = TRUE), "try-error"))
ok("the config options pass", identical(rotation_estimate_options()$default, ROTATION_ESTIMATE_MINUTES_DEFAULT))
fb <- local({ e <- new.env(); for (x in parse("build_rotation_estimates.R")) {
  if (is.call(x) && identical(x[[1]], as.name("if")) && grepl("ESTIMATE_MINUTES", deparse(x[[2]])[1])) eval(x[[3]], e) }
  list(o = e$ROTATION_ESTIMATE_MINUTES_OPTIONS, d = e$ROTATION_ESTIMATE_MINUTES_DEFAULT) })
ok("the fallbacks in build_rotation_estimates.R match config.R",
   identical(fb$o, ROTATION_ESTIMATE_MINUTES_OPTIONS) && identical(fb$d, ROTATION_ESTIMATE_MINUTES_DEFAULT))

# ------------------------------------------------------------------------------
cat("2. Export of the test-only NYK stints fixture\n")
out <- tempfile("rot_est_"); dir.create(out)
sp <- file.path(REPO_ROOT, "web", "tests", "fixtures", "rotations", "nyk_stints_2026-27.json")
res <- export_rotation_estimates("NYK", 2027, out, stints_path = sp, n_boot = 20, seed = 1,
                                 options = c(100, 250, 450), default = 250)
j <- jsonlite::fromJSON(res$path, simplifyVector = FALSE)
ok("writes <team>_estimates.json with one options entry per minutes option",
   basename(res$path) == "nyk_estimates.json" && length(j$options) == 3L &&
     identical(vapply(j$options, function(o) o$min_minutes, numeric(1)), c(100, 250, 450)))
ok("minutes_options and minutes_default are written into the file",
   identical(as.numeric(unlist(j$minutes_options)), c(100, 250, 450)) && j$minutes_default == 250)
ok("every row has the published field set",
   all(vapply(unlist(lapply(j$options, `[[`, "estimates"), recursive = FALSE),
              function(e) setequal(names(e), .rfc_keys$estimate), logical(1))))
ok("the file passes the estimates check (fixture guard off: made-up players)",
   identical(validate_rotation_files(out, fixture_guard = FALSE), character(0)))

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
quit(status = if (failures == 0L) 0L else 1L)
