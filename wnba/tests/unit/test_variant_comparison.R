# ==============================================================================
# test_variant_comparison.R - Base-R unit tests for variant_comparison.R
# (runs cleanly via Rscript without testthat, matching WNBA CI's run-tests.R)
# ==============================================================================

.repo_root <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  cur <- if (length(f) == 1L && nzchar(f)) dirname(normalizePath(f, winslash = "/", mustWork = FALSE)) else getwd()
  while (!file.exists(file.path(cur, "variant_comparison.R")) && dirname(cur) != cur) {
    cur <- dirname(cur)
  }
  if (!file.exists(file.path(cur, "variant_comparison.R"))) {
    stop("Cannot locate project root", call. = FALSE)
  }
  cur
})

source(file.path(.repo_root, "classification_metrics.R"))
source(file.path(.repo_root, "variant_comparison.R"))

near_eq <- function(a, b, tol = 1e-6) !is.na(a) && !is.na(b) && abs(a - b) <= tol

n_checks <- 0L
n_fail <- 0L
ok <- function(desc, expr) {
  n_checks <<- n_checks + 1L
  if (isTRUE(expr)) {
    cat(sprintf("[PASS] %s\n", desc))
  } else {
    n_fail <<- n_fail + 1L
    cat(sprintf("[FAIL] %s\n", desc))
  }
}

assert_error <- function(expr, pattern) {
  res <- tryCatch(
    {
      force(expr)
      list(errored = FALSE, msg = "")
    },
    error = function(e) list(errored = TRUE, msg = conditionMessage(e))
  )
  res$errored && grepl(pattern, res$msg, fixed = FALSE)
}

fx <- jsonlite::fromJSON(file.path(.repo_root, "tests", "fixtures", "variant_comparison_fixture.json"))
prod_meta <- list(id = "prod", name = "Production", family = NULL)
pop_meta <- list(id = "pop", label = "Fixture", note = NA_character_)
variant_of <- function(rows, provenance = "component_signal") {
  list(id = "v1", name = "Variant one", family = NULL, provenance = provenance,
       game_id = rows$game_id, p_home = rows$p_home)
}
run_fx <- function(v_rows = fx$variant, provenance = "component_signal") {
  compute_variant_comparison(list(variant_of(v_rows, provenance)), fx$production, pop_meta, prod_meta)
}

w46 <- wilson_interval(4, 6)
w36 <- wilson_interval(3, 6)
w55 <- wilson_interval(5, 5)
ok("wilson_interval(4, 6) matches hand calculation",
   near_eq(w46$low, 0.3) && near_eq(w46$high, 0.9032))
ok("wilson_interval(3, 6) matches hand calculation",
   near_eq(w36$low, 0.1876) && near_eq(w36$high, 0.8124))
ok("wilson_interval(5, 5) matches hand calculation",
   near_eq(w55$low, 0.5655) && near_eq(w55$high, 1))
ok("wilson_interval(0, 0) returns NA", identical(wilson_interval(0, 0), NA))
ok("wilson_interval(7, 6) stops loudly",
   assert_error(wilson_interval(7, 6), "correct must be between 0 and n"))

pop <- run_fx()
p <- pop$variants[[1]]
ok("population covers 6 games and 2 variants", identical(pop$games, 6L) && length(pop$variants) == 2L)
ok("production row comes first and matches hand count",
   identical(p$provenance, "production") &&
     identical(p$classification$matrix$tp, 3L) &&
     identical(p$classification$matrix$fp, 1L) &&
     identical(p$classification$matrix$fn, 1L) &&
     identical(p$classification$matrix$tn, 1L) &&
     near_eq(p$classification$metrics$accuracy, 0.6667) &&
     identical(p$accuracyInterval, wilson_interval(4, 6)))

v <- pop$variants[[2]]
ok("variant is aligned by game_id and 0.5 grades as home forecast",
   identical(v$id, "v1") &&
     identical(v$provenance, "component_signal") &&
     is.na(v$family) &&
     identical(v$classification$matrix$tp, 2L) &&
     identical(v$classification$matrix$fp, 1L) &&
     identical(v$classification$matrix$fn, 2L) &&
     identical(v$classification$matrix$tn, 1L) &&
     near_eq(v$classification$metrics$accuracy, 0.5) &&
     identical(v$accuracyInterval, wilson_interval(3, 6)) &&
     identical(v$classification$games, 6L))

shifted <- fx$variant
shifted$game_id[1] <- "g7"
dup <- fx$variant
dup$game_id[1] <- "g5"
ok("shifted game_id stops the build",
   assert_error(run_fx(shifted), "not graded on the production games"))
ok("missing game_id row stops the build",
   assert_error(run_fx(fx$variant[1:5, ]), "not graded on the production games"))
ok("duplicate game_id stops the build",
   assert_error(run_fx(dup), "not graded on the production games"))
ok("unknown provenance stops the build",
   assert_error(run_fx(provenance = "made_up"), "unknown provenance"))

cat(sprintf("\n%d checks, %d failure(s).\n", n_checks, n_fail))
if (n_fail > 0L) quit(status = 1L)
