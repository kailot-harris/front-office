# ==============================================================================
# tests/test_rotation_file_checks.R
# validate_rotation_files() (rotation_file_checks.R) and the publish gate's
# rotation checks in tools/publish_web.R (NBA_analytics#305, R6):
#   1-3. the validator passes on good files and catches a schema break, a
#        Style stat in cards, the card caps, broken invariants (including the
#        per-stint rebound-chance invariants of rotationInvariants.ts), a
#        test-fixture marker and a betting term;
#   4.   assertion R passes with no directory, passes on good files, fails on
#        bad ones, and never requires freshness;
#   5.   assertion D lists ">>> [ROTATION-FAILED]" lines but never fails on
#        them, and stays strict for every other stage;
#   6.   A and F never see rotation files (not in WEB_DATA_FILES).
#
# Inputs are the test-only fixtures of tests/fixtures/rotation_stage_fixture.R,
# written to temporary directories. The log lines in section 5 are written
# inline; they describe the runner's own messages, not any sports data.
#
# Plain script like the other tests/test_*.R files (PASS/FAIL lines, non-zero
# exit on failure).
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

REPO_ROOT <- normalizePath(".", winslash = "/", mustWork = TRUE)
if (!file.exists(file.path(REPO_ROOT, "rotation_file_checks.R"))) {
  REPO_ROOT <- normalizePath(file.path(REPO_ROOT, ".."), winslash = "/", mustWork = TRUE)
}
setwd(REPO_ROOT)

checks <- 0L
failures <- 0L
ok <- function(desc, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) {
    cat(sprintf("  PASS  %s\n", desc))
  } else {
    failures <<- failures + 1L
    cat(sprintf("  FAIL  %s\n", desc))
  }
}

source(file.path(REPO_ROOT, "tools", "publish_web.R"))
setwd(REPO_ROOT)
CURRENT_SEASON <- 2027L   # the fixtures are 2026-27 files
source(file.path(REPO_ROOT, "rotation_file_checks.R"))
source(file.path(REPO_ROOT, "tests", "fixtures", "rotation_stage_fixture.R"))

V <- function(d) validate_rotation_files(d, fixture_guard = FALSE)
# A good fixture dir with one file replaced by a modified object.
with_change <- function(file, change) {
  d <- rotation_fixture_dir(REPO_ROOT)
  obj <- jsonlite::fromJSON(file.path(d, file), simplifyVector = FALSE)
  write_rotation_fixture(change(obj), file.path(d, file))
  d
}
has <- function(problems, pattern) any(grepl(pattern, problems, fixed = TRUE))

# ------------------------------------------------------------------------------
cat("1. Good files pass\n")
good <- rotation_fixture_dir(REPO_ROOT)
ok("the fixture dir passes every structural check", identical(V(good), character(0)))
ok("an absent directory has nothing to check", identical(validate_rotation_files(tempfile("none_")), character(0)))
g_on <- validate_rotation_files(good)
ok("with the guard on, the only problems are the fixture markers",
   length(g_on) > 0L && all(grepl("test-fixture marker", g_on, fixed = TRUE)))

# ------------------------------------------------------------------------------
cat("2. Schema and invariant breaks are caught\n")
p <- V(with_change("nyk_cards.json", function(o) { o$floors <- NULL; o }))
ok("schema break: a missing top-level key", has(p, "nyk_cards.json lacks floors"))
p <- V(with_change("nyk_map.json", function(o) { o$extra <- 1L; o }))
ok("schema break: an unexpected top-level key", has(p, "unexpected key(s) extra"))
p <- V(with_change("nyk_cards.json", function(o) { o$cards[[1]]$stat <- "usage"; o }))
ok("a Style stat in cards", has(p, "cards[1]: stat usage is not an Impact stat"))
p <- V(with_change("nyk_cards.json", function(o) { o$near_qualifying[[1]]$stat <- "shot_mix"; o }))
ok("a Style stat in near_qualifying", has(p, "near_qualifying[1]: stat shot_mix is not an Impact stat"))
p <- V(with_change("nyk_cards.json", function(o) {
  o$cards <- c(o$cards, o$cards, o$cards)[seq_len(ROTATION_MAX_CARDS + 1L)]; o }))
