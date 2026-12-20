# ==============================================================================
# tools/home_advantage_verify.R -- MLB-Analytics#307. Research only.
#
# Second derivation of the study's headline counts by a different code path:
# reads the per-game CSV rebuilt from the cache (not committed), recounts with base
# aggregate(), and compares with the results JSON. Also compares 2026 results
# with production's forecast ledger, which is built by a separate pipeline.
# Scores nothing. Writes docs/research/home_advantage_study_checks.json and
# exits non-zero on any mismatch.
# Usage (repo root): Rscript --vanilla tools/home_advantage_verify.R
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
J <- jsonlite::fromJSON("docs/research/home_advantage_study_results.json", simplifyVector = FALSE)
if (!identical(J$settings$stage, "holdout")) stop("results JSON is not from the holdout stage")
# the per-game table is not committed (owner, 2026-12-19); it is rebuilt from the cache
GAMES_CSV <- "cache/home_advantage/home_advantage_study_games.csv"
if (!file.exists(GAMES_CSV))
  stop("missing ", GAMES_CSV, " (not committed). Rebuild it first: HA307_STAGE=games Rscript --vanilla tools/home_advantage_study.R")
# it must be the same table the holdout stage wrote (commit 4dc4d48): MD5 of its LF text
# MD5 of the text with CR removed, so the check does not depend on the platform's line endings
.lf <- tempfile(fileext = ".csv"); writeChar(gsub("\r", "", readChar(GAMES_CSV, file.size(GAMES_CSV), useBytes = TRUE), fixed = TRUE, useBytes = TRUE), .lf, eos = NULL, useBytes = TRUE)
games_md5 <- unname(tools::md5sum(.lf)); unlink(.lf)
GAMES_MD5_HOLDOUT <- "d337a239aa4b913507df31fdf69bf78a"
if (!identical(games_md5, GAMES_MD5_HOLDOUT))
  stop(GAMES_CSV, " differs from the table the holdout stage wrote (MD5 ", games_md5, ", expected ", GAMES_MD5_HOLDOUT, ")")
csv <- utils::read.csv(GAMES_CSV, stringsAsFactors = FALSE)
csv$away_from_park <- as.logical(csv$away_from_park)
main <- csv[!csv$away_from_park, ]

by <- aggregate(list(games = rep(1L, nrow(main)), home_wins = main$home_won), list(season = main$season), sum)
rows <- c(J$fit$by_season, J$holdout$by_season)
js <- data.frame(season = vapply(rows, function(r) r$season, numeric(1)),
                 games = vapply(rows, function(r) r$games, numeric(1)),
                 home_wins = vapply(rows, function(r) r$home_wins, numeric(1)))
m <- merge(by, js, by = "season", suffixes = c("_csv", "_json"))
season_mismatch <- sum(m$games_csv != m$games_json | m$home_wins_csv != m$home_wins_json)

fit_s <- unlist(J$settings$fit_seasons); hold_s <- unlist(J$settings$holdout_seasons)
pool <- function(s) c(games = sum(main$season %in% s), wins = sum(main$home_won[main$season %in% s]))
pf <- pool(fit_s); ph <- pool(hold_s)
pooled_ok <- pf[["games"]] == J$fit$pooled$games && pf[["wins"]] == J$fit$pooled$home_wins &&
  ph[["games"]] == J$holdout$pooled$games && ph[["wins"]] == J$holdout$pooled$home_wins

# production ledger (separate pipeline): 2026 results
led <- jsonlite::fromJSON("web/public/data/forecast_ledger.json")$rows
led$game_pk <- as.integer(led$game_id)
lm <- merge(led[, c("game_pk", "home_won", "home_win_probability")], csv[csv$season == 2026, c("game_pk", "home_won")],
            by = "game_pk", suffixes = c("_ledger", "_study"))
ledger_rows_2026 <- nrow(led)
ledger_matched <- nrow(lm)
ledger_agree <- sum(as.integer(lm$home_won_ledger) == lm$home_won_study)
ledger_unmatched_study <- sum(!(csv$game_pk[csv$season == 2026] %in% led$game_pk))

# why the two ledger counts differ: the matched games that are away from the park
# (part 5 leaves them out), and the ledger rows that are not study games at all,
# looked up in the cached 2026 schedule the study and the ledger both read
ledger_matched_afp <- sum(lm$game_pk %in% csv$game_pk[csv$season == 2026 & csv$away_from_park])
extra_pk <- setdiff(led$game_pk, csv$game_pk[csv$season == 2026])
ing <- as.data.frame(readRDS("cache/ingest/mlb_schedule_2026.rds"), stringsAsFactors = FALSE)
ing$game_pk <- as.integer(ing$game_pk)
ex <- ing[ing$game_pk %in% extra_pk, c("game_pk", "game_type", "status_detailed_state", "is_tie")]
ex <- ex[!duplicated(ex$game_pk, fromLast = TRUE), ]
ex$why <- ifelse(ex$is_tie %in% TRUE, "tie",
          paste0("game type ", ex$game_type, ", status ", ex$status_detailed_state))
