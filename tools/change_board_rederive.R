# ==============================================================================
# tools/change_board_rederive.R - second derivation for the Change board study (#613)
#
# Path 2. Calls no cb_* function and not the study script. Shares only the loader
# (readRDS + hp_clean_box() from R/hot_players.R) and the constants HP_MIN_LEAGUE_GAMES,
# HP_MIN_MPG, HP_ACTIVE_DAYS, HP_USUAL_GAMES.
#  (a) One night's lists, fixed before any result was seen: season 2023 (2022-23), the 3rd
#      real-order night (first 150-game date + 56 days). Own eligibility, own per-minute
#      rates, own shuffle p (sample.int draws, 2,000 then 200,000 when p < 0.01), own
#      Benjamini-Hochberg. Compared with the committed nightly counts (tested) and the
#      committed listed rows (change_board_listed_real.csv).
#  (b) The headline figures recomputed from the committed CSVs with own code: the primary
#      mean per view (nightly counts), the 3-game-run difference, and the planted dating
#      error median and 90th percentile (planted CSV).
# Usage: HP_BOX_DIR=<box folder> Rscript tools/change_board_rederive.R
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R"); source("R/hot_players.R")
set.seed(613L)
DIR <- "docs/research"
rules <- fromJSON(file.path(DIR, "change_board_rules.json"), simplifyVector = FALSE)
res <- fromJSON(file.path(DIR, "change_board_results.json"), simplifyVector = FALSE)
SEASON <- 2023L; NIGHT_INDEX <- 3L                         # fixed in this script's first commit
FILE <- "player_box_2023.rds"
md5 <- vapply(rules$data_files, `[[`, "", "md5")[vapply(rules$data_files, `[[`, "", "file") == FILE]
path <- file.path(Sys.getenv("HP_BOX_DIR"), FILE)
if (!file.exists(path) || unname(tools::md5sum(path)) != md5) stop("box file missing or md5 differs: ", FILE)
raw <- as.data.frame(readRDS(path)); raw <- raw[raw$season %in% SEASON, , drop = FALSE]
d <- hp_clean_box(raw)

# night
gd <- unique(d[c("game_id", "date")]); per <- table(gd$date)
first <- as.Date(names(per))[which(cumsum(as.integer(per)) >= HP_MIN_LEAGUE_GAMES)[1]]
night <- first + 28L * (NIGHT_INDEX - 1L)

own_p <- function(x, m, n, B) {
  G <- length(x); X <- sum(x); M <- sum(m)
  obs <- abs(sum(x[(G - n + 1):G]) / sum(m[(G - n + 1):G]) - sum(x[1:(G - n)]) / sum(m[1:(G - n)]))
  idx <- vapply(seq_len(B), function(i) sample.int(G, n), integer(n))
  sx <- colSums(matrix(x[idx], n)); sm <- colSums(matrix(m[idx], n))
  ch <- abs(sx / sm - (X - sx) / (M - sm))
  (1 + sum(ch >= obs - 1e-9 * max(obs, 1e-12))) / (1 + B)
}
own_bh <- function(p, q = 0.10) {
  m <- length(p); o <- order(p); ok <- which(p[o] <= seq_len(m) / m * q)
  out <- rep(FALSE, m); if (length(ok)) out[o[seq_len(max(ok))]] <- TRUE
  out
}
past <- d[d$date <= night, ]; past <- past[order(past$id, past$date, past$game_id), ]
games <- split(past, past$id)
stats_ <- unlist(rules$views$stats); windows <- as.integer(unlist(rules$views$windows))
counts <- read.csv(file.path(DIR, "change_board_nightly_counts.csv"), stringsAsFactors = FALSE)
listed <- read.csv(file.path(DIR, "change_board_listed_real.csv"), stringsAsFactors = FALSE, colClasses = c(id = "character"))
views <- list(); t0 <- Sys.time()
for (s in stats_) for (n in windows) {
  rows <- list()
  for (id in names(games)) {
    g <- games[[id]]; G <- nrow(g)
    if (G < n + HP_USUAL_GAMES) next
    rec <- (G - n + 1):G; ear <- 1:(G - n)
    if (mean(g$min[rec]) < HP_MIN_MPG || mean(g$min[ear]) < HP_MIN_MPG || as.integer(night - g$date[G]) > HP_ACTIVE_DAYS) next
    ch <- 36 * (sum(g[[s]][rec]) / sum(g$min[rec]) - sum(g[[s]][ear]) / sum(g$min[ear]))
    p <- own_p(g[[s]], g$min, n, 2000L); if (p < 0.01) p <- own_p(g[[s]], g$min, n, 200000L)
    rows[[id]] <- data.frame(id = id, change36 = ch, p = p, stringsAsFactors = FALSE)
  }
  v <- do.call(rbind, rows); v$listed <- own_bh(v$p)
  st <- counts[counts$run == "real" & counts$season == SEASON & counts$night == as.character(night) & counts$stat == s & counts$window == n, ]
  L1 <- listed[listed$season == SEASON & listed$night == as.character(night) & listed$stat == s & listed$window == n, ]
  L2 <- v[v$listed, ]
  both <- intersect(L1$id, L2$id)
  ch_diff <- if (length(both)) max(abs(L1$change36[match(both, L1$id)] - L2$change36[match(both, L2$id)])) else 0
  only1 <- setdiff(L1$id, L2$id); only2 <- setdiff(L2$id, L1$id)
  views[[length(views) + 1L]] <- list(stat = s, window = n, tested_study = st$tested, tested_rederived = nrow(v),
    listed_study = nrow(L1), listed_rederived = nrow(L2), listed_both = length(both), max_change36_diff = ch_diff,
    only_study = lapply(only1, function(i) list(id = i, p_study = L1$p[L1$id == i], p_rederived = v$p[v$id == i])),
    only_rederived = lapply(only2, function(i) list(id = i, p_rederived = v$p[v$id == i])))
}
tab <- do.call(rbind, lapply(views, function(x) as.data.frame(x[c("stat", "window", "tested_study", "tested_rederived", "listed_study", "listed_rederived", "listed_both", "max_change36_diff")])))
print(tab, row.names = FALSE)

