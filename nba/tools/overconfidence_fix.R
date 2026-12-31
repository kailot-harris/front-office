# Test of the three planned fixes, issue 637 steps 4 and 5. Rules: docs/research/overconfidence_fix_rules.md.
# Rscript tools/overconfidence_fix.R --ratings   build and prove the inputs of every fix (reads no result)
# Rscript tools/overconfidence_fix.R --score     learn and score once those inputs are committed
# BT637 = folder holding data/, seasons/ and fix_ratings/.
suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })
for (f in c("tools/matching_check_lib.R", "tools/season_rebuild_lib.R", "tools/overconfidence_lib.R", "tools/overconfidence_fix_lib.R", "R/atomic_write.R")) source(f)
a <- commandArgs(TRUE); B <- Sys.getenv("BT637"); stopifnot(nzchar(B), length(a) == 1, a %in% c("--ratings", "--score"))
MAN <- "docs/research/overconfidence_fix_ratings.json"; OUT <- "docs/research/overconfidence_fix"; FR <- file.path(B, "fix_ratings")
rules <- read_json("docs/research/overconfidence_fix_rules.json", simplifyVector = TRUE)
stopifnot(identical(as.integer(rules$scored), FX_SCORED), identical(as.integer(rules$learning_only), FX_LEARN_ONLY), identical(rules$fixes, FX_FIXES), all(rules$update_weights == FX_UPDATE),
          setequal(rules$checks, FX_CHECKS), setequal(rules$blocks, OC_BLOCKS), rules$smallest_difference$log_loss_gain == FX_SMALLEST, rules$reweight_step == .05)
git <- function(...) system2("git", c(...), stdout = TRUE)
md5 <- function(f) unname(tools::md5sum(f))
inp <- fromJSON("docs/research/season_rebuild_inputs.json"); now <- md5(file.path(B, "data", inp$file))
if (anyNA(now) || any(now != inp$md5)) stop("a listed input is missing or changed")
files <- function(s) list.files(file.path(B, "seasons", paste0("season_", s)), "^\\d{4}-\\d{2}-\\d{2}\\.rds$", full.names = TRUE)
old <- fromJSON("docs/research/overconfidence_forecasts.json")
for (s in OC_SEASONS) { t <- tempfile(); f <- files(s); writeLines(paste(basename(f), md5(f)), t, sep = "\n"); if (md5(t) != old$md5_of_md5s[old$season == s]) stop("the rebuilt forecasts of ", s, " changed") }
games <- function(s) sr_season_games(sr_regular(as.data.frame(arrow::read_parquet(file.path(B, "data/schedule", sprintf("nba_schedule_%d.parquet", s))))), s)

if (a == "--ratings") {
  dir.create(FR, showWarnings = FALSE); boxes <- function(y) as.data.frame(readRDS(file.path(B, "data/box", sprintf("player_box_%d.rds", y))))
  live <- fx_live_functions(new.env()); RC <- paste0("rating_", c("bottom_up", "rapm", "shot_fatigue", "embeddings")); proof <- list()
  for (SE in OC_SEASONS) {
    S <- games(SE); S <- S[, !names(S) %in% c("home_score", "away_score", "home_winner", "away_winner")]; op <- min(as.Date(S$game_date))
    box <- boxes(SE); box <- box[box$season_type %in% 2 & as.character(box$game_id) %in% as.character(S$game_id), ]
    prev <- bind_rows(lapply((SE - 3):(SE - 1), boxes)); past <- fx_past(prev, SE); cur <- fx_box(box)
    on <- box[!is.na(box$minutes) & box$minutes > 0, ]; f <- files(SE); spot <- round(length(f) * c(.35, .8)); e1 <- e3 <- c(); e2 <- list(); rows <- list()
    for (i in seq_along(f)) {
      z <- readRDS(f[i]); D <- as.Date(z$date); R <- as.data.frame(z$ratings); g <- z$forecasts; M <- as.matrix(R[, RC])
      ro <- mc_games_only_roster(box, prev, D, op + 13, SE - 1, 1200)
      PT <- c(list(now = fx_bpm(past, NULL, D, NA)), lapply(setNames(FX_UPDATE, FX_UPDATE), function(w) fx_bpm(past, cur, D, w)))
      raw <- lapply(PT, function(P) fx_rate(ro$team_name, ro$player_id, ro$player_name, P)[R$team_name]); if (anyNA(unlist(raw))) stop("a team has no rating on ", D)
      cen <- lapply(raw, function(v) round(v - mean(v), 2)); e1 <- c(e1, abs(cen$now - M[, 1]))
      if (i %in% spot) for (w in c(1.5, 6)) { t <- tempfile(fileext = ".rds"); saveRDS(bind_rows(prev, box[as.Date(box$game_date) < D, ]), t); L <- fx_live_bpm(live, t, SE, w); unlink(t)
        v <- vapply(R$team_name, function(k) live$compute_team_live_rating(k, as_tibble(ro), L)$net_rating, 0); e2[[length(e2) + 1]] <- data.frame(date = format(D), weight = w, largest = max(abs(round(v - mean(v), 2) - cen[[as.character(w)]]))) }
      h <- match(g$home_team, R$team_name); v <- match(g$away_team, R$team_name); stopifnot(!anyNA(h), !anyNA(v))
      sched <- ifelse(is.na(g$comp_schedule), 0, g$comp_schedule); home_on <- as.numeric(g$comp_home_court != 0); stopifnot(all(g$comp_home_court %in% c(0, FX_HOME)))
      fit <- lapply(cen, function(k) fx_reblend(M, k - cen$now)); stopifnot(identical(fit$now$net, round(c(M %*% FX_WEIGHTS), 2)), max(abs(fit$now$net - R$ensemble_net_rating)) < .011)
      gap <- function(k) round(fit[[k]]$net[h] - fit[[k]]$net[v], 2); sg <- function(k) fx_sigma(fit[[k]]$sd[h], fit[[k]]$sd[v])
      e3 <- c(e3, abs(pnorm((gap("now") + FX_HOME * home_on + sched) / sg("now")) - g$predicted_home_win_prob))
      o <- on[as.character(on$game_id) %in% as.character(g$game_id), ]; key <- paste(o$game_id, o$team_name)
      dl <- function(k) { r <- fx_rate(key, as.integer(o$athlete_id), o$athlete_display_name, PT[[k]]); r1 <- function(t) unname(r[paste(g$game_id, t)]); FX_BOX_SHARE * ((r1(g$home_team) - r1(g$away_team)) - unname(raw[[k]][g$home_team] - raw[[k]][g$away_team])) }
      q <- data.frame(season = SE, game_id = as.character(g$game_id), game_date = as.Date(g$game_date), as_of = D, weekly_run = g$weekly_run %in% TRUE, home_on = home_on, sched = sched, gap = gap("now"), sigma = sg("now"), dl = dl("now"))
      H <- M[h, , drop = FALSE]; A <- M[v, , drop = FALSE]; colnames(H) <- paste0("h", 1:4); colnames(A) <- paste0("a", 1:4); q <- cbind(q, H, A)
      for (w in as.character(FX_UPDATE)) { q[[paste0("gap_", w)]] <- gap(w); q[[paste0("sigma_", w)]] <- sg(w); q[[paste0("dl_", w)]] <- dl(w) }
      rownames(q) <- NULL; rows[[i]] <- q }
    x <- do.call(rbind, rows); write_rds_atomic(x, file.path(FR, sprintf("season_%d.rds", SE))); e2 <- do.call(rbind, e2)
    proof[[length(proof) + 1]] <- data.frame(season = SE, dates = length(f), team_dates = length(e1), rating_within_0.02 = mean(e1 <= .02 + 1e-9), rating_largest = max(e1), live_dates = paste(unique(e2$date), collapse = ", "), live_largest = max(e2$largest),
      forecasts = nrow(x), chance_largest = max(e3), daily_without_box_score = sum(is.na(x$dl) & x$as_of == x$game_date), file = sprintf("season_%d.rds", SE), md5 = md5(file.path(FR, sprintf("season_%d.rds", SE))))
    print(proof[[length(proof)]]) }
  p <- do.call(rbind, proof); good <- all(p$rating_within_0.02 >= .999) && all(p$live_largest <= .02 + 1e-9) && all(p$chance_largest <= .0002)
  write_json_atomic(list(all_proofs_pass = good, seasons = p), MAN, pretty = TRUE, auto_unbox = TRUE, digits = 8); cat("all proofs pass:", good, "\n"); quit(save = "no", status = if (good) 0 else 1) }

