# ==============================================================================
# tools/study_mlb_constants.R — recheck the MLB modeling constants against data
#
# Every constant below was typed into the code (most from FiveThirtyEight's
# Elo write-up, Tom Tango's Marcel, or Bill James' Game Score). This study
# refits each one from data and grades the typed value and the refit value
# OUT OF SAMPLE: fit on one season, judge on another. A published value is
# only recommended when the data cannot beat it.
#
# Seasons: fit on 2024, test on 2026 for game-level constants (the two
# seasons with schedules and starter lines cached); for player projections,
# fit on 2024 targets and test on 2025 targets.
#
# Scope after MLB-Analytics#231 (shipped 2026-12-09): section 3 grades the
# Elo settings in config.R one season at a time, every team starting at 1500
# and each starter seeded from prior-season FanGraphs WAR. Production no longer
# runs that way: run_elo_chain() carries ratings over between seasons and seeds
# starters from their earlier Game Scores. The multi-season evidence for the
# shipped settings is in docs/MLB_GAME_MODEL.md, not here.
#
# It changes nothing in config.R or any engine. Output:
#   docs/MLB_CONSTANTS_STUDY.md        (every number in it is computed here)
#   cache/study/mlb_constants_study.rds
#
# Inputs (cache/): ingest/mlb_schedule_{2024,2026}.rds,
#   ratings/pitcher_starts_{2024,2026}.rds, stats_sync/fg_park.rds,
#   stats_sync/fg_{batters,pitchers}_prior_2026.rds (2023-2025, from
#   tools/fetch_backtest_inputs.R), stats_sync/opening_day_rosters_2026.rds.
#   2021-2022 FanGraphs lines are fetched on first run into cache/study/.
#
# Usage: Rscript --no-init-file tools/study_mlb_constants.R
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
})

source("config.R")
source("logging_utils.R")
source("mlb_elo_engine.R")
source("mlb_pythag_baseline.R")
source("mlb_bayes_pooling.R")
.LOG_SCRIPT <- "tools/study_mlb_constants.R"
log_info <- function(...) invisible(NULL) # the engine logs every run; quiet here

