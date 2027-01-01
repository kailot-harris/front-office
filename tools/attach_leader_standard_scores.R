# ==============================================================================
# tools/attach_leader_standard_scores.R - add the ZS-1 percentile and z-score
# fields and every qualified player's row to an already-published
# player_leaders.json without refetching any game log
# (kailot-harris/front-office#385, kailot-harris/MLB-Analytics#329)
#
# Rebuilds the cards from the file's own `season_totals` (the same path the
# evening refresh uses, build_player_leaders.R pl_build_payload()), keeping the
# file's generated_at, season and sources, so the only change is the new keys:
# `key`, percentile_league, z_league, percentile_position, z_position on every
# leader row, the top-level `standard_scores` block, `views` on ranked cards, the
# `players` table and methods$qualified_rows. The script refuses to write if any
# other value would change (it compares the rebuilt and the published payload,
# both with these keys removed).
#
# Usage: Rscript --vanilla tools/attach_leader_standard_scores.R [path]
#        (path defaults to web/public/data/player_leaders.json under the repo)
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tools") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
setwd(REPO_ROOT)

Sys.setenv(MLB_SKIP_STAGE_AUTORUN = "1")
env <- new.env(parent = globalenv())
suppressMessages(sys.source(file.path(REPO_ROOT, "build_player_leaders.R"), envir = env))

cli <- commandArgs(trailingOnly = TRUE)
path <- if (length(cli)) cli[1] else file.path(REPO_ROOT, "web", "public", "data", "player_leaders.json")
if (!file.exists(path)) stop("missing ", path, call. = FALSE)

old <- fromJSON(path, simplifyVector = FALSE)
tot <- env$pl_read_totals(old)
now <- as.POSIXct(old$generated_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
if (is.na(now)) stop("cannot read generated_at from ", path, call. = FALSE)

out <- env$pl_build_payload(tot$batters, tot$pitchers, tot$team_games, tot$game_ids,
                            tot$guts, old$sources, now = now,
                            season = as.integer(old$season))

# Strip the new keys and compare with the published file: nothing else may move.
new_doc <- fromJSON(env$pl_json_text(out), simplifyVector = FALSE)
strip <- function(d) {
  d$standard_scores <- NULL
  d$players <- NULL
  d$methods$qualified_rows <- NULL
  d$cards <- lapply(d$cards, function(cd) {
    cd$leaders <- lapply(cd$leaders, function(rows) lapply(rows, function(r) {
      r[c("key", env$PL_SS_ROW_FIELDS)] <- NULL
      r
    }))
    cd$views <- NULL
    cd
  })
  d
}
if (!identical(strip(new_doc), strip(old))) {
  stop("rebuilt payload differs from the published file beyond the new keys; nothing written",
       call. = FALSE)
}

env$pl_write_payload(out, path)
st <- out$standard_scores$stats
cat(sprintf("Wrote %s: %d stats in standard_scores (%s)\n", path, length(st),
            paste(sprintf("%s %d", names(table(vapply(st, `[[`, "", "status"))),
                          as.integer(table(vapply(st, `[[`, "", "status")))), collapse = ", ")))