if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files")
need <- c(MAN, paste0("docs/research/overconfidence_fix_rules.", c("md", "json")), "tools/overconfidence_lib.R", "tools/overconfidence_fix_lib.R", "tools/overconfidence_fix.R", "tests/test_overconfidence_fix.R")
if (length(git("ls-files", need)) != length(need)) stop("rules, scripts, test and ratings list must be committed first")
m <- fromJSON(MAN); if (!isTRUE(m$all_proofs_pass) || any(md5(file.path(FR, m$seasons$file)) != m$seasons$md5)) stop("the ratings are not the proved, committed ones")
load1 <- function(set) { d <- oc_prepare(do.call(rbind, lapply(OC_SEASONS, function(s) oc_join(do.call(rbind, lapply(files(s), function(z) readRDS(z)$forecasts[, c("game_id", "game_date", "season", "predicted_home_win_prob", "as_of", "weekly_run")])), games(s), set))))
  x <- do.call(rbind, lapply(OC_SEASONS, function(s) readRDS(file.path(FR, sprintf("season_%d.rds", s))))); x <- if (set == "daily") x[x$as_of == x$game_date, ] else x[x$weekly_run, ]
  i <- match(d$game_id, x$game_id); stopifnot(!anyNA(i), nrow(x) == nrow(d), all(x$game_date[i] == d$game_date)); d$days <- d$t30 * 30; cbind(d, x[i, setdiff(names(x), c("season", "game_id", "game_date", "as_of", "weekly_run"))]) }
daily <- load1("daily"); weekly <- load1("weekly")
r <- fx_score(daily, weekly, rules$n_boot, rules$seed); fc <- r$forecasts; r$forecasts <- NULL
r <- c(list(settings_used = rules[c("skill", "issue", "seed", "n_boot")], audit = list(source_commit = git("rev-parse", "HEAD"), run_at = format(Sys.time(), "%Y-%m-%d %H:%M"), games_scored = sum(!daily$cup_final & daily$season %in% FX_SCORED))), r)
dir.create(OUT, showWarnings = FALSE)
write_csv_atomic(cbind(fc[, 1:2], daily[match(fc$game_id, daily$game_id), c("game_date", "home", "away", "y", "cup_final", "min_played")], fc[, -(1:2)]), file.path(OUT, "games.csv"), row.names = FALSE)
write_json_atomic(r, file.path(OUT, "results.json"), pretty = TRUE, auto_unbox = TRUE, digits = 8)
cat("winner:", r$winner, "|", r$answer, "\n"); print(r$passes); print(r$passes_weekly); print(unlist(r$verdict)); print(r$settings); print(r$backup); print(r$intervals, digits = 3); print(r$intervals_now, digits = 3); print(r$over_shrinking); print(r$winner_against_other_passing); print(r$parts, digits = 4)
