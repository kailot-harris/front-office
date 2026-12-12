# ==============================================================================
# tests/test_publish_gate_components.R
#
# front-office#243: publish_web.R Assertion G must run both `contracts` and
# `components` (`--only=contracts,components`) and block the publish when the
# `components` stage fails, even if `contracts` passes.
#
# Uses a temporary web/ directory with a stubbed scripts/run-test-suite.mjs so
# no build or full vitest run is needed inside the R test suite, plus a real
# CLI check that run-test-suite.mjs rejects unknown stages in --only lists.
#
# Usage: Rscript tests/test_publish_gate_components.R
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

node <- Sys.which("node")
check(nzchar(node), "node is available on PATH")

orig_web_dir <- .PW_WEB_DIR
tmp_web <- tempfile("pw_gate_web_")
dir.create(file.path(tmp_web, "scripts"), recursive = TRUE)
dir.create(file.path(tmp_web, "node_modules"), recursive = TRUE)
# G's dependency guard (front-office#252) compares the lockfile with npm's
# hidden lockfile; an empty but matching pair keeps the stub web/ in step.
writeLines('{"lockfileVersion": 3, "packages": {}}', file.path(tmp_web, "package-lock.json"))
writeLines('{"lockfileVersion": 3, "packages": {}}', file.path(tmp_web, "node_modules", ".package-lock.json"))
on.exit({
  .PW_WEB_DIR <- orig_web_dir
  unlink(tmp_web, recursive = TRUE, force = TRUE)
}, add = TRUE)

write_stub_runner <- function(components_fail = TRUE) {
  stub_lines <- c(
    "const args = process.argv.slice(2);",
    "const onlyArg = args.find((a) => a.startsWith('--only=')) ?? '';",
    "console.log(`ONLY_ARG=${onlyArg}`);",
    "if (onlyArg !== '--only=contracts,components') {",
    "  console.error(`Expected --only=contracts,components, got ${onlyArg}`);",
    "  process.exit(3);",
    "}",
    "console.log('TEST SUITE SUMMARY');",
    "console.log('  contracts: 120 passed, 0 failed');",
    if (components_fail) {
      c(
        "console.log('  components: 21 passed, 1 failed');",
        "console.log('  121 passed, 1 failed');",
        "process.exit(1);"
      )
    } else {
      c(
        "console.log('  components: 22 passed, 0 failed');",
        "console.log('  142 passed, 0 failed');",
        "process.exit(0);"
      )
    }
  )
  writeLines(stub_lines, file.path(tmp_web, "scripts", "run-test-suite.mjs"))
}

.PW_WEB_DIR <- tmp_web

cat("\n[1] Assertion G fails (fatal) when components fails even if contracts passes\n")
write_stub_runner(components_fail = TRUE)
res_fail <- .assert_web_contracts(skip = FALSE)
check(identical(res_fail$id, "G"), "result id is G")
check(identical(res_fail$pass, FALSE), "Assertion G fails when components fails")
check(identical(res_fail$fatal, TRUE), "Assertion G failure is fatal (blocks publish)")
check(grepl("FAILS", res_fail$summary, fixed = TRUE),
      sprintf("summary reports failure: %s", res_fail$summary))
check(any(grepl("components: 21 passed, 1 failed", res_fail$detail, fixed = TRUE)),
      "detail preserves component failure summary")

cat("\n[2] Assertion G passes when both contracts and components pass\n")
write_stub_runner(components_fail = FALSE)
res_pass <- .assert_web_contracts(skip = FALSE)
check(identical(res_pass$pass, TRUE), "Assertion G passes when both stages pass")
check(identical(res_pass$fatal, TRUE), "Assertion G remains fatal-class check")
check(grepl("142 passed, 0 failed", res_pass$summary, fixed = TRUE),
      sprintf("summary includes combined pass counts: %s", res_pass$summary))

cat("\n[3] run-test-suite.mjs rejects unknown stages in comma-separated --only\n")
real_runner <- file.path(REPO_ROOT, "web", "scripts", "run-test-suite.mjs")
bad_out <- suppressWarnings(system2(
  node,
  c(shQuote(real_runner), "--only=contracts,nonexistent_stage"),
  stdout = TRUE, stderr = TRUE
))
bad_status <- attr(bad_out, "status")
check(identical(as.integer(bad_status), 2L),
      sprintf("unknown stage in --only list exits 2 (got %s)", paste(bad_status, collapse = "")))
check(any(grepl("No stage matched", bad_out, fixed = TRUE)),
      "error output explains no stage matched")

cat(sprintf("\nSummary: %d passed, %d failed\n", n_pass, n_fail))
if (n_fail > 0L) quit(status = 1L)
