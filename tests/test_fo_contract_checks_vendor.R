# ==============================================================================
# tests/test_fo_contract_checks_vendor.R
#
# tools/fo-contract-checks/ holds byte-for-byte copies of front-office's
# forecast-ledger and WPA checks and their schemas (front-office#357), made by
# tools/fo-contract-checks/sync.mjs, which also writes manifest.json (the
# pinned front-office commit and each file's sha256). This fails when any copy
# differs from its recorded hash: never edit a copy, re-pin instead with
#   node tools/fo-contract-checks/sync.mjs <40-char front-office commit>
#
# Usage: Rscript tests/test_fo_contract_checks_vendor.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})

DIR <- file.path(REPO_ROOT, "tools", "fo-contract-checks")
EXPECTED <- c("scripts/forecast_ledger_check.mjs", "scripts/wpa_check.mjs",
              "schemas/forecast_ledger.schema.json", "schemas/forecast_ledger_corrections.schema.json",
              "schemas/player_wpa.schema.json", "schemas/wpa_game.schema.json")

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

m <- jsonlite::fromJSON(file.path(DIR, "manifest.json"), simplifyVector = FALSE)
check(identical(m$source_repo, "kailot-harris/front-office"), "manifest names the source repo")
check(grepl("^[0-9a-f]{40}$", m$source_commit), sprintf("manifest pins a full commit (%s)", m$source_commit))
check(setequal(names(m$files), EXPECTED), "manifest lists exactly the six files")
for (f in names(m$files)) {
  p <- file.path(DIR, f)
  got <- if (file.exists(p)) unname(as.character(tools::sha256sum(p))) else "<missing>"
  check(identical(got, m$files[[f]]$sha256), sprintf("%s matches its sha256", f))
}

cat(sprintf("\n%d passed, %d failed\n", n_pass, n_fail))
if (n_fail > 0L) quit(status = 1L)
