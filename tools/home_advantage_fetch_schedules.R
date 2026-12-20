# ==============================================================================
# tools/home_advantage_fetch_schedules.R -- MLB-Analytics#307. Research only.
#
# One-time fetch of final scores for the home-advantage study: ONE request per
# season to the public MLB Stats API schedule endpoint (the same endpoint
# tools/model_upgrade/fetch_game_inputs.R uses, plus the linescore so innings
# are known). No boxscores, no other host. Raw responses are saved unchanged in
# the git-ignored cache/home_advantage/raw/ and a manifest records the URL,
# time, size and game count of each file. Files already present are kept, so a
# re-run makes no request.
#
# Approved scope (owner, 2026-12-18): seasons 2012-2023 and 2025 only. 2024 and
# 2026 come from the cached cache/ingest/mlb_schedule_<S>.rds files.
#
# Usage (worktree root): Rscript --vanilla tools/home_advantage_fetch_schedules.R
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))

HA_FETCH_SEASONS <- c(2012:2023, 2025L)
API <- "https://statsapi.mlb.com/api/v1"
out_dir <- file.path("cache", "home_advantage", "raw")
if (!file.exists("config.R") || !dir.exists("tools")) stop("run from the repo root")
source("R/atomic_write.R")   # cache writers go through write_atomic() (MLB-Analytics#292)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
man_file <- file.path("cache", "home_advantage", "fetch_manifest.csv")
man <- if (file.exists(man_file)) utils::read.csv(man_file, stringsAsFactors = FALSE) else NULL

for (s in HA_FETCH_SEASONS) {
  dest <- file.path(out_dir, sprintf("schedule_%d.json", s))
  if (file.exists(dest) && file.size(dest) > 0) { cat("[INFO] keep", dest, "\n"); next }
  url <- sprintf("%s/schedule?sportId=1&season=%d&gameType=R,F,D,L,W&hydrate=team,linescore", API, s)
  ok <- FALSE
  for (i in 1:3) {
    ok <- tryCatch({ write_atomic(dest, function(tmp) utils::download.file(url, tmp, mode = "wb", quiet = TRUE),
                                  check = "json"); TRUE },
                   error = function(e) { cat("[WARN]", conditionMessage(e), "\n"); FALSE })
    if (ok && file.size(dest) > 0) break
    Sys.sleep(5 * i)
  }
  if (!ok || file.size(dest) == 0) stop("schedule fetch failed: ", url)
  js <- jsonlite::fromJSON(dest, simplifyVector = FALSE)
  n_games <- sum(vapply(js$dates, function(d) length(d$games), integer(1)))
  row <- data.frame(season = s, url = url, file = basename(dest), bytes = file.size(dest),
                    games_listed = n_games,
                    fetched_at_utc = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
  man <- rbind(man, row)
  write_csv_atomic(man, man_file)
  cat(sprintf("[INFO] %d: %d bytes, %d games listed\n", s, row$bytes, n_games))
  Sys.sleep(3)
}
cat("[INFO] done\n")
