# tools/save_daily_inputs.R -- daily copies of the roster and injury inputs (#515)
#
# The ratings chain reads two inputs that keep no history: the active rosters
# (cache/active_rosters_cache.rds, from sync_rosters.R) and the injury list
# (cache/injury_data_cache.rds, from injury_scraper.R). Each run overwrites them,
# so a backtest cannot see what the model saw on a past morning. The pricing input
# rating_disagreement_sd (cache/ensemble_team_ratings.rds) is not in
# data/history/ratings_history.csv either. This stage keeps one dated copy of each.
#
# Files (append-only CSVs, one block of rows per date):
#   data/history/roster_history.csv      date, saved_at, team_name, team_id, player_id, player_name, position
#   data/history/injury_history.csv      date, saved_at, report_date, team_name, player_id, player_name, status, injury_desc
#   data/history/rating_sd_history.csv   date, saved_at, team, rating_disagreement_sd
# `date` is the run's ET calendar date; `saved_at` is the UTC save time, so a
# reader can tell a morning copy from a late one.
#
# One block per run, keyed by saved_at. Several pipeline runs can share an ET date
# (Slot C after midnight when there are new results, 09:00, the 18:00 refresh), so
# every run whose inputs differ from the latest saved block of that kind appends its
# own block; a run whose rows are identical to that block appends nothing
# ("unchanged"). Nothing already written is ever rewritten. A reader picks, for a
# forecast made at time t, the latest block with saved_at <= t. A day on which the
# pipeline did not run has no block: a reader must treat that day as missing (or
# say explicitly that it carries the previous block forward), never fill it silently.
# An empty source (no injuries listed) is saved as a single row of empty fields.
#
# run_full_pipeline.R calls it twice: rosters and injuries right after
# injury_scraper.R (so a later failing stage cannot lose them), and the rating SD
# right after season_simulator.R writes the ratings.
#
# Never fails the pipeline: every error becomes a warning and the run carries on.
# tools/commit_history.R commits these files with the other history files.
#
# Writes use a temp file then file.rename(). When NBA_analytics#522's
# R/atomic_write.R lands, .sdi_write_csv() should call that helper instead.

SDI_TZ <- "America/New_York"

SDI_FILES <- list(
  roster = list(
    path = file.path("data", "history", "roster_history.csv"),
    src  = "active_rosters_cache.rds",
    cols = c("team_name", "team_id", "player_id", "player_name", "position")
  ),
  injury = list(
    path = file.path("data", "history", "injury_history.csv"),
    src  = "injury_data_cache.rds",
    cols = c("report_date", "team_name", "player_id", "player_name", "status", "injury_desc")
  ),
  rating_sd = list(
    path = file.path("data", "history", "rating_sd_history.csv"),
    src  = "ensemble_team_ratings.rds",
    cols = c("team", "rating_disagreement_sd")
  )
)

.sdi_today <- function(now = Sys.time(), tz = SDI_TZ) {
  format(as.POSIXct(now, tz = "UTC"), "%Y-%m-%d", tz = tz)
}

.sdi_rows <- function(kind, src_df) {
  spec <- SDI_FILES[[kind]]
  df <- as.data.frame(src_df, stringsAsFactors = FALSE)
  if (kind == "injury" && "game_date" %in% names(df)) df$report_date <- as.character(df$game_date)
  miss <- setdiff(spec$cols, names(df))
  if (length(miss)) stop(sprintf("%s lacks %s", spec$src, paste(miss, collapse = ", ")))
  out <- df[, spec$cols, drop = FALSE]
  for (cl in names(out)) {
    v <- out[[cl]]
    if (is.numeric(v)) v <- round(v, 4)
    v <- as.character(v)
    v[is.na(v)] <- ""
    # one CSV line per row: no embedded newlines
    out[[cl]] <- gsub("[\r\n]+", " ", v)
  }
  out
}

.sdi_write_csv <- function(df, path) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  tmp <- paste0(path, ".tmp-", Sys.getpid())
  utils::write.csv(df, tmp, row.names = FALSE, na = "")
  if (!file.rename(tmp, path)) {
    unlink(tmp)
    stop(sprintf("could not replace %s", path))
  }
  invisible(path)
}

.sdi_read_csv <- function(path) {
  utils::read.csv(path, colClasses = "character", na.strings = character(0),
                  check.names = FALSE, stringsAsFactors = FALSE)
}

# Saves one kind. Returns "saved", "unchanged" (same rows as the latest block) or "failed: ...".
save_one_input <- function(kind, cache_dir, repo_root = ".", now = Sys.time()) {
  tryCatch({
    spec <- SDI_FILES[[kind]]
    src <- file.path(cache_dir, spec$src)
    if (!file.exists(src)) stop(sprintf("%s not found", src))
    path <- file.path(repo_root, spec$path)
    day <- .sdi_today(now)
    old <- if (file.exists(path)) .sdi_read_csv(path) else NULL
    rows <- .sdi_rows(kind, readRDS(src))
    # An empty list is saved as one row of empty fields, so "nothing listed at this
    # time" is recorded rather than leaving the previous block in force.
    if (!nrow(rows)) rows <- as.data.frame(lapply(rows, function(v) ""), stringsAsFactors = FALSE)
    if (!is.null(old) && nrow(old)) {
      last <- old[old$saved_at == max(old$saved_at), setdiff(names(old), c("date", "saved_at")), drop = FALSE]
      rownames(last) <- NULL; cmp <- rows; rownames(cmp) <- NULL
      if (identical(names(last), names(cmp)) && nrow(last) == nrow(cmp) &&
          identical(as.list(last), as.list(cmp))) return("unchanged")
    }
    new <- data.frame(date = rep(day, nrow(rows)),
                      saved_at = rep(format(as.POSIXct(now, tz = "UTC"), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), nrow(rows)),
                      rows, stringsAsFactors = FALSE, check.names = FALSE)
    if (!is.null(old)) {
      if (!identical(names(old), names(new))) stop(sprintf("%s header differs from the expected columns", path))
      new <- rbind(old, new)
    }
    .sdi_write_csv(new, path)
    "saved"
  }, error = function(e) paste("failed:", conditionMessage(e)))
}

# Pipeline entry point. Never stops; warns once per failed kind.
run_save_daily_inputs <- function(cache_dir = if (exists("CACHE_DIR")) CACHE_DIR else "cache",
                                  repo_root = if (exists("PROJECT_DIR")) PROJECT_DIR else ".",
                                  now = Sys.time(), kinds = names(SDI_FILES)) {
  res <- vapply(kinds, save_one_input, character(1),
                cache_dir = cache_dir, repo_root = repo_root, now = now)
  for (k in names(res)) {
    msg <- sprintf("[DAILY INPUTS] %s: %s", k, res[[k]])
    if (startsWith(res[[k]], "failed")) warning(msg, call. = FALSE) else message(msg)
  }
  invisible(res)
}

# Zero-argument wrappers for run_stage()'s call_fn.
run_save_daily_inputs_rosters_injuries <- function() run_save_daily_inputs(kinds = c("roster", "injury"))
run_save_daily_inputs_rating_sd <- function() run_save_daily_inputs(kinds = "rating_sd")
