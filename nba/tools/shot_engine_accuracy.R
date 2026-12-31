# Old vs corrected shot rating: forecast accuracy and calibration.
# Rules: docs/research/shot_engine_accuracy_rules.md. Usage: Rscript tools/shot_engine_accuracy.R <input-dir> <out-dir>
suppressPackageStartupMessages({ library(dplyr); library(tidyr); library(jsonlite) })
args <- commandArgs(TRUE); IN <- args[1]; OUT <- args[2]
RULES <- fromJSON("docs/research/shot_engine_accuracy_rules.json")
for (i in seq_len(nrow(RULES$data_files))) {
  f <- file.path(IN, RULES$data_files$path[i])
  if (!file.exists(f) || unname(tools::md5sum(f)) != RULES$data_files$md5[i]) stop("input missing or changed: ", f)
}
if (length(system2("git", c("status", "--porcelain", "--untracked-files=no"), stdout = TRUE))) stop("uncommitted changes")
WEIGHT <- 0.20 * 0.60 # season_simulator.R: ensemble weight x edge multiplier
HCA <- 2.40; SIGMA <- 11.8; WINDOW <- 15L; SHRINK_GAMES <- 10; N_BOOT <- RULES$n_boot; SEED <- RULES$seed

load_engine <- function(ref) {
  e <- new.env(parent = globalenv())
  src <- system2("git", c("show", paste0(ref, ":shot_quality_engine.R")), stdout = TRUE)
  for (x in parse(text = src, encoding = "UTF-8")) {
    if (is.call(x) && as.character(x[[1]])[1] == "<-" && is.name(x[[2]]) && !startsWith(as.character(x[[2]]), ".")) eval(x, e)
  }
  e
}
# Fixed commits: 4901cabb is main before NBA_analytics#632, cf9e0fdc is the head of #632 (fetch refs/pull/632/head if it is missing).
ENG <- list(current = load_engine("4901cabb"), corrected = load_engine("cf9e0fdc"))

# Team ratings from shots that are already cut to the cut-off.
edges <- function(e, shots) {
  f <- e$prepare_fga(shots); b <- e$build_xfg_baseline(f)
  f <- f |> left_join(select(b, dist_bin, is_corner_3, x_prob_bin), by = c("dist_bin", "is_corner_3")) |>
    mutate(xp = coalesce(x_prob_bin, e$calc_expected_shot_prob(dist, is_corner_3)))
  r <- f |> group_by(team, season, game_id) |>
    summarise(act = sum(made * val, na.rm = TRUE), exp = sum(xp * val, na.rm = TRUE), .groups = "drop") |>
    arrange(team, desc(season), desc(as.numeric(game_id))) |> group_by(team) |> slice_head(n = WINDOW) |>
    summarise(edge = -round(round(mean(act), 1) - round(mean(exp), 1), 2), .groups = "drop")
  setNames(r$edge, r$team)
}
FIX <- c(GS = "GSW", SA = "SAS", NY = "NYK", UTAH = "UTA", NO = "NOP", WSH = "WAS")
abbr <- function(x) unname(ifelse(x %in% names(FIX), FIX[x], x))

# ---- 2026-27: logged pre-game forecasts ----
gaps_logged <- function(l, s26, s27) {
  for (a in names(ENG)) l[[a]] <- NA_real_
  for (r in unique(l$run)) {
    k <- l$run == r; cut <- min(l$prediction_timestamp[k]) - 12 * 3600
    s <- bind_rows(s26, s27[s27$tip < cut, names(s26)])
    for (a in names(ENG)) { z <- edges(ENG[[a]], s); l[[a]][k] <- z[l$h[k]] - z[l$a[k]] }
  }
  l
}
sc <- as.data.frame(readRDS(file.path(IN, "matchups_schedule_2027.rds"))); sc$game_id <- as.character(sc$game_id)
tip <- setNames(as.POSIXct(sub("Z$", "", as.character(sc$start_date)), format = "%Y-%m-%dT%H:%M", tz = "UTC"), sc$game_id)
s26 <- as.data.frame(readRDS(file.path(IN, "nba_shots_2026.rds"))); s27 <- as.data.frame(readRDS(file.path(IN, "nba_shots_2027.rds")))
s27$tip <- tip[as.character(s27$game_id)]
log <- as.data.frame(readRDS(file.path(IN, "prediction_accuracy_log.rds")))
l <- log[is.finite(log$comp_shot_fatigue) & log$status == "RESOLVED" & log$season == 2027, ]
i <- match(l$game_id, sc$game_id); l$h <- abbr(sc$home_abbreviation[i]); l$a <- abbr(sc$away_abbreviation[i])
stopifnot(!anyNA(i), all(l$prediction_timestamp < tip[l$game_id]), !anyDuplicated(l$game_id))
l$run <- format(l$prediction_timestamp, "%Y-%m-%d"); l <- gaps_logged(l, s26, s27)
comps <- c("comp_bottom_up", "comp_rapm", "comp_shot_fatigue", "comp_embeddings", "comp_home_court", "comp_schedule")
l$m <- rowSums(l[comps], na.rm = TRUE)
stopifnot(max(abs(pnorm(l$m / l$sigma_game) - l$predicted_home_win_prob)) < 0.001)
p27 <- data.frame(game_id = l$game_id, date = as.Date(l$game_date), home = l$h, y = as.integer(l$target_home_win == "Win"),
  res = sc$home_score[i] - sc$away_score[i], sigma = l$sigma_game, run = l$run,
  m_current = l$m, m_corrected = l$m + WEIGHT * (l$corrected - l$current), m_none = l$m - WEIGHT * l$current)
