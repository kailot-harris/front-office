# tools/shadow_timing_log.R - the shadow file for weekly against daily forecasts (#699)
#
# From 2027-01-01 the published forecast is the daily one, and the weekly
# forecast keeps being made but is not published. This file holds the format
# and the writer for those unpublished forecasts. The daily run's last step,
# tools/weekly_shadow_forecast.R, calls it.
#
# File: <dir>/forecast_timing_shadow.csv, one row per game and timing. `dir` is
# a folder outside every git checkout, as for the game-day shadow test
# (tools/shadow_forecast_lib.R). README.md says which file is which.
#
# Rules, all enforced by append_shadow_timing():
#   - The first forecast for a game and timing is kept and never rewritten.
#   - No row is made, or saved, at or after the game's tip-off.
#   - A row is saved whole (blend, four components, times, model run) or refused.
#   - An existing file that cannot be read or breaks a rule stops the writer and
#     is left as it is. Restore it from the daily backup; never start it over.
#
# No published file may read this one. tests/test_shadow_timing_log.R lists the
# only files allowed to name it.

SHADOW_TIMING_FILE    <- "forecast_timing_shadow.csv"
SHADOW_TIMINGS        <- c("weekly", "daily")
SHADOW_TIMING_MODELS  <- c("bottom_up", "rapm", "shot_fatigue", "embeddings")
SHADOW_TIMING_COLS <- c("game_id", "game_date", "game_start", "home_team", "away_team",
                        "timing", "role", "source", "forecast_generated_at", "model_run_at", "model_version",
                        "home_win_prob", paste0("prob_", SHADOW_TIMING_MODELS),
                        paste0("points_", SHADOW_TIMING_MODELS),
                        "points_home_court", "points_schedule", "margin_sigma")
# The log's parts and blend differ by rounding only: 0.00005 at most over the 286
# rows logged from 2026-11-17 to 2026-12-31.
SHADOW_TIMING_BLEND_TOLERANCE <- 0.002

# The atomic writer and the location guard, loaded from this file's own checkout.
.st_root <- local({
  hits <- character(0)
  for (fr in sys.frames()) for (v in c("ofile", "file")) {
    o <- tryCatch(get(v, envir = fr, inherits = FALSE), error = function(e) NULL)
    if (is.character(o) && length(o) == 1L && grepl("shadow_timing_log\\.R$", o)) hits <- c(hits, dirname(dirname(o)))
  }
  c(hits, getwd())[1]
})
.st_guard <- new.env(parent = globalenv())
sys.source(file.path(.st_root, "tools", "shadow_forecast_lib.R"), envir = .st_guard)
if (!exists("write_atomic", mode = "function")) source(file.path(.st_root, "R", "atomic_write.R"), local = TRUE)

