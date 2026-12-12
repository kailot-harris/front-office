# ==============================================================================
# tests/test_fo_contract_checks_vendor.R  (front-office#357)
#
# tools/fo-contract-checks/ holds byte-for-byte copies of the aggregator's
# forecast-ledger and Win Probability Added checks, pinned by manifest.json
# (front-office commit + sha256 per file). This test fails if any copy differs
# from its recorded hash, so a local edit cannot quietly change what the
# publish gate and CI check. It also proves the comparison catches a tampered
# copy (on a temp copy of the folder, never the real one).
#
# Fix a failure by re-pinning, never by editing the copies:
#   node tools/fo-contract-checks/sync.mjs <front-office commit sha>
#
# Usage: Rscript tests/test_fo_contract_checks_vendor.R   (base R + jsonlite)
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))

failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else file.path(getwd(), "tests")
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})
VENDOR <- file.path(REPO_ROOT, "tools", "fo-contract-checks")

EXPECTED_FILES <- c(
  "scripts/forecast_ledger_check.mjs",
  "scripts/wpa_check.mjs",
  "schemas/forecast_ledger.schema.json",
  "schemas/forecast_ledger_corrections.schema.json",
  "schemas/player_wpa.schema.json",
  "schemas/wpa_game.schema.json",
  "scripts/standard_scores_check.mjs",
  "schemas/standard_scores.schema.json"
)

hash_problems <- function(dir) {
  m <- fromJSON(file.path(dir, "manifest.json"), simplifyVector = FALSE)
  out <- character(0)
  for (rel in names(m$files)) {
    p <- file.path(dir, rel)
    if (!file.exists(p)) { out <- c(out, sprintf("%s missing", rel)); next }
    have <- unname(as.character(tools::sha256sum(p)))
    if (!identical(have, m$files[[rel]])) out <- c(out, sprintf("%s: %s != manifest %s", rel, have, m$files[[rel]]))
  }
  out
}

m <- fromJSON(file.path(VENDOR, "manifest.json"), simplifyVector = FALSE)
ok("manifest names kailot-harris/front-office", identical(m$repository, "kailot-harris/front-office"))
ok("manifest pins a full 40-character commit", is.character(m$commit) && grepl("^[0-9a-f]{40}$", m$commit))
ok("manifest lists exactly the eight vendored files", setequal(names(m$files), EXPECTED_FILES))
ok("every manifest hash is a sha256", all(grepl("^[0-9a-f]{64}$", unlist(m$files))))

probs <- hash_problems(VENDOR)
if (length(probs)) cat(paste0("    ", probs, "\n"), sep = "")
ok("every vendored file matches its manifest sha256", length(probs) == 0L)

# Tamper check on a temp copy: one appended byte must be caught.
tmp <- tempfile("fo_vendor_")
dir.create(tmp)
invisible(file.copy(file.path(VENDOR, c("scripts", "schemas", "manifest.json")), tmp, recursive = TRUE))
ok("an untouched temp copy passes", length(hash_problems(tmp)) == 0L)
cat(" ", file = file.path(tmp, "scripts", "wpa_check.mjs"), append = TRUE)
tampered <- hash_problems(tmp)
ok("a tampered copy fails, naming the file", length(tampered) == 1L && grepl("^scripts/wpa_check.mjs", tampered))
invisible(file.remove(file.path(tmp, "schemas", "player_wpa.schema.json")))
ok("a missing copy fails", any(grepl("^schemas/player_wpa.schema.json missing", hash_problems(tmp))))
unlink(tmp, recursive = TRUE)

cat(sprintf("\n%s\n", if (failures == 0L) "ALL PASSED" else sprintf("%d FAILED", failures)))
quit(status = if (failures == 0L) 0L else 1L)