stopifnot(!anyNA(p27), all((p27$res > 0) == (p27$y == 1)))

# ---- 2025-26: forecasts from earlier games only ----
box <- as.data.frame(readRDS(file.path(IN, "box_scores_cache.rds")))
box <- box[box$season == 2026 & box$season_type == 2 & box$team_home_away == "home", ]
g <- data.frame(game_id = as.character(box$game_id), date = as.Date(box$game_date), h = abbr(box$team_abbreviation),
  a = abbr(box$opponent_team_abbreviation), res = box$team_score - box$opponent_team_score)
g <- g[g$h %in% unique(l$h) & g$a %in% unique(l$h) & !duplicated(g$game_id), ]; g <- g[order(g$date, g$game_id), ]
backtest <- function(g, shots) {
  shots$date <- g$date[match(as.character(shots$game_id), g$game_id)]; shots <- shots[!is.na(shots$date), ]
  out <- list()
  for (d in as.character(unique(g$date))) {
    past <- g[g$date < as.Date(d), ]; now <- g[g$date == as.Date(d), ]
    n <- table(c(past$h, past$a)); ok <- !is.na(n[now$h]) & !is.na(n[now$a]) & n[now$h] >= WINDOW & n[now$a] >= WINDOW
    now <- now[which(ok), ]; if (!nrow(now)) next
    rt <- tapply(c(past$res, -past$res), c(past$h, past$a), function(x) sum(x) / (length(x) + SHRINK_GAMES))
    s <- shots[shots$date < as.Date(d), ]; s$date <- NULL
    base <- rt[now$h] - rt[now$a] + HCA; gap <- lapply(ENG, function(e) { z <- edges(e, s); z[now$h] - z[now$a] })
    out[[d]] <- data.frame(now[c("game_id", "date", "res")], home = now$h, base = unname(base), current = unname(gap$current), corrected = unname(gap$corrected))
  }
  bind_rows(out)
}
b <- backtest(g, s26)

# ---- Look-ahead checks: spoil every later game, earlier inputs must not move ----
spoil <- function(s, k) { s$score_value[k] <- 3; s$scoring_play[k] <- TRUE; s }
r0 <- sort(unique(l$run))[3]; c0 <- min(l$prediction_timestamp[l$run == r0]) - 12 * 3600
l2 <- gaps_logged(l, s26, spoil(s27, s27$tip >= c0)); e <- l$run <= r0
look_27 <- identical(l2$current[e], l$current[e]) && identical(l2$corrected[e], l$corrected[e]) && !identical(l2$corrected, l$corrected)
d0 <- as.Date("2026-01-20"); g2 <- g; g2$res[g2$date >= d0] <- 40
b2 <- backtest(g2, spoil(s26, as.character(s26$game_id) %in% g$game_id[g$date >= d0])); v <- c("base", "current", "corrected")
look_26 <- identical(b2[b2$date <= d0, v], b[b$date <= d0, v]) && !identical(b2[v], b[v])
if (!look_27 || !look_26) stop("look-ahead check failed")

mk26 <- function(base) data.frame(b[c("game_id", "date", "home", "res")], y = as.integer(b$res > 0), sigma = SIGMA, run = "all",
  m_current = base + WEIGHT * b$current, m_corrected = base + WEIGHT * b$corrected, m_none = base)
p26 <- mk26(b$base); seeded <- mk26(log$predicted_margin[match(b$game_id, log$game_id)])

