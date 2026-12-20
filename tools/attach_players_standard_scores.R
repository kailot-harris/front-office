# ==============================================================================
# tools/attach_players_standard_scores.R - add the ZS-1 percentile and z-score
# fields to the published Players-hub files without re-running any model
# (front-office#386, ZS-2d; NBA_analytics#457/#459 pattern).
#
# The builders do the same step on every run from now on (build_player_leaders.R
# natively; export_web_datasets.R, build_clutch_dataset.R, build_passing_dataset.R
# and build_player_dna_dataset.R through ps_attach_published()). This tool
# applies it once to the files already published, so the fields exist before the
# next scheduled run.
#
#   player_leaders.json         the cards are rebuilt from the same-season caches
#                               (play-by-play, player stats, snap counts, players
#                               table; read only) and every rebuilt card must list
#                               exactly the published players and values, or the
#                               tool stops and writes nothing. Only the new keys
#                               (row key, position_group, percentile_*, z_*;
#                               methods.standard_scores, methods.position_groups;
#                               the top-level standard_scores block) are copied
#                               onto the published file. The two Pro Football
#                               Reference cards (rush_yac, pressures) are not
#                               fetched: both are unranked (hidden / pending), so
#                               their fields are null whatever the pool.
#   player_qb_profiles.json     fields per row + player_qb_profiles.standard_scores.json
#   clutch_leverage_metrics.json fields per row + clutch_leverage_metrics.standard_scores.json
#   passing_index.json          fields per row + passing_index.standard_scores.json,
#                               and zone fields + block in passing/<player_id>.json
#   player_dna_profiles.json    fields in each statsSummary + block
#
# Every file is checked after writing: with the new keys stripped it must equal
# the file as it was (same keys, same values). Any difference stops the tool.
#
# Usage:
#   NFL_CACHE_DIR=<dir with nfl_pbp_<season>.rds ...> Rscript tools/attach_players_standard_scores.R
#   (NFL_CACHE_DIR defaults to config.R's CACHE_DIR; only read, never written)
# Root: NFL_PROJECT_DIR, else this script's location, else the working directory.
# ==============================================================================

