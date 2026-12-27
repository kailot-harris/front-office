# ==============================================================================
# Change board stats (NBA_analytics#620): checks added after the independent review
# (docs/research/change_board_stats_review.md, study fix round 1). Added after the run;
# none of them sets or changes a verdict.
#
#   dens      ts_den and usg_den recomputed from the raw box columns with this script's own
#             arithmetic (not cb_box_fields()), over the cleaned row set, against the loader's.
#   shuffle   property check of cbs_shuffle_season() at the study's seed, runs 1 and 3, every
#             season: ids, dates, games and teams unchanged; each player's rows a permutation of
#             their real rows (every box field moved together); run 3 moves whole runs of 3.
#   fixden    property check of cbs_fixed_den() at the study's seed, every season and stat:
#             denominators unchanged; numerator totals per player-season conserved (usg: only the
#             combined numerator fga + 0.44 fta + tov is checked, not fga, fta and tov one by one);
#             whole counts, never negative; FTM <= FTA.
#   counts    listing counts beside the one-in-ten guides (committed nightly counts), worst
#             single-season mean per no-change run, fixed-denominator season-left-out worst,
#             players tested per candidate; the rate hand-check summary.
# The shuffle and fixed-denominator constructions are rebuilt once each (no shuffle p-value,
# no test): the whole script, the counts part included, runs under the shared compute lock and outside the no-run windows.
# Usage: CB_RULES_JSON=<rules> FO_COMPUTE_LOCK=<lock dir> HP_BOX_DIR=<box folder>
#        Rscript tools/change_board_stats_crosscheck.R      (writes docs/research/<name>_crosscheck.json)
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R"); source("R/hot_players.R"); source("R/change_board.R"); source("R/change_board_fields.R")
source("tools/change_board_study_lib.R")
DIR <- "docs/research"
RULES <- cbs_read_rules(cbs_rules_path()); NAME <- RULES$name
SEED <- as.integer(RULES$seed); SEASONS <- as.integer(unlist(RULES$seasons)); STATS <- unlist(RULES$views$stats)
LOCK <- cbs_lock_path()
with_lock(LOCK, label = paste0(NAME, "_crosscheck"), {   # the whole script, counts included, under the lock (owner 2026-12-24)
cbs_refuse_in_window(cbs_schedule(RULES))   # inside the lock, as in the other study scripts: a held lock refuses first, on any clock
data <- cbs_load_seasons(RULES, SEASONS)$seasons
files <- vapply(RULES$data_files, `[[`, "", "file")
box <- Sys.getenv(RULES$data_dir_env)
dens <- list(); shuf <- list(); fix <- list()
for (s in SEASONS) {
  d <- data[[as.character(s)]]
  # ---- dens: own arithmetic on the raw columns ----
  f <- file.path(box, if (s >= 2024L) files[grep("2024_2026", files)] else sprintf("player_box_%d.rds", s))
  raw <- as.data.frame(readRDS(f)); raw <- raw[raw$season %in% s, , drop = FALSE]
  at <- match(paste(d$game_id, d$id), paste(as.character(raw$game_id), as.character(raw$athlete_id)))
  fga <- as.numeric(raw$field_goals_attempted[at]); fta <- as.numeric(raw$free_throws_attempted[at])
  tov <- as.numeric(raw$turnovers[at]); mins <- as.numeric(raw$minutes[at])
  plays <- fga + 0.44 * fta + tov; k <- paste(d$game_id, d$team)
  tp <- tapply(plays, k, sum); tm <- tapply(mins, k, sum)
  own_usg <- as.vector(ifelse(tm[k] < 200, NA_real_, tp[k] * mins / (tm[k] / 5)))   # 200: the board's team-minute floor, typed here
  own_ts <- 2 * (fga + 0.44 * fta)
  dens[[length(dens) + 1L]] <- data.frame(season = s, rows = nrow(d), ts_max_diff = max(abs(own_ts - d$ts_den)),
    usg_max_diff = max(abs(own_usg - d$usg_den), na.rm = TRUE), usg_na_same = identical(is.na(own_usg), is.na(d$usg_den)),
    usg_na_rows = sum(is.na(d$usg_den)))
  # ---- shuffle property check ----
  cols <- intersect(CBS_BOX_COLS, names(d))
  base <- d[order(d$id, d$date, d$game_id), , drop = FALSE]; rownames(base) <- NULL
  sig0 <- do.call(paste, c(lapply(base[cols], function(x) format(x, digits = 15)), sep = "|"))
  for (run in c(1L, 2L)) {
    sh <- cbs_shuffle_season(d, run, s, SEED)
    sig1 <- do.call(paste, c(lapply(sh[cols], function(x) format(x, digits = 15)), sep = "|"))
    keys_same <- identical(sh[c("id", "date", "game_id", "team")], base[c("id", "date", "game_id", "team")])
    perm_ok <- TRUE; runs_ok <- TRUE; moved <- 0L; players <- 0L
    for (ix in split(seq_len(nrow(base)), base$id)) {
      players <- players + 1L
      a <- sig0[ix]; b <- sig1[ix]
      if (!identical(sort(a), sort(b))) perm_ok <- FALSE
      if (!identical(a, b)) moved <- moved + 1L
      if (run == 2L) {                       # b must be the real runs of 3, whole, in some order
        blocks <- split(a, ceiling(seq_along(a) / 3)); used <- rep(FALSE, length(blocks)); pos <- 1L
        while (pos <= length(b) && runs_ok) {
          hit <- which(!used & vapply(blocks, function(z) pos + length(z) - 1L <= length(b) && identical(z, b[pos:(pos + length(z) - 1L)]), TRUE))[1]
          if (is.na(hit)) runs_ok <- FALSE else { used[hit] <- TRUE; pos <- pos + length(blocks[[hit]]) }
        }
      }
    }
    shuf[[length(shuf) + 1L]] <- data.frame(season = s, run = if (run == 1L) "shuffle1" else "shuffle3", players = players,
      players_reordered = moved, keys_unchanged = keys_same, each_player_a_permutation = perm_ok,
      whole_runs_of_3 = if (run == 2L) runs_ok else NA)
  }
  # ---- fixed-denominator property check ----
  fd <- cbs_fixed_den(d, s, SEED, STATS)
  for (st in STATS) {
    def <- CB_STAT_DEFS[[st]]; x <- fd[[st]]
    den_same <- identical(x[[def$den]], base[[def$den]]) && identical(x[cols[cols != def$num]], base[cols[cols != def$num]])
    n0 <- base[[def$num]]; n1 <- x[[def$num]]; ok <- !is.na(n0) & !is.na(base[[def$den]])
    tot0 <- tapply(n0[ok], base$id[ok], sum); tot1 <- tapply(n1[ok], base$id[ok], sum)
    fix[[length(fix) + 1L]] <- data.frame(season = s, stat = st, denominators_unchanged = den_same,
      na_kept = identical(is.na(n0), is.na(n1)),
      max_total_diff = if (st == "ft_pct") NA_real_ else max(abs(tot1 - tot0)),
      ft_pooled_made_real = if (st == "ft_pct") sum(n0[ok]) else NA_real_, ft_pooled_made_drawn = if (st == "ft_pct") sum(n1[ok]) else NA_real_,
      whole_counts = if (st == "usg") NA else all(abs(n1[ok] - round(n1[ok])) < 1e-9),
      negative = sum(n1[ok] < 0), ftm_above_fta = if (st == "ft_pct") sum(n1[ok] > x$fta[ok]) else NA_integer_)
  }
  cat(format(Sys.time(), "%H:%M:%S"), "season", s, "checked\n")
}
out <- list(dens = do.call(rbind, dens), shuffle = do.call(rbind, shuf), fixden = do.call(rbind, fix))

# ---- counts from the committed files (no box data) ----
res <- fromJSON(file.path(DIR, paste0(NAME, "_results.json")), simplifyVector = TRUE)
nc <- read.csv(file.path(DIR, paste0(NAME, "_nightly_counts.csv")), stringsAsFactors = FALSE)
nc$night <- as.character(nc$night); real_nights <- unique(paste(nc$season, nc$night)[nc$run == "real"])
nc$m <- ifelse(is.na(nc$min_attempts), "", paste0(" m", nc$min_attempts)); nc$key <- paste0(nc$stat, " ", nc$window, nc$m)
paired <- nc[paste(nc$season, nc$night) %in% real_nights, ]
cnt <- function(run) tapply(paired$listed[paired$run == run], paired$key[paired$run == run], sum)
cr <- cnt("real"); cs <- cnt("shuffle1"); cf <- cnt("fixden")
keys <- res$primary$by_view$key
counts <- data.frame(key = keys, real = as.integer(cr[keys]), shuffled = as.integer(cs[keys]), fixden = as.integer(cf[keys]),
                     nights = length(real_nights), rate = res$primary$by_view$stat %in% c("ft_pct", "ts_pct"))
counts$tested_real_mean <- res$secondary$real$by_view$mean_tested
rate <- counts[counts$rate, ]
worst <- do.call(rbind, lapply(c("shuffle1", "shuffle3", "fixden"), function(run) {
  x <- nc[nc$run == run, ]; m <- aggregate(listed ~ key + season, x, mean); i <- which.max(m$listed)
  data.frame(run = run, mean = m$listed[i], view = m$key[i], season = m$season[i]) }))
slo <- res$checks$season_left_out$rows; fsl <- slo[slo$run == "fixden", ]
# #613's real-order nights against this run's, for the views both studies test (same nights expected;
# the board's path for these views should be unchanged).
old <- file.path(DIR, "change_board_nightly_counts.csv")
rerun613 <- if (file.exists(old)) {
  o <- read.csv(old, stringsAsFactors = FALSE); o$night <- as.character(o$night)
  o <- o[o$run == "real", ]; n <- nc[nc$run == "real" & is.na(nc$min_attempts), ]
  sv <- unique(paste(o$stat, o$window)); n <- n[paste(n$stat, n$window) %in% sv, ]
  m <- merge(o[c("season", "night", "stat", "window", "tested", "listed")], n[c("season", "night", "stat", "window", "tested", "listed")],
             by = c("season", "night", "stat", "window"), suffixes = c("_613", "_620"))
  by <- do.call(rbind, lapply(split(m, paste(m$stat, m$window)), function(z) data.frame(view = paste(z$stat[1], z$window[1]),
    nights = nrow(z), tested_equal_nights = sum(z$tested_613 == z$tested_620), listed_613 = sum(z$listed_613), listed_620 = sum(z$listed_620))))
  list(views = nrow(by), nights_613 = length(unique(paste(o$season, o$night))), nights_620 = length(real_nights),
       nights_matched = length(unique(paste(m$season, m$night))), all_tested_equal = all(m$tested_613 == m$tested_620),
       no_change_nights_same = setequal(unique(paste(read.csv(old)$season, read.csv(old)$night)[read.csv(old)$run == "shuffle1"]),
                                        unique(paste(nc$season, nc$night)[nc$run == "shuffle1"])),
       by_view = by) } else NULL
# Run log entries the review asked for (from git and the file system, not typed).
g <- function(...) system2("git", c(...), stdout = TRUE)
smoke <- file.path("cache", paste0(NAME, "_smoke_full"), paste0(NAME, "_addendum.json"))
run_log <- list(
  board_guard = paste0("R/change_board.R changed after the rules commit, before any run: ",
                       g("log", "-1", shQuote("--format=%h at %ad: %s"), "--date=format:%H:%M", "74612bb4"),
                       " (an input guard on min_den and a comment; nothing changes for valid input; no amendment recorded it)"),
  smoke_addendum = if (file.exists(smoke)) paste0("tools/change_board_addendum.R on the made-up full-scale seasons wrote ", smoke, " at ",
                       format(file.mtime(smoke), "%H:%M:%S"), ", during the real run and outside the lock (light, made-up data only)") else "not found",
  real_run = paste0("real run at ", substr(res$audit$source_commit, 1, 8), ": ", res$audit$runtime_minutes, " minutes, through the lock"))
hr <- file.path(DIR, paste0(NAME, "_handcheck_rate.csv"))
hrc <- if (file.exists(hr)) { h <- read.csv(hr, stringsAsFactors = FALSE)
  list(drawn = nrow(h), correct = sum(h$verdict == "correct"), wrong = sum(h$verdict == "wrong"), unclear = sum(h$verdict == "unclear"),
       ft_rows = sum(grepl("\\|ft_pct\\|", h$row_id)), ts_rows = sum(grepl("\\|ts_pct\\|", h$row_id))) } else NULL
dn <- out$dens; sh <- out$shuffle; fx <- out$fixden
summary <- list(
  dens = list(ts_max_diff = max(dn$ts_max_diff), usg_max_diff = max(dn$usg_max_diff), usg_na_same = all(dn$usg_na_same),
              rows = sum(dn$rows), seasons = nrow(dn)),
  shuffle = list(seasons_runs = nrow(sh), keys_unchanged = all(sh$keys_unchanged), all_permutations = all(sh$each_player_a_permutation),
                 whole_runs_of_3 = all(sh$whole_runs_of_3[sh$run == "shuffle3"]),
                 share_reordered = sum(sh$players_reordered) / sum(sh$players)),
  fixden = list(cases = nrow(fx), denominators_unchanged = all(fx$denominators_unchanged), na_kept = all(fx$na_kept),
                max_total_diff = max(fx$max_total_diff, na.rm = TRUE), whole_counts = all(fx$whole_counts, na.rm = TRUE),
                negative = sum(fx$negative), ftm_above_fta = sum(fx$ftm_above_fta, na.rm = TRUE),
                ft_made_real = sum(fx$ft_pooled_made_real, na.rm = TRUE), ft_made_drawn = sum(fx$ft_pooled_made_drawn, na.rm = TRUE)),
  rate_pooled = list(real = sum(rate$real), shuffled = sum(rate$shuffled), fixden = sum(rate$fixden), tests = nrow(rate),
                     max_real = max(rate$real), max_shuffled = max(rate$shuffled)),
  counts = counts, worst_season_mean = worst,
  fixden_season_left_out = list(worst_mean = max(fsl$mean), worst_family_high = max(fsl$family_high), failing = sum(!fsl$pass)),
  handcheck_rate = hrc, rerun_613 = rerun613, run_log = run_log,
  primary_tested_only = list(max_mean = max(tapply(nc$listed[nc$run == "shuffle1" & nc$tested > 0], nc$key[nc$run == "shuffle1" & nc$tested > 0], mean))))
write_json_atomic(list(note = "checks added after the independent review (study fix round 1); none sets or changes a verdict",
                       summary = summary, dens_by_season = dn, shuffle_by_season = sh, fixden_by_case = fx),
                  file.path(DIR, paste0(NAME, "_crosscheck.json")), auto_unbox = TRUE, pretty = TRUE, digits = NA, na = "null")
str(summary[c("dens", "shuffle", "fixden", "rate_pooled", "fixden_season_left_out", "handcheck_rate", "rerun_613", "run_log", "primary_tested_only")]); print(worst)
})
