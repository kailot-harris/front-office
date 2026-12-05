# ==============================================================================
# tools/live_wp_model/setup.R  (NFL_analytics#281)
#
# Resolves the project root (NFL_PROJECT_DIR, else this file's --file= location, else a working
# directory holding config.R), sets it as the working directory, and sources config.R plus the
# existing model code and this folder's modules. Defines functions only.
# ==============================================================================

lw_project_root <- function() {
  env <- Sys.getenv("NFL_PROJECT_DIR", "")
  if (nzchar(env) && file.exists(file.path(env, "config.R"))) return(normalizePath(env, winslash = "/"))
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (length(f)) {
    d <- dirname(normalizePath(f[1], winslash = "/", mustWork = FALSE))
    for (k in 0:3) {
      if (file.exists(file.path(d, "config.R"))) return(d)
      d <- dirname(d)
    }
  }
  d <- getwd()
  for (k in 0:3) {
    if (file.exists(file.path(d, "config.R"))) return(normalizePath(d, winslash = "/"))
    d <- dirname(d)
  }
  stop("cannot find the project root (config.R)")
}

lw_setup <- function(load_model_code = TRUE) {
  setwd(lw_project_root())
  suppressPackageStartupMessages({
    library(dplyr)
    library(jsonlite)
  })
  source("config.R")
  if (load_model_code) {
    source("tools/backtest_common.R")
    source("tools/ridge_massey_model.R")
    source("tools/elo_model.R")
    source("tools/forecast_engine.R")
    source("tools/qb_injury_features.R")
  }
  for (f in c("features.R", "margins.R", "plays.R", "models.R", "gate.R", "export.R")) {
    p <- file.path("tools", "live_wp_model", f)
    if (file.exists(p)) source(p)
  }
  if (load_model_code) lw_load_power_rating_fn()
  invisible(getwd())
}
