# ==============================================================================
# tools/home_advantage_core.R
# The tuning and scoring path of the home advantage study (NFL_analytics#439), as functions,
# so that tools/home_advantage_study.R and tests/test_home_advantage_core.R run the same code.
# Needs tools/home_advantage_helpers.R and run_elo_walkforward() (tools/elo_model.R) loaded.
# No top-level side effects.
# ==============================================================================

# cfg: list(elo_k, pts_per_margin, sigma, w_grid, lambda_grid, first_season, fit_last,
#           scored_fit, tune_first, h_ref)
ha_core_cfg <- function(elo_k, pts_per_margin, sigma, h_ref,
                        w_grid = c(1L, 2L, 3L, 5L, 8L),
                        lambda_grid = c(0.0005, 0.001, 0.002, 0.005, 0.01, 0.02),
                        first_season = 2002L, fit_last = 2015L, scored_fit = 2005:2015,
                        tune_first = 2003L) {
  list(elo_k = elo_k, pts_per_margin = pts_per_margin, sigma = sigma, h_ref = h_ref,
       w_grid = w_grid, lambda_grid = lambda_grid, first_season = first_season,
       fit_last = fit_last, scored_fit = scored_fit, tune_first = tune_first)
}

# Strength from production's Elo walk, residuals, and every candidate home term for every game.
# g: ha_prepare_games() output plus a logical `main` column (update / main-set games).
ha_forecast_all <- function(g, cfg) {
  no_fatigue <- data.frame(game_id = character(0), team = character(0), fatigue_drag_pts = numeric(0))
  elo <- run_elo_walkforward(g[, c("game_id", "season", "week", "gameday", "home_team", "away_team",
                                   "home_score", "away_score")], no_fatigue, cfg$elo_k)
  g$d <- (elo$home_elo_pre[match(g$game_id, elo$game_id)] -
          elo$away_elo_pre[match(g$game_id, elo$game_id)]) / cfg$pts_per_margin
  if (any(is.na(g$d))) stop("Elo path missing games")
  g$resid <- g$margin - g$d
  upd <- g$main
  seasons <- sort(unique(g$season))
  sp <- sapply(cfg$w_grid, function(w) {
    t <- ha_season_prev_terms(g$season, g$resid, upd, seasons, w); t[match(g$season, seasons)]
  })
  sp <- matrix(sp, nrow = nrow(g)); colnames(sp) <- paste0("W", cfg$w_grid)
  h0 <- mean(g$resid[upd & g$season == cfg$first_season])
  later <- g$season > cfg$first_season
  dy <- sapply(cfg$lambda_grid, function(l) {
    out <- rep(h0, nrow(g))
    out[later] <- ha_dynamic_terms(g$gameday[later], g$resid[later], upd[later], l, h0)
    out
  })
  dy <- matrix(dy, nrow = nrow(g)); colnames(dy) <- paste0("L", cfg$lambda_grid)
  expd <- ha_season_prev_terms(g$season, g$resid, upd, seasons, 1000L)[match(g$season, seasons)]
  list(g = g, sp = sp, dy = dy, expanding = expd, h0 = h0)
}

ha_score_cols <- function(fa, h_mat, sigma) {
  p <- apply(h_mat, 2, function(h) ha_prob(fa$g$d, h, sigma))
  b <- apply(p, 2, function(pp) ha_brier(pp, fa$g$y))
  list(p = matrix(p, nrow = nrow(fa$g)), b = matrix(b, nrow = nrow(fa$g)))
}