ok("more than ROTATION_MAX_CARDS cards", has(p, "more than ROTATION_MAX_CARDS"))
p <- V(with_change("nyk_cards.json", function(o) {
  o$cards <- c(o$cards, list(o$cards[[1]])); o }))
ok("more than ROTATION_MAX_CARDS_PER_PAIR cards for one pair", has(p, "more than ROTATION_MAX_CARDS_PER_PAIR"))
p <- V(with_change("nyk_cards.json", function(o) {
  lo <- o$cards[[1]]$interval_low; o$cards[[1]]$interval_low <- -abs(lo) - 1; o$cards[[1]]$interval_high <- abs(lo) + 1; o }))
ok("an interval that does not exclude zero", has(p, "does not exclude zero"))
p <- V(with_change("nyk_cards.json", function(o) { o$also_passed[[1]]$passed_fdr <- FALSE; o }))
ok("an also-passed entry without passed_fdr", has(p, "also_passed[1]: passed_fdr is not true"))
p <- V(with_change("nyk_cards.json", function(o) { o$unavailable_reason <- "Nothing passed yet."; o }))
ok("unavailable_reason set while there are cards", has(p, "unavailable_reason must be null"))
p <- V(with_change("lal_map.json", function(o) { o$team <- "BOS"; o }))
ok("team does not match the file name", has(p, "lal_map.json: team BOS does not match the file name"))
p <- V(with_change("nyk_stints_2026-27.json", function(o) { o$season <- "2025-26"; o }))
ok("season does not match the file name", has(p, "season 2025-26 does not match the file name"))
p <- V(with_change("nyk_stints_2026-27.json", function(o) { o$stints[[1]]$minutes <- o$stints[[1]]$minutes + 1; o }))
ok("stint minutes that do not add up to the game length", has(p, "!= game length"))
# Per-stint invariants mirrored from stintViolations() (rotationInvariants.ts).
sid1 <- rotation_fixture_obj(REPO_ROOT, "stints")$stints[[1]]$stint_id
p <- V(with_change("nyk_stints_2026-27.json", function(o) {
  s <- o$stints[[1]]
  s$player_counts[[1]]$dreb <- s$dreb_chances + 1L
  o$stints[[1]] <- s; o }))
ok("a stint with dreb > dreb_chances", has(p, paste0(sid1, ": dreb/dreb_chances inconsistent")))
p <- V(with_change("nyk_stints_2026-27.json", function(o) {
  s <- o$stints[[1]]
  s$dreb_chances <- s$opponent_shooting$fga - s$opponent_shooting$fgm + 1L
  s$player_counts[[1]]$dreb <- 0L
  o$stints[[1]] <- s; o }))
ok("a stint with dreb_chances > opponent misses", has(p, paste0(sid1, ": dreb/dreb_chances inconsistent")))
p <- V(with_change("nyk_stints_2026-27.json", function(o) {
  s <- o$stints[[1]]
  s$player_counts[[1]]$oreb <- s$oreb_chances + 1L
  o$stints[[1]] <- s; o }))
ok("a stint with oreb > oreb_chances", has(p, paste0(sid1, ": oreb/oreb_chances inconsistent")))
p <- V(with_change("nyk_stints_2026-27.json", function(o) {
  o$stints[[1]]$player_counts[[1]]$ast <- 99L; o }))
ok("a stint with more assists than made shots", has(p, paste0(sid1, ": assists exceed made shots")))
p <- V(with_change("nyk_stints_2026-27.json", function(o) {
  o$stints[[1]]$team_points <- o$stints[[1]]$team_points + 1L
  o$stints[[1]]$team_margin <- o$stints[[1]]$team_margin + 1L; o }))
ok("team_points that are not the counted points", has(p, paste0(sid1, ": team_points")) && has(p, "!= final"))
p <- V(with_change("nyk_stints_2026-27.json", function(o) {
  o$stints[[1]]$lineup[[2]] <- o$stints[[1]]$lineup[[1]]; o }))
ok("a lineup without five distinct players", has(p, paste0(sid1, ": lineup not 5 distinct players")))
p <- V(with_change("nyk_stints_2026-27.json", function(o) {
  o$stints[[2]]$stint_id <- o$stints[[1]]$stint_id; o }))
