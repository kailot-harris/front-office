# ==============================================================================
# tools/home_advantage_amendment.R
# Amendment to the home advantage study (NFL_analytics#439), dated 2026-12-18, added at the
# second review, after the holdout was scored. Post hoc: no rule or choice uses it. It forecasts
# nothing new. It reads the committed per-game file (docs/research/home_advantage_study_games.csv)
# and the ledger as committed at the study's base commit, and does what the rules file asked
# for but the study script did not:
#   - 2020 with and without in part 3, the win-share and adjusted trends, and the fit-versus-
#     holdout rows;
#   - neutral games scored for every variant, with its own term and with 0 (rules, part 4 (c));
#   - the best holdout variant's Brier recomputed by a separate plain loop (rules, checks);
#   - the ledger's neutral row reported apart (rules, part 5);
#   - home games per team-season and the hashes of the inputs.
# Before anything new it recomputes the without-2020 figures the results JSON already holds and
# stops if any differs, so the with-2020 figures come from the same code path.
# Writes docs/research/home_advantage_amendment.json. Run from the repo root.
# ==============================================================================
setwd(if (file.exists("config.R")) getwd() else stop("run from the repo root"))
suppressPackageStartupMessages({ library(jsonlite); library(dplyr) })
source("config.R")
source(file.path("tools", "home_advantage_helpers.R"))
SEED <- 439L
N_BOOT <- as.integer(Sys.getenv("HA_N_BOOT", "1000"))
N_BOOT_PRED <- 2L * N_BOOT
HOLDOUT <- 2016:2025
BASE_COMMIT <- "8d37e045"            # main as the study branch was cut; the ledger the study read
CSV <- file.path("docs", "research", "home_advantage_study_games.csv")
RES <- file.path("docs", "research", "home_advantage_study_results.json")
r <- fromJSON(RES)
df <- read.csv(CSV, stringsAsFactors = FALSE)
df$gameday <- as.Date(df$gameday)
df$regular <- df$game_type == "REG"
df$tie <- df$margin == 0
df$neutral_any <- df$neutral | df$elsewhere
df$week_block <- paste(df$season, df$regular, df$week, sep = "_")
df$home_team_season <- paste(df$home_team, df$season, sep = "_")
variants <- c("ref", "zero", "fixed", "season_prev", "dynamic")
for (v in variants) df[[paste0("b_", v)]] <- ha_brier(df[[paste0("p_", v)]], df$y)
# The results JSON stores 4 decimals, so a reproduced figure must agree to that rounding.
same <- function(a, b, what, tol = 5e-5 + 1e-12) {
  a <- unname(unlist(a)); b <- unname(unlist(b))
  if (length(a) != length(b) || any(is.na(a) != is.na(b)) || any(abs(a - b) > tol, na.rm = TRUE))
    stop("amendment does not reproduce the results JSON: ", what)
}

# ---- Part 2 with 2020 -------------------------------------------------------------------
season_tab <- df |> filter(main) |> group_by(season) |>
  summarise(games = n(), win_share = mean(y), mean_margin = mean(margin),
            mean_adjusted = mean(resid), .groups = "drop") |> as.data.frame()