# (b) headline figures from the committed CSVs
s1 <- counts[counts$run == "shuffle1", ]; s3 <- counts[counts$run == "shuffle3", ]
pm <- tapply(s1$listed, paste(s1$stat, s1$window), mean)
k1 <- paste(s1$season, s1$night, s1$stat, s1$window); k3 <- paste(s3$season, s3$night, s3$stat, s3$window)
dd <- s3$listed[match(k1, k3)] - s1$listed
dm <- tapply(dd, paste(s1$stat, s1$window), mean)
pl <- read.csv(file.path(DIR, "change_board_planted.csv"), stringsAsFactors = FALSE)
pl <- pl[pl$listed_dir %in% TRUE, ]
err <- abs(pl$est_games_since - pl$true_games_since)
json_prim <- vapply(res$primary$by_view, function(r) r$mean, 0); names(json_prim) <- vapply(res$primary$by_view, function(r) paste(r$stat, r$window), "")
json_diff <- vapply(res$checks$shuffle3$diff_by_view, function(r) r$diff, 0); names(json_diff) <- vapply(res$checks$shuffle3$diff_by_view, function(r) paste(r$stat, r$window), "")
out <- list(
  path1 = "tools/change_board_study.R: cb_test_view() (cb_eligible, cb_rates, cb_shuffle_p, stats::p.adjust), cb_start(); aggregation in the study script",
  path2 = "tools/change_board_rederive.R: own eligibility, own rates, own_p() (sample.int shuffles), own_bh(); tapply/quantile on the committed CSVs",
  shared = "readRDS() + hp_clean_box() (loader); constants HP_MIN_LEAGUE_GAMES, HP_MIN_MPG, HP_ACTIVE_DAYS, HP_USUAL_GAMES",
  night = list(season = SEASON, night = as.character(night), night_index = NIGHT_INDEX, views = views,
               tested_all_equal = all(tab$tested_study == tab$tested_rederived), listed_study_total = sum(tab$listed_study),
               listed_rederived_total = sum(tab$listed_rederived), listed_both_total = sum(tab$listed_both),
               max_change36_diff = max(tab$max_change36_diff), minutes = round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 1)),
  headlines = list(primary_max_abs_diff = max(abs(pm[names(json_prim)] - json_prim)),
                   shuffle3_max_abs_diff = max(abs(dm[names(json_diff)] - json_diff)),
                   dating_median_csv = stats::median(err), dating_median_json = res$secondary$dating$median_error$estimate,
                   dating_p90_csv = unname(stats::quantile(err, 0.9)), dating_p90_json = res$secondary$dating$p90_error$estimate,
                   dating_listed_csv = length(err), dating_listed_json = res$secondary$dating$listed))
write_json_atomic(out, file.path(DIR, "change_board_rederive.json"), auto_unbox = TRUE, digits = 6, pretty = TRUE)
str(out$headlines)