ok("a duplicate stint_id", has(p, paste0(sid1, ": duplicate stint_id")))
p <- V(with_change("nyk_stints_2026-27.json", function(o) {
  pc <- o$stints[[1]]$player_counts[[1]]
  o$stints[[1]]$player_counts[[1]]$fgm_rim <- pc$fga_rim + 1L; o }))
ok("a player with makes above attempts", has(p, "makes exceed attempts"))
ok("index: the fixture's two active teams pass, a subset of the 30 live teams",
   length(ROTATION_PILOT_TEAMS) == 30L && identical(V(good), character(0)))
p <- V(with_change("index.json", function(o) { for (i in seq_along(o$teams)) o$teams[[i]]$pilot_active <- TRUE; o }))
ok("index: all 30 teams active passes", identical(p, character(0)))
saved_live <- ROTATION_PILOT_TEAMS
ROTATION_PILOT_TEAMS <- c("NYK", "LAL")   # a shorter live list, to exercise the check
p <- V(with_change("index.json", function(o) { o$teams[[1]]$pilot_active <- TRUE; o }))
ROTATION_PILOT_TEAMS <- saved_live
ok("index: pilot_active on a team without live pages", has(p, "pilot_active is true for team(s) without live rotation pages: ATL"))
p <- V(with_change("index.json", function(o) { o$teams <- o$teams[-1]; o }))
ok("index: 29 teams", has(p, "30 distinct team codes"))
d <- rotation_fixture_dir(REPO_ROOT); writeLines("{}", file.path(d, "notes.json"))
ok("a stray file name", has(V(d), "notes.json: not a rotation file name"))
d <- rotation_fixture_dir(REPO_ROOT); writeLines("{not json", file.path(d, "nyk_map.json"))
ok("unparseable JSON", has(V(d), "nyk_map.json: does not parse as JSON"))

# ------------------------------------------------------------------------------
cat("3. Content guards\n")
fixture_name <- rotation_fixture_obj(REPO_ROOT, "stints")$players[[1]]$player_name
ok("rotation_content_problems() flags a fixture player name",
   has(rotation_content_problems(list(players = list(list(player_name = fixture_name))), "x.json"), "test-fixture marker"))
ok("...and a reserved fixture id",
   has(rotation_content_problems(list(player_id = rotation_fixture_obj(REPO_ROOT, "stints")$players[[1]]$player_id), "x.json"),
       "test-fixture marker"))
idx_only <- tempfile("rot_idx_"); dir.create(idx_only)
invisible(file.copy(file.path(good, "index.json"), idx_only))
ok("a file without markers passes with the guard on", identical(validate_rotation_files(idx_only), character(0)))
term <- ROTATION_BETTING_TERMS[[1]]
p <- V(with_change("lal_cards.json", function(o) { o$unavailable_reason <- paste("No pair qualifies yet; see the", term, "note."); o }))
ok("a betting term in a string value", has(p, "lal_cards.json: betting term"))
p <- V(with_change("lal_cards.json", function(o) { o$unavailable_reason <- "No pair has reached the minimum lineups total yet."; o }))
ok("a word that merely contains a term is not flagged", !has(p, "betting term"))
ok("every guard term is caught as a whole word",
   all(vapply(ROTATION_BETTING_TERMS, function(t) length(rotation_content_problems(list(a = paste("x", t, "y")), "x.json")) == 1L, logical(1))))

# ------------------------------------------------------------------------------
cat("4. Publish gate assertion R\n")
r <- .assert_rotation_files(file.path(tempfile("no_rot_"), "rotations"))
ok("R passes when the directory is absent", isTRUE(r$pass) && identical(r$id, "R") && isTRUE(r$fatal))
r <- .assert_rotation_files(good, fixture_guard = FALSE)
ok("R passes on good files", isTRUE(r$pass))
old <- rotation_fixture_dir(REPO_ROOT, generated_at = "2025-01-01T00:00:00Z")
ok("R never requires freshness (year-old stamps pass)", isTRUE(.assert_rotation_files(old, fixture_guard = FALSE)$pass))
bad <- with_change("nyk_cards.json", function(o) { o$cards[[1]]$stat <- "ast_rate"; o })
r <- .assert_rotation_files(bad, fixture_guard = FALSE)
ok("R fails (fatal) on a bad file and names the problem", !isTRUE(r$pass) && isTRUE(r$fatal) &&
     any(grepl("not an Impact stat", r$detail, fixed = TRUE)))
