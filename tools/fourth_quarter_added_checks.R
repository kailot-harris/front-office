# ==============================================================================
# tools/fourth_quarter_added_checks.R - descriptive checks added AFTER the
# fourth-quarter study's results (NBA_analytics#556, orchestrator review).
#
# Changes no rule, verdict or committed result. Fit seasons only (the usable list
# in docs/research/fourth_quarter_rules.json); the holdout is not re-scored.
#   1. Like-for-like: split-half net r for each earlier quarter alone (Q1, Q2, Q3),
#      each a quarter's worth of possessions like Q4, beside Q4 itself, and the
#      Spearman-Brown prediction from the Q1-3 r down to Q4's possession count.
#   2. Season-centred offence / defence / net r for Q4 (each half's value minus
#      that season's mean across teams), since raw offence and defence share
#      the league's scoring level within a season.
# Same possession rule, garbage-time rule (Q4 only), halves and minimums as the
# study; 1,000 team-season bootstrap resamples, seed 556.
# Usage: Rscript tools/fourth_quarter_added_checks.R
# ==============================================================================

src <- readLines("tools/fourth_quarter_study.R")
Sys.setenv(Q4_PHASE = "rules")
eval(parse(text = src[1:(grep("^# ---- Rules phase", src) - 1)]))
RULES <- jsonlite::fromJSON("docs/research/fourth_quarter_rules.json")
FIT <- as.integer(RULES$seasons$usable_fit)
OUT_ADDED <- file.path("docs", "research", "fourth_quarter_added_checks.json")

# Per-quarter offence and defence points and possessions, added to the study's table.
team_games_study <- team_games
team_games <- function(d) {
  tg <- team_games_study(d)
  d <- d[d$period_number <= 3, , drop = FALSE]
  add <- list()
  for (sd in c("home", "away")) {
    pts <- if (sd == "home") d$pts_home else d$pts_away; pts[is.na(pts)] <- 0
    pst <- if (sd == "home") d$poss_start_home else d$poss_start_away
    m <- do.call(cbind, lapply(1:3, function(q) cbind(pts * (d$period_number == q), pst * (d$period_number == q))))
    colnames(m) <- as.vector(t(outer(1:3, c("pts", "poss"), function(q, k) sprintf("%s_q%d", k, q))))
    add[[sd]] <- rowsum(m, d$game_id)
  }
  me <- ifelse(tg$home, "home", "away"); op <- ifelse(tg$home, "away", "home")
  for (cl in colnames(add$home)) {
    tg[[paste0("off_", cl)]] <- ifelse(me == "home", add$home[tg$game_id, cl], add$away[tg$game_id, cl])
    tg[[paste0("def_", cl)]] <- ifelse(op == "home", add$home[tg$game_id, cl], add$away[tg$game_id, cl])
  }
  tg
}

tg <- do.call(rbind, lapply(FIT, function(s) { message("season ", s); derive_season(s)$tg }))
tg <- tg[tg$season_type == 2L, , drop = FALSE]
tg <- add_halves(tg)
tg$half_oddeven <- ifelse(tg$sched_k %% 2 == 1, "A", "B")

set.seed(SEED)
pair_r <- function(a, b) {
  ok <- is.finite(a) & is.finite(b); a <- a[ok]; b <- b[ok]; n <- length(a)
  bs <- replicate(N_BOOT, { i <- sample.int(n, n, TRUE); cor(a[i], b[i]) })
  ci <- unname(quantile(bs, c(.025, .975)))
  list(units = n, r = cor(a, b), lo = ci[1], hi = ci[2])
}
unit <- paste(tg$season, tg$team)
halves <- function(col) {
  f <- function(p, q) { x <- tapply(tg[[p]], list(unit, tg[[col]]), sum) / tapply(tg[[q]], list(unit, tg[[col]]), sum); x }
  f
}
slices <- list(Q1 = c("pts_q1", "poss_q1"), Q2 = c("pts_q2", "poss_q2"), Q3 = c("pts_q3", "poss_q3"),
               Q4_garbage_dropped = c("pts_q4_main", "poss_q4_main"), Q4_all_possessions = c("pts_q4_all", "poss_q4_all"),
               Q1_to_Q3 = c("pts_q13", "poss_q13"))
quarter_rows <- list(); centred_rows <- list()
for (col in c("half_date", "half_oddeven")) {
  f <- halves(col)
  split_name <- if (col == "half_date") "first_vs_second_half" else "odd_vs_even"
  for (nm in names(slices)) {
    k <- slices[[nm]]
    off <- f(paste0("off_", k[1]), paste0("off_", k[2])); def <- f(paste0("def_", k[1]), paste0("def_", k[2]))
    net <- off - def
    r <- pair_r(net[, "A"], net[, "B"])
    quarter_rows[[length(quarter_rows) + 1]] <- data.frame(split = split_name, slice = nm,
      possessions_per_team_season = sum(tg[[paste0("off_", k[2])]]) / length(unique(unit)),
      units = r$units, net_r = r$r, lo = r$lo, hi = r$hi)
    if (nm == "Q4_garbage_dropped") {
      season <- sub(" .*", "", rownames(off))
      cen <- function(x) x - ave(x, season, FUN = function(v) mean(v, na.rm = TRUE))
      for (ms in c("off", "def", "net")) {
        m <- switch(ms, off = off, def = def, net = net)
        raw <- pair_r(m[, "A"], m[, "B"]); cc <- pair_r(cen(m[, "A"]), cen(m[, "B"]))
        centred_rows[[length(centred_rows) + 1]] <- data.frame(split = split_name, measure = ms,
          units = raw$units, r_raw = raw$r, r_season_centred = cc$r, lo_centred = cc$lo, hi_centred = cc$hi)
      }
    }
  }
}
qr <- do.call(rbind, quarter_rows); cr <- do.call(rbind, centred_rows)
# Spearman-Brown prediction from Q1-3 down to Q4's possession count (ratio k)
k <- sum(tg$off_poss_q4_main) / sum(tg$off_poss_q13)
sb_down <- function(r) k * r / (1 + (k - 1) * r)
pred <- sapply(c("first_vs_second_half", "odd_vs_even"), function(sp) sb_down(qr$net_r[qr$split == sp & qr$slice == "Q1_to_Q3"]))
out <- list(issue = 556L, added_after_results = TRUE, changes_rules_or_verdicts = FALSE, seed = SEED, n_boot = N_BOOT,
            fit_seasons = FIT, team_seasons = length(unique(unit)),
            possession_ratio_q4_to_q13 = k, spearman_brown_predicted_q4_net_r = as.list(pred),
            quarter_net_r = qr, q4_season_centred = cr,
            generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"))
write(jsonlite::toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), OUT_ADDED)
print(qr); print(cr); print(pred); print(k)