REPO_ROOT <- local({
  env <- Sys.getenv("NFL_PROJECT_DIR", "")
  if (nzchar(env)) return(normalizePath(env, winslash = "/", mustWork = TRUE))
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tools") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
setwd(REPO_ROOT)
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source("build_player_leaders.R")

cache_dir <- Sys.getenv("NFL_CACHE_DIR", CACHE_DIR)
data_dir <- WEB_DATA_DIR

same_after_strip <- function(before, path) {
  after <- ps_read_json(path)
  if (!identical(ps_strip_new_keys(after), ps_strip_new_keys(before))) {
    stop("attach changed an existing key or value in ", path, call. = FALSE)
  }
  invisible(TRUE)
}

# ---- player_leaders.json ------------------------------------------------------
attach_leaders <- function(path = WEB_JSON_PLAYER_LEADERS) {
  old <- ps_read_json(path)
  season <- as.integer(old$season)
  rd <- function(f) as.data.frame(readRDS(file.path(cache_dir, f)), stringsAsFactors = FALSE)
  inp <- list(
    pbp = rd(basename(CACHE_DNA_PBP)), pstats = rd(basename(CACHE_DNA_PLAYER_STATS)),
    snaps = rd(basename(CACHE_SNAP_COUNTS)), players = rd(basename(CACHE_LEADERS_PLAYERS)),
    pfr_rush = NULL, pfr_def = NULL,
    pfr_errors = list(rush = "not fetched by the attach tool", def = "not fetched by the attach tool"))
  built <- ldr_build_cards(inp, season)
  pfr_keys <- c("rush_yac", "pressures")
  fresh <- ldr_build_payload(unname(built$cards), built$diag, old$sources, season = season)
  fresh_cards <- .ldr_cards_by_key(jsonlite::fromJSON(ldr_json_text(fresh$cards), simplifyVector = FALSE))
  out <- old
  for (ci in seq_along(out$cards)) {
    cd <- out$cards[[ci]]
    nw <- fresh_cards[[cd$key]]
    for (ri in seq_along(cd$leaders)) {
      r <- cd$leaders[[ri]]
      if (cd$key %in% pfr_keys) {
        # Unranked stat: the fields are null for every row whatever the pool.
        status <- fresh$standard_scores$stats[[cd$key]]$status
        if (identical(status, "ranked")) stop("card ", cd$key, " is ranked but was not rebuilt", call. = FALSE)
        src <- list(key = cd$key, position_group = nfl_position_group(r$position %||% NA_character_))
        if (is.na(src$position_group)) src$position_group <- NULL
      } else {
        m <- Filter(function(x) identical(x$player_id, r$player_id), nw$leaders)
        if (length(m) != 1L || !isTRUE(all.equal(m[[1]]$value, r$value)) || !identical(m[[1]]$rank, r$rank)) {
          stop(sprintf("card %s row %s (%s): the caches do not rebuild the published row; refresh the caches or rerun the builder",
                       cd$key, ri, r$player_id), call. = FALSE)
        }
        src <- m[[1]]
      }
      r$key <- cd$key
      if (!is.null(src$position_group)) r$position_group <- src$position_group else r["position_group"] <- list(NULL)
      for (f in LDR_SS_FIELDS) r <- ps_set(r, f, if (is.null(src[[f]])) NA_real_ else src[[f]])
      cd$leaders[[ri]] <- r
    }
    if (!(cd$key %in% pfr_keys) && length(nw$leaders) != length(cd$leaders)) {
      stop("card ", cd$key, ": the caches rebuild a different number of leaders", call. = FALSE)
    }
    out$cards[[ci]] <- cd
  }
  out$methods$percentiles_and_z_scores <- fresh$methods$percentiles_and_z_scores
  out$methods$position_groups <- jsonlite::fromJSON(ldr_json_text(fresh$methods$position_groups), simplifyVector = FALSE)
  out$standard_scores <- fresh$standard_scores
  writeLines(ldr_json_text(out), path, useBytes = TRUE)
  same_after_strip(old, path)
  cat(sprintf("player_leaders.json: %d cards; statuses: %s\n", length(out$cards),
              paste(sprintf("%s=%s", names(out$standard_scores$stats),
                            vapply(out$standard_scores$stats, `[[`, "", "status")), collapse = ", ")))
}

# ---- the other files ------------------------------------------------------------
attach_other <- function(kind, path) {
  before <- ps_read_json(path)
  pdir <- file.path(dirname(path), "passing")
  before_players <- if (kind == "passing") lapply(sort(list.files(pdir, "[.]json$", full.names = TRUE)), ps_read_json)
  season <- if (kind == "dna") before$season else CURRENT_SEASON
  # note = FALSE: re-attaching fields to an existing file is not a rebuild,
  # so it must not refresh the gate's rebuild record (NFL_analytics#456).
  res <- ps_attach_published(kind, path, season = season, note = FALSE)
  if (!identical(res, "ok")) stop(kind, ": ", res, call. = FALSE)
  same_after_strip(before, path)
  if (kind == "passing") {
    fs <- sort(list.files(pdir, "[.]json$", full.names = TRUE))
    for (i in seq_along(fs)) same_after_strip(before_players[[i]], fs[i])
  }
  cat(sprintf("%s: fields added\n", basename(path)))
}

attach_leaders()
attach_other("qb_profiles", WEB_JSON_PLAYER_QB_PROFILES)
attach_other("clutch", WEB_JSON_CLUTCH_LEVERAGE_METRICS)
attach_other("passing", WEB_JSON_PASSING_INDEX)
attach_other("dna", WEB_JSON_PLAYER_DNA_PROFILES)
