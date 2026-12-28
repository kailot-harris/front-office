# ==============================================================================
# tools/momentum_measures_rederive.R - Independent second derivation (#262)
# Recomputes fit headline RMSEs from docs/research/momentum_measures_events.csv
# without calling any computing function from R/momentum_measures.R.
# ==============================================================================

ev <- utils::read.csv("docs/research/momentum_measures_events.csv", stringsAsFactors = FALSE)
ok <- !is.na(ev$pred_base) & !is.na(ev$pred_ridge) & !is.na(ev$net5_beyond_elo)
n_eval <- sum(ok)
rmse_base <- sqrt(mean((ev$net5_beyond_elo[ok] - ev$pred_base[ok])^2))
rmse_ridge <- sqrt(mean((ev$net5_beyond_elo[ok] - ev$pred_ridge[ok])^2))
rmse_diff <- rmse_base - rmse_ridge

fit_txt <- paste(readLines("docs/research/momentum_measures_fit_results.json", warn = FALSE), collapse = "\n")
r_txt <- gsub("null", "NA", gsub("true", "TRUE", gsub("false", "FALSE",
         gsub("\\{", "list(", gsub("\\}", ")", gsub("\\[", "c(", gsub("\\]", ")",
         gsub('"([^"]+)"\\s*:', "`\\1` =", fit_txt))))))))
fit_json <- eval(parse(text = r_txt))

stopifnot(n_eval == fit_json$primary_fit$n_eval)
stopifnot(abs(rmse_base - fit_json$primary_fit$rmse_base) < 1e-10)
stopifnot(abs(rmse_ridge - fit_json$primary_fit$rmse_ridge) < 1e-10)
stopifnot(abs(rmse_diff - fit_json$primary_fit$rmse_diff) < 1e-10)

cat(sprintf("PASS: second derivation matches fit_results.json (n_eval=%d, rmse_diff=%.6f).\n", n_eval, rmse_diff))
