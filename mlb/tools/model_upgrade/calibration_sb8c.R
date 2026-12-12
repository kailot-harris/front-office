# SB-8c calibration comparison (#226). Research only.
#
# Reads the saved out-of-sample predictions in cache/model_upgrade/sb8c_games.rds
# (written by evaluate_sb8c.R) and compares calibration across every candidate.
# No backtest is rerun and no model is refit.
#
#   Rscript tools/model_upgrade/calibration_sb8c.R
#
# Writes docs/research/model_upgrade_sb8c_calibration.md (plus a JSON copy if jsonlite
# is installed) and a reliability-diagram PNG.

suppressWarnings(suppressMessages({ has_json <- requireNamespace("jsonlite", quietly = TRUE) }))
G <- readRDS(file.path("cache", "model_upgrade", "sb8c_games.rds"))
set.seed(226)

MODELS <- c("home record" = "p_record", "production" = "p_prod", "Test A" = "p_A", "1 pitcher prior" = "p_1",
            "2 tuned settings" = "p_2", "4 runs model" = "p_4", "5 Marcel seed" = "p_5",
            "5 carry-regression" = "p_5c", "6 stack" = "p_6")
SPLITS <- list(regular = G$game_type == "R", "Mar-May" = G$split == "mar_may",
               "Jun on" = G$split == "jun_on", postseason = G$split == "postseason")
N_BOOT <- 1000L

clip <- function(p) pmin(pmax(p, 1e-4), 1 - 1e-4)
calib <- function(p, y) { x <- qlogis(clip(p)); cf <- coef(glm(y ~ x, family = binomial)); unname(cf) }
# Murphy decomposition over 10 equal-count bins: Brier ~= REL - RES + UNC.
murphy <- function(p, y, bins = 10) {
  b <- cut(p, unique(quantile(p, seq(0, 1, length.out = bins + 1))), include.lowest = TRUE)
  n <- tapply(y, b, length); pb <- tapply(p, b, mean); ob <- tapply(y, b, mean); ybar <- mean(y)
  c(rel = sum(n * (pb - ob)^2) / length(y), res = sum(n * (ob - ybar)^2) / length(y), unc = ybar * (1 - ybar),
    ece = sum(n * abs(pb - ob)) / length(y)) }
# Fixed-width probability bins so every model is read on the same scale.
BREAKS <- c(0, 0.35, 0.40, 0.45, 0.50, 0.55, 0.60, 0.65, 1)
rel_table <- function(p, y) {
  b <- cut(p, BREAKS, include.lowest = TRUE, right = FALSE)
  data.frame(bin = levels(b), n = as.vector(table(b)), mean_p = as.vector(tapply(p, b, mean)),
             observed = as.vector(tapply(y, b, mean))) }

metrics <- function(p, y) {
  cb <- calib(p, y); m <- murphy(p, y)
  boot <- replicate(N_BOOT, { i <- sample.int(length(y), replace = TRUE); calib(p[i], y[i]) })
  list(n = length(y), brier = mean((p - y)^2), mean_p = mean(p), observed = mean(y),
       in_the_large = mean(p) - mean(y), intercept = cb[1], slope = cb[2],
       intercept_ci = unname(quantile(boot[1, ], c(.025, .975))), slope_ci = unname(quantile(boot[2, ], c(.025, .975))),
       reliability = m[["rel"]], resolution = m[["res"]], uncertainty = m[["unc"]], ece = m[["ece"]],
       sharpness_sd = sd(p)) }

res <- list(); rel <- list(); seas <- list()
for (s in names(SPLITS)) for (m in names(MODELS)) {
  i <- SPLITS[[s]]; res[[s]][[m]] <- metrics(G[[MODELS[[m]]]][i], G$home_won[i])
  if (s %in% c("regular", "postseason")) rel[[s]][[m]] <- rel_table(G[[MODELS[[m]]]][i], G$home_won[i]) }
for (yr in sort(unique(G$season))) for (m in names(MODELS)) {
  i <- G$game_type == "R" & G$season == yr; cb <- calib(G[[MODELS[[m]]]][i], G$home_won[i])
  seas[[m]] <- rbind(seas[[m]], data.frame(season = yr, intercept = cb[1], slope = cb[2],
                                           in_the_large = mean(G[[MODELS[[m]]]][i]) - mean(G$home_won[i]))) }