extra_why <- as.list(table(c(ex$why, rep("not in the cached schedule", length(setdiff(extra_pk, ex$game_pk))))))

# blocks behind each interval: series (API number) and home team-seasons
blocks <- function(s) {
  g <- main[main$season %in% s, ]
  list(games = nrow(g), series = length(unique(g$series_api)),
       team_seasons = length(unique(paste(g$season, g$home_name))))
}

# away-from-park games, one row each, from the committed CSV
# owner decision 2026-12-19, counts only: the per-game list goes to the ignored cache
afp <- csv[csv$away_from_park, c("official_date", "season", "away_name", "home_name", "venue_name")]
afp <- afp[order(afp$official_date, afp$home_name), ]
utils::write.csv(afp, "cache/home_advantage/home_advantage_study_away_from_park_games.csv", row.names = FALSE)
afp_count <- list(games = nrow(afp), seasons = as.list(table(afp$season)),
                  matches_results = nrow(afp) == sum(vapply(J$audit$away_from_park, function(z) z$games, numeric(1))))

# regular-season listings that the cleaning step drops without a count: listings of a
# game whose final listing is kept elsewhere (postponed or suspended first listings).
# Read from the same cache the study reads; compared with the audit table's arithmetic.
source("tools/home_advantage_helpers.R")
load_raw <- function(s) {
  if (s %in% HA_INGEST_SEASONS) return(ha_from_ingest(readRDS(sprintf("cache/ingest/mlb_schedule_%d.rds", s)), s))
  ha_parse_api_schedule(jsonlite::fromJSON(sprintf("cache/home_advantage/raw/schedule_%d.json", s), simplifyVector = FALSE), s)
}
uncounted <- lapply(names(J$audit$per_season), function(s) {
  a <- J$audit$per_season[[s]]
  g <- load_raw(as.integer(s)); reg <- g[g$game_type == "R", ]
  fin_pk <- reg$game_pk[reg$status %in% HA_FINAL & !is.na(reg$home_score) & !is.na(reg$away_score)]
  ok <- reg$status %in% HA_FINAL & !is.na(reg$home_score) & !is.na(reg$away_score)
  er <- reg[reg$game_pk %in% fin_pk & !ok, ]                       # earlier listings of games later played
  nf <- reg[!(reg$game_pk %in% fin_pk), ]
  nf_extra <- nf[duplicated(nf$game_pk), ]                          # extra listings of games never played
  by_table <- a$regular_rows - a$games_kept - a$duplicate_listings_dropped - a$ties_dropped - sum(unlist(a$not_final_status))
  st <- table(er$status)
  list(season = as.integer(s), rows = nrow(er) + nrow(nf_extra), earlier_listings_of_played_games = nrow(er),
       extra_listings_of_unplayed_games = nrow(nf_extra), from_audit_table = by_table,
       matches = nrow(er) + nrow(nf_extra) == by_table,
       status = if (length(st)) as.list(st) else setNames(list(), character()))
})
uncounted_ok <- all(vapply(uncounted, function(u) u$matches, logical(1)))

# precision check of one by-game interval (pitch-clock break): the study's seed with
# 1,000 resamples, and 20,000 resamples. Descriptive only; nothing is scored.
pcz <- main[main$season >= 2021, ]; pcg <- pcz$season <= 2022
set.seed(307 + 25); pc1 <- round(100 * ha_boot_diff(pcz$home_won, pcg, seq_len(nrow(pcz)), 1000L), 4)
set.seed(307 + 25); pc20 <- round(100 * ha_boot_diff(pcz$home_won, pcg, seq_len(nrow(pcz)), 20000L), 4)
pc_check <- list(games = nrow(pcz), ci_game_1000_seed_332 = pc1, ci_game_20000_seed_332 = pc20,
                 json_ci_game = unlist(J$holdout$break_pitch_clock$ci_game),
                 json_reproduced = isTRUE(all.equal(pc1, unlist(J$holdout$break_pitch_clock$ci_game), tolerance = 1e-6)))

# forecasts in the CSV
h <- csv[!is.na(csv$p_C0), ]
p0_ok <- all(abs(h$p_C0 - J$part1$p0_with_travel) < 5e-5)
c3_equals_c1 <- sum(abs(h$p_C3 - h$p_C1) < 1e-12)

# source format: API-fetched vs cached-ingest seasons
src <- aggregate(list(games = rep(1L, nrow(csv))), list(season = csv$season, source = csv$source), sum)

