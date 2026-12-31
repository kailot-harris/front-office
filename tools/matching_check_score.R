# Matching check (NBA_analytics#637, step 2): compare rebuilt with logged forecasts. No results are read.
# Usage, from the repo root: Rscript tools/matching_check_score.R --out <replay dir>
suppressPackageStartupMessages(library(jsonlite)); source("tools/matching_check_lib.R")
a <- commandArgs(TRUE); OUT <- a[match("--out", a) + 1]
R <- fromJSON("docs/research/matching_check_rules.json"); set.seed(R$seed)
LOG <- file.path(mc_folder("NBA_STUDY_PRIMARY"), "cache/prediction_accuracy_log.rds")
if (unname(tools::md5sum(LOG)) != R$data_files$md5[1]) stop("the forecast log changed since the rules were written")
L <- as.data.frame(readRDS(LOG)); L <- L[L$log_source == "LOGGED_PREGAME", setdiff(names(L), MC_OUTCOMES)]
L$batch <- format(as.POSIXct(L$prediction_timestamp), "%Y-%m-%d", tz = "America/New_York")
z0 <- function(x) ifelse(is.na(x), 0, x)
hc <- ifelse(is.na(L$comp_home_court), MC_HOME_COURT, L$comp_home_court)
L$p <- L$predicted_home_win_prob
L$gap <- ifelse(is.na(L$predicted_margin), mc_implied_gap(L$p), L$predicted_margin - hc - z0(L$comp_schedule))
boot <- function(x, y) {
  ix <- split(seq_len(nrow(x)), x$batch)
  m <- replicate(R$n_boot, { i <- unlist(ix[sample(length(ix), replace = TRUE)]); unlist(mc_compare(x[i, ], y[i, ])[c("abs_pp", "home_pp", "fav_pp", "gap_ratio")]) })
  apply(m, 1, quantile, c(.025, .975))
}
res <- list(); per <- list()
for (v in c("games", "best")) {
  r <- do.call(rbind, lapply(R$batches$date, function(d) readRDS(file.path(OUT, sprintf("rebuilt_%s_%s.rds", v, d)))))
  r <- r[match(L$game_id, r$game_id), ]; stopifnot(identical(r$game_id, L$game_id), identical(r$home_team, L$home_team))
  late <- L$batch >= "2026-10-27"
  for (g in list(list("all", rep(TRUE, nrow(L))), list("projector", late), list("october_slate", !late))) {
    k <- g[[2]]; o <- mc_compare(L[k, ], r[k, ]); ci <- boot(L[k, ], r[k, ])
    o <- cbind(rosters = v, games = g[[1]], o, blocks = length(unique(L$batch[k])))
    for (m in colnames(ci)) { o[[paste0(m, "_lo")]] <- ci[1, m]; o[[paste0(m, "_hi")]] <- ci[2, m] }
    res[[length(res) + 1]] <- o
  }
  for (b in R$batches$date) { k <- L$batch == b; per[[length(per) + 1]] <- cbind(rosters = v, batch = b, mc_compare(L[k, ], r[k, ])) }
  write.csv(data.frame(L[, c("batch", "game_id", "game_date", "home_team", "away_team")], live_p = L$p, rebuilt_p = r$p, live_gap = L$gap, rebuilt_gap = r$gap),
            file.path(OUT, paste0("pairs_", v, ".csv")), row.names = FALSE)
}
res <- do.call(rbind, res); per <- do.call(rbind, per)
write_json(list(settings = R[c("skill", "issue", "seed", "limits")], source_commit = system2("git", c("rev-parse", "HEAD"), stdout = TRUE), summary = res, per_batch = per),
           file.path(OUT, "matching_check_results.json"), digits = 6, pretty = TRUE, auto_unbox = TRUE)
num <- function(d) { i <- vapply(d, is.double, TRUE); d[i] <- lapply(d[i], round, 2); d }
print(num(res), row.names = FALSE); print(num(per[, c("rosters", "batch", "n", "abs_pp", "home_pp", "fav_pp", "gap_live", "gap_ratio", "pass")]), row.names = FALSE)