# The fit stage: keeps only seasons up to cfg$fit_last (whatever g holds), scores the fit
# seasons walk-forward and chooses the frozen settings. Returns the scored fit rows, the
# per-season choices and the frozen settings.
ha_fit_core <- function(g, cfg) {
  g <- g[g$season <= cfg$fit_last, , drop = FALSE]
  fa <- ha_forecast_all(g, cfg)
  df <- fa$g
  loss_sp <- ha_score_cols(fa, fa$sp, cfg$sigma)$b
  loss_dy <- ha_score_cols(fa, fa$dy, cfg$sigma)$b
  loss_sp[!df$main, ] <- NA; loss_dy[!df$main, ] <- NA
  choose_w <- ha_choose_walkforward(loss_sp, df$season, cfg$scored_fit, cfg$tune_first)
  choose_l <- ha_choose_walkforward(loss_dy, df$season, cfg$scored_fit, cfg$tune_first)
  rows <- df$season %in% cfg$scored_fit
  out <- df[rows, , drop = FALSE]
  idx_w <- choose_w[match(out$season, cfg$scored_fit)]
  idx_l <- choose_l[match(out$season, cfg$scored_fit)]
  h <- cbind(ref = cfg$h_ref, zero = 0, fixed = fa$expanding[rows],
             season_prev = fa$sp[cbind(which(rows), idx_w)],
             dynamic = fa$dy[cbind(which(rows), idx_l)])
  for (v in colnames(h)) {
    out[[paste0("h_", v)]] <- h[, v]
    out[[paste0("p_", v)]] <- ha_prob(out$d, h[, v], cfg$sigma)
    out[[paste0("b_", v)]] <- ha_brier(out[[paste0("p_", v)]], out$y)
  }
  final_w <- ha_choose_walkforward(loss_sp, df$season, cfg$fit_last + 1L, cfg$tune_first)
  final_l <- ha_choose_walkforward(loss_dy, df$season, cfg$fit_last + 1L, cfg$tune_first)
  tune_rows <- df$season >= cfg$tune_first
  list(fa = fa, scored = out, variants = colnames(h), choose_w = choose_w, choose_l = choose_l,
       loss_sp = loss_sp, loss_dy = loss_dy,
       frozen = list(W = cfg$w_grid[final_w], lambda = cfg$lambda_grid[final_l],
                     h_fixed = mean(df$resid[df$main]), h0_dynamic = fa$h0,
                     tune_brier_season_prev = setNames(as.list(colMeans(loss_sp[tune_rows, , drop = FALSE], na.rm = TRUE)), colnames(fa$sp)),
                     tune_brier_dynamic = setNames(as.list(colMeans(loss_dy[tune_rows, , drop = FALSE], na.rm = TRUE)), colnames(fa$dy))))
}

# Holdout gate (added at the second review, after this study's holdout had run; it cannot run for
# it). Run from the repository root `repo`. Refuses unless: the results file is not committed;
# the frozen and fit files are committed and unchanged; the tree is clean apart from the receipt;
# the study script, helpers and core are committed; and the per-game file does not exist. A
# per-game file left by an earlier run means forecasts already sit beside outcomes, so scoring
# again needs the owner's approval, passed as `approval` (text naming who approved and when).
# Before returning it writes a "started" receipt, so a run that crashes later still leaves one.
# Hashes are git blob hashes (`git hash-object`), which match the committed bytes.
ha_holdout_gate <- function(repo, files, receipt, approval = "") {
  git <- function(...) suppressWarnings(system2("git", c("-C", shQuote(repo), ...), stdout = TRUE, stderr = FALSE))
  ok <- function(...) { out <- git(...); st <- attr(out, "status"); is.null(st) || st == 0 }
  rel <- function(p) { p <- normalizePath(p, winslash = "/", mustWork = FALSE)
    sub(paste0("^", normalizePath(repo, winslash = "/"), "/"), "", p) }
  if (ok("ls-files", "--error-unmatch", "--", rel(files$results)))
    stop("the holdout was already scored and its results are committed; not scoring again")
  for (f in c(files$frozen, files$fit))
    if (!ok("ls-files", "--error-unmatch", "--", rel(f)) || !ok("diff", "--quiet", "HEAD", "--", rel(f)))
      stop(f, " must be committed and unchanged against HEAD before the holdout stage")
  for (f in files$code)
    if (!ok("ls-files", "--error-unmatch", "--", rel(f))) stop(f, " must be committed before the holdout stage")
  dirty <- git("status", "--porcelain", "--untracked-files=all")
  dirty <- dirty[!grepl(basename(receipt), dirty, fixed = TRUE)]
  if (file.exists(files$games) && nzchar(approval))
    dirty <- dirty[!grepl(basename(files$games), dirty, fixed = TRUE)]
  if (length(dirty)) stop("the holdout stage needs a clean tree; uncommitted: ", paste(dirty, collapse = "; "))
  if (file.exists(files$games) && !nzchar(approval))
    stop("per-game holdout forecasts already exist (", files$games, "): forecasts sit beside outcomes, ",
         "so scoring again needs the owner's approval (HA_RESCORE_APPROVED)")
  blob <- function(f) if (file.exists(f)) git("hash-object", "--", normalizePath(f, winslash = "/")) else NA_character_
  rc <- list(started = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"), commit = git("rev-parse", "HEAD"),
             forecasts_existed = file.exists(files$games), approval = if (nzchar(approval)) approval else NULL,
             code_blobs = setNames(lapply(files$code, blob), basename(files$code)),
             frozen_blob = blob(files$frozen), fit_blob = blob(files$fit))
  write_lines_atomic(jsonlite::toJSON(rc, auto_unbox = TRUE, pretty = TRUE, null = "null"), receipt)
  invisible(rc)
}