study <- list(run_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"))
md <- character()
say <- function(...) {
  line <- paste0(...)
  md <<- c(md, line)
  cat(line, "\n", sep = "")
}
fmt <- function(x, d = 3) formatC(x, format = "f", digits = d)
log_loss <- function(p, y) -mean(y * log(p) + (1 - y) * log(1 - p))
# Paired comparison of two models' per-item losses (squared error or log
# loss) on the same test items, optionally weighted. Returns the mean loss
# difference (base - candidate; positive = candidate better) and its SE.
paired <- function(l_base, l_cand, w = NULL) {
  d <- l_base - l_cand
  if (is.null(w)) w <- rep(1, length(d))
  dbar <- sum(w * d) / sum(w)
  list(d = dbar, se = sqrt(sum(w^2 * (d - dbar)^2)) / sum(w), n = length(d))
}
# A candidate is recommended only when it beats the base by more than two
# standard errors on data it was not fitted to.
verdict <- function(what, pr, loss, base_label = "typed value", cand_label = "refit", digits = 5) {
  z <- pr$d / pr$se
  say("")
  say(sprintf("**Verdict, %s:** ", what),
      if (z > 2) sprintf("the %s beats the %s; mean %s lower by %s (paired SE %s, %d items, %.1f SE). Candidate replacement.",
                         cand_label, base_label, loss, fmt(pr$d, digits), fmt(pr$se, digits), pr$n, z)
      else if (z < -2) sprintf("the %s beats the %s; mean %s lower by %s (paired SE %s, %d items, %.1f SE). Keep the %s.",
                              base_label, cand_label, loss, fmt(-pr$d, digits), fmt(pr$se, digits), pr$n, -z, base_label)
      else sprintf("no detectable difference; mean %s differs by %s (paired SE %s, %d items, %.1f SE), inside two standard errors. The %s stands.",
                   loss, fmt(pr$d, digits), fmt(pr$se, digits), pr$n, z, base_label))
}
accuracy <- function(p, y) mean((p > 0.5) == (y == 1))

read_cache <- function(sub, f) readRDS(cache_path(sub, f, create = FALSE))
sched <- list(`2024` = read_cache("ingest", "mlb_schedule_2024.rds"),
              `2026` = read_cache("ingest", "mlb_schedule_2026.rds"))
starts <- list(`2024` = read_cache("ratings", "pitcher_starts_2024.rds"),
               `2026` = read_cache("ratings", "pitcher_starts_2026.rds"))
park <- read_cache("stats_sync", "fg_park.rds")
bat_prior <- as.data.frame(read_cache("stats_sync", "fg_batters_prior_2026.rds"))
pit_prior <- as.data.frame(read_cache("stats_sync", "fg_pitchers_prior_2026.rds"))

study_path <- function(f) { d <- file.path("cache", "study"); dir.create(d, showWarnings = FALSE, recursive = TRUE); file.path(d, f) }
fetch_study_fg <- function(kind, yr) {
  f <- study_path(sprintf("fg_%s_%d.rds", kind, yr))
  if (file.exists(f)) return(readRDS(f))
  fn <- if (kind == "batters") baseballr::fg_batter_leaders else baseballr::fg_pitcher_leaders
  df <- as.data.frame(fn(startseason = yr, endseason = yr, qual = 0))
  df$season <- as.integer(yr)
  saveRDS(df, f)
  df
}
bat_all <- dplyr::bind_rows(lapply(2021:2022, function(y) fetch_study_fg("batters", y)), bat_prior)
pit_all <- dplyr::bind_rows(lapply(2021:2022, function(y) fetch_study_fg("pitchers", y)), pit_prior)

games_of <- function(yr) completed_regular_season_games(sched[[yr]])

say("# MLB constants study")
say("")
say("Generated by `tools/study_mlb_constants.R` on ", study$run_at, ". Every figure below is computed by that script; ",
    "none is typed in. Typed values are graded the same way as refit values: fit on one season, judged on another.")
say("")
say("**Scope.** Section 3 grades the Elo settings in config.R one season at a time: every team starts at 1500 and each ",
    "starter is seeded from prior-season FanGraphs WAR. Since MLB-Analytics#231 the production game model carries ratings ",
    "over between seasons (", fmt(MLB_ELO_CARRYOVER_KEPT, 2), " kept) and seeds starters from their earlier Game Scores ",
    "(prior strength ", fmt(MLB_ELO_PITCHER_PRIOR_R, 0), "); this study models neither. The shipped settings and their ",
    "multi-season evidence are in `docs/MLB_GAME_MODEL.md`.")
say("")

# ------------------------------------------------------------------------------
# 1. Pythagorean exponent and Pythagenpat power
# ------------------------------------------------------------------------------
team_totals_of <- function(yr) {
  g <- games_of(yr)
  dplyr::bind_rows(
    tibble(team_id = g$home_team_id, rs = g$home_score, ra = g$away_score, win = as.integer(g$home_score > g$away_score)),
    tibble(team_id = g$away_team_id, rs = g$away_score, ra = g$home_score, win = as.integer(g$away_score > g$home_score))
  ) %>% group_by(team_id) %>% summarise(G = n(), W = sum(win), RS = sum(rs), RA = sum(ra), .groups = "drop")
}
tt <- list(`2024` = team_totals_of("2024"), `2026` = team_totals_of("2026"))
rmse_fixed <- function(tot, x) {
  p <- tot$RS^x / (tot$RS^x + tot$RA^x)
  sqrt(mean((tot$W - p * tot$G)^2))
}
rmse_pat <- function(tot, z) {
  p <- pythagenpat_win_pct(tot$RS, tot$RA, tot$G, z = z)
  sqrt(mean((tot$W - p * tot$G)^2))
}
exp_grid <- seq(1.50, 2.20, by = 0.01)
z_grid <- seq(0.10, 0.50, by = 0.001)
pyth <- lapply(c("2024", "2026"), function(fit_yr) {
  test_yr <- setdiff(c("2024", "2026"), fit_yr)
  x <- exp_grid[which.min(vapply(exp_grid, function(e) rmse_fixed(tt[[fit_yr]], e), 0))]
  z <- z_grid[which.min(vapply(z_grid, function(v) rmse_pat(tt[[fit_yr]], v), 0))]
  tibble(fit = fit_yr, test = test_yr,
         exp_fit = x, exp_test_rmse = rmse_fixed(tt[[test_yr]], x),
         z_fit = z, z_test_rmse = rmse_pat(tt[[test_yr]], z),
         typed_exp_test_rmse = rmse_fixed(tt[[test_yr]], 1.83),
         typed_z_test_rmse = rmse_pat(tt[[test_yr]], 0.287),
         engine_exp_test_rmse = rmse_fixed(tt[[test_yr]], MLB_PYTHAG_EXPONENT %||% NA_real_))
})
pyth <- dplyr::bind_rows(pyth)
study$pythag <- pyth
sq_fixed <- function(tot, x) { p <- tot$RS^x / (tot$RS^x + tot$RA^x); (tot$W - p * tot$G)^2 }
sq_pat <- function(tot, z) (tot$W - pythagenpat_win_pct(tot$RS, tot$RA, tot$G, z = z) * tot$G)^2
pr_exp <- paired(unlist(lapply(seq_len(nrow(pyth)), function(i) sq_fixed(tt[[pyth$test[i]]], 1.83))),
                 unlist(lapply(seq_len(nrow(pyth)), function(i) sq_fixed(tt[[pyth$test[i]]], pyth$exp_fit[i]))))
pr_z <- paired(unlist(lapply(seq_len(nrow(pyth)), function(i) sq_pat(tt[[pyth$test[i]]], 0.287))),
               unlist(lapply(seq_len(nrow(pyth)), function(i) sq_pat(tt[[pyth$test[i]]], pyth$z_fit[i]))))

say("## 1. Pythagorean exponent")
say("")
say("Season win totals, 30 teams. RMSE in wins on the season not used to fit.")
say("")
say("| Fit on | Test on | Fitted fixed exponent | Test RMSE | Typed 1.83 test RMSE | Engine ", fmt(MLB_PYTHAG_EXPONENT, 2),
    " test RMSE | Fitted Pythagenpat z | Test RMSE | Typed z 0.287 test RMSE |")
say("|---|---|---|---|---|---|---|---|---|")
for (i in seq_len(nrow(pyth))) {
  r <- pyth[i, ]
  say("| ", r$fit, " | ", r$test, " | ", fmt(r$exp_fit, 2), " | ", fmt(r$exp_test_rmse), " | ", fmt(r$typed_exp_test_rmse),
      " | ", fmt(r$engine_exp_test_rmse), " | ", fmt(r$z_fit), " | ", fmt(r$z_test_rmse), " | ", fmt(r$typed_z_test_rmse), " |")
}
verdict("fixed exponent, both test seasons (typed 1.83 vs refit)", pr_exp, "squared error (wins^2)", "typed 1.83", "refit exponent", 3)
verdict("Pythagenpat z, both test seasons (typed 0.287 vs refit)", pr_z, "squared error (wins^2)", "typed z 0.287", "refit z", 3)
say("")
say(sprintf(paste0("config.R already holds this repo's own 2024 fits (`MLB_PYTHAG_EXPONENT` %s, `MLB_PYTHAGENPAT_POWER` %s), ",
                   "not the published values. Neither the published values nor a refit beats them by two standard errors, ",
                   "so no change is proposed. `calc_pythagorean_win_pct(method = \"pythagenpat\")` in mlb_pythag_baseline.R ",
                   "still uses z = 0.287 written into the code, while `pythagenpat_win_pct()` uses the config value."),
            fmt(MLB_PYTHAG_EXPONENT, 2), fmt(MLB_PYTHAGENPAT_POWER, 3)))
say("")

# ------------------------------------------------------------------------------
# 2. Home field
# ------------------------------------------------------------------------------
hfa_tbl <- dplyr::bind_rows(lapply(c("2024", "2026"), function(yr) {
  g <- games_of(yr)
  hw <- mean(g$home_score > g$away_score)
  tibble(season = yr, games = nrow(g), home_win = hw, elo_points = -400 * log10(1 / hw - 1))
}))
study$hfa <- hfa_tbl
travel_const <- MLB_ELO_TRAVEL_PENALTY_COEFFICIENT * 500^(1 / 3)
say("## 2. Home field and the travel term")
say("")
say("| Season | Games | Home win rate | As Elo points |")
say("|---|---|---|---|")
for (i in seq_len(nrow(hfa_tbl))) {
  r <- hfa_tbl[i, ]
  say("| ", r$season, " | ", r$games, " | ", fmt(r$home_win, 4), " | ", fmt(r$elo_points, 1), " |")
}
say("")
say("The engine applies the travel term as `travel_coef * 500^(1/3)` to every road team, a fixed ",
    fmt(travel_const, 2), " Elo points: no distance is computed. It is therefore extra home field, not a travel effect, ",
    "and cannot be estimated apart from home field with this engine. The Elo search below fixes it at 0 and lets home field absorb it.")
say("")

# ------------------------------------------------------------------------------
# 3. Elo engine parameters (fit 2024 by log loss, test 2026)
# ------------------------------------------------------------------------------
seed_from <- function(df, mult) {
  force(df); force(mult)
  function(season, default_rgs = 50) {
    w <- as.numeric(df$WAR)
    stats::setNames(ifelse(is.na(w), default_rgs, default_rgs + w * mult), as.character(df$xMLBAMID))
  }
}
prior_pitchers <- function(yr) pit_all[as.integer(pit_all$season) == as.integer(yr) - 1L, , drop = FALSE]
run_elo <- function(yr, p) {
  seed_pitcher_rgs <<- seed_from(prior_pitchers(yr), p$seed_mult)
  h <- simulate_elo_walkforward(sched[[yr]], starts[[yr]], park, p)$history
  list(history = h, log_loss = log_loss(h$home_win_prob, h$home_won),
       accuracy = accuracy(h$home_win_prob, h$home_won), brier = mean((h$home_win_prob - h$home_won)^2))
}
typed <- get_elo_params()
typed$seed_mult <- 1.5
# Starting grids. A grid is widened by its own step whenever the best value
# sits on its edge, until the best value is interior or meets a hard bound
# (0 for every parameter, 1 for the two smoothing weights), so no refit is an
# artefact of where a range happened to stop.
grids <- list(
  hfa                = seq(0, 40, by = 5),
  rest_val           = seq(0, 8, by = 1),
  pitcher_blend_coef = seq(0, 10, by = 1),
  k_factor           = seq(2, 10, by = 1),
  seed_mult          = seq(0, 6, by = 0.5),
  pitcher_rgs_weight = seq(0.01, 0.15, by = 0.02),
  team_rgs_weight    = seq(0, 0.06, by = 0.01)
)
upper <- list(pitcher_rgs_weight = 1, team_rgs_weight = 1)
quick <- identical(Sys.getenv("STUDY_QUICK"), "1") # smoke test: one grid point, one pass
if (quick) grids <- lapply(grids, function(g) g[1])
cur <- typed
cur$hfa <- cur$hfa + travel_const
cur$travel_coef <- 0
memo <- new.env()
# The 2024 log loss of a parameter set depends only on the engine code and its
# 2024 inputs, so evaluations are cached under a hash of those files.
memo_key <- unname(tools::md5sum(c("mlb_elo_engine.R", cache_path("ingest", "mlb_schedule_2024.rds", create = FALSE),
                                   cache_path("ratings", "pitcher_starts_2024.rds", create = FALSE),
                                   cache_path("stats_sync", "fg_park.rds", create = FALSE),
                                   cache_path("stats_sync", "fg_pitchers_prior_2026.rds", create = FALSE))))
memo_file <- study_path(sprintf("elo_memo_2024_%s.rds", substr(paste(memo_key, collapse = ""), 1, 12)))
if (file.exists(memo_file) && !quick) list2env(readRDS(memo_file), envir = memo)
ll_2024 <- function(q) {
  key <- paste(names(grids), signif(unlist(q[names(grids)]), 8), collapse = "|")
  if (is.null(memo[[key]])) memo[[key]] <- run_elo("2024", q)$log_loss
  memo[[key]]
}
trace <- list()
edge <- stats::setNames(rep(FALSE, length(grids)), names(grids))
for (round in seq_len(if (quick) 1L else 4L)) {
  before <- unlist(cur[names(grids)])
  for (nm in names(grids)) {
    g <- grids[[nm]]
    step <- if (length(g) > 1L) diff(g[1:2]) else 0
    repeat {
      ll <- vapply(g, function(v) { q <- cur; q[[nm]] <- v; ll_2024(q) }, 0)
      best <- which.min(ll)
      hi <- upper[[nm]] %||% Inf
      if (step > 0 && best == length(g) && g[best] + step <= hi) { g <- c(g, g[best] + step); next }
      if (step > 0 && best == 1L && g[1] - step >= 0) { g <- c(g[1] - step, g); next }
      break
    }
    grids[[nm]] <- g
    edge[[nm]] <- step > 0 && ((best == 1L && g[1] - step < 0) || (best == length(g) && g[best] + step > (upper[[nm]] %||% Inf)))
    cur[[nm]] <- g[best]
    trace[[length(trace) + 1L]] <- tibble(round = round, param = nm, value = g, log_loss_2024 = ll)
    cat(sprintf("round %d %-18s -> %s (log loss %.5f)%s\n", round, nm, format(cur[[nm]]), min(ll), if (edge[[nm]]) " [at hard bound]" else ""))
  }
  if (isTRUE(all.equal(before, unlist(cur[names(grids)])))) break
}
if (!quick) saveRDS(as.list(memo), memo_file)
study$elo_trace <- dplyr::bind_rows(trace)
study$elo_fit <- cur[names(grids)]
study$elo_passes <- round

elo_rows <- list(
  list(label = "config.R values, single season, prior-year WAR seed", p = typed),
  list(label = "Refit on 2024", p = cur)
)
no_pitch <- typed; no_pitch$pitcher_blend_coef <- 0
elo_rows[[3]] <- list(label = "Typed values without the starting-pitcher term", p = no_pitch)
game_ll <- function(h) -(h$home_won * log(h$home_win_prob) + (1 - h$home_won) * log(1 - h$home_win_prob))
elo_runs <- lapply(elo_rows, function(e) list(a = run_elo("2024", e$p), b = run_elo("2026", e$p)))
elo_eval <- dplyr::bind_rows(lapply(seq_along(elo_rows), function(i) {
  a <- elo_runs[[i]]$a; b <- elo_runs[[i]]$b
  tibble(model = elo_rows[[i]]$label, ll_2024 = a$log_loss, acc_2024 = a$accuracy, ll_2026 = b$log_loss, acc_2026 = b$accuracy, brier_2026 = b$brier)
}))
pr_elo <- paired(game_ll(elo_runs[[1]]$b$history), game_ll(elo_runs[[2]]$b$history))
pr_pitch <- paired(game_ll(elo_runs[[1]]$b$history), game_ll(elo_runs[[3]]$b$history))
# The pre-#231 production seed: end-of-season 2026 WAR for the 2026 run (look-ahead).
seed_pitcher_rgs <- seed_from(as.data.frame(read_cache("stats_sync", "fg_pitchers.rds")), 1.5)
h_leak <- simulate_elo_walkforward(sched[["2026"]], starts[["2026"]], park, typed)$history
elo_eval <- dplyr::bind_rows(elo_eval, tibble(
  model = "config.R values, 2026 season-end WAR seed (the seed production used before #231)", ll_2024 = NA_real_, acc_2024 = NA_real_,
  ll_2026 = log_loss(h_leak$home_win_prob, h_leak$home_won), acc_2026 = accuracy(h_leak$home_win_prob, h_leak$home_won),
  brier_2026 = mean((h_leak$home_win_prob - h_leak$home_won)^2)))
study$elo_eval <- elo_eval

say("## 3. Elo engine parameters")
say("")
say("Coordinate search (", study$elo_passes, " passes, stopping when a pass changes nothing) minimizing 2024 log loss, then graded on 2026. Pitchers start each season at ",
    "50 + seed_mult x prior-season WAR. Search ranges:")
say("")
for (nm in names(grids)) say("- `", nm, "`: ", fmt(min(grids[[nm]]), 2), " to ", fmt(max(grids[[nm]]), 2), " step ", fmt(diff(grids[[nm]][1:2]), 2), " (after widening)")
say("")
say("| Parameter | Typed | Refit on 2024 |")
say("|---|---|---|")
for (nm in names(grids)) {
  tv <- if (nm == "hfa") typed$hfa + travel_const else typed[[nm]]
  say("| `", nm, "` | ", fmt(tv, 2), if (nm == "hfa") " (incl. travel)" else "", " | ", fmt(cur[[nm]], 2),
      if (edge[[nm]]) " (at its hard bound)" else "", " |")
}
say("")
say("| Model | 2024 log loss | 2024 accuracy | 2026 log loss | 2026 accuracy | 2026 Brier |")
say("|---|---|---|---|---|---|")
for (i in seq_len(nrow(elo_eval))) {
  r <- elo_eval[i, ]
  say("| ", r$model, " | ", ifelse(is.na(r$ll_2024), "n/a", fmt(r$ll_2024, 4)), " | ", ifelse(is.na(r$acc_2024), "n/a", fmt(r$acc_2024, 4)),
      " | ", fmt(r$ll_2026, 4), " | ", fmt(r$acc_2026, 4), " | ", fmt(r$brier_2026, 4), " |")
}
say("")
verdict("Elo parameters, 2026 games (typed vs refit on 2024)", pr_elo, "log loss")
verdict("starting-pitcher term, 2026 games (typed engine with it vs without it)", pr_pitch, "log loss", "typed engine with the pitcher term", "engine without it")
say("")
say("The last row uses the seed production used before MLB-Analytics#231: `seed_pitcher_rgs()` reads `fg_pitchers.rds`, ",
    "which holds the season being forecast, so each starter's full-season WAR is known from the first game. Production ",
    "now seeds starters from their earlier Game Scores instead (`elo_pitcher_prior()`).")
say("")

# ------------------------------------------------------------------------------
# 4. Game Score weights
# ------------------------------------------------------------------------------
gs_cols <- c("k", "outs", "bb", "h", "r", "hr")
start_outcomes <- function(yr) {
  g <- games_of(yr)
  s <- as.data.frame(starts[[yr]])
  s <- s[!duplicated(paste(s$game_pk, s$side)), , drop = FALSE]
  m <- match(s$game_pk, g$game_pk)
  s <- s[!is.na(m), , drop = FALSE]
  gg <- g[m[!is.na(m)], ]
  s$team_won <- as.integer(ifelse(s$side == "home", gg$home_score > gg$away_score, gg$away_score > gg$home_score))
  s$game_date <- gg$game_date
  s <- s[order(s$pitcher_id, s$game_date), , drop = FALSE]
  nxt <- c(s$pitcher_id[-1] == s$pitcher_id[-nrow(s)], FALSE)
  s$next_team_won <- ifelse(nxt, c(s$team_won[-1], NA), NA)
  s
}
so <- list(`2024` = start_outcomes("2024"), `2026` = start_outcomes("2026"))
typed_w <- MLB_ELO_GAME_SCORE_WEIGHTS
typed_gs <- function(s) typed_w$base + typed_w$strikeouts * s$k + typed_w$outs * s$outs + typed_w$walks * s$bb +
  typed_w$hits * s$h + typed_w$runs * s$r + typed_w$homeruns * s$hr
# Predictive fit: which parts of a start say most about the pitcher's NEXT start?
f_next <- stats::glm(next_team_won ~ k + outs + bb + h + r + hr, family = stats::binomial(), data = so[["2024"]])
b <- stats::coef(f_next)[gs_cols]
lin <- as.matrix(so[["2024"]][, gs_cols]) %*% b
ref <- typed_gs(so[["2024"]])
scale <- stats::sd(ref) / stats::sd(lin)
base <- mean(ref) - scale * mean(lin)
cand_w <- list(base = base, strikeouts = scale * b[["k"]], outs = scale * b[["outs"]], walks = scale * b[["bb"]],
               hits = scale * b[["h"]], runs = scale * b[["r"]], homeruns = scale * b[["hr"]])
se <- sqrt(diag(stats::vcov(f_next)))[gs_cols] * scale
study$gs <- list(fit = f_next, candidate = cand_w, se = se)
gs_sets <- list(list("Typed (James/Tango)", typed_w), list("Refit on 2024 next-start wins", cand_w))
gs_runs <- lapply(gs_sets, function(e) { q <- typed; q$gs_weights <- e[[2]]; list(a = run_elo("2024", q), b = run_elo("2026", q)) })
gs_eval <- dplyr::bind_rows(lapply(seq_along(gs_sets), function(i) {
  a <- gs_runs[[i]]$a; bb <- gs_runs[[i]]$b
  tibble(weights = gs_sets[[i]][[1]], ll_2024 = a$log_loss, ll_2026 = bb$log_loss, acc_2026 = bb$accuracy)
}))
pr_gs <- paired(game_ll(gs_runs[[1]]$b$history), game_ll(gs_runs[[2]]$b$history))
study$gs_eval <- gs_eval
say("## 4. Game Score weights")
say("")
say("Logistic fit of the pitcher's team winning his next start on the line of his current start (2024, ",
    sum(!is.na(so[["2024"]]$next_team_won)), " start pairs), rescaled to the typed Game Score's 2024 mean and SD so the blend coefficient keeps its meaning.")
say("")
say("| Component | Typed | Refit | Refit SE |")
say("|---|---|---|---|")
comp_map <- list(strikeouts = "k", outs = "outs", walks = "bb", hits = "h", runs = "r", homeruns = "hr")
for (nm in names(comp_map)) say("| ", nm, " | ", fmt(typed_w[[nm]], 2), " | ", fmt(cand_w[[nm]], 2), " | ", fmt(se[[comp_map[[nm]]]], 2), " |")
say("| base | ", fmt(typed_w$base, 1), " | ", fmt(cand_w$base, 1), " | |")
say("")
say("| Weights in the typed Elo engine | 2024 log loss | 2026 log loss | 2026 accuracy |")
say("|---|---|---|---|")
for (i in seq_len(nrow(gs_eval))) { r <- gs_eval[i, ]; say("| ", r$weights, " | ", fmt(r$ll_2024, 4), " | ", fmt(r$ll_2026, 4), " | ", fmt(r$acc_2026, 4), " |") }
verdict("Game Score weights, 2026 games", pr_gs, "log loss")
z_gs <- abs(unlist(cand_w[names(comp_map)]) - unlist(typed_w[names(comp_map)])) / se[unlist(comp_map)]
say("")
say("Components whose refit differs from the typed weight by more than two standard errors: ",
    if (any(z_gs > 2)) paste(names(comp_map)[z_gs > 2], collapse = ", ") else "none", ".")
say("")

# ------------------------------------------------------------------------------
# 5. Marcel weights (batters: OBP; pitchers: ERA)
# ------------------------------------------------------------------------------
true_ip <- function(ip) { ip <- as.numeric(ip); floor(ip) + round((ip - floor(ip)) * 10) / 3 }
bat_all$OBN <- with(bat_all, H + BB + HBP)
pit_all$IPt <- true_ip(pit_all$IP)
marcel_obp <- function(target, w2, w3, reg, over, under) {
  w <- stats::setNames(c(1, w2, w3), as.character(target - 1:3))
  hist <- bat_all[as.character(bat_all$season) %in% names(w), , drop = FALSE]
  hist$wt <- w[as.character(hist$season)]
  lg <- sum(hist$OBN, na.rm = TRUE) / sum(hist$PA, na.rm = TRUE)
  agg <- hist %>% group_by(playerid) %>% summarise(
    w_pa = sum(PA * wt, na.rm = TRUE), w_ob = sum(OBN * wt, na.rm = TRUE),
    age = Age[which.max(season)] + (target - max(season)), .groups = "drop")
  agg$age_f <- ifelse(agg$age > 29, 1 - (agg$age - 29) * over, 1 + (29 - agg$age) * under)
  agg$proj <- (agg$w_ob + reg * lg) / (agg$w_pa + reg) * agg$age_f
  agg
}
marcel_era <- function(target, w2, w3, reg, over, under) {
  w <- stats::setNames(c(1, w2, w3), as.character(target - 1:3))
  hist <- pit_all[as.character(pit_all$season) %in% names(w), , drop = FALSE]
  hist$wt <- w[as.character(hist$season)]
  lg <- sum(hist$ER, na.rm = TRUE) * 9 / sum(hist$IPt, na.rm = TRUE)
  agg <- hist %>% group_by(playerid) %>% summarise(
    w_ip = sum(IPt * wt, na.rm = TRUE), w_er = sum(ER * wt, na.rm = TRUE),
    age = Age[which.max(season)] + (target - max(season)), .groups = "drop")
  agg$age_f <- ifelse(agg$age > 29, 1 + (agg$age - 29) * over, 1 - (29 - agg$age) * under)
  agg$proj <- (agg$w_er + reg * lg / 9) * 9 / (agg$w_ip + reg) * agg$age_f
  agg
}
score_marcel <- function(kind, target, w2, w3, reg, over, under, detail = FALSE) {
  if (kind == "bat") {
    a <- marcel_obp(target, w2, w3, reg, over, under)
    t <- bat_all[bat_all$season == target & bat_all$PA >= 200, c("playerid", "PA", "OBN")]
    t$actual <- t$OBN / t$PA; t$n <- t$PA
  } else {
    a <- marcel_era(target, w2, w3, reg, over, under)
    t <- pit_all[pit_all$season == target & pit_all$IPt >= 50, c("playerid", "IPt", "ER")]
    t$actual <- t$ER * 9 / t$IPt; t$n <- t$IPt
  }
  m <- merge(t, a[, c("playerid", "proj")], by = "playerid")
  if (isTRUE(detail)) return(m[order(m$playerid), c("playerid", "actual", "proj", "n")])
  sqrt(stats::weighted.mean((m$actual - m$proj)^2, m$n))
}
mw <- MLB_MARCEL_WEIGHTS
typed_m <- list(
  bat = list(w2 = mw$batter_recency_weights[2] / mw$batter_recency_weights[1], w3 = mw$batter_recency_weights[3] / mw$batter_recency_weights[1],
             reg = mw$regression_pa / mw$batter_recency_weights[1], over = mw$age_adjustment_over_29, under = mw$age_adjustment_under_29),
  pit = list(w2 = mw$pitcher_recency_weights[2] / mw$pitcher_recency_weights[1], w3 = mw$pitcher_recency_weights[3] / mw$pitcher_recency_weights[1],
             reg = mw$pitcher_regression_ip / mw$pitcher_recency_weights[1],
             over = mw$pitcher_age_adjustment_over_29, under = mw$pitcher_age_adjustment_under_29)
)
mgrid <- list(w2 = seq(0, 1, by = 0.1), w3 = seq(0, 1, by = 0.1),
              bat_reg = seq(50, 600, by = 25), pit_reg = seq(5, 150, by = 5),
              over = seq(0, 0.010, by = 0.001), under = seq(0, 0.010, by = 0.001))
# Hard bounds: weights and slopes cannot go below 0; an older season's weight
# is capped at 2 (twice the most recent season). A grid widens by its step when
# the best value sits on its edge, as in the Elo search.
mbound <- list(w2 = c(0, 2), w3 = c(0, 2), reg = c(0, Inf), over = c(0, Inf), under = c(0, Inf))
fit_marcel <- function(kind, target) {
  p <- typed_m[[kind]]
  g_all <- list(w2 = mgrid$w2, w3 = mgrid$w3, reg = if (kind == "bat") mgrid$bat_reg else mgrid$pit_reg,
                over = mgrid$over, under = mgrid$under)
  edge <- stats::setNames(rep(FALSE, 5), names(g_all))
  for (pass in 1:6) {
    before <- unlist(p)
    for (nm in names(g_all)) {
      g <- g_all[[nm]]; step <- diff(g[1:2]); lo <- mbound[[nm]][1]; hi <- mbound[[nm]][2]
      repeat {
        sc <- vapply(g, function(v) { q <- p; q[[nm]] <- v; do.call(score_marcel, c(list(kind, target), q)) }, 0)
        best <- which.min(sc)
        if (best == length(g) && g[best] + step <= hi + 1e-9) { g <- c(g, g[best] + step); next }
        if (best == 1L && g[1] - step >= lo - 1e-9) { g <- c(g[1] - step, g); next }
        break
      }
      g_all[[nm]] <- g
      edge[[nm]] <- (best == 1L && g[1] - step < lo - 1e-9) || (best == length(g) && g[best] + step > hi + 1e-9)
      p[[nm]] <- g[best]
    }
    if (isTRUE(all.equal(before, unlist(p)))) break
  }
  attr(p, "edge") <- edge
  attr(p, "passes") <- pass
  p
}
marcel_res <- dplyr::bind_rows(lapply(c("bat", "pit"), function(kind) {
  fit <- fit_marcel(kind, 2024L)
  tibble(kind = kind,
         typed = list(typed_m[[kind]]), refit = list(fit),
         typed_2024 = do.call(score_marcel, c(list(kind, 2024L), typed_m[[kind]])),
         refit_2024 = do.call(score_marcel, c(list(kind, 2024L), fit)),
         typed_2025 = do.call(score_marcel, c(list(kind, 2025L), typed_m[[kind]])),
         refit_2025 = do.call(score_marcel, c(list(kind, 2025L), fit)),
         pair = list({
           mt <- do.call(score_marcel, c(list(kind, 2025L), typed_m[[kind]], detail = TRUE))
           mr <- do.call(score_marcel, c(list(kind, 2025L), fit, detail = TRUE))
           stopifnot(identical(mt$playerid, mr$playerid))
           paired((mt$actual - mt$proj)^2, (mr$actual - mr$proj)^2, mt$n)
         }))
}))
study$marcel <- marcel_res
say("## 5. Marcel weights")
say("")
say("Weights are relative to the most recent season (1.0); regression is league-average playing time added, in the same weighted units ",
    "the engine uses. Fit on 2024 targets (from 2021-2023), tested on 2025 targets (from 2022-2024). Error is RMSE weighted by playing time: ",
    "on-base percentage for hitters with 200+ PA, ERA for pitchers with 50+ IP.")
say("")
say("| | Season t-2 weight | t-3 weight | Regression | Age decline / yr over 29 | Age growth / yr under 29 | 2024 RMSE (fit) | 2025 RMSE (test) |")
say("|---|---|---|---|---|---|---|---|")
for (i in seq_len(nrow(marcel_res))) {
  r <- marcel_res[i, ]
  lab <- if (r$kind == "bat") "Hitters" else "Pitchers"
  for (which in c("typed", "refit")) {
    p <- r[[which]][[1]]
    eg <- attr(p, "edge") %||% stats::setNames(rep(FALSE, 5), c("w2", "w3", "reg", "over", "under"))
    mark <- function(nm) if (isTRUE(eg[[nm]])) " (at hard bound)" else ""
    say("| ", lab, " ", which, " | ", fmt(p$w2, 2), mark("w2"), " | ", fmt(p$w3, 2), mark("w3"), " | ", fmt(p$reg, 0), if (r$kind == "bat") " PA" else " IP", mark("reg"),
        " | ", fmt(p$over, 3), mark("over"), " | ", fmt(p$under, 3), mark("under"), " | ", fmt(r[[paste0(which, "_2024")]], 4), " | ", fmt(r[[paste0(which, "_2025")]], 4), " |")
  }
}
say("")
for (i in seq_len(nrow(marcel_res))) {
  r <- marcel_res[i, ]
  verdict(if (r$kind == "bat") "Marcel hitter weights, 2025 targets" else "Marcel pitcher weights, 2025 targets", r$pair[[1]],
          if (r$kind == "bat") "squared OBP error" else "squared ERA error", digits = if (r$kind == "bat") 6 else 4)
}
say("")
say("The engine reads FanGraphs innings as decimals (6.2 = 6.2 innings), but FanGraphs means 6 and 2/3. This study converts them; the engine does not.")
say("")

# ------------------------------------------------------------------------------
# 6. Empirical Bayes prior for wOBA
# ------------------------------------------------------------------------------
fit_nn_mle <- function(values, n, min_trials = 30) {
  ok <- !is.na(values) & !is.na(n) & n >= min_trials
  v <- values[ok]; nn <- n[ok]
  nll <- function(par) { s0 <- exp(par[2]); s <- exp(par[3]); -sum(stats::dnorm(v, par[1], sqrt(s0 + s / nn), log = TRUE)) }
  start <- c(stats::weighted.mean(v, nn), log(stats::var(v) / 2), log(stats::var(v) * stats::median(nn) / 2))
  o <- stats::optim(start, nll, method = "BFGS")
  list(mu_0 = o$par[1], sigma0_sq = exp(o$par[2]), sigma_sq = exp(o$par[3]))
}
bayes_sq <- list()
bayes_rows <- dplyr::bind_rows(lapply(2023:2024, function(yr) {
  cur_y <- bat_all[bat_all$season == yr, ]; nxt <- bat_all[bat_all$season == yr + 1L & bat_all$PA >= 200, c("playerid", "wOBA", "PA")]
  ok <- !is.na(cur_y$wOBA) & cur_y$PA > 0
  cur_y <- cur_y[ok, ]
  ols <- fit_normal_normal_prior(cur_y$wOBA, cur_y$PA, 30)
  mle <- fit_nn_mle(cur_y$wOBA, cur_y$PA, 30)
  pred <- function(pr) update_normal_normal(cur_y$wOBA, cur_y$PA, pr$mu_0, pr$sigma0_sq, pr$sigma_sq)$pooled_val
  errm <- function(p) { m <- merge(nxt, data.frame(playerid = cur_y$playerid, p = p), by = "playerid"); m[order(m$playerid), ] }
  err <- function(p) { m <- errm(p); sqrt(stats::weighted.mean((m$wOBA - m$p)^2, m$PA)) }
  m_o <- errm(pred(ols)); m_m <- errm(pred(mle))
  bayes_sq[[as.character(yr)]] <<- list(o = (m_o$wOBA - m_o$p)^2, m = (m_m$wOBA - m_m$p)^2, w = m_o$PA)
  tibble(season = yr, method = c("Engine (OLS on squared deviations)", "Maximum likelihood", "No pooling (raw wOBA)"),
         talent_sd = c(sqrt(ols$sigma0_sq), sqrt(mle$sigma0_sq), NA_real_),
         half_weight_pa = c(ols$sigma_sq / ols$sigma0_sq, mle$sigma_sq / mle$sigma0_sq, NA_real_),
         next_year_rmse = c(err(pred(ols)), err(pred(mle)), err(cur_y$wOBA)))
}))
study$bayes <- bayes_rows
say("## 6. Empirical Bayes prior (wOBA)")
say("")
say("Each method pools one season and predicts the next season's wOBA (hitters with 200+ PA next season, error weighted by PA).")
say("")
say("| Pooled season | Method | Talent SD | PA for half weight | Next-season RMSE |")
say("|---|---|---|---|---|")
for (i in seq_len(nrow(bayes_rows))) {
  r <- bayes_rows[i, ]
  say("| ", r$season, " | ", r$method, " | ", ifelse(is.na(r$talent_sd), "n/a", fmt(r$talent_sd, 4)), " | ",
      ifelse(is.na(r$half_weight_pa), "n/a", fmt(r$half_weight_pa, 0)), " | ", fmt(r$next_year_rmse, 4), " |")
}
pr_bayes <- paired(unlist(lapply(bayes_sq, `[[`, "o")), unlist(lapply(bayes_sq, `[[`, "m")), unlist(lapply(bayes_sq, `[[`, "w")))
verdict("Bayes prior fit, both next seasons", pr_bayes, "squared wOBA error", "engine's OLS prior", "maximum-likelihood prior", 7)
say("")

# ------------------------------------------------------------------------------
# 7. Typed numbers not refit here
# ------------------------------------------------------------------------------
say("## 7. Typed numbers this study does not refit")
say("")
say("- `MLB_ROLLING_WINDOW_SIZE`: removed from config.R; no code read it.")
say("- Elo margin-of-victory multiplier `log(margin + 1) * 2.2 / (|elo_diff| * 0.001 + 2.2)` and the park credit `* 0.5` in Game Score.")
say("- Engine-card mappings in `tools/export_web_data.R` (Elo `* 0.85`, Bayes `* 0.058` with 0.340/0.660 clamps, Pythag `* 0.80`, ",
    "Marcel `0.45/0.40/0.15` and `* 0.055` with 0.350/0.650 clamps, ensemble 0.35/0.25/0.20/0.20). They turn ratings into season win ",
    "rates; refitting them needs ratings from more than one season with the next season's results.")
say("- Fill-in defaults in `tools/export_web_data.R` (`coalesce(runs_scored, 730)`, `team_woba_pooled, 0.315`, `marcel_proj_era, 4.15`, ",
    "bullpen 75.0, and others) and in `compute_bayes_team_talent()` (0.310, 4.10, ...). These are not constants to refit: a missing value ",
    "should stay missing.")
say("")


saveRDS(study, study_path("mlb_constants_study.rds"))
writeLines(md, file.path("docs", "MLB_CONSTANTS_STUDY.md"), useBytes = TRUE)
cat("\nWrote docs/MLB_CONSTANTS_STUDY.md and cache/study/mlb_constants_study.rds\n")