trend_for <- function(keep, col) {           # as the study script
  st <- season_tab[keep, ]
  tm <- ha_trend_models(st$season, st[[col]], st$games)
  set.seed(SEED)
  sl <- replicate(N_BOOT, {
    j <- sample.int(nrow(st), nrow(st), TRUE)
    if (length(unique(st$season[j])) < 3) return(NA_real_)
    unname(coef(lm(st[[col]][j] ~ st$season[j], weights = st$games[j]))[2])
  })
  c(tm, list(slope_lo = unname(quantile(sl, 0.025, na.rm = TRUE)),
             slope_hi = unname(quantile(sl, 0.975, na.rm = TRUE)), season_blocks = nrow(st)))
}
compl <- season_tab$season <= max(HOLDOUT)
chk <- trend_for(compl & season_tab$season != 2020, "win_share")
for (k in c("win_share_without_2020", "adjusted_without_2020", "margin_with_2020")) {
  col <- c(win_share_without_2020 = "win_share", adjusted_without_2020 = "mean_adjusted", margin_with_2020 = "mean_margin")[[k]]
  keep <- if (grepl("without", k)) compl & season_tab$season != 2020 else compl
  chk <- trend_for(keep, col)
  same(chk[c("slope_per_season", "slope_lo", "slope_hi", "loso_mse")],
       r$part2$trend[[k]][c("slope_per_season", "slope_lo", "slope_hi", "loso_mse")], paste("trend", k))
}
period_diff <- function(col_x, excl2020) {   # as the study script
  rr <- which(df$main & df$season <= max(HOLDOUT) & (!excl2020 | df$season != 2020))
  x <- col_x[rr]; grp <- df$season[rr] %in% HOLDOUT
  boot_one <- function(block) {
    bl <- block[rr]; set.seed(SEED)
    stat <- replicate(N_BOOT, {
      vals <- sapply(c(FALSE, TRUE), function(gp) {
        ub <- unique(bl[grp == gp]); pick <- sample(ub, length(ub), TRUE)
        idx <- unlist(split(which(grp == gp), bl[grp == gp])[pick], use.names = FALSE)
        mean(x[idx])
      })
      vals[2] - vals[1]
    })
    list(lo = unname(quantile(stat, 0.025)), hi = unname(quantile(stat, 0.975)),
         n_blocks = length(unique(bl)))
  }
  list(fit_mean = mean(x[!grp]), holdout_mean = mean(x[grp]), fit_games = sum(!grp),
       holdout_games = sum(grp), diff = mean(x[grp]) - mean(x[!grp]),
       week = boot_one(df$week_block), team_season = boot_one(df$home_team_season))
}
for (k in c("win_share_without_2020", "adjusted_without_2020", "margin_with_2020")) {
  x <- switch(k, win_share_without_2020 = df$y, adjusted_without_2020 = df$resid, margin_with_2020 = df$margin)
  chk <- period_diff(x, grepl("without", k))
  same(list(chk$diff, chk$week$lo, chk$week$hi, chk$team_season$lo, chk$team_season$hi),
       with(r$part2$fit_vs_holdout[[k]], list(diff, week$lo, week$hi, team_season$lo, team_season$hi)),
       paste("fit versus holdout", k))
}
part2_with_2020 <- list(
  trend = list(win_share_with_2020 = trend_for(compl, "win_share"),
               adjusted_with_2020 = trend_for(compl, "mean_adjusted")),
  fit_vs_holdout = list(win_share_with_2020 = period_diff(df$y, FALSE),
                        adjusted_with_2020 = period_diff(df$resid, FALSE)))

# ---- Part 3 with 2020 -------------------------------------------------------------------
part3_for <- function(with2020) {           # as the study script
  rel <- which(df$main & df$season <= max(HOLDOUT) & (with2020 | df$season != 2020))
  tg <- rbind(
    data.frame(unit = paste(df$home_team[rel], df$season[rel]), team = df$home_team[rel],
               season = df$season[rel], is_home = TRUE, gameday = df$gameday[rel],
               raw = df$margin[rel], adj = df$resid[rel]),
    data.frame(unit = paste(df$away_team[rel], df$season[rel]), team = df$away_team[rel],
               season = df$season[rel], is_home = FALSE, gameday = df$gameday[rel],
               raw = -df$margin[rel], adj = -df$resid[rel]))
  tg <- tg[order(tg$unit, tg$is_home, tg$gameday), ]
  tg$ord <- ave(seq_len(nrow(tg)), tg$unit, tg$is_home, FUN = seq_along)
  split_curve <- do.call(rbind, lapply(1:4, function(n) {
    a <- ha_split_half(transform(tg, value = raw), n); b <- ha_split_half(transform(tg, value = adj), n)
    data.frame(n_per_half = n, r_raw = a$r, r_adjusted = b$r, team_seasons = a$n_units)
  }))
  ts <- tg |> group_by(unit, team, season) |>
    summarise(ha_raw = mean(raw[is_home]) - mean(raw[!is_home]),
              chance_var = var(raw[is_home]) / sum(is_home) + var(raw[!is_home]) / sum(!is_home),
              home_games = sum(is_home), .groups = "drop") |>
    group_by(season) |> mutate(centred = ha_raw - mean(ha_raw)) |> ungroup()
  nxt <- ts |> transmute(team, season = season - 1L, centred_next = centred)
  pairs <- inner_join(ts, nxt, by = c("team", "season"))
  set.seed(SEED)
  rb <- replicate(N_BOOT, { j <- sample.int(nrow(pairs), nrow(pairs), TRUE)
    cor(pairs$centred[j], pairs$centred_next[j]) })
  var_share <- function(d) (var(d$centred) - mean(d$chance_var, na.rm = TRUE)) / var(d$centred)
  set.seed(SEED)
  vb <- replicate(N_BOOT, var_share(ts[sample.int(nrow(ts), nrow(ts), TRUE), ]))
  list(team_seasons = nrow(ts), split_half = split_curve,
       across_seasons = list(pairs = nrow(pairs), r = cor(pairs$centred, pairs$centred_next),
                             lo = unname(quantile(rb, 0.025)), hi = unname(quantile(rb, 0.975))),
       variance_split = list(real_share = var_share(ts), lo = unname(quantile(vb, 0.025)),
                             hi = unname(quantile(vb, 0.975))),
       home_games_per_team_season = as.list(table(ts$home_games)))
}
p3_without <- part3_for(FALSE)
same(list(p3_without$split_half$r_raw, p3_without$across_seasons$r, p3_without$variance_split$real_share,
          p3_without$variance_split$lo, p3_without$variance_split$hi),
     list(r$part3$split_half$r_raw, r$part3$across_seasons$r, r$part3$variance_split$real_share,
          r$part3$variance_split$lo, r$part3$variance_split$hi), "part 3")
