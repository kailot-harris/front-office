# ==============================================================================
# tests/test_rotation_league_estimates.R
# League summary grid builder (Phase 1, NBA_analytics#294):
#   1. builds league_estimates.json verbatim from <team>_estimates.json across
#      ROTATION_ALL_TEAMS;
#   2. filters clear_of_zero == TRUE, ranks by abs(adjusted) descending with
#      deterministic tie-break (-adjusted, team, player_a_id, player_b_id),
#      caps rows at top_n = 8, and tracks total_clear;
#   3. records missing/unreadable teams in sorted missing_teams ([] when all 30
#      are present);
#   4. preserves length-0 and length-1 JSON arrays (missing_teams, rows) and
#      null p_adjusted on Style rows;
#   5. passes validate_rotation_files(..., fixture_guard = FALSE) and never
#      touches web/public/data/.
#
# Plain script (PASS/FAIL lines, non-zero exit on failure).
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

REPO_ROOT <- normalizePath(".", winslash = "/", mustWork = TRUE)
if (!file.exists(file.path(REPO_ROOT, "build_rotation_league_estimates.R"))) {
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

source(file.path(REPO_ROOT, "config.R"))
CURRENT_SEASON <- 2027L
source(file.path(REPO_ROOT, "build_rotation_league_estimates.R"))
source(file.path(REPO_ROOT, "rotation_file_checks.R"))
source(file.path(REPO_ROOT, "tests", "fixtures", "rotation_stage_fixture.R"))

real_publish_dir <- file.path(WEB_DATA_DIR, "rotations")
real_before <- if (dir.exists(real_publish_dir)) tools::md5sum(list.files(real_publish_dir, full.names = TRUE)) else NULL

STAMP <- "2026-12-01T12:00:00Z"
STAMP_TS <- as.POSIXct(STAMP, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

make_est_row <- function(pa, pb, stat, adjusted, clear = TRUE, min_m = 250,
                         se = 1.234, p_val = 0.0021, p_adj = NULL, strong = FALSE) {
  cat_ <- unname(get0(paste0("ROTATION_STAT_CATEGORY_", toupper(stat))))
  if (identical(cat_, "impact") && is.null(p_adj)) p_adj <- min(1, p_val * 2)
  if (!identical(cat_, "impact")) p_adj <- NULL
  lo <- if (clear) {
    if (adjusted >= 0) round(adjusted * 0.4, 4) else round(adjusted * 1.5, 4)
  } else {
    -abs(adjusted) - 1
  }
  hi <- if (clear) {
    if (adjusted >= 0) round(adjusted * 1.5, 4) else round(adjusted * 0.4, 4)
  } else {
    abs(adjusted) + 1
  }
  list(
    player_a_id   = pa,
    player_a_name = paste("Test Player", pa),
    player_b_id   = pb,
    player_b_name = paste("Test Player", pb),
    stat          = stat,
    stat_category = cat_,
    raw           = round(adjusted * 1.15, 4),
    adjusted      = adjusted,
    interval_low  = lo,
    interval_high = hi,
    se            = se,
    p_value       = p_val,
    p_adjusted    = p_adj,
    minutes       = min_m + 25.5,
    possessions   = (min_m + 25.5) * 2,
    clear_of_zero = clear,
    strong        = strong
  )
}

write_team_est <- function(dir, team, rows_by_opt) {
  obj <- list(
    team            = team,
    season          = "2026-27",
    generated_at    = STAMP,
    fdr_q           = ROTATION_FDR_Q,
    fdr_method      = ROTATION_FDR_METHOD,
    bootstrap_n     = ROTATION_BOOTSTRAP_N,
    minutes_options = as.list(ROTATION_ESTIMATE_MINUTES_OPTIONS),
    minutes_default = ROTATION_ESTIMATE_MINUTES_DEFAULT,
    options = lapply(seq_along(ROTATION_ESTIMATE_MINUTES_OPTIONS), function(i) {
      m <- ROTATION_ESTIMATE_MINUTES_OPTIONS[i]
      ests <- rows_by_opt[[as.character(m)]]
      if (is.null(ests)) ests <- list()
      imp <- sum(vapply(ests, function(r) identical(r$stat_category, "impact"), logical(1)))
      clr <- sum(vapply(ests, function(r) isTRUE(r$clear_of_zero), logical(1)))
      str <- sum(vapply(ests, function(r) isTRUE(r$strong), logical(1)))
      list(min_minutes = m, tests = imp, dropped = 0L, clear_of_zero = clr, strong = str, estimates = ests)
    })
  )
  write_rotation_fixture(obj, file.path(dir, sprintf("%s_estimates.json", tolower(team))))
}

# ------------------------------------------------------------------------------
cat("1. Filtering, abs(adjusted) ranking, tie-breaks, top_n cap and verbatim copy\n")
d1 <- tempfile("rle_1_")
dir.create(d1, recursive = TRUE)

# Create 10 clear_of_zero net_rating rows + 1 non-clear row + 1 style row at 100 min across teams.
write_team_est(d1, "BOS", list("100" = list(
  make_est_row("9000010", "9000011", "net_rating",  5.0,  clear = TRUE,  min_m = 100, strong = TRUE),
  make_est_row("9000012", "9000013", "net_rating", -7.5,  clear = TRUE,  min_m = 100, strong = TRUE),
  make_est_row("9000014", "9000015", "net_rating",  9.9,  clear = FALSE, min_m = 100, strong = FALSE), # excluded
  make_est_row("9000016", "9000017", "usage",       4.1234, clear = TRUE, min_m = 100, strong = FALSE) # style: p_adjusted NULL
)))
write_team_est(d1, "ATL", list("100" = list(
  make_est_row("9000020", "9000021", "net_rating",  5.0,  clear = TRUE,  min_m = 100, strong = TRUE),
  make_est_row("9000022", "9000023", "net_rating", -5.0,  clear = TRUE,  min_m = 100, strong = FALSE),
  make_est_row("9000024", "9000025", "net_rating",  6.1,  clear = TRUE,  min_m = 100, strong = TRUE),
  make_est_row("9000026", "9000027", "net_rating",  3.2,  clear = TRUE,  min_m = 100, strong = FALSE)
)))
write_team_est(d1, "NYK", list("100" = list(
  make_est_row("9000032", "9000033", "net_rating",  5.0,  clear = TRUE,  min_m = 100, strong = TRUE),
  make_est_row("9000030", "9000033", "net_rating",  5.0,  clear = TRUE,  min_m = 100, strong = TRUE),
  make_est_row("9000030", "9000031", "net_rating",  5.0,  clear = TRUE,  min_m = 100, strong = TRUE),
  make_est_row("9000034", "9000035", "net_rating",  2.0,  clear = TRUE,  min_m = 100, strong = FALSE)
)))
# Unreadable file for CHI -> treated as missing
writeLines("{not valid json", file.path(d1, "chi_estimates.json"))

res1 <- export_rotation_league_estimates(d1, out_dir = d1, season = 2027L, generated_at = STAMP_TS)
raw_txt1 <- paste(readLines(res1$path, warn = FALSE), collapse = "\n")
j1 <- jsonlite::fromJSON(res1$path, simplifyVector = FALSE)

ok("writes league_estimates.json with exact top-level keys",
   identical(names(j1), c("generated_at", "season", "top_n", "minutes_options", "minutes_default", "missing_teams", "options")))
ok("season, top_n, minutes_options, minutes_default match config",
   identical(j1$season, "2026-27") && j1$top_n == 8L &&
     identical(as.numeric(unlist(j1$minutes_options)), ROTATION_ESTIMATE_MINUTES_OPTIONS) &&
     j1$minutes_default == ROTATION_ESTIMATE_MINUTES_DEFAULT)
ok("missing_teams records the 27 absent/unreadable teams in sorted order (CHI included)",
   length(j1$missing_teams) == 27L &&
     identical(unlist(j1$missing_teams), sort(setdiff(ROTATION_ALL_TEAMS, c("ATL", "BOS", "NYK")))) &&
     "CHI" %in% unlist(j1$missing_teams))
ok("options[1].stats keys are in exact ROTATION_STATS contract order",
   identical(names(j1$options[[1]]$stats), ROTATION_STATS))

nb <- j1$options[[1]]$stats$net_rating
ok("total_clear counts all 10 qualifying pairings while rows are capped at 8 (non-clear excluded)",
   nb$total_clear == 10L && length(nb$rows) == 8L)

# Expected order of top 8 net_rating rows:
# 1: BOS -7.5 (|7.5|)
# 2: ATL 6.1 (|6.1|)
# 3: ATL 5.0 (|5.0|, +5.0, ATL)
# 4: BOS 5.0 (|5.0|, +5.0, BOS)
# 5: NYK 5.0 9000030-9000031 (|5.0|, +5.0, NYK, 9000030, 9000031)
# 6: NYK 5.0 9000030-9000033
# 7: NYK 5.0 9000032-9000033
# 8: ATL -5.0 (|5.0|, -5.0)
got_sig <- vapply(nb$rows, function(r) sprintf("%s:%.1f:%s:%s", r$team, r$adjusted, r$player_a_id, r$player_b_id), character(1))
want_sig <- c(
  "BOS:-7.5:9000012:9000013",
  "ATL:6.1:9000024:9000025",
  "ATL:5.0:9000020:9000021",
  "BOS:5.0:9000010:9000011",
  "NYK:5.0:9000030:9000031",
  "NYK:5.0:9000030:9000033",
  "NYK:5.0:9000032:9000033",
  "ATL:-5.0:9000022:9000023"
)
ok("abs(adjusted) ranking and deterministic tie-breaks (-adjusted, team, player_a_id, player_b_id)",
   identical(got_sig, want_sig))

# Verbatim copy check (including Style row with p_adjusted = null and length-1 rows array)
ub <- j1$options[[1]]$stats$usage
ok("Style bucket has total_clear = 1, 1 row, and p_adjusted = null preserved as a key",
   ub$total_clear == 1L && length(ub$rows) == 1L &&
     "p_adjusted" %in% names(ub$rows[[1]]) && is.null(ub$rows[[1]]$p_adjusted) &&
     identical(ub$rows[[1]]$adjusted, 4.1234) && identical(ub$rows[[1]]$team, "BOS"))
ok("length-1 rows array serializes as a JSON array (not unboxed)",
   grepl('"usage"\\s*:\\s*\\{\\s*"total_clear"\\s*:\\s*1,\\s*"rows"\\s*:\\s*\\[', raw_txt1))
ok("empty stat bucket has total_clear = 0 and empty rows array []",
   j1$options[[1]]$stats$ast_rate$total_clear == 0L && identical(j1$options[[1]]$stats$ast_rate$rows, list()))
d1_check <- tempfile("rle_1_chk_"); dir.create(d1_check)
invisible(file.copy(res1$path, file.path(d1_check, "league_estimates.json")))
ok("output passes validate_rotation_files(..., fixture_guard = FALSE)",
   identical(validate_rotation_files(d1_check, fixture_guard = FALSE), character(0)))

# ------------------------------------------------------------------------------
cat("2. All 30 teams present -> missing_teams == [], and 29 teams -> length-1 array\n")
d30 <- tempfile("rle_30_")
dir.create(d30, recursive = TRUE)
for (tm in ROTATION_ALL_TEAMS) {
  write_rotation_fixture(rotation_fixture_obj(REPO_ROOT, "estimates", tm, generated_at = STAMP),
                         file.path(d30, sprintf("%s_estimates.json", tolower(tm))))
}
res30 <- export_rotation_league_estimates(d30, out_dir = d30, season = 2027L, generated_at = STAMP_TS)
raw30 <- paste(readLines(res30$path, warn = FALSE), collapse = "\n")
j30 <- jsonlite::fromJSON(res30$path, simplifyVector = FALSE)
ok("all 30 teams present produces missing_teams = []",
   identical(j30$missing_teams, list()) && grepl('"missing_teams"\\s*:\\s*\\[\\]', raw30))
ok("30-team fixture output passes validate_rotation_files(..., fixture_guard = FALSE)",
   identical(validate_rotation_files(d30, fixture_guard = FALSE), character(0)))

# Remove exactly 1 team (WAS) -> length-1 missing_teams must remain a JSON array ["WAS"]
unlink(file.path(d30, "was_estimates.json"))
res29 <- export_rotation_league_estimates(d30, out_dir = d30, season = 2027L, generated_at = STAMP_TS)
raw29 <- paste(readLines(res29$path, warn = FALSE), collapse = "\n")
j29 <- jsonlite::fromJSON(res29$path, simplifyVector = FALSE)
ok("1 missing team serializes missing_teams as a length-1 JSON array [\"WAS\"]",
   identical(j29$missing_teams, list("WAS")) && grepl('"missing_teams"\\s*:\\s*\\[\\s*"WAS"\\s*\\]', raw29))
ok("29-team output passes validate_rotation_files(..., fixture_guard = FALSE)",
   identical(validate_rotation_files(d30, fixture_guard = FALSE), character(0)))

# ------------------------------------------------------------------------------
cat("3. Real web/public/data/rotations is untouched\n")
real_after <- if (dir.exists(real_publish_dir)) tools::md5sum(list.files(real_publish_dir, full.names = TRUE)) else NULL
ok("web/public/data/rotations is unchanged", identical(real_before, real_after))

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
quit(status = if (failures == 0L) 0L else 1L)
