# Live vs backtested quarterback-backup rule on 2026 forecasts (NFL_analytics#490). Research only.
# Run from the repo root: QBR_DATA=<folder with the files in the rules JSON> Rscript tools/qb_backup_rule_study.R
# Reads local files and this repository's own history; downloads nothing.
suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })
source("R/qb_backup_rule.R"); source("tools/qb_injury_features.R")
DIR <- "docs/research"; NAME <- "qb_backup_rule"
rules <- fromJSON(file.path(DIR, paste0(NAME, "_rules.json")))
DATA <- Sys.getenv("QBR_DATA"); if (!nzchar(DATA)) stop("set QBR_DATA")
N_BOOT <- as.integer(Sys.getenv("QBR_N_BOOT", rules$n_boot))
git <- function(...) system2("git", shQuote(c(...)), stdout = TRUE)
if (length(git("status", "--porcelain", "--untracked-files=no", "--", "*.R", "docs/research/qb_backup_rule_rules.json"))) stop("uncommitted changes to tracked code")
rules$data_files <- c(rules$data_files, rules$amendment_3_files, rules$amendment_6_files)
for (f in rules$data_files) {
  p <- file.path(DATA, f$file)
  if (!file.exists(p)) stop("missing data file: ", f$file)
  if (unname(tools::md5sum(p)) != f$md5) stop("md5 differs: ", f$file)
}
rd <- function(k) as.data.frame(readRDS(file.path(DATA, rules$data_files[[k]]$file)))
set.seed(rules$seed)

# ---- games ----
log <- rd("log"); sch <- rd("schedules")
s26 <- sch[sch$season == 2026 & sch$game_type == "REG", ]
pre <- log[log$season == 2026 & log$log_source == "LOGGED_PREGAME" & log$refreshed_at < log$kickoff_time, ]
for (k in c("refreshed_at", "kickoff_time")) attr(pre[[k]], "tzone") <- "UTC"
if (anyDuplicated(pre$game_id)) stop("duplicate game in the log")
m <- match(pre$game_id, s26$game_id); if (anyNA(m)) stop("logged game not in the schedule")
if (any(abs(qbr_step(pre$home_qb_backup, pre$away_qb_backup) - pre$step_qb_adjustment) > 1e-9)) stop("logged flags and step disagree")
if (any(abs(pre$step_rounding) > 1e-9)) stop("margin steps do not add up")
if (any(abs(stats::pnorm(pre$projected_margin / pre$margin_sigma) - pre$home_win_prob) > 1e-9)) stop("logged probability not reproduced")
pre$home_qb <- s26$home_qb_id[m]; pre$away_qb <- s26$away_qb_id[m]

# ---- backtest rule, listed starters ----
st <- qbr_starter_table(s26[!is.na(s26$home_score), ])
bt <- compute_qb_backup_flags(st[, c("season", "week", "team", "gsis_id")])
look <- function(team, week, col) bt[[col]][match(paste(team, week), paste(bt$team, bt$week))]
for (s in c("home", "away")) {
  pre[[paste0("bt_", s)]] <- look(pre[[paste0(s, "_team")]], pre$week, "qb_backup_started")
  pre[[paste0("primary_", s)]] <- look(pre[[paste0(s, "_team")]], pre$week, "primary_qb_asof")
}

