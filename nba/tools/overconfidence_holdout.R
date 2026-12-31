# One-time holdout test, issue 637 step 5. Rules: docs/research/overconfidence_holdout_rules.md. BT637 = study data folder.
# Rscript tools/overconfidence_holdout.R --fit       which weight the choosing seasons pick (no holdout file is read)
# Rscript tools/overconfidence_holdout.R --parity    the ratings code must reproduce the committed 2023-24 ratings
# Rscript tools/overconfidence_holdout.R --ratings   build and prove the ratings of 2024-25 and 2025-26 (reads no result)
# Rscript tools/overconfidence_holdout.R --score     score once
suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })
for (f in c("tools/matching_check_lib.R", "tools/season_rebuild_lib.R", "tools/overconfidence_lib.R", "tools/overconfidence_fix_lib.R", "tools/overconfidence_holdout_lib.R", "R/atomic_write.R")) source(f)
a <- commandArgs(TRUE); B <- Sys.getenv("BT637"); stopifnot(nzchar(B), length(a) == 1, a %in% c("--fit", "--parity", "--ratings", "--score"))
R <- function(x) file.path("docs/research", paste0("overconfidence_", x)); FR <- file.path(B, "holdout_ratings"); OLD <- file.path(B, "fix_ratings"); MAN <- R("holdout_inputs.json")
if (!ho_same_as_frozen(read_json(R("holdout_frozen.json"), simplifyVector = TRUE))) stop("code and frozen settings disagree")
git <- function(...) system2("git", c(...), stdout = TRUE); md5 <- function(f) unname(tools::md5sum(f))
if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files")
inp <- fromJSON("docs/research/season_rebuild_inputs.json"); now <- md5(file.path(B, "data", inp$file)); if (anyNA(now) || any(now != inp$md5)) stop("a listed input is missing or changed")
files <- function(s) list.files(file.path(B, "seasons", paste0("season_", s)), "^\\d{4}-\\d{2}-\\d{2}\\.rds$", full.names = TRUE)
print_of <- function(s) { t <- tempfile(); f <- files(s); writeLines(paste(basename(f), md5(f)), t, sep = "\n"); md5(t) }
data <- function(kind, y) { f <- sprintf(c(schedule = "schedule/nba_schedule_%d.parquet", box = "box/player_box_%d.rds")[[kind]], y); if (!f %in% inp$file) stop("not a listed input: ", f)
  as.data.frame(if (kind == "box") readRDS(file.path(B, "data", f)) else arrow::read_parquet(file.path(B, "data", f))) }
games <- function(s) sr_season_games(sr_regular(data("schedule", s)), s)
load1 <- function(seasons, set, dir, prep) { d <- prep(do.call(rbind, lapply(seasons, function(s) oc_join(do.call(rbind, lapply(files(s), function(z) readRDS(z)$forecasts[, c("game_id", "game_date", "season", "predicted_home_win_prob", "as_of", "weekly_run")])), games(s), set))))
  x <- do.call(rbind, lapply(seasons, function(s) readRDS(file.path(dir, sprintf("season_%d.rds", s))))); x <- if (set == "daily") x[x$as_of == x$game_date, ] else x[x$weekly_run, ]
  i <- match(d$game_id, x$game_id); stopifnot(!anyNA(i), nrow(x) == nrow(d), all(x$game_date[i] == d$game_date)); d$days <- d$t30 * 30; cbind(d, x[i, setdiff(names(x), c("season", "game_id", "game_date", "as_of", "weekly_run"))]) }
build <- function(SE, live) { S <- games(SE); S <- S[, !names(S) %in% c("home_score", "away_score", "home_winner", "away_winner")]; ho_ratings(SE, S, data("box", SE), bind_rows(lapply((SE - 3):(SE - 1), data, kind = "box")), files(SE), live) }