p3_with <- part3_for(TRUE)
max_r <- max(p3_with$split_half$r_raw, na.rm = TRUE)
p3_with$verdict <- if (max_r >= 0.7) "rank" else if (max_r >= 0.5) "early read" else "do not rank"

# ---- Neutral games: every variant, with its own term and with 0 -------------------------
nrows <- which((df$season %in% HOLDOUT | df$season == 2026) & df$neutral_any)
same(length(nrows), r$part4$neutral_games$games, "neutral game count")
neutral_by_variant <- lapply(setNames(variants, variants), function(v) {
  own <- df[[paste0("b_", v)]][nrows]
  x <- own - df$b_ref[nrows]
  out <- list(brier_own_term = mean(own))
  if (v != "ref") out$diff_vs_ref <- list(mean = mean(x),
    game = as.list(ha_block_boot(x, df$game_id[nrows], N_BOOT_PRED, SEED)),
    week = as.list(ha_block_boot(x, df$week_block[nrows], N_BOOT_PRED, SEED)))
  out
})
zero_b <- ha_brier(ha_prob(df$d[nrows], 0, NFL_MARGIN_SIGMA), df$y[nrows])
same(mean(zero_b), r$part4$neutral_games$brier_zero, "neutral Brier with 0")
neutral_part <- list(games = length(nrows), brier_with_0 = mean(zero_b),
                     week_blocks = length(unique(df$week_block[nrows])),
                     by_variant = neutral_by_variant,
                     without_2020 = local({
                       k <- nrows[df$season[nrows] != 2020]
                       x <- ha_brier(ha_prob(df$d[k], 0, NFL_MARGIN_SIGMA), df$y[k]) - df$b_ref[k]
                       list(games = length(k), diff_zero_minus_ref = list(mean = mean(x),
                         game = as.list(ha_block_boot(x, df$game_id[k], N_BOOT_PRED, SEED))),
                         by_variant = lapply(setNames(variants[-1], variants[-1]), function(v) {
                           y <- df[[paste0("b_", v)]][k] - df$b_ref[k]
                           list(mean = mean(y), game = as.list(ha_block_boot(y, df$game_id[k], N_BOOT_PRED, SEED)))
                         }))
                     }))

# ---- Second derivation of the best holdout variant, plain loop --------------------------
ho_main <- which(df$season %in% HOLDOUT & df$main)
best_v <- variants[which.min(r$part4$holdout_main$brier)]   # stored in this variant order
if (best_v != "season_prev") stop("best holdout variant is not season_prev; extend this loop")
W <- r$part4$frozen$W
ssum <- list(); scnt <- list()                     # per-season residual sums, by a plain loop
for (j in seq_len(nrow(df))) {
  if (df$main[j]) {
    key <- as.character(df$season[j])
    ssum[[key]] <- (if (is.null(ssum[[key]])) 0 else ssum[[key]]) + df$resid[j]
    scnt[[key]] <- (if (is.null(scnt[[key]])) 0 else scnt[[key]]) + 1
  }
}
tot <- 0; n <- 0
for (i in ho_main) {
  s <- df$season[i]; sm <- 0; k <- 0
  for (q in (s - W):(s - 1)) { key <- as.character(q); if (!is.null(ssum[[key]])) { sm <- sm + ssum[[key]]; k <- k + scnt[[key]] } }
  p <- pnorm((df$d[i] + sm / k) / NFL_MARGIN_SIGMA)
  tot <- tot + (p - df$y[i])^2; n <- n + 1
}
second_best <- list(variant = best_v, brier_loop = tot / n,
                    brier_main_path = mean(df$b_season_prev[ho_main]),
                    abs_diff = abs(tot / n - mean(df$b_season_prev[ho_main])))