# ---- write-up ---------------------------------------------------------------------
f3 <- function(x) sprintf("%+.3f", x); f2 <- function(x) sprintf("%.2f", x)
out <- c("# SB-8c calibration comparison (#226)", "",
  "Research only. Built from the saved out-of-sample predictions of the SB-8c run",
  "(`cache/model_upgrade/sb8c_games.rds`); no backtest was rerun and nothing was refit.",
  "Every prediction is walk-forward: each test season uses only fits from earlier seasons.",
  "Test seasons 2018, 2019, 2021-2026; regular season n = 19,435, postseason n = 318.", "",
  "How to read it:", "",
  "- **Intercept / slope**: logistic fit of the result on the model's log-odds. Perfect is 0 / 1.",
  "  Intercept > 0 means the model under-rates home teams; slope < 1 means its probabilities are too extreme,",
  "  slope > 1 too timid. 95% game-level bootstrap intervals in brackets.",
  "- **Bias**: mean forecast minus home win rate (calibration-in-the-large).",
  "- **REL** (reliability, lower is better) and **RES** (resolution, higher is better) come from the Murphy",
  "  decomposition of Brier over 10 equal-count bins, x1e-4. **ECE** is the binned mean absolute gap.",
  "- **SD** is the standard deviation of the forecasts (how far from 50/50 the model is willing to go).", "")
for (s in names(SPLITS)) {
  out <- c(out, sprintf("## %s", s), "",
    "| Model | Brier | Bias | Intercept [95%] | Slope [95%] | REL | RES | ECE | SD |", "|---|---|---|---|---|---|---|---|---|")
  for (m in names(MODELS)) { r <- res[[s]][[m]]
    out <- c(out, sprintf("| %s | %.5f | %s | %s [%s, %s] | %s [%s, %s] | %.1f | %.1f | %.3f | %.3f |", m, r$brier,
      f3(r$in_the_large), f3(r$intercept), f3(r$intercept_ci[1]), f3(r$intercept_ci[2]),
      f2(r$slope), f2(r$slope_ci[1]), f2(r$slope_ci[2]), r$reliability * 1e4, r$resolution * 1e4, r$ece, r$sharpness_sd)) }
  out <- c(out, "") }

for (s in c("regular", "postseason")) {
  bins <- rel[[s]][["production"]]$bin
  out <- c(out, sprintf("## Reliability table, %s (observed home win rate per forecast bin)", s), "",
    paste0("| Model | ", paste(bins, collapse = " | "), " |"), paste0("|---|", strrep("---|", length(bins))))
  for (m in names(MODELS)) { t <- rel[[s]][[m]]
    cell <- ifelse(t$n == 0, "-", sprintf("%.3f / %.3f (%d)", t$mean_p, t$observed, t$n))
    out <- c(out, sprintf("| %s | %s |", m, paste(cell, collapse = " | "))) }
  out <- c(out, "", "Each cell is mean forecast / observed rate (games).", "") }

out <- c(out, "## Per-season calibration, regular season (intercept / slope)", "",
  paste0("| Model | ", paste(seas[[1]]$season, collapse = " | "), " |"), paste0("|---|", strrep("---|", nrow(seas[[1]]))))
for (m in names(MODELS)) out <- c(out, sprintf("| %s | %s |", m,
  paste(sprintf("%s / %s", f3(seas[[m]]$intercept), f2(seas[[m]]$slope)), collapse = " | ")))
out <- c(out, "", "Plot: `docs/research/model_upgrade_sb8c_calibration.png`.", "")
writeLines(out, "docs/research/model_upgrade_sb8c_calibration.md", useBytes = TRUE)
if (has_json) jsonlite::write_json(list(splits = res, per_season = seas), "docs/research/model_upgrade_sb8c_calibration.json",
                                   auto_unbox = TRUE, digits = 6, pretty = TRUE)

# ---- reliability diagram ----------------------------------------------------------
png("docs/research/model_upgrade_sb8c_calibration.png", width = 1400, height = 700, res = 120)
par(mfrow = c(1, 2), mar = c(4, 4, 3, 1))
cols <- c("grey50", "black", "#1b9e77", "#e6ab02", "#7570b3", "#a6761d", "#e7298a", "#66a61e", "#d95f02")
for (s in c("regular", "postseason")) {
  plot(c(0.3, 0.75), c(0.3, 0.75), type = "n", xlab = "Mean forecast (home win)", ylab = "Observed home win rate",
       main = sprintf("Reliability, %s", s)); abline(0, 1, lty = 2, col = "grey70")
  for (k in seq_along(MODELS)) { t <- rel[[s]][[k]]; t <- t[t$n >= ifelse(s == "regular", 100, 10), ]
    lines(t$mean_p, t$observed, col = cols[k], lwd = ifelse(names(MODELS)[k] %in% c("production", "Test A"), 2.5, 1.2), type = "b", pch = 16, cex = 0.6) }
  legend("topleft", names(MODELS), col = cols, lwd = 2, cex = 0.7, bty = "n") }
invisible(dev.off())
cat("wrote docs/research/model_upgrade_sb8c_calibration.{md,png}\n")