r <- .assert_rotation_files(good)
ok("R with its default guard fails on the test fixtures", !isTRUE(r$pass) &&
     any(grepl("test-fixture marker", r$problems, fixed = TRUE)))
ok("publish_web() runs R with the default guard",
   grepl(".assert_rotation_files(file.path(WEB_DATA_DIR, \"rotations\"))",
         paste(trimws(deparse(body(publish_web), width.cutoff = 500L)), collapse = " "),
         fixed = TRUE))

# ------------------------------------------------------------------------------
cat("5. Assertion D and the isolated rotation tag\n")
banner <- ">>> NBA QUANTITATIVE ENGINE v5.0 STARTED: latest run"
rot_line <- ">>> [ROTATION-FAILED] NYK 2026-27: export failed - its previously published files are kept"
only_rot <- c(">>> NBA QUANTITATIVE ENGINE v5.0 STARTED: earlier run", banner, ">>> [COMPLETED] x.R", rot_line)
ok(".scan_stage_warnings() does not count the rotation tag", !length(.scan_stage_warnings(only_rot)))
ok(".scan_rotation_failures() finds it", identical(.scan_rotation_failures(only_rot), rot_line))
d_strict <- .assert_log_scan(only_rot, fail_on_warnings = TRUE)
ok("D passes under --strict-warnings with only a rotation failure", isTRUE(d_strict$pass))
ok("D reports the rotation failure in detail and summary",
   any(grepl("[ISOLATED, never fatal]", d_strict$detail, fixed = TRUE)) &&
     grepl("1 isolated rotation failure(s) (never fatal)", d_strict$summary, fixed = TRUE))
mixed <- c(banner, rot_line, "  >>> [FAILED] build_other.R: boom")
d_mixed <- .assert_log_scan(mixed, fail_on_warnings = TRUE)
ok("D stays strict for any other stage's [FAILED]", !isTRUE(d_mixed$pass) && identical(d_mixed$warnings, "  >>> [FAILED] build_other.R: boom"))
ok("D is non-fatal without strict, as before", isTRUE(.assert_log_scan(mixed, FALSE)$pass))
old_rot <- c(">>> NBA QUANTITATIVE ENGINE v5.0 STARTED: earlier run", rot_line, banner)
ok("rotation failures from an earlier run are not reported", !length(.scan_rotation_failures(old_rot)))
ok("a [FAILED] line for the rotation script itself is still a stage warning",
   length(.scan_stage_warnings(c(banner, ">>> [FAILED] build_rotation_dataset.R: parse error"))) == 1L)

# ------------------------------------------------------------------------------
cat("6. A and F never see rotation files\n")
# Relative to WEB_DATA_DIR, so a checkout path that contains "rotations" (a
# worktree named after the feature, say) does not trip it.
ok("WEB_DATA_FILES holds no rotations/ path",
   !any(grepl("rotations", substring(WEB_DATA_FILES, nchar(WEB_DATA_DIR) + 1L), fixed = TRUE)))
a <- .assert_mtime_freshness(Sys.time())
ok("A's detail names no rotation file", !any(grepl("rotations|_stints_|_cards[.]json|_map[.]json", a$detail)))
f <- .assert_payload_provenance(Sys.time())
ok("F's file list holds no rotation file", !any(grepl("_stints_|_cards[.]json|_map[.]json", c(f$stale, f$unstamped))))

# ------------------------------------------------------------------------------
cat("7. One team list: config.R, and the fallbacks that mirror it\n")
cfg <- new.env()
sys.source(file.path(REPO_ROOT, "config.R"), envir = cfg)
ok("config.R: ROTATION_ALL_TEAMS is 30 distinct codes",
   length(cfg$ROTATION_ALL_TEAMS) == 30L && !anyDuplicated(cfg$ROTATION_ALL_TEAMS))
