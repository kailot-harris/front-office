# Rehearsal of the holdout load, score and save steps on 2022-23 and 2023-24, seasons already scored in the earlier study. Reads no holdout season. BT637 = data folder.
# First run from the scratch folder before the holdout was scored; committed and rerun after the independent review asked for the evidence.
x <- readLines("tools/overconfidence_holdout.R"); i <- grep('^if \\(a == "--fit"\\)', x)[1]; y <- x[seq_len(i - 1)]; y <- sub("a <- commandArgs(TRUE)", 'a <- "--score"', y, fixed = TRUE); eval(parse(text = y))
g <- function(set) { d <- load1(2023:2024, set, OLD, oc_prepare); d$season <- d$season + 2L; d }
r <- ho_score(g("daily"), g("weekly"), n_boot = 200); fc <- r$forecasts; r$forecasts <- NULL; t <- tempfile(); write_csv_atomic(fc, t, row.names = FALSE); write_json_atomic(r, t, pretty = TRUE, auto_unbox = TRUE, digits = 8)
e <- fromJSON("docs/research/overconfidence_fix/results.json")$parts; m <- r$parts
for (k in 1:2) cat(c("2022-23", "2023-24")[k], "same log-loss as the committed study:", isTRUE(all.equal(m$log_loss[m$part == oc_label(2024 + k)], c(e$log_loss[e$part == c("2022-23", "2023-24")[k] & e$fix == "now"], e$log_loss[e$part == c("2022-23", "2023-24")[k] & e$fix == "update"]), tolerance = 1e-6)), "\n")
cat("checks", length(unique(r$intervals$check)), "rows", nrow(r$intervals), "missing values", sum(is.na(r$intervals$lo)), sum(is.na(m$log_loss)), "blocks", unique(r$intervals$blocks), "\n"); str(r$passes); str(fromJSON(t)$verdict)
