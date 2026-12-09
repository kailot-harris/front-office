# ==============================================================================
# tools/add_diagnostics_skill_score.R
#
# One-off: add `brierSkillScore` to the FROZEN 2026 projections_diagnostics.json
# without changing any other figure in it.
#
# Why a tool and not a re-export: the frozen file was written by an older
# exporter (it has no classification/liveForecast blocks), so re-running
# export_web_json.R would change far more than the one new field. This tool
#   1. rebuilds the diagnostics from the calibration set with the CURRENT
#      diagnostics_builder.R (build_wnba_diagnostics),
#   2. refuses unless every field already in the frozen file is identical to the
#      rebuild (so the new score provably comes from the same data),
#   3. inserts brierSkillScore right after brierScore, restamps generated_at,
#      and writes the file in the same jsonlite format.
# The caller then re-freezes it with
#   Rscript tools/freeze_season.R --season 2026 --replace projections_diagnostics.json --reason "..."
#
# Input: the calibration set at <input root>/cache/model_calibration_input.rds.
# The input root defaults to the project root; set WNBA_LEDGER_INPUT_ROOT to read
# another checkout's caches (read-only). Exit status 1 on any mismatch.
# ==============================================================================

local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (length(f)) setwd(normalizePath(file.path(dirname(f[1]), ".."), mustWork = FALSE))
})

suppressPackageStartupMessages(library(jsonlite))
source("logging_utils.R")
source("config.R")
source("diagnostics_builder.R")

add_diagnostics_skill_score <- function(path = WEB_JSON_PROJECTIONS_DIAGNOSTICS,
                                        calib_path = file.path(Sys.getenv("WNBA_LEDGER_INPUT_ROOT", PROJECT_DIR),
                                                               "cache", "model_calibration_input.rds"),
                                        now = Sys.time()) {
  if (!file.exists(path)) stop("diagnostics file not found: ", path)
  if (!file.exists(calib_path)) stop("calibration set not found: ", calib_path)
  old <- fromJSON(path, simplifyVector = FALSE)
  rebuilt <- build_wnba_diagnostics(readRDS(calib_path))
  # Round-trip the rebuild through the same JSON encoding so the comparison is
  # on what would be published, not on R's in-memory doubles.
  rebuilt <- fromJSON(toJSON(rebuilt, auto_unbox = TRUE, na = "null"), simplifyVector = FALSE)
  keys <- setdiff(names(old), c("generated_at", "brierSkillScore"))
  diff <- keys[!vapply(keys, function(k) identical(old[[k]], rebuilt[[k]]), logical(1))]
  if (length(diff)) stop("rebuild differs from the frozen file in: ", paste(diff, collapse = ", "),
                         " - refusing to add a score from different data")
  if (is.null(rebuilt$brierSkillScore)) stop("rebuild has no brierSkillScore")

  out <- list()
  for (k in names(old)) {
    if (identical(k, "brierSkillScore")) next
    out[[k]] <- if (identical(k, "generated_at")) format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC") else old[[k]]
    if (identical(k, "brierScore")) out$brierSkillScore <- rebuilt$brierSkillScore
  }
  write_json(out, path, pretty = TRUE, auto_unbox = TRUE, na = "null")
  message(sprintf("projections_diagnostics.json: brierSkillScore = %s (brierScore %s, %s games)",
                  format(out$brierSkillScore), format(out$brierScore), out$totalResolvedGames))
  invisible(out)
}

if (!interactive() && sys.nframe() == 0) {
  res <- tryCatch(add_diagnostics_skill_score(), error = function(e) {
    message("[ERROR] ", conditionMessage(e)); NULL
  })
  quit(status = if (is.null(res)) 1L else 0L)
}