ok("config.R: ROTATION_PILOT_TEAMS is all 30 teams, in the same order",
   identical(cfg$ROTATION_PILOT_TEAMS, cfg$ROTATION_ALL_TEAMS))
# The `if (!exists("ROTATION_ALL_TEAMS")) ...` fallback of a file, evaluated on its own.
fallback_teams <- function(file) {
  for (e in as.list(parse(file.path(REPO_ROOT, file), keep.source = FALSE))) {
    if (is.call(e) && identical(e[[1]], as.name("if")) &&
        identical(deparse(e[[2]]), "!exists(\"ROTATION_ALL_TEAMS\")")) {
      env <- new.env()
      eval(e[[3]], env)
      return(env$ROTATION_ALL_TEAMS)
    }
  }
  NULL
}
for (f in c("build_rotation_cards.R", "rotation_file_checks.R")) {
  ok(sprintf("%s: its ROTATION_ALL_TEAMS fallback matches config.R", f),
     identical(fallback_teams(f), cfg$ROTATION_ALL_TEAMS))
}
ok("rotation_file_checks.R: the index check uses the same 30 codes",
   identical(ROTATION_CHECK_TEAMS, cfg$ROTATION_ALL_TEAMS))

# ------------------------------------------------------------------------------
cat("E. Estimates files (ranked-estimates spec, #294)\n")
with_est <- function(file, change) {
  d <- rotation_fixture_dir(REPO_ROOT, estimates = TRUE)
  obj <- jsonlite::fromJSON(file.path(d, file), simplifyVector = FALSE)
  write_rotation_fixture(change(obj), file.path(d, file))
  d
}
ok("fixture dir with estimates passes (including the cross-check with cards)",
   identical(V(rotation_fixture_dir(REPO_ROOT, estimates = TRUE)), character(0)))
p <- V(with_est("nyk_estimates.json", function(o) { o$options[[1]]$estimates[[1]]$adjusted <- 99; o }))
ok("estimate outside its interval", has(p, "adjusted is outside its interval"))
p <- V(with_est("nyk_estimates.json", function(o) { o$options[[1]]$estimates[[1]]$clear_of_zero <- FALSE; o }))
ok("clear_of_zero disagreeing with the interval", has(p, "clear_of_zero disagrees with the interval"))
p <- V(with_est("nyk_estimates.json", function(o) {
  k <- which(vapply(o$options[[1]]$estimates, function(e) !isTRUE(e$clear_of_zero) && e$stat_category == "impact", logical(1)))[1]
  o$options[[1]]$estimates[[k]]$strong <- TRUE; o }))
ok("strong without clear_of_zero", has(p, "strong without clear_of_zero"))
p <- V(with_est("nyk_estimates.json", function(o) { o$options[[2]]$strong <- 0L; o }))
ok("a strong count that disagrees with the rows", has(p, "strong count"))
p <- V(with_est("nyk_estimates.json", function(o) { o$minutes_options <- list(100, 300, 450); o }))
ok("minutes_options not from config.R", has(p, "is not ROTATION_ESTIMATE_MINUTES_OPTIONS"))
p <- V(with_est("nyk_estimates.json", function(o) { o$options[[1]]$estimates[[1]]$p_value <- "0.1"; o }))
ok("a field of the wrong type", has(p, "field types are wrong"))
p <- V(with_est("nyk_estimates.json", function(o) {
  k <- which(vapply(o$options[[1]]$estimates, function(e) e$stat_category == "style", logical(1)))[1]
  o$options[[1]]$estimates[[k]]$p_adjusted <- 0.5; o }))
ok("a Style row with p_adjusted", has(p, "must be null for a Style row"))
p <- V(with_est("nyk_estimates.json", function(o) {
  o$options[[2]]$estimates <- Filter(function(e) e$stat != "def_rating", o$options[[2]]$estimates)
  o$options[[2]]$tests <- o$options[[2]]$tests - 1L
  o$options[[2]]$clear_of_zero <- o$options[[2]]$clear_of_zero - 1L
  o$options[[2]]$strong <- o$options[[2]]$strong - 1L; o }))
ok("a card missing from an option it clears", has(p, "is missing from the 250-minute option"))
p <- V(with_est("nyk_estimates.json", function(o) { o$extra <- 1; o }))
ok("an unexpected top-level key", has(p, "nyk_estimates.json has unexpected key(s) extra"))