if (a == "--fit") { if (file.exists(R("holdout_fit_results.json"))) stop("the fit results exist and are not overwritten")
  m <- fromJSON(R("fix_ratings.json"))$seasons; if (any(md5(file.path(OLD, m$file)) != m$md5)) stop("the choosing-season ratings changed")
  d <- load1(OC_SEASONS, "daily", OLD, oc_prepare); k <- !d$cup_final; pick <- fx_learn(d, 2025L, "update")$weight
  tab <- function(z) setNames(lapply(FX_UPDATE, function(w) mean(.fx_ll(fx_apply(z, list(weight = w), "update"), z$y))), FX_UPDATE)
  r <- list(picked = pick, matches_frozen = pick == HO_WEIGHT, weights_tried = FX_UPDATE, seasons = oc_label(OC_SEASONS), games = sum(k), log_loss_by_weight = tab(d[k, ]), log_loss_by_weight_scored_seasons = tab(d[k & d$season %in% FX_SCORED, ]),
            choosing_results_md5 = md5(R("fix/results.json")), source_commit = git("rev-parse", "HEAD"))
  write_json_atomic(r, R("holdout_fit_results.json"), pretty = TRUE, auto_unbox = TRUE, digits = 6); str(r); quit(save = "no", status = if (r$matches_frozen) 0 else 1) }

if (a == "--parity") { z <- build(2024L, fx_live_functions(new.env())); o <- readRDS(file.path(OLD, "season_2024.rds")); k <- names(z$x); print(z$proof)
  same <- identical(z$x$game_id, o$game_id) && isTRUE(all.equal(z$x, o[, k], tolerance = 1e-12, check.attributes = FALSE)); cat("columns compared:", k, "\nsame as the committed 2023-24 ratings:", same, "\n"); quit(save = "no", status = if (same) 0 else 1) }

if (a == "--ratings") { dir.create(FR, showWarnings = FALSE); live <- fx_live_functions(new.env())
  p <- do.call(rbind, lapply(HO_SEASONS, function(s) { z <- build(s, live); f <- sprintf("season_%d.rds", s); write_rds_atomic(z$x, file.path(FR, f)); print(z$proof)
    cbind(z$proof, daily_games = sum(z$x$as_of == z$x$game_date), rebuild_commit = "c2e9aabf", forecast_files = length(files(s)), forecasts_md5 = print_of(s), file = f, md5 = md5(file.path(FR, f))) }))
  good <- ho_proved(p); write_json_atomic(list(all_proofs_pass = good, seasons = p), MAN, pretty = TRUE, auto_unbox = TRUE, digits = 8); cat("all proofs pass:", good, "\n"); quit(save = "no", status = if (good) 0 else 1) }

need <- c(MAN, R("holdout_rules.md"), R("holdout_frozen.json"), R("holdout_fit_results.json"), "docs/research/season_rebuild_inputs.json", paste0("tools/overconfidence_", c("lib.R", "fix_lib.R", "holdout_lib.R", "holdout.R")), "tools/season_rebuild_lib.R", "tests/test_overconfidence_holdout.R")
if (length(git("ls-files", need)) != length(need)) stop("rules, settings, scripts, test and hash lists must be committed first")
m <- fromJSON(MAN); if (!isTRUE(m$all_proofs_pass) || !identical(as.integer(m$seasons$season), HO_SEASONS) || any(md5(file.path(FR, m$seasons$file)) != m$seasons$md5)) stop("the ratings are not the proved, committed ones")
if (any(vapply(HO_SEASONS, print_of, "") != m$seasons$forecasts_md5)) stop("the rebuilt forecasts changed")
head_ <- git("rev-parse", "HEAD"); OUT <- R("holdout")
ho_stage("overconfidence_holdout", load_fn = function() list(daily = load1(HO_SEASONS, "daily", FR, ho_prepare), weekly = load1(HO_SEASONS, "weekly", FR, ho_prepare)), score_fn = function(h) {
  r <- ho_score(h$daily, h$weekly); fc <- r$forecasts; r$forecasts <- NULL
  r <- c(list(audit = list(source_commit = head_, run_at = format(Sys.time(), "%Y-%m-%d %H:%M"), games_scored = sum(!h$daily$cup_final))), r); dir.create(OUT, showWarnings = FALSE)
  write_csv_atomic(fc, file.path(OUT, "games.csv"), row.names = FALSE); write_json_atomic(r, file.path(OUT, "results.json"), pretty = TRUE, auto_unbox = TRUE, digits = 8)
  options(width = 200); print(r[setdiff(names(r), c("intervals", "parts"))]); print(r$intervals, digits = 3); print(r$parts, digits = 4) })
cat(readLines(R("holdout_run.log")), sep = "\n")
