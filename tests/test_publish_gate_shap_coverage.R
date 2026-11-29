# ==============================================================================
# tests/test_publish_gate_shap_coverage.R
#
# NBA_analytics#279: publish_web.R Assertion I (.assert_shap_coverage) must
# flag prior-history games (awayPrior >= 1 && homePrior >= 1) whose
# xgboost_shap is null or whose attribution file is missing, cap the reported
# game IDs at 20 with "+N more", stay non-fatal (fatal = FALSE), and pass on a
# clean slate that includes zero-prior-history games with xgboost_shap = null.
#
# Uses temporary JSON fixtures only (no cache or network).
#
# Usage: Rscript tests/test_publish_gate_shap_coverage.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})

old_wd <- getwd()
on.exit(setwd(old_wd), add = TRUE)
setwd(REPO_ROOT)
source(file.path(REPO_ROOT, "tools", "publish_web.R"))

n_pass <- 0L
n_fail <- 0L
check <- function(cond, label) {
  if (isTRUE(cond)) {
    n_pass <<- n_pass + 1L
    cat("  PASS:", label, "\n")
  } else {
    n_fail <<- n_fail + 1L
    cat("  FAIL:", label, "\n")
  }
}

make_fixture_dir <- function() {
  d <- tempfile("pw_shap_cov_")
  dir.create(file.path(d, "games"), recursive = TRUE)
  dir.create(file.path(d, "explainability"), recursive = TRUE)
  d
}

write_json_file <- function(path, obj) {
  writeLines(jsonlite::toJSON(obj, auto_unbox = TRUE, null = "null"), path)
}

dummy_shap <- list(
  away_prior_games_n = 1L,
  home_prior_games_n = 1L,
  factors = list()
)

make_game_row <- function(game_id, game_date, away_team, home_team,
                          is_completed = FALSE, has_game_detail = FALSE,
                          has_explainability = TRUE) {
  list(
    game_id = game_id,
    game_date = game_date,
    away_team = away_team,
    home_team = home_team,
    is_completed = is_completed,
    has_game_detail = has_game_detail,
    has_explainability = has_explainability
  )
}

# Helper: two completed opening games on 2026-10-20 so BOS, NYK, MIA, PHI each
# have >= 1 completed game strictly before any date >= 2026-10-22.
seed_completed_openers <- function(dir) {
  openers <- list(
    make_game_row("1001", "2026-10-20", "BOS", "NYK", is_completed = TRUE,
                  has_game_detail = TRUE, has_explainability = FALSE),
    make_game_row("1002", "2026-10-20", "MIA", "PHI", is_completed = TRUE,
                  has_game_detail = TRUE, has_explainability = FALSE)
  )
  for (g in openers) {
    write_json_file(
      file.path(dir, "games", paste0(g$game_id, ".json")),
      list(data = list(explainability = list(xgboost_shap = NULL)))
    )
  }
  openers
}

# ------------------------------------------------------------------------------
cat("\n[1] Gap with xgboost_shap = null on a prior-history game\n")
d1 <- make_fixture_dir()
on.exit(unlink(d1, recursive = TRUE, force = TRUE), add = TRUE)
rows1 <- c(
  seed_completed_openers(d1),
  list(make_game_row("2001", "2026-10-22", "BOS", "MIA", is_completed = FALSE,
                     has_game_detail = FALSE, has_explainability = TRUE))
)
write_json_file(file.path(d1, "explainability", "2001.json"),
                list(data = list(xgboost_shap = NULL)))
write_json_file(file.path(d1, "matchups_slates.json"), list(matchups = rows1))

res1 <- .assert_shap_coverage(d1)
check(identical(res1$id, "I"), "result id is I")
check(identical(res1$pass, FALSE), "flags prior-history game with xgboost_shap = null")
check(identical(res1$fatal, FALSE), "Assertion I is non-fatal (fatal = FALSE)")
check(identical(res1$flagged_ids, "2001"), "flagged_ids contains 2001")
check(grepl("1 of 1", res1$summary, fixed = TRUE),
      sprintf("summary includes count (1 of 1): %s", res1$summary))
check(any(grepl("2001", res1$detail, fixed = TRUE)), "detail names game_id 2001")