.st_utc <- function(x) ifelse(is.na(x), NA_character_, format(x, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
.st_time <- function(x) as.numeric(as.POSIXct(as.character(x), format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
.st_num <- function(x, digits) ifelse(is.finite(x), sprintf("%.*f", digits, x), NA_character_)
.st_key <- function(df) paste(df$game_id, df$timing, sep = "|")

.st_path <- function(dir) {
  if (length(dir) != 1L || is.na(dir) || !nzchar(dir)) stop("shadow timing log: no folder given", call. = FALSE)
  if (.st_guard$.shadow_in_git(dir)) {
    stop(sprintf("shadow timing log: %s is inside a git work tree, or git could not confirm it is not", dir), call. = FALSE)
  }
  file.path(dir, SHADOW_TIMING_FILE)
}

# Shadow rows from the rows the projector priced (.pwp_build_week_projections()).
# `game_start` is POSIXct, one per row; `weights` is the projector's PWP_WEIGHTS.
# `source` says which run made the forecast, so rows from a run other than the
# weekly step can be told apart.
# A component's probability uses the formula of the Variants tab
# (variant_comparison.R): its own points at full weight, plus home court and
# schedule, over the game's sigma.
shadow_timing_rows <- function(log_rows, game_start, timing, weights, model_run_at, model_version, source) {
  if (length(timing) != 1L || !timing %in% SHADOW_TIMINGS) {
    stop("shadow timing log: timing must be one of ", paste(SHADOW_TIMINGS, collapse = ", "), call. = FALSE)
  }
  stopifnot(length(game_start) == nrow(log_rows), all(SHADOW_TIMING_MODELS %in% names(weights)))
  hc <- as.numeric(log_rows$comp_home_court)
  sched <- as.numeric(log_rows$comp_schedule)
  sigma <- as.numeric(log_rows$sigma_game)
  out <- data.frame(
    game_id = as.character(log_rows$game_id), game_date = format(as.Date(log_rows$game_date)),
    game_start = .st_utc(game_start),
    home_team = as.character(log_rows$home_team), away_team = as.character(log_rows$away_team),
    timing = rep(timing, nrow(log_rows)), role = rep("shadow", nrow(log_rows)),
    source = rep(as.character(source), nrow(log_rows)),
    forecast_generated_at = .st_utc(log_rows$prediction_timestamp),
    model_run_at = rep(.st_utc(model_run_at), nrow(log_rows)),
    model_version = rep(as.character(model_version), nrow(log_rows)),
    home_win_prob = .st_num(as.numeric(log_rows$predicted_home_win_prob), 4), stringsAsFactors = FALSE)
  for (m in SHADOW_TIMING_MODELS) {
    points <- as.numeric(log_rows[[paste0("comp_", m)]])
    margin <- points / weights[[m]] + hc + ifelse(is.finite(sched), sched, 0)
    out[[paste0("prob_", m)]] <- .st_num(stats::pnorm(margin / sigma), 6)
    out[[paste0("points_", m)]] <- .st_num(points, 4)
  }
  out$points_home_court <- .st_num(hc, 4)
  out$points_schedule <- .st_num(sched, 4)
  out$margin_sigma <- .st_num(sigma, 4)
  out[, SHADOW_TIMING_COLS, drop = FALSE]
}

# Why each row may not stand, "" when it may. `now` is the clock at saving; NULL
# for rows already in the file.
.st_problems <- function(rows, now = NULL) {
  why <- rep("", nrow(rows))
  mark <- function(bad, text) { hit <- !nzchar(why) & (is.na(bad) | bad); why[hit] <<- rep_len(text, length(bad))[hit] }
  # points_schedule alone may be empty: the projector leaves it out without travel data.
  for (col in setdiff(SHADOW_TIMING_COLS, "points_schedule")) {
    mark(is.na(rows[[col]]) | !nzchar(rows[[col]]), paste("no", col))
  }
  for (col in SHADOW_TIMING_COLS) mark(grepl("[,\"\r\n]", rows[[col]]), paste("a comma, quote or line break in", col))
  mark(rows$role != "shadow", "role is not shadow")
  mark(!rows$timing %in% SHADOW_TIMINGS, "unknown timing")
  start <- .st_time(rows$game_start); made <- .st_time(rows$forecast_generated_at)
  mark(made >= start, "made at or after tip-off")
  if (!is.null(now)) {
    mark(as.numeric(now) >= start, "saved at or after tip-off")
    mark(made > as.numeric(now), "generated time is in the future")
  }
  num <- function(col) suppressWarnings(as.numeric(rows[[col]]))
  for (col in c("home_win_prob", paste0("prob_", SHADOW_TIMING_MODELS))) {
    mark(!(num(col) > 0 & num(col) < 1), paste(col, "is not between 0 and 1"))
  }
  parts <- Reduce(`+`, lapply(c(paste0("points_", SHADOW_TIMING_MODELS), "points_home_court"), num))
  sched <- num("points_schedule")
  blend <- stats::pnorm((parts + ifelse(is.na(sched), 0, sched)) / num("margin_sigma"))
  mark(abs(blend - num("home_win_prob")) > SHADOW_TIMING_BLEND_TOLERANCE, "the components do not add up to the blend")
  why
}

.st_header <- paste(SHADOW_TIMING_COLS, collapse = ",")

# The file's lines and its rows. Stops if the file breaks any rule.
.st_read <- function(path) {
  empty <- as.data.frame(setNames(replicate(length(SHADOW_TIMING_COLS), character(0), simplify = FALSE), SHADOW_TIMING_COLS))
  if (!file.exists(path)) return(list(lines = .st_header, rows = empty))
  bad <- function(why) stop(sprintf("shadow timing log: %s %s. It was left as it is; restore it from the backup.", path, why), call. = FALSE)
  lines <- readLines(path, warn = FALSE)
  if (!length(lines) || !identical(lines[1], .st_header)) bad("is empty or has other columns")
  if (length(lines) == 1L) return(list(lines = lines, rows = empty))
  if (any(lengths(gregexpr(",", lines, fixed = TRUE)) != length(SHADOW_TIMING_COLS) - 1L)) bad("has a cut-off row")
  rows <- utils::read.csv(text = lines, colClasses = "character", na.strings = "NA", quote = "")
  if (anyDuplicated(.st_key(rows))) bad("has duplicate rows for a game and timing")
  why <- .st_problems(rows)
  if (any(nzchar(why))) bad(sprintf("has a row that breaks a rule (%s: %s)", rows$game_id[nzchar(why)][1], why[nzchar(why)][1]))
  list(lines = lines, rows = rows)
}

read_shadow_timing <- function(dir) .st_read(.st_path(dir))$rows

# Adds the rows that are new and allowed. Returns list(added, already, refused);
# `refused` has a reason per row. The caller should report every refusal.
append_shadow_timing <- function(rows, dir, now = Sys.time()) {
  path <- .st_path(dir)
  if (!identical(names(rows), SHADOW_TIMING_COLS)) stop("shadow timing log: the rows do not have the documented columns", call. = FALSE)
  if (anyDuplicated(.st_key(rows))) stop("shadow timing log: duplicate rows for a game and timing in one batch", call. = FALSE)
  old <- .st_read(path)
  known <- .st_key(rows) %in% .st_key(old$rows)
  why <- .st_problems(rows, now)
  add <- !known & !nzchar(why)
  if (any(add)) {
    dir.create(dir, recursive = TRUE, showWarnings = FALSE)
    text <- do.call(paste, c(lapply(rows[add, ], function(v) ifelse(is.na(v), "NA", v)), sep = ","))
    # The old lines go back as they were read, so an append cannot change them.
    write_lines_atomic(c(old$lines, text), path, append_only = TRUE)
  }
  refused <- rows[!known & nzchar(why), c("game_id", "timing")]
  refused$reason <- why[!known & nzchar(why)]
  list(added = rows[add, ], already = rows[known, ], refused = refused)
}

# Game ids of published rows that are really shadow forecasts: same game, same
# generation time. Catches a shadow row whose columns were renamed on the way.
# `published` is a list of rows as in forecast_ledger.json.
shadow_timing_leaks <- function(shadow, published) {
  key <- vapply(published, function(r) paste(r$game_id, r$forecast_generated_at), character(1))
  ids <- vapply(published, function(r) as.character(r$game_id), character(1))
  unique(ids[key %in% paste(shadow$game_id, shadow$forecast_generated_at)])
}
