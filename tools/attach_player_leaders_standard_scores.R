# ==============================================================================
# tools/attach_player_leaders_standard_scores.R - add the ZS-1 percentile and z
# fields to the already-published player_leaders.json without re-reading the
# caches or refitting RAPM (front-office#384; ported from the NBA_analytics#456
# regeneration path)
#
# Rebuilds the box-score cards from the file's own `season_totals` with the
# same functions build_player_leaders.R runs (the evening-refresh path), copies
# the impact (RAPM) cards through, and keeps the file's generated_at and
# sources, so the only change is the new keys: `key`, percentile_league,
# z_league, percentile_position and z_position on every leader row, and the
# top-level `standard_scores` block, plus every qualified player of a ranked
# card (`views`, `players` and methods$qualified_rows, WNBA_analytics#426).
# Minimums come from
# docs/research/leader_reliability_study_results.json (WNBA_analytics#267).
#
# Usage: Rscript tools/attach_player_leaders_standard_scores.R [path]
#        (path defaults to web/public/data/player_leaders.json)
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tools") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
setwd(REPO_ROOT)

Sys.setenv(WNBA_SKIP_STAGE_AUTORUN = "1")
ple <- new.env(parent = globalenv())
suppressMessages(sys.source(file.path(REPO_ROOT, "build_player_leaders.R"), envir = ple))
Sys.unsetenv("WNBA_SKIP_STAGE_AUTORUN")

cli <- commandArgs(trailingOnly = TRUE)
path <- if (length(cli)) cli[1] else file.path(REPO_ROOT, "web", "public", "data", "player_leaders.json")
if (!file.exists(path)) stop("missing ", path, call. = FALSE)

payload <- jsonlite::fromJSON(path, simplifyVector = FALSE)
tot <- ple$pl_read_totals(payload)
impact <- ple$pl_copied_impact(payload)
now <- as.POSIXct(payload$generated_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
season <- suppressWarnings(as.integer(payload$season))
if (is.na(season)) stop("cannot read the season from ", path, call. = FALSE)

out <- ple$pl_build_payload(tot$players, tot$team_games, tot$game_ids, impact, payload$sources,
                            now = now, season = season,
                            prev_standard_scores = payload$standard_scores$stats)
ple$pl_write_payload(out, path)

ss <- out$standard_scores$stats
cat(sprintf("Wrote %s (season %s, %d cards)\n", path, out$season, length(out$cards)))
for (k in names(ss)) {
  cat(sprintf("  %-11s %-12s %-12s min %-6s r %s\n", k, ss[[k]]$status, ss[[k]]$z_type,
              format(ss[[k]]$sample_minimum), format(ss[[k]]$split_half_agreement)))
}