# ------------------------------------------------------------------------------
cat("\n[2] Gap where attribution source file is missing on disk\n")
d2 <- make_fixture_dir()
on.exit(unlink(d2, recursive = TRUE, force = TRUE), add = TRUE)
rows2 <- c(
  seed_completed_openers(d2),
  list(
    make_game_row("2002", "2026-10-22", "NYK", "PHI", is_completed = FALSE,
                  has_game_detail = FALSE, has_explainability = TRUE),
    make_game_row("2003", "2026-10-23", "BOS", "PHI", is_completed = TRUE,
                  has_game_detail = TRUE, has_explainability = FALSE)
  )
)
# Intentionally do NOT write explainability/2002.json or games/2003.json
write_json_file(file.path(d2, "matchups_slates.json"), list(matchups = rows2))

res2 <- .assert_shap_coverage(d2)
check(identical(res2$pass, FALSE), "flags missing attribution files")
check(identical(res2$fatal, FALSE), "missing-file gap remains non-fatal")
check(identical(res2$flagged_ids, c("2002", "2003")), "flags both 2002 and 2003")
check(grepl("2 of 2", res2$summary, fixed = TRUE),
      sprintf("summary reports 2 of 2: %s", res2$summary))

# ------------------------------------------------------------------------------
cat("\n[3] More than 20 flagged games caps detail list at 20 with +N more\n")
d3 <- make_fixture_dir()
on.exit(unlink(d3, recursive = TRUE, force = TRUE), add = TRUE)
rows3 <- seed_completed_openers(d3)
for (i in seq_len(23L)) {
  gid <- sprintf("30%02d", i)
  rows3[[length(rows3) + 1L]] <- make_game_row(
    gid, "2026-10-25", "BOS", "MIA",
    is_completed = FALSE, has_game_detail = FALSE, has_explainability = TRUE
  )
  write_json_file(file.path(d3, "explainability", paste0(gid, ".json")),
                  list(data = list(xgboost_shap = NULL)))
}
write_json_file(file.path(d3, "matchups_slates.json"), list(matchups = rows3))

res3 <- .assert_shap_coverage(d3)
check(identical(res3$pass, FALSE), "flags >20 gap")
check(identical(length(res3$flagged_ids), 23L), "tracks all 23 flagged ids")
check(grepl("23 of 23", res3$summary, fixed = TRUE),
      sprintf("summary reports 23 of 23: %s", res3$summary))
check(identical(length(res3$detail), 21L),
      sprintf("detail has 20 game lines + 1 overflow line (got %d)", length(res3$detail)))
check(identical(trimws(res3$detail[[21L]]), "+3 more"),
      sprintf("last detail line is '+3 more' (got '%s')", trimws(res3$detail[[21L]])))

# ------------------------------------------------------------------------------
cat("\n[4] Clean slate including a zero-prior-history game with xgboost_shap = null\n")
d4 <- make_fixture_dir()
on.exit(unlink(d4, recursive = TRUE, force = TRUE), add = TRUE)
rows4 <- c(
  seed_completed_openers(d4),
  list(
    # Zero-prior-history game (LAL has 0 prior completed games) -> null is allowed
    make_game_row("4001", "2026-10-22", "LAL", "BOS", is_completed = FALSE,
                  has_game_detail = FALSE, has_explainability = TRUE),
    # Prior-history game (BOS and MIA both completed on 2026-10-20) -> non-null SHAP
    make_game_row("4002", "2026-10-22", "BOS", "MIA", is_completed = FALSE,
                  has_game_detail = FALSE, has_explainability = TRUE)
  )
)
write_json_file(file.path(d4, "explainability", "4001.json"),
                list(data = list(xgboost_shap = NULL)))
write_json_file(file.path(d4, "explainability", "4002.json"),
                list(data = list(xgboost_shap = dummy_shap)))
write_json_file(file.path(d4, "matchups_slates.json"), list(matchups = rows4))

res4 <- .assert_shap_coverage(d4)
check(identical(res4$pass, TRUE), "clean slate passes Assertion I")
check(identical(res4$fatal, FALSE), "clean result keeps fatal = FALSE")
check(identical(length(res4$flagged_ids), 0L), "0 games flagged")
check(grepl("0 of 1", res4$summary, fixed = TRUE),
      sprintf("summary counts 1 prior-history game (excluding 0-prior): %s", res4$summary))

cat(sprintf("\nSummary: %d passed, %d failed\n", n_pass, n_fail))
if (n_fail > 0L) quit(status = 1L)