# ------------------------------------------------------------------------------
cat("L. League estimates file (league_estimates.json, #294)\n")
with_le <- function(change) {
  d <- rotation_fixture_dir(REPO_ROOT, estimates = TRUE, league_estimates = TRUE)
  obj <- jsonlite::fromJSON(file.path(d, "league_estimates.json"), simplifyVector = FALSE)
  write_rotation_fixture(change(obj), file.path(d, "league_estimates.json"))
  d
}
le_dir <- rotation_fixture_dir(REPO_ROOT, estimates = TRUE, league_estimates = TRUE)
ok("fixture dir with league_estimates.json passes structural checks", identical(V(le_dir), character(0)))
ok("with fixture guard on, league_estimates.json triggers test-fixture marker guard",
   any(grepl("league_estimates.json: test-fixture marker", validate_rotation_files(le_dir), fixed = TRUE)))
p <- V(with_le(function(o) { o$top_n <- NULL; o }))
ok("league_estimates: missing top-level key caught", has(p, "league_estimates.json lacks top_n"))
p <- V(with_le(function(o) { o$extra <- 1L; o }))
ok("league_estimates: unexpected top-level key caught", has(p, "unexpected key(s) extra"))
p <- V(with_le(function(o) { o$top_n <- 5L; o }))
ok("league_estimates: wrong top_n caught", has(p, "top_n must be 8"))
p <- V(with_le(function(o) { o$minutes_options <- list(100, 300, 450); o }))
ok("league_estimates: wrong minutes_options caught", has(p, "is not ROTATION_ESTIMATE_MINUTES_OPTIONS"))
p <- V(with_le(function(o) { o$minutes_default <- 100; o }))
ok("league_estimates: wrong minutes_default caught", has(p, "is not ROTATION_ESTIMATE_MINUTES_DEFAULT"))
p <- V(with_le(function(o) { o$missing_teams <- rev(o$missing_teams); o }))
ok("league_estimates: unsorted missing_teams caught", has(p, "missing_teams must be sorted"))
p <- V(with_le(function(o) {
  o$options[[1]]$stats <- o$options[[1]]$stats[rev(names(o$options[[1]]$stats))]; o }))
ok("league_estimates: stats not in contract order caught", has(p, "not in contract stat order"))
p <- V(with_le(function(o) { o$options[[1]]$stats$net_rating$total_clear <- 0L; o }))
ok("league_estimates: total_clear < length(rows) caught", has(p, "total_clear (0) < length(rows)"))
p <- V(with_le(function(o) {
  r <- o$options[[1]]$stats$net_rating$rows[[1]]
  rows9 <- lapply(seq_len(9L), function(k) {
    rr <- r; rr$player_a_id <- as.character(9100100 + k); rr
  })
  o$options[[1]]$stats$net_rating$rows <- rows9
  o$options[[1]]$stats$net_rating$total_clear <- 9L; o }))
ok("league_estimates: length(rows) > top_n caught", has(p, "exceeds top_n"))
p <- V(with_le(function(o) { o$options[[1]]$stats$net_rating$rows[[1]]$clear_of_zero <- FALSE; o }))
ok("league_estimates: clear_of_zero FALSE row caught", has(p, "clear_of_zero must be true"))
p <- V(with_le(function(o) {
  rows <- o$options[[1]]$stats$net_rating$rows
  o$options[[1]]$stats$net_rating$rows <- rev(rows); o }))
ok("league_estimates: rows out of abs(adjusted) order caught", has(p, "not ordered by abs(adjusted) descending"))
p <- V(with_le(function(o) {
  o$options[[1]]$stats$net_rating$rows[[1]]$team <- "ATL"; o }))
ok("league_estimates: row team in missing_teams caught", has(p, "listed in missing_teams"))
p <- V(with_le(function(o) {
  o$options[[1]]$stats$net_rating$rows[[1]]$player_a_name <- paste("Test", ROTATION_BETTING_TERMS[[1]], "Guard"); o }))
ok("league_estimates: betting term caught by content guard", has(p, "league_estimates.json: betting term"))

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
quit(status = if (failures == 0L) 0L else 1L)