if (second_best$abs_diff > 1e-9) stop("second derivation of the best variant does not match")

# ---- Part 5: the ledger the study read, its neutral row apart ---------------------------
led_txt <- system2("git", c("show", paste0(BASE_COMMIT, ":web/public/data/forecast_ledger.json")), stdout = TRUE)
led_blob <- system2("git", c("rev-parse", paste0(BASE_COMMIT, ":web/public/data/forecast_ledger.json")), stdout = TRUE)
led <- fromJSON(paste(led_txt, collapse = "\n"))$rows
gen <- led[led$kind == "genuine" & !is.na(led$home_won), ]
gen$y <- as.numeric(gen$home_won)
same(list(nrow(gen), mean(ha_brier(gen$home_win_probability, gen$y))),
     list(r$part5$games, r$part5$brier_logged), "ledger rows at the base commit")
gen$neutral_any <- df$neutral_any[match(gen$game_id, df$game_id)]
gen$week_block <- df$week_block[match(gen$game_id, df$game_id)]
nn <- gen[!gen$neutral_any, ]
deltas <- round(seq(-3, 3, by = 0.1), 1)
curve <- sapply(deltas, function(dl) mean(ha_brier(pnorm(qnorm(nn$home_win_probability) + dl / NFL_MARGIN_SIGMA), nn$y)))
neu <- gen[gen$neutral_any, ]
part5_neutral <- list(
  ledger_blob = led_blob, ledger_commit = BASE_COMMIT,
  neutral_rows = lapply(seq_len(nrow(neu)), function(i) list(game_id = neu$game_id[i],
    logged_probability = neu$home_win_probability[i], home_won = neu$y[i],
    brier = ha_brier(neu$home_win_probability[i], neu$y[i]))),
  without_neutral = list(games = nrow(nn), brier_logged = mean(ha_brier(nn$home_win_probability, nn$y)),
                         best_delta = deltas[which.min(curve)], brier_at_best = min(curve),
                         week_blocks = length(unique(nn$week_block))))

# ---- Inputs ------------------------------------------------------------------------------
# Git blob hashes (`git hash-object`): they match the committed bytes, unlike an md5 of a
# working copy whose line endings git may have converted.
md5 <- function(f) system2("git", c("hash-object", "--", f), stdout = TRUE)
cache <- file.path(Sys.getenv("HA_CACHE_DIR", "cache"), "schedules_cache.rds")
inputs <- list(
  games_csv_blob = md5(CSV), results_json_blob = md5(RES),
  schedules_cache = list(note = paste("read in place from the primary checkout's cache at each run;",
                                      "its hash and time were not recorded then. Shown here as found",
                                      "when this amendment ran; the cache is rewritten by the daily",
                                      "pipeline, so it need not be the file the study read."),
                         md5_now = if (file.exists(cache)) unname(tools::md5sum(cache)) else NA,
                         modified_now = if (file.exists(cache)) format(file.mtime(cache), "%Y-%m-%d %H:%M") else NA),
  ledger = list(commit = BASE_COMMIT, blob = led_blob,
                note = "the study read the ledger in its worktree, as committed at the base commit; reproduced exactly here"))
regular_by_season <- setNames(as.list(r$audit$season_counts$regular), r$audit$season_counts$season)

out <- list(
  issue = 439L, dated = "2026-12-18",
  label = "amendment, post hoc, added at the second review after the holdout was scored; no rule or choice uses it",
  source_file = CSV, resamples = N_BOOT, resamples_pred = N_BOOT_PRED, seed = SEED,
  reproduces_results_json = TRUE,
  part2_with_2020 = part2_with_2020, part3_with_2020 = p3_with,
  home_games_per_team_season_without_2020 = p3_without$home_games_per_team_season,
  neutral_games = neutral_part, second_derivation_best = second_best,
  part5_neutral = part5_neutral, inputs = inputs, regular_by_season = regular_by_season)
write_lines_atomic(toJSON(out, auto_unbox = TRUE, digits = 6, na = "null", pretty = TRUE),
                   file.path("docs", "research", "home_advantage_amendment.json"))
message("amendment written")
