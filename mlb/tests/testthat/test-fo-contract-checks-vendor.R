# ------------------------------------------------------------------------------
# Vendored aggregator checks (front-office#357).
#
# tools/fo-contract-checks/ holds byte-for-byte copies of the aggregator's
# forecast-ledger check (deploy gate 5) and Win Probability Added check (gate
# 6), pinned by manifest.json (front-office commit + sha256 per file). This test
# fails if any copy differs from its recorded hash, so a local edit cannot
# quietly change what the publish gate and CI check. It also proves the
# comparison catches a tampered or missing copy, on a temp copy of the folder,
# never the real one.
#
# Fix a failure by re-pinning, never by editing the copies:
#   node tools/fo-contract-checks/sync.mjs <40-character front-office commit sha>
# ------------------------------------------------------------------------------
if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate the project root (no config.R).", call. = FALSE)
}
suppressPackageStartupMessages(library(testthat))

fo_vendor_dir <- file.path("tools", "fo-contract-checks")

fo_vendor_files <- c(
  "scripts/forecast_ledger_check.mjs",
  "scripts/wpa_check.mjs",
  "schemas/forecast_ledger.schema.json",
  "schemas/forecast_ledger_corrections.schema.json",
  "schemas/player_wpa.schema.json",
  "schemas/wpa_game.schema.json"
)

# One line per file that is missing or whose sha256 differs from manifest.json.
fo_hash_problems <- function(dir) {
  m <- jsonlite::fromJSON(file.path(dir, "manifest.json"), simplifyVector = FALSE)
  out <- character(0)
  for (rel in names(m$files)) {
    p <- file.path(dir, rel)
    if (!file.exists(p)) { out <- c(out, sprintf("%s missing", rel)); next }
    have <- unname(as.character(tools::sha256sum(p)))
    if (!identical(have, m$files[[rel]])) {
      out <- c(out, sprintf("%s: %s != manifest %s", rel, have, m$files[[rel]]))
    }
  }
  out
}

test_that("the manifest pins six files at a full front-office commit", {
  m <- jsonlite::fromJSON(file.path(fo_vendor_dir, "manifest.json"), simplifyVector = FALSE)
  expect_identical(m$repository, "kailot-harris/front-office")
  expect_match(m$commit, "^[0-9a-f]{40}$")
  expect_setequal(names(m$files), fo_vendor_files)
  expect_true(all(grepl("^[0-9a-f]{64}$", unlist(m$files))))
})

test_that("every vendored file matches its manifest sha256", {
  expect_identical(fo_hash_problems(fo_vendor_dir), character(0))
})

test_that("a tampered or missing copy is caught", {
  tmp <- tempfile("fo_vendor_")
  dir.create(tmp)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  file.copy(file.path(fo_vendor_dir, c("scripts", "schemas", "manifest.json")), tmp, recursive = TRUE)
  expect_identical(fo_hash_problems(tmp), character(0))

  cat(" ", file = file.path(tmp, "scripts", "wpa_check.mjs"), append = TRUE)
  tampered <- fo_hash_problems(tmp)
  expect_length(tampered, 1L)
  expect_match(tampered, "^scripts/wpa_check.mjs")

  file.remove(file.path(tmp, "schemas", "player_wpa.schema.json"))
  expect_true(any(grepl("^schemas/player_wpa.schema.json missing", fo_hash_problems(tmp))))
})