# fetch record (git-ignored manifest written by the fetch script)
mf <- "cache/home_advantage/fetch_manifest.csv"
if (!file.exists(mf)) stop("missing ", mf)
man <- utils::read.csv(mf, stringsAsFactors = FALSE)
fetch <- list(files = nrow(man), seasons = man$season, total_mb = round(sum(man$bytes) / 1e6, 1),
              min_mb = round(min(man$bytes) / 1e6, 1), max_mb = round(max(man$bytes) / 1e6, 1),
              first_utc = min(man$fetched_at_utc), last_utc = max(man$fetched_at_utc),
              host = unique(sub("^https://([^/]+)/.*$", "\\1", man$url)))

# the study's code: every tools/home_advantage_*.R file. Refuse to record a commit
# while any of them has uncommitted changes, so the recorded commit is the code that ran.
CODE <- c("tools/home_advantage_study.R", "tools/home_advantage_helpers.R", "tools/home_advantage_verify.R",
          "tools/home_advantage_render.R", "tools/home_advantage_counts_only.R", "tools/home_advantage_fetch_schedules.R")
dirty <- system2("git", c("status", "--porcelain", "--", CODE), stdout = TRUE)
if (length(dirty)) stop("commit the study code first; uncommitted: ", paste(dirty, collapse = "; "))
src_commit <- system2("git", c("log", "-1", "--format=%H", "--", CODE), stdout = TRUE)
if (length(src_commit) != 1 || !grepl("^[0-9a-f]{40}$", src_commit)) stop("cannot read the study code's commit")

# commit that last wrote the results JSON (the holdout stage), and the commit that
# added the fetch script: the fetch ran with that version, before the rules commit
gl <- function(...) system2("git", c("log", "--format=%H", ...), stdout = TRUE)
# first commit whose results file is from the holdout stage (later commits only reformat it)
RES <- "docs/research/home_advantage_study_results.json"
res_commit <- Find(function(h) identical(jsonlite::fromJSON(paste(system2("git", c("show", paste0(h, ":", RES)), stdout = TRUE),
                                         collapse = "\n"), simplifyVector = FALSE)$settings$stage, "holdout"),
                   rev(gl("--", RES)))
# code changes after the holdout run, oldest first
post_holdout <- rev(system2("git", c("log", shQuote("--format=%h %s"), paste0(res_commit, "..HEAD"), "--", CODE), stdout = TRUE))
fetch_added <- gl("--diff-filter=A", "--", "tools/home_advantage_fetch_schedules.R")
# last commit that changed the fetch script's content, ignoring line-ending-only changes
fetch_last <- Filter(function(h) system2("git", c("diff", "--quiet", "--ignore-cr-at-eol", paste0(h, "^"), h, "--",
                                                  "tools/home_advantage_fetch_schedules.R")) != 0,
                     setdiff(gl("--", "tools/home_advantage_fetch_schedules.R"), fetch_added))[1]
if (length(res_commit) != 1 || length(fetch_added) != 1) stop("cannot read the results or fetch-script commits")

out <- list(games_csv = GAMES_CSV, games_csv_md5 = games_md5, source_commit = src_commit, results_commit = res_commit, code_changes_after_holdout = post_holdout,
  fetch_script_commit_run = fetch_added, fetch_script_commit_now = fetch_last, fetch = fetch,
  season_rows_compared = nrow(m), season_mismatches = season_mismatch, pooled_match = pooled_ok,
  ledger = list(rows_2026 = ledger_rows_2026, matched = ledger_matched, results_agree = ledger_agree,
                study_games_not_in_ledger = ledger_unmatched_study,
                matched_away_from_park = ledger_matched_afp, rows_not_study_games = length(extra_pk),
                rows_not_study_games_why = extra_why),
  blocks = list(fit = blocks(fit_s), holdout = blocks(hold_s), with_2020_fit = blocks(c(fit_s, 2020))),
  away_from_park_games = afp_count,
  uncounted_regular_rows = uncounted, pitch_clock_by_game_precision = pc_check,
  holdout_forecast_rows = nrow(h), p0_matches_part1 = p0_ok, c3_rows_equal_c1 = c3_equals_c1,
  games_by_source = src)
writeLines(jsonlite::toJSON(out, auto_unbox = TRUE, digits = 4, pretty = TRUE, dataframe = "rows"), "docs/research/home_advantage_study_checks.json")
bad <- !afp_count$matches_results || !uncounted_ok || !pc_check$json_reproduced || season_mismatch > 0 || !pooled_ok || ledger_agree != ledger_matched || !p0_ok ||
  ledger_matched - ledger_matched_afp != J$part5$rows || length(extra_pk) != ledger_rows_2026 - ledger_matched
if (bad) stop("verification mismatch; see docs/research/home_advantage_study_checks.json")
cat("[INFO] verification passed\n")