# ---- Scores ----
ll <- function(p, y) { p <- pmin(pmax(p, 1e-6), 1 - 1e-6); -(y * base::log(p) + (1 - y) * base::log(1 - p)) }
slope <- function(p, y) unname(coef(suppressWarnings(glm(y ~ qlogis(p), family = binomial())))[2])
groups <- function(p, y) { q <- cut(rank(p, ties.method = "first"), 5, labels = FALSE)
  data.frame(group = 1:5, n = as.vector(table(q)), chance = as.vector(tapply(p, q, mean)), won = as.vector(tapply(y, q, sum)), share = as.vector(tapply(y, q, mean))) }
gap5 <- function(p, y) { z <- groups(p, y); sum(z$n * abs(z$chance - z$share)) / sum(z$n) }
one <- function(d, a) { m <- d[[paste0("m_", a)]]; p <- pnorm(m / d$sigma)
  c(log_loss = mean(ll(p, d$y)), brier = mean((p - d$y)^2), right = sum((p >= .5) == (d$y == 1)), margin_error = mean(abs(m - d$res)),
    chance_minus_wins = mean(p) - mean(d$y), slope = slope(p, d$y), group_gap = gap5(p, d$y)) }
boot <- function(d, a, ref, block) {
  set.seed(SEED); ix <- split(seq_len(nrow(d)), block)
  dd <- function(x) one(x, a) - one(x, ref); est <- dd(d)
  B <- replicate(N_BOOT, dd(d[unlist(ix[sample(length(ix), replace = TRUE)], use.names = FALSE), ]))
  data.frame(measure = names(est), diff = unname(est), lo = apply(B, 1, quantile, .025, na.rm = TRUE), hi = apply(B, 1, quantile, .975, na.rm = TRUE), blocks = length(ix), row.names = NULL)
}
wk <- function(d) format(d$date, "%G-%V")
compare <- function(d, a = "corrected", ref = "current") bind_rows(week = boot(d, a, ref, wk(d)), home_team = boot(d, a, ref, d$home), .id = "block")
summ <- function(d) list(n = nrow(d), home_wins = sum(d$y), from = min(d$date), to = max(d$date),
  arms = lapply(c(current = "current", corrected = "corrected", none = "none"), function(a) as.list(one(d, a))),
  change = list(mean_abs_pts = mean(abs(d$m_corrected - d$m_current)), max_abs_pts = max(abs(d$m_corrected - d$m_current)),
    max_abs_chance = max(abs(pnorm(d$m_corrected / d$sigma) - pnorm(d$m_current / d$sigma))), picks_changed = sum((d$m_corrected >= 0) != (d$m_current >= 0))),
  corrected_vs_current = compare(d), corrected_vs_none = compare(d, "corrected", "none"), current_vs_none = compare(d, "current", "none"),
  groups = list(current = groups(pnorm(d$m_current / d$sigma), d$y), corrected = groups(pnorm(d$m_corrected / d$sigma), d$y)))
loo <- lapply(split(seq_len(nrow(p27)), wk(p27)), function(k) { x <- p27[-k, ]; mean(ll(pnorm(x$m_corrected / x$sigma), x$y) - ll(pnorm(x$m_current / x$sigma), x$y)) })
res <- list(audit = list(source_commit = system2("git", c("rev-parse", "HEAD"), stdout = TRUE), look_ahead = c(look_27, look_26)),
  season_2027 = summ(p27), season_2027_later_runs = summ(p27[p27$run > "2026-11-20", ]), leave_week_out_log_loss = loo,
  season_2026 = summ(p26), season_2026_seeded = summ(seeded))
dir.create(OUT, showWarnings = FALSE); write_json(res, file.path(OUT, "results.json"), auto_unbox = TRUE, pretty = TRUE, digits = 8)
write.csv(p27, file.path(OUT, "games_2027.csv"), row.names = FALSE); write.csv(p26, file.path(OUT, "games_2026.csv"), row.names = FALSE)
for (n in c("season_2027", "season_2027_later_runs", "season_2026", "season_2026_seeded")) { x <- res[[n]]
  cat("\n==", n, "games", x$n, "home wins", x$home_wins, "\n"); print(round(sapply(x$arms, unlist), 5)); print(unlist(x$change))
  for (k in c("corrected_vs_current", "corrected_vs_none", "current_vs_none")) { cat("--", k, "\n"); z <- x[[k]]; z[3:5] <- round(z[3:5], 5); print(z[if (k == "corrected_vs_current") TRUE else z$measure %in% c("log_loss", "brier", "margin_error"), ], row.names = FALSE) } }
cat("\nleave a week out, log-loss difference range:", range(unlist(loo)), "\n"); print(res$season_2027$groups)
