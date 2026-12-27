# ==============================================================================
# tools/change_board_rederive.R - second derivation for the Change board studies (#613, #620)
#
# Which study: env CB_RULES_JSON (default docs/research/change_board_rules.json, #613); files
# are prefixed with the rules' `name`.
# Path 2. Calls no cb_* board function (cb_eligible, cb_rates, cb_shuffle_p, cb_test_view,
# cb_start) and not the study script. Shares only the loader (readRDS + hp_clean_box() from
# R/hot_players.R, and for #620 cb_box_fields() from R/change_board_fields.R, which adds the
# box fields) and the constants HP_MIN_LEAGUE_GAMES, HP_MIN_MPG, HP_ACTIVE_DAYS, HP_USUAL_GAMES.
# Stat definitions come from the rules' `definitions` (per-36 on minutes when absent, #613).
#  (a) One night's lists, fixed in the rules before any result was seen (#620 rules `rederive`;
#      #613: season 2023, the 3rd real-order night = first 150-game date + 56 days). Own
#      eligibility (usable games, den sums > 0 and >= the minimum in both stretches), own rates,
#      own shuffle p (sample.int draws, 2,000 then 200,000 when p < 0.01; a draw whose recent or
#      earlier side holds no game with den > 0 is a hit), own Benjamini-Hochberg. Compared with
#      the committed nightly counts (tested) and the committed listed rows.
#  (b) The headline figures recomputed from the committed CSVs with own code: the primary mean per
#      view, the 3-game-run difference, and the planted dating error median and 90th percentile.
# Refuses to start (before reading any file) when FO_COMPUTE_LOCK is unset or its lock is held,
# or inside a no-run window; the whole computation runs under with_lock().
# Lock (owner's rules, rules Amendment 3): FO_COMPUTE_LOCK names the shared lock folder; keep the
#   path out of every tracked file. Not acquired -> the script stops (non-zero), no retry. It is
#   released on a normal end, an error, a window stop and Ctrl-C; a hard kill (taskkill /f, power
#   loss) leaves it in place: report such a lock to the owner, never clear it.
# Usage: CB_RULES_JSON=<rules> FO_COMPUTE_LOCK=<lock dir> HP_BOX_DIR=<box folder> Rscript tools/change_board_rederive.R
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R"); source("R/hot_players.R"); source("R/change_board_fields.R")
DIR <- "docs/research"
RULES_JSON <- { p <- Sys.getenv("CB_RULES_JSON"); if (nzchar(p)) p else file.path(DIR, "change_board_rules.json") }
rules <- fromJSON(RULES_JSON, simplifyVector = FALSE)
NAME <- rules$name
# Run safety (fix round 1): the shared compute lock and the no-run windows, before any file is read.
# Only the lock and window helpers of the study library are used; no cb_* board function is called.
source("tools/change_board_study_lib.R")
LOCK <- cbs_lock_path()                                 # stops if FO_COMPUTE_LOCK is unset
with_lock(LOCK, label = paste0(NAME, "_rederive"), {
cbs_refuse_in_window(cbs_schedule(rules))   # inside the lock, as in the other study scripts: a held lock refuses first, on any clock
set.seed(as.integer(rules$seed))
res <- fromJSON(file.path(DIR, paste0(NAME, "_results.json")), simplifyVector = FALSE)
SEASON <- if (!is.null(rules$rederive$season)) as.integer(rules$rederive$season) else 2023L          # #613: fixed in this script's first commit
NIGHT_INDEX <- if (!is.null(rules$rederive$real_night_index)) as.integer(rules$rederive$real_night_index) else 3L
ATTEMPT_DEN <- c(ft_pct = 1, ts_pct = 2)     # typed here: ts_den = 2 x (FGA + 0.44 FTA), one attempt = FGA + 0.44 FTA
stats_ <- unlist(rules$views$stats); windows <- as.integer(unlist(rules$views$windows))
defs <- lapply(stats::setNames(stats_, stats_), function(s) {
  x <- rules$definitions[[s]]; if (is.null(x)) list(num = s, den = "min", scale = 36) else list(num = x$num, den = x$den, scale = as.numeric(x$scale)) })
cands <- list(); for (s in unlist(rules$minimums$stats)) cands[[s]] <- as.numeric(unlist(rules$minimums$candidates_attempts))

FILE <- vapply(rules$data_files, `[[`, "", "file"); md5 <- vapply(rules$data_files, `[[`, "", "md5")
FILE_I <- if (SEASON >= 2024L) grep("2024_2026", FILE) else match(sprintf("player_box_%d.rds", SEASON), FILE)
path <- file.path(Sys.getenv("HP_BOX_DIR"), FILE[FILE_I])
if (!file.exists(path) || unname(tools::md5sum(path)) != md5[FILE_I]) stop("box file missing or md5 differs: ", FILE[FILE_I])
raw <- as.data.frame(readRDS(path)); raw <- raw[raw$season %in% SEASON, , drop = FALSE]
d <- hp_clean_box(raw)
if (any(vapply(defs, function(x) !all(c(x$num, x$den) %in% names(d)), logical(1))))
  d <- withCallingHandlers(cb_box_fields(raw, d), warning = function(w) if (grepl("team minutes under", conditionMessage(w), fixed = TRUE)) invokeRestart("muffleWarning"))

# night
gd <- unique(d[c("game_id", "date")]); per <- table(gd$date)
first <- as.Date(names(per))[which(cumsum(as.integer(per)) >= HP_MIN_LEAGUE_GAMES)[1]]
night <- first + 28L * (NIGHT_INDEX - 1L)

own_p <- function(x, m, n, B) {
  G <- length(x); X <- sum(x); M <- sum(m); P0 <- sum(m > 0)
  obs <- abs(sum(x[(G - n + 1):G]) / sum(m[(G - n + 1):G]) - sum(x[1:(G - n)]) / sum(m[1:(G - n)]))
  idx <- vapply(seq_len(B), function(i) sample.int(G, n), integer(n))
  sx <- colSums(matrix(x[idx], n)); sm <- colSums(matrix(m[idx], n)); sp <- colSums(matrix((m > 0)[idx], n))
  ch <- abs(sx / sm - (X - sx) / (M - sm))
  hit <- sp == 0 | sp == P0 | !is.finite(ch) | ch >= obs - 1e-9 * max(obs, 1e-12)
  (1 + sum(hit)) / (1 + B)
}
own_bh <- function(p, q = 0.10) {
  m <- length(p); o <- order(p); ok <- which(p[o] <= seq_len(m) / m * q)
  out <- rep(FALSE, m); if (length(ok)) out[o[seq_len(max(ok))]] <- TRUE
  out
}
counts <- read.csv(file.path(DIR, paste0(NAME, "_nightly_counts.csv")), stringsAsFactors = FALSE)
listed <- read.csv(file.path(DIR, paste0(NAME, "_listed_real.csv")), stringsAsFactors = FALSE, colClasses = c(id = "character"))
if (!"change" %in% names(listed)) listed$change <- listed$change36             # #613 CSV column name
if (!"min_attempts" %in% names(counts)) counts$min_attempts <- NA_real_
if (!"min_attempts" %in% names(listed)) listed$min_attempts <- NA_real_
same_min <- function(x, a) if (is.na(a)) is.na(x) else x %in% a
views <- list(); t0 <- Sys.time()
for (s in stats_) for (n in windows) {
  df <- defs[[s]]
  past <- d[d$date <= night & !is.na(d[[df$num]]) & !is.na(d[[df$den]]), ]; past <- past[order(past$id, past$date, past$game_id), ]
  games <- split(past, past$id)
  base <- list()
  for (id in names(games)) {
    g <- games[[id]]; G <- nrow(g)
    if (G < n + HP_USUAL_GAMES) next
    rec <- (G - n + 1):G; ear <- 1:(G - n)
    if (mean(g$min[rec]) < HP_MIN_MPG || mean(g$min[ear]) < HP_MIN_MPG || as.integer(night - g$date[G]) > HP_ACTIVE_DAYS) next
    dr <- sum(g[[df$den]][rec]); de <- sum(g[[df$den]][ear])
    if (dr <= 0 || de <= 0) next
    base[[id]] <- list(g = g, dr = dr, de = de, ch = df$scale * (sum(g[[df$num]][rec]) / dr - sum(g[[df$num]][ear]) / de))
  }
  for (a in if (is.null(cands[[s]])) NA_real_ else cands[[s]]) {
    md <- if (is.na(a)) 0 else a * ATTEMPT_DEN[[s]]
    rows <- list()
    for (id in names(base)) {
      b <- base[[id]]; if (b$dr < md || b$de < md) next
      p <- own_p(b$g[[df$num]], b$g[[df$den]], n, 2000L); if (p < 0.01) p <- own_p(b$g[[df$num]], b$g[[df$den]], n, 200000L)
      rows[[id]] <- data.frame(id = id, change = b$ch, p = p, stringsAsFactors = FALSE)
    }
    v <- if (length(rows)) do.call(rbind, rows) else data.frame(id = character(), change = numeric(), p = numeric())
    v$listed <- if (nrow(v)) own_bh(v$p) else logical()
    st <- counts[counts$run == "real" & counts$season == SEASON & counts$night == as.character(night) & counts$stat == s & counts$window == n &
                 same_min(counts$min_attempts, a), ]
    L1 <- listed[listed$season == SEASON & listed$night == as.character(night) & listed$stat == s & listed$window == n & same_min(listed$min_attempts, a), ]
    L2 <- v[v$listed, ]
    both <- intersect(L1$id, L2$id)
    ch_diff <- if (length(both)) max(abs(L1$change[match(both, L1$id)] - L2$change[match(both, L2$id)])) else 0
    only1 <- setdiff(L1$id, L2$id); only2 <- setdiff(L2$id, L1$id)
    views[[length(views) + 1L]] <- list(stat = s, window = n, min_attempts = a, tested_study = if (nrow(st)) st$tested else NA_integer_,
      tested_rederived = nrow(v), listed_study = nrow(L1), listed_rederived = nrow(L2), listed_both = length(both), max_change_diff = ch_diff,
      only_study = lapply(only1, function(i) list(id = i, p_study = L1$p[L1$id == i], p_rederived = v$p[v$id == i])),
      only_rederived = lapply(only2, function(i) list(id = i, p_rederived = v$p[v$id == i])))
  }
}
tab <- do.call(rbind, lapply(views, function(x) as.data.frame(x[c("stat", "window", "min_attempts", "tested_study", "tested_rederived", "listed_study",
                                                                   "listed_rederived", "listed_both", "max_change_diff")])))
print(tab, row.names = FALSE)

# (b) headline figures from the committed CSVs
vkey <- function(stat, window, a) { a <- rep_len(a, length(stat)); ifelse(is.na(a), paste(stat, window), paste0(stat, " ", window, " m", a)) }
s1 <- counts[counts$run == "shuffle1", ]; s3 <- counts[counts$run == "shuffle3", ]
k1 <- vkey(s1$stat, s1$window, s1$min_attempts)
pm <- tapply(s1$listed, k1, mean)
n1 <- paste(s1$season, s1$night, k1); n3 <- paste(s3$season, s3$night, vkey(s3$stat, s3$window, s3$min_attempts))
dd <- s3$listed[match(n1, n3)] - s1$listed
dm <- tapply(dd, k1, mean)
pl <- read.csv(file.path(DIR, paste0(NAME, "_planted.csv")), stringsAsFactors = FALSE)
pl <- pl[pl$listed_dir %in% TRUE, ]
err <- abs(pl$est_games_since - pl$true_games_since)
jkey <- function(r) vkey(r$stat, r$window, if (is.null(r$min_attempts)) NA_real_ else r$min_attempts)
json_prim <- vapply(res$primary$by_view, function(r) r$mean, 0); names(json_prim) <- vapply(res$primary$by_view, jkey, "")
json_diff <- vapply(res$checks$shuffle3$diff_by_view, function(r) r$diff, 0); names(json_diff) <- vapply(res$checks$shuffle3$diff_by_view, jkey, "")
dat <- if (!is.null(res$secondary$dating$pooled)) res$secondary$dating$pooled$all else res$secondary$dating
out <- list(
  path1 = "tools/change_board_study.R: cb_test_view() (cb_eligible, cb_usable, cb_rates, cb_shuffle_p, stats::p.adjust), cb_start(); aggregation in the study script",
  path2 = "tools/change_board_rederive.R: own eligibility, own rates, own_p() (sample.int shuffles), own_bh(); tapply/quantile on the committed CSVs",
  shared = "readRDS() + hp_clean_box() + cb_box_fields() (loader); constants HP_MIN_LEAGUE_GAMES, HP_MIN_MPG, HP_ACTIVE_DAYS, HP_USUAL_GAMES; stat definitions read from the rules",
  night = list(season = SEASON, night = as.character(night), night_index = NIGHT_INDEX, views = views,
               tested_all_equal = all(tab$tested_study == tab$tested_rederived, na.rm = FALSE), listed_study_total = sum(tab$listed_study),
               listed_rederived_total = sum(tab$listed_rederived), listed_both_total = sum(tab$listed_both),
               max_change_diff = max(tab$max_change_diff), minutes = round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 1)),
  headlines = list(primary_max_abs_diff = max(abs(pm[names(json_prim)] - json_prim)),
                   shuffle3_max_abs_diff = max(abs(dm[names(json_diff)] - json_diff)),
                   dating_median_csv = stats::median(err), dating_median_json = dat$median_error$estimate,
                   dating_p90_csv = unname(stats::quantile(err, 0.9)), dating_p90_json = dat$p90_error$estimate,
                   dating_listed_csv = length(err), dating_listed_json = dat$listed))
write_json_atomic(out, file.path(DIR, paste0(NAME, "_rederive.json")), auto_unbox = TRUE, digits = 6, na = "null", pretty = TRUE)
str(out$headlines)
})