# ---- newest published depth-chart starter before kickoff ----
RPATH <- "web/public/data/live_qb_rosters.json"; TIP <- "e657029d"
shas <- git("log", "--format=%H", TIP, "--", RPATH)
ros <- bind_rows(lapply(shas, function(h) {
  j <- fromJSON(paste(git("show", paste0(h, ":", RPATH)), collapse = "\n"), simplifyVector = FALSE)
  bind_rows(lapply(names(j$teams), function(t) data.frame(at = j$generated_at, team = t, gsis_id = j$teams[[t]]$qbs[[1]]$gsis_id)))
}))
ros$at <- as.POSIXct(ros$at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"); ros <- ros[order(ros$at), ]
pick <- function(team, before) {
  x <- ros[ros$team == team & as.numeric(ros$at) < as.numeric(before), ]
  if (!nrow(x)) c(NA, NA) else c(tail(x$gsis_id, 1), as.character(as.numeric((as.numeric(before) - as.numeric(tail(x$at, 1))) / 3600)))
}
for (s in c("home", "away")) {
  z <- mapply(pick, pre[[paste0(s, "_team")]], pre$kickoff_time)
  pre[[paste0("snap_", s)]] <- z[1, ]; pre[[paste0("snap_age_", s)]] <- as.numeric(z[2, ])
  z <- mapply(pick, pre[[paste0(s, "_team")]], pre$refreshed_at + 1800)
  pre[[paste0("runsnap_", s)]] <- z[1, ]
  cur <- coalesce(pre[[paste0("snap_", s)]], pre[[paste0(s, "_qb")]])
  pre[[paste0("btp_", s)]] <- cur != pre[[paste0("primary_", s)]]
}

# ---- live rule re-derived ----
est <- qbr_established(rd("depth_2025"))
for (s in c("home", "away")) pre[[paste0("est_", s)]] <- unname(est[pre[[paste0(s, "_team")]]])
lg <- bind_rows(lapply(c("home", "away"), function(s) data.frame(game_id = pre$game_id, week = pre$week, side = s,
  team = pre[[paste0(s, "_team")]], logged = pre[[paste0(s, "_qb_backup")]], est = pre[[paste0("est_", s)]],
  snap = pre[[paste0("runsnap_", s)]], actual = pre[[paste0(s, "_qb")]], final = !is.na(pre$home_score))))
lg$live_snap <- lg$snap != lg$est; lg$live_actual <- lg$actual != lg$est

# ---- forecast versions ----
v <- pre |> mutate(step_bt = qbr_step(bt_home, bt_away), step_btp = qbr_step(btp_home, btp_away),
  p_made = home_win_prob, p_none = qbr_prob(projected_margin, step_qb_adjustment, 0, margin_sigma),
  p_bt = qbr_prob(projected_margin, step_qb_adjustment, step_bt, margin_sigma),
  p_btp = qbr_prob(projected_margin, step_qb_adjustment, step_btp, margin_sigma))
fin <- v[!is.na(v$home_score), ]
g <- fin[fin$home_score != fin$away_score, ]; g$y <- as.integer(g$home_score > g$away_score)
if (anyNA(g[, c("p_made", "p_none", "p_bt", "p_btp", "bt_home", "bt_away")])) stop("unscored version")

# ---- scores ----
weights <- function(d) sapply(QBR_BLOCKS, function(b) qbr_weights(d, b, N_BOOT), simplify = FALSE)
W <- weights(g)
interval <- function(x, w = W) lapply(w, function(k) qbr_ci(x, k, rules$level))
SC <- list(brier = qbr_brier, logloss = qbr_logloss)
one <- function(p) lapply(SC, function(f) { x <- f(p, g$y); list(mean = mean(x), ci = interval(x)) })
versions <- list(as_made = one(g$p_made), removed = one(g$p_none), backtest_rule = one(g$p_bt), backtest_rule_pregame = one(g$p_btp))
adj <- function(step) list(adjusted = sum(step != 0), pct = 100 * mean(step != 0))
versions$as_made$games <- adj(g$step_qb_adjustment); versions$removed$games <- adj(0 * g$week)
versions$backtest_rule$games <- adj(g$step_bt); versions$backtest_rule_pregame$games <- c(adj(g$step_btp), list(with_chart = sum(!is.na(g$snap_home) & !is.na(g$snap_away)), sides_with_chart = sum(!is.na(g$snap_home)) + sum(!is.na(g$snap_away))))
pair <- function(a, b, a2 = a, b2 = b) lapply(SC, function(f) {
  d <- f(g[[a]], g$y) - f(g[[b]], g$y); d2 <- f(g[[a2]], g$y) - f(g[[b2]], g$y)
  weekout <- unlist(lapply(sort(unique(g$week)), function(k) {
    i <- g$week != k; c(list(dropped = k, diff = mean(d[i])), interval(d[i], weights(g[i, ]))) |> list() }), recursive = FALSE)
  cis <- c(interval(d), interval(d2), unlist(lapply(weekout, function(x) x[QBR_BLOCKS]), recursive = FALSE))
  hw <- vapply(interval(d), function(ci) diff(ci) / 2, 0)
  list(diff = mean(d), ci = interval(d), pregame_starter = list(diff = mean(d2), ci = interval(d2)), each_week_out = weekout,
    changed_games = sum(abs(d) > 1e-9), sd = stats::sd(d), detectable = max(hw), verdict = qbr_verdict(cis, QBR_SMALLEST_BRIER))
})
pairs <- list(made_vs_backtest = pair("p_made", "p_bt", "p_made", "p_btp"),
  made_vs_removed = pair("p_made", "p_none"), backtest_vs_removed = pair("p_bt", "p_none", "p_btp", "p_none"))
prim <- pairs$made_vs_backtest$brier
too_few <- prim$detectable > QBR_SMALLEST_BRIER
need <- ceiling((stats::qnorm(0.975) * prim$sd / QBR_SMALLEST_BRIER)^2)

# ---- calibration, and the side each version lowered ----
calib <- function(p) list(mean_forecast = 100 * mean(p), home_wins = sum(g$y), pct = 100 * mean(g$y),
  bins = lapply(1:5, function(k) { i <- pmin(floor(p * 5) + 1, 5) == k
    list(from = 20 * (k - 1), to = 20 * k, games = sum(i), home_wins = sum(g$y[i]), expected = sum(p[i])) }))
calibration <- list(as_made = calib(g$p_made), removed = calib(g$p_none), backtest_rule = calib(g$p_bt))
lowered <- function(step) { i <- step != 0; home <- step[i] < 0; q <- function(p) sum(ifelse(home, p[i], 1 - p[i]))
  list(games = sum(i), wins = sum(ifelse(home, g$y[i], 1 - g$y[i])), exp_as_made = q(g$p_made), exp_removed = q(g$p_none), exp_backtest = q(g$p_bt)) }
sides <- list(live = lowered(g$step_qb_adjustment), backtest = lowered(g$step_bt))

# ---- teams flagged in every logged game ----
first <- st |> arrange(week) |> group_by(team) |> summarise(first_qb = first(gsis_id), .groups = "drop")
nm <- rbind(setNames(sch[, c("home_qb_id", "home_qb_name")], c("id", "name")), setNames(sch[, c("away_qb_id", "away_qb_name")], c("id", "name")))
nm <- nm[!is.na(nm$id) & !duplicated(nm$id), ]; qbname <- function(id) nm$name[match(id, nm$id)]
tm <- lg |> filter(final) |> group_by(team) |> summarise(games = n(), flagged = sum(logged), .groups = "drop") |>
  left_join(first, by = "team") |> mutate(est = unname(est[team]), established_2025 = qbname(est), first_2026 = qbname(first_qb),
    every_game = flagged == games, offseason_change = est != first_qb)
bts <- bind_rows(transmute(fin, team = home_team, f = bt_home), transmute(fin, team = away_team, f = bt_away)) |> group_by(team) |> summarise(backtest_flagged = sum(f), .groups = "drop")
tm <- left_join(tm, bts, by = "team")
A <- tm$team[tm$every_game & tm$offseason_change]
g$with_always <- g$home_team %in% A | g$away_team %in% A
keep <- lapply(sort(unique(g$week)), function(k) g$week != k); WK <- lapply(keep, function(j) weights(g[j, ]))
grp <- function(p) lapply(SC, function(f) { x <- f(p, g$y); i <- g$with_always
  ci1 <- function(j) lapply(W, function(w) qbr_ci(x[j], w[j, , drop = FALSE], rules$level))
  d <- lapply(W, function(w) qbr_ci_groups(x, i, w, rules$level))
  out <- do.call(c, Map(function(j, ws) lapply(ws, function(w) qbr_ci_groups(x[j], i[j], w, rules$level)), keep, WK))
  list(with = list(mean = mean(x[i]), ci = ci1(i)), rest = list(mean = mean(x[!i]), ci = ci1(!i)), diff = mean(x[i]) - mean(x[!i]), diff_ci = d,
    detectable = max(vapply(d, function(ci) diff(ci) / 2, 0)), each_week_out = {
      z <- vapply(out, function(ci) ci[1] > 0 || ci[2] < 0, NA); wk <- rep(sort(unique(g$week)), each = length(W))
      list(intervals = length(out), exclude_zero = sum(z), which = paste(unique(paste("week", wk[z], "dropped,", names(out)[z], "blocks")), collapse = "; "), cis = unname(out)) }, verdict = qbr_verdict(c(d, out), 0)) })
one_side <- xor(g$home_team %in% A, g$away_team %in% A); hs <- g$home_team[one_side] %in% A
groups <- list(teams = length(A), names = paste(A, collapse = ", "), games_with = sum(g$with_always), games_rest = sum(!g$with_always),
  as_made = grp(g$p_made), removed = grp(g$p_none), one_side_games = sum(one_side),
  one_side_wins = sum(ifelse(hs, g$y[one_side], 1 - g$y[one_side])),
  one_side_exp_made = sum(ifelse(hs, g$p_made[one_side], 1 - g$p_made[one_side])),
  one_side_exp_removed = sum(ifelse(hs, g$p_none[one_side], 1 - g$p_none[one_side])))

# ---- how often each rule flags ----
flagcount <- function(d, h, a) { h <- d[[h]] %in% TRUE; a <- d[[a]] %in% TRUE
  list(games = nrow(d), any = sum(h | a), any_pct = 100 * mean(h | a), net = sum(h != a), both = sum(h & a), home_only = sum(h & !a), away_only = sum(a & !h)) }
weekly <- bind_rows(lapply(sort(unique(fin$week)), function(k) { d <- fin[fin$week == k, ]
  L <- flagcount(d, "home_qb_backup", "away_qb_backup"); B <- flagcount(d, "bt_home", "bt_away")
  data.frame(week = k, games = nrow(d), live_any = L$any, live_net = L$net, live_home_only = L$home_only, live_away_only = L$away_only, live_both = L$both, backtest_any = B$any, backtest_net = B$net) }))
MPATH <- "web/public/data/matchups_current_week.json"
runs <- lapply(c(before = "afbe24ff", at_0201 = "14bb75b4", at_0415 = "5dbefe2b"), function(h) {
  j <- fromJSON(paste(git("show", paste0(h, ":", MPATH)), collapse = "\n"), simplifyVector = FALSE)
  d <- bind_rows(lapply(Filter(function(x) !x$is_completed, j$matchups), function(x) data.frame(game_id = x$game_id, margin = x$projected_margin)))
  list(at = j$generated_at, d = d) })
up <- inner_join(runs$at_0201$d, runs$at_0415$d, by = "game_id", suffix = c("_a", "_b")) |>
  left_join(s26[, c("game_id", "home_team", "away_team")], by = "game_id")
at15 <- as.POSIXct("2026-12-25 10:00:00", tz = "UTC")
fl <- function(t) vapply(t, function(x) pick(x, at15)[1] != est[[x]], NA)
up$h <- fl(up$home_team); up$a <- fl(up$away_team); up$step <- qbr_step(up$h, up$a)
run_check <- list(games = nrow(up), any = sum(up$h | up$a), any_pct = 100 * mean(up$h | up$a), net = sum(up$step != 0), both = sum(up$h & up$a),
  moved = sum(abs(up$margin_b - up$margin_a) > 0.8), explained = sum(abs(up$margin_b - up$margin_a - up$step) < 0.11), at_0201 = runs$at_0201$at, at_0415 = runs$at_0415$at)
open <- v[is.na(v$home_score), ]

# ---- stand-in for the depth chart, measured on 2025 ----
dc <- rd("depth_2025"); q <- dc[dc$pos_abb %in% "QB" & dc$pos_rank %in% 1, ]
q$t <- as.POSIXct(sub("Z$", "", q$dt), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC"); q <- q[order(q$t), ]
s25 <- sch[sch$season == 2025 & sch$game_type == "REG" & !is.na(sch$home_score), ]
t25 <- qbr_starter_table(s25)
t25$ko <- as.POSIXct(paste(s25$gameday, s25$gametime), format = "%Y-%m-%d %H:%M", tz = "America/New_York")[match(t25$game_id, s25$game_id)]
t25$dc <- mapply(function(t, k) { x <- q$gsis_id[q$team == t & as.numeric(q$t) < as.numeric(k)]; if (length(x)) tail(x, 1) else NA }, t25$team, t25$ko)
f1 <- compute_qb_backup_flags(transmute(t25, season, week, team, gsis_id = dc)) |> transmute(week, team, by_chart = qb_backup_started)
f2 <- compute_qb_backup_flags(t25[, c("season", "week", "team", "gsis_id")]) |> transmute(week, team, by_listed = qb_backup_started)
cmp <- inner_join(f1, f2, by = c("week", "team")); late <- cmp$week >= min(g$week); ok <- !is.na(cmp$by_chart) & !is.na(cmp$by_listed)
games25 <- function(col, wk = range(s25$week)) { s25 <- s25[s25$week >= wk[1] & s25$week <= wk[2], ]
  h <- cmp[[col]][match(paste(s25$home_team, s25$week), paste(cmp$team, cmp$week))]; a <- cmp[[col]][match(paste(s25$away_team, s25$week), paste(cmp$team, cmp$week))]
  list(games = nrow(s25), any = sum(h %in% TRUE | a %in% TRUE), any_pct = 100 * mean(h %in% TRUE | a %in% TRUE), net = sum((h %in% TRUE) != (a %in% TRUE))) }
standin <- list(same_starter = sum(t25$dc == t25$gsis_id, na.rm = TRUE), starters = sum(!is.na(t25$dc) & !is.na(t25$gsis_id)),
  same_flag = sum((cmp$by_chart == cmp$by_listed)[ok]), flags = sum(ok), same_flag_late = sum((cmp$by_chart == cmp$by_listed)[ok & late]), flags_late = sum(ok & late),
  chart = games25("by_chart"), listed = games25("by_listed"),
  chart_same_weeks = games25("by_chart", range(fin$week)), listed_same_weeks = games25("by_listed", range(fin$week)),
  snap_2026_same = sum(c(fin$snap_home == fin$home_qb, fin$snap_away == fin$away_qb), na.rm = TRUE), snap_2026 = sum(!is.na(c(fin$snap_home, fin$snap_away))),
  snap_age_max = max(c(fin$snap_age_home, fin$snap_age_away), na.rm = TRUE), pregame_flag_differs = sum(c(g$btp_home != g$bt_home, g$btp_away != g$bt_away)))
kn <- !is.na(lg$snap)
rederive <- list(sides = nrow(lg), with_snapshot = sum(kn), agree_snapshot = sum((lg$live_snap == lg$logged)[kn]),
  sides_final = sum(lg$final), agree_actual_final = sum((lg$live_actual == lg$logged)[lg$final]))

# ---- exploratory (amendment 2) ----
sf <- bind_rows(transmute(fin, team = home_team, live = home_qb_backup, bt = bt_home), transmute(fin, team = away_team, live = away_qb_backup, bt = bt_away))
clean <- tm$team[tm$every_game & tm$offseason_change & tm$backtest_flagged == 0]
overlap <- list(sides = nrow(sf), live = sum(sf$live), backtest = sum(sf$bt), both = sum(sf$live & sf$bt), live_only = sum(sf$live & !sf$bt), backtest_only = sum(!sf$live & sf$bt),
  offseason_teams = sum(tm$offseason_change), always_teams = sum(tm$every_game), always_no_offseason = sum(tm$every_game & !tm$offseason_change),
  always_live_never_backtest = paste(clean, collapse = ", "), n_always_live_never_backtest = length(clean),
  always_side_flags = sum(tm$flagged[tm$team %in% A]), always_side_backtest = sum(tm$backtest_flagged[tm$team %in% A]))
led <- fromJSON(paste(git("show", paste0(TIP, ":web/public/data/forecast_ledger.json")), collapse = "\n"))$rows
lp <- led$home_win_probability[match(fin$game_id, led$game_id)]; kind <- led$kind[match(fin$game_id, led$game_id)]
hit <- function(p) abs(lp - pmin(pmax(p, 0.001), 0.999)) < 2e-6
netadj <- fin$step_qb_adjustment != 0; lk <- !is.na(kind) & kind != "backtest"
ledger <- list(rows = sum(lk), same_as_log = sum(hit(fin$p_made) & lk), adjusted = sum(lk & netadj), equals_removed = sum(hit(fin$p_none) & netadj & lk),
  removed_games = paste(fin$game_id[hit(fin$p_none) & netadj & lk], collapse = ", "), brier = mean(((lp - (fin$home_score > fin$away_score))^2)[lk & fin$home_score != fin$away_score]),
  la_sea_flags = sum(unlist(pre[pre$game_id == "2026_16_LA_SEA", c("home_qb_backup", "away_qb_backup")])))

# ---- exploratory (amendment 3): starters taken from play-by-play ----
ros26 <- rd("rosters"); qbs <- unique(ros26$gsis_id[ros26$position %in% "QB"])
pb <- rd("pbp_2026"); pb <- pb[pb$qb_dropback %in% 1 & pb$passer_player_id %in% qbs, c("game_id", "play_id", "posteam", "passer_player_id")]
pb <- pb[order(pb$game_id, pb$play_id), ]; pb <- pb[!duplicated(pb[, c("game_id", "posteam")]), ]
sp <- st; hitp <- match(paste(sp$game_id, sp$team), paste(pb$game_id, pb$posteam))
sp$gsis_id <- coalesce(pb$passer_player_id[hitp], sp$gsis_id)
bp <- compute_qb_backup_flags(sp[, c("season", "week", "team", "gsis_id")])
lp2 <- function(t, w) bp$qb_backup_started[match(paste(t, w), paste(bp$team, bp$week))]
fp <- fin; fp$h <- lp2(fp$home_team, fp$week); fp$a <- lp2(fp$away_team, fp$week)
gp <- fp[match(g$game_id, fp$game_id), ]; p_pbp <- qbr_prob(g$projected_margin, g$step_qb_adjustment, qbr_step(gp$h, gp$a), g$margin_sigma)
stpair <- lapply(SC, function(f) { d <- f(g$p_made, g$y) - f(p_pbp, g$y); list(score = mean(f(p_pbp, g$y)), score_ci = interval(f(p_pbp, g$y)), diff = mean(d), ci = interval(d), changed_games = sum(abs(d) > 1e-9)) })
for (s in names(SC)) if (sign(stpair[[s]]$diff) != sign(pairs$made_vs_backtest[[s]]$diff) && grepl("^cannot be told apart", pairs$made_vs_backtest[[s]]$verdict))
  pairs$made_vs_backtest[[s]]$verdict <- "cannot be told apart (versions disagree)"
sidesp <- bind_rows(transmute(fp, team = home_team, live = home_qb_backup, bt = h), transmute(fp, team = away_team, live = away_qb_backup, bt = a))
key <- match(paste(lg$game_id, lg$team), paste(sp$game_id, sp$team))
pbp <- c(list(sides = nrow(sp), from_pbp = sum(!is.na(hitp)), listed_differs = sum(sp$gsis_id != st$gsis_id), flags = flagcount(fp, "h", "a"), adjusted = sum(gp$h != gp$a),
  live_sides = sum(sidesp$live), backtest_sides = sum(sidesp$bt), both = sum(sidesp$live & sidesp$bt),
  always_side_backtest = sum(sidesp$bt[sidesp$team %in% A]), agree_live = sum(((sp$gsis_id[key] != lg$est) == lg$logged)[lg$final])), stpair)
pbp$pct_adjusted <- 100 * pbp$adjusted / nrow(g)

# ---- exploratory (amendment 6): starters taken from the 2026 depth charts ----
dc6 <- rd("depth_2026"); q6 <- dc6[dc6$pos_abb %in% "QB" & dc6$pos_rank %in% 1, ]
q6$t <- as.POSIXct(sub("Z$", "", q6$dt), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC"); if (anyNA(q6$t)) stop("unread chart time")
if (anyDuplicated(q6[, c("team", "t")])) stop("two first quarterbacks in one chart")
q6 <- q6[order(q6$t), ]
charted <- function(team, before) mapply(function(t, b) { x <- q6$gsis_id[q6$team == t & as.numeric(q6$t) < b]; if (length(x)) tail(x, 1) else NA }, team, as.numeric(before), USE.NAMES = FALSE)
ko6 <- as.POSIXct(paste(s26$gameday, s26$gametime), format = "%Y-%m-%d %H:%M", tz = "America/New_York")
sc <- st; sc$gsis_id <- charted(sc$team, ko6[match(sc$game_id, s26$game_id)])
bc <- compute_qb_backup_flags(sc[, c("season", "week", "team", "gsis_id")]); kc <- function(t, w) match(paste(t, w), paste(bc$team, bc$week))
fc <- fin
for (s in c("home", "away")) { tt <- fc[[paste0(s, "_team")]]; r <- kc(tt, fc$week)
  fc[[paste0("cur_", s)]] <- charted(tt, fc$refreshed_at); fc[[paste0("ch_", s)]] <- fc[[paste0("cur_", s)]] != bc$primary_qb_asof[r]
  fc[[paste0("ck_", s)]] <- bc$qb_backup_started[r]; fc[[paste0("lv_", s)]] <- fc[[paste0("cur_", s)]] != unname(est[tt]) }
cc <- fc[match(g$game_id, fc$game_id), ]; if (anyNA(cc[, c("ch_home", "ch_away", "ck_home", "ck_away")])) stop("a scored game has no chart")
cpair <- function(h, a) { st6 <- qbr_step(cc[[h]], cc[[a]]); q <- qbr_prob(g$projected_margin, g$step_qb_adjustment, st6, g$margin_sigma)
  c(list(flags = flagcount(fc, h, a), adjusted = sum(st6 != 0), pct_adjusted = 100 * mean(st6 != 0), p = q), lapply(SC, function(f) { d <- f(g$p_made, g$y) - f(q, g$y); r <- f(q, g$y) - f(g$p_none, g$y)
    list(score = mean(f(q, g$y)), score_ci = interval(f(q, g$y)), diff = mean(d), ci = interval(d), changed_games = sum(abs(d) > 1e-9), minus_removed = mean(r), minus_removed_ci = interval(r)) })) }
chart6 <- list(at_forecast = cpair("ch_home", "ch_away"), at_kickoff = cpair("ck_home", "ck_away")); p_chart <- chart6$at_forecast$p; chart6 <- lapply(chart6, function(z) z[names(z) != "p"])
both <- function(a) c(fc[[paste0(a, "_home")]], fc[[paste0(a, "_away")]]); lgd <- c(fc$home_qb_backup, fc$away_qb_backup)
chart6 <- c(chart6, list(sides = length(lgd), live_agrees = sum(both("lv") == lgd, na.rm = TRUE), live_differs = paste(paste(c(fc$home_team, fc$away_team), "week", c(fc$week, fc$week))[!(both("lv") == lgd) %in% TRUE], collapse = ", "),
  backtest_sides = sum(both("ch")), both_sides = sum(both("ch") & lgd), same_as_listed = sum(both("ch") == c(fc$bt_home, fc$bt_away)), listed_starter_differs = sum(sc$gsis_id != st$gsis_id, na.rm = TRUE), team_games = nrow(sc), no_chart = sum(is.na(sc$gsis_id)),
  first_chart = min(q6$dt), last_chart = max(q6$dt)))

# ---- write ----
gc <- g |> transmute(game_id, week, home_team, away_team, home_score, away_score, refreshed_at = format(refreshed_at, tz = "UTC", "%Y-%m-%dT%H:%M:%SZ"), margin_sigma,
  projected_margin, step_logged = step_qb_adjustment, home_live = home_qb_backup, away_live = away_qb_backup, home_backtest = bt_home, away_backtest = bt_away,
  home_starter = qbname(home_qb), away_starter = qbname(away_qb), home_established_2025 = qbname(est_home), away_established_2025 = qbname(est_away),
  home_primary_asof = qbname(primary_home), away_primary_asof = qbname(primary_away), home_snapshot = coalesce(qbname(snap_home), snap_home), away_snapshot = coalesce(qbname(snap_away), snap_away),
  p_as_made = p_made, p_removed = p_none, p_backtest = p_bt, p_backtest_pregame = p_btp, p_backtest_pbp = p_pbp, p_backtest_chart = p_chart, home_backtest_chart = cc$ch_home, away_backtest_chart = cc$ch_away, home_backtest_pbp = gp$h, away_backtest_pbp = gp$a, home_won = y, with_always)
write.csv(gc, file.path(DIR, paste0(NAME, "_games.csv")), row.names = FALSE)
write.csv(tm |> transmute(team, games, live_flagged = flagged, backtest_flagged, established_2025, first_2026, every_game, offseason_change), file.path(DIR, paste0(NAME, "_teams.csv")), row.names = FALSE)
write.csv(lg[(lg$logged != lg$live_actual & lg$final) | (kn & lg$logged != lg$live_snap), ] |> mutate(across(c(est, snap, actual), ~ coalesce(qbname(.x), .x))), file.path(DIR, paste0(NAME, "_flag_mismatches.csv")), row.names = FALSE)
res <- list(settings = c(rules[c("issue", "seed", "level", "smallest_difference")], list(n_boot = N_BOOT)),
  audit = list(skill_version = rules$skill_version, source_commit = git("rev-parse", "HEAD"), rules_commit = git("log", "--diff-filter=A", "--format=%h", "--", file.path(DIR, paste0(NAME, "_rules.json"))),
    data_files = rules$data_files),
  population = list(logged = nrow(pre), final = nrow(fin), ties = nrow(fin) - nrow(g), scored = nrow(g), open = nrow(open), weeks = qbr_n_blocks(g, "week"), teams = qbr_n_blocks(g, "team"),
    first_week = min(g$week), last_week = max(g$week), sigma_old = sum(g$margin_sigma != 12.6)),
  counts = list(live = flagcount(fin, "home_qb_backup", "away_qb_backup"), backtest = flagcount(fin, "bt_home", "bt_away"), open_live = flagcount(open, "home_qb_backup", "away_qb_backup"), weekly = weekly),
  run_check = run_check, versions = versions, pairs = pairs, primary = list(too_few = too_few, games_needed = need, verdict = pairs$made_vs_backtest$brier$verdict),
  calibration = calibration, sides = sides, groups = groups, overlap = overlap, ledger = ledger, pbp_starters = pbp, chart_2026 = chart6, standin = standin, rederive = rederive)
write_json(res, file.path(DIR, paste0(NAME, "_study_results.json")), auto_unbox = TRUE, digits = 6, na = "null", pretty = TRUE)
cat("done\n")
