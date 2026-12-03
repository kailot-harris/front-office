# ==============================================================================
# build_rotation_estimates.R
# Ranked rotation estimates, step 2 of the ranked-estimates spec (epic #294).
#
#   export_rotation_estimates(team, season, out_dir) -> <out_dir>/<team>_estimates.json
#
# Every tested pairing of a team, with its estimate and uncertainty, for each
# "minutes together" option in ROTATION_ESTIMATE_MINUTES_OPTIONS (config.R).
# The cards file (<team>_cards.json, build_rotation_cards.R) is unchanged; this
# file sits next to it so the web can show a ranked list under the cards.
#
# ------------------------------------------------------------------------------
# One fit per option
# ------------------------------------------------------------------------------
# For an option of m minutes, fit_rotation_models() is run with floor
# max(m, ROTATION_FLOOR_MINUTES_MIN) for every stat. The floor decides which
# pair terms enter each ridge model, so the estimates of a pair depend on the
# option: one fit at 100 minutes filtered upward does not reproduce the fits at
# 250 and 450 closely enough (on NYK 2026-27: the "clear of zero" read
# disagreed for 4.5% of the 450-minute rows and the adjusted effect moved by
# 0.26 standard errors on average, up to 0.67). A fit takes about a second per
# team, so each option gets its own fit.
#
# ------------------------------------------------------------------------------
# Rows and flags, per option
# ------------------------------------------------------------------------------
# A row is one pair x stat (all 11 stats) with shared minutes at or above the
# option's floor and a finite p-value: the tested pairings. Per row:
#   raw, adjusted, interval_low/high (bootstrap 2.5%/97.5% percentiles), se
#   (jackknife), p_value (t reference), minutes, possessions;
#   stat_category: "impact" or "style" (ROTATION_STAT_CATEGORY_<STAT>);
#   p_adjusted: ROTATION_FDR_METHOD (BH) across that option's Impact rows, the
#     same family the cards use (one team's qualified pair x Impact-stat
#     tests); null for Style rows, which are not tested for the cards;
#   clear_of_zero: the interval excludes zero;
#   strong: today's card rule, p_adjusted <= ROTATION_FDR_Q and clear_of_zero
#     (Impact rows only).
# A row whose point estimate lies outside its own percentile interval, or
# without a raw figure, is left out and counted in the option's `dropped`
# (the cards drop such tests too, contract invariants 11 and 12). The BH
# adjustment is computed before that, over every tested Impact row.
# Rows are ordered by stat (contract order), then adjusted effect, largest
# first, then pair ids.
# ==============================================================================

if (!exists("ROTATION_FDR_Q") && file.exists("config.R")) source("config.R")
if (!exists("select_rotation_cards")) {
  .re_here <- if (file.exists("build_rotation_cards.R")) "." else {
    a <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
    if (length(a) == 1L) dirname(normalizePath(a)) else "."
  }
  source(file.path(.re_here, "build_rotation_cards.R"))
}

# Fallbacks so the file can be sourced on its own (values mirror config.R).
if (!exists("ROTATION_ESTIMATE_MINUTES_OPTIONS")) {
  ROTATION_ESTIMATE_MINUTES_OPTIONS <- local({ low <- 100; mid <- 250; high <- 450; c(low, mid, high) })
}
if (!exists("ROTATION_ESTIMATE_MINUTES_DEFAULT")) ROTATION_ESTIMATE_MINUTES_DEFAULT <- 250

# Checks the options once: positive, increasing, the default among them.
rotation_estimate_options <- function(options = ROTATION_ESTIMATE_MINUTES_OPTIONS,
                                      default = ROTATION_ESTIMATE_MINUTES_DEFAULT) {
  options <- as.numeric(options)
  if (!length(options) || any(!is.finite(options)) || any(options <= 0) || is.unsorted(options, strictly = TRUE)) {
    stop("ROTATION_ESTIMATE_MINUTES_OPTIONS must be positive and strictly increasing")
  }
  if (!(length(default) == 1L && default %in% options)) {
    stop("ROTATION_ESTIMATE_MINUTES_DEFAULT must be one of ROTATION_ESTIMATE_MINUTES_OPTIONS")
  }
  list(options = options, default = as.numeric(default))
}

# The rows of one option from a fit made with that option's floor.
# Returns list(rows = data frame, tests, dropped).
select_rotation_estimates <- function(fit, min_minutes, q = ROTATION_FDR_Q,
                                      method = ROTATION_FDR_METHOD) {
  floor_m <- max(min_minutes, ROTATION_FLOOR_MINUTES_MIN)
  t <- fit[fit$minutes >= floor_m & is.finite(fit$p_value), , drop = FALSE]
  t$stat_category <- rotation_stat_category(t$stat)
  imp <- t$stat_category == "impact"
  t$p_adjusted <- rep(NA_real_, nrow(t))
  t$p_adjusted[imp] <- rotation_fdr_adjust(t$p_value[imp], method = method)
  t$clear_of_zero <- is.finite(t$interval_low) & is.finite(t$interval_high) &
    (t$interval_low > 0 | t$interval_high < 0)
  t$strong <- imp & !is.na(t$p_adjusted) & t$p_adjusted <= q & t$clear_of_zero
  ok <- is.finite(t$raw) & is.finite(t$adjusted) & is.finite(t$se) &
    t$interval_low <= t$adjusted & t$adjusted <= t$interval_high
  rows <- t[ok, , drop = FALSE]
  rows <- rows[order(match(rows$stat, ROTATION_STATS), -rows$adjusted,
                     rows$player_a_id, rows$player_b_id), , drop = FALSE]
  rownames(rows) <- NULL
  list(rows = rows, tests = sum(imp), dropped = sum(!ok))
}

.re_row <- function(r) {
  low <- .rc_round(r$interval_low, keep_sign = TRUE)
  high <- .rc_round(r$interval_high, keep_sign = TRUE)
  adj <- .rc_round(r$adjusted)
  if (adj < low || adj > high) adj <- r$adjusted
  list(player_a_id = r$player_a_id, player_a_name = r$player_a_name,
       player_b_id = r$player_b_id, player_b_name = r$player_b_name,
       stat = r$stat, stat_category = r$stat_category,
       raw = .rc_round(r$raw), adjusted = adj, interval_low = low, interval_high = high,
       se = signif(r$se, 4), p_value = signif(r$p_value, 4),
       p_adjusted = if (is.na(r$p_adjusted)) NULL else signif(r$p_adjusted, 4),
       minutes = round(r$minutes, 2), possessions = round(r$possessions, 2),
       clear_of_zero = isTRUE(r$clear_of_zero), strong = isTRUE(r$strong))
}

# Writes <out_dir>/<team>_estimates.json. Returns, invisibly,
# list(path, options = list of select_rotation_estimates() results, runtime_s).
#   stints_path, n_boot, seed: as export_rotation_cards()
export_rotation_estimates <- function(team, season, out_dir, stints_path = NULL,
                                      n_boot = ROTATION_BOOTSTRAP_N, seed = NULL,
                                      options = ROTATION_ESTIMATE_MINUTES_OPTIONS,
                                      default = ROTATION_ESTIMATE_MINUTES_DEFAULT,
                                      generated_at = Sys.time()) {
  team <- toupper(team)
  label <- .rc_label(season)
  opt <- rotation_estimate_options(options, default)
  sp <- .rc_stints_path(team, season, out_dir, stints_path)
  stints <- jsonlite::fromJSON(sp, simplifyVector = FALSE)
  if (!identical(stints$team, team) || !identical(stints$season, label)) {
    stop(sprintf("export_rotation_estimates: %s holds %s %s, not %s %s.", sp, stints$team,
                 stints$season, team, label))
  }
  d <- load_rotation_stints(stints)
  t0 <- proc.time()[["elapsed"]]
  sels <- lapply(opt$options, function(m) {
    fit <- fit_rotation_models(d, floors = max(m, ROTATION_FLOOR_MINUTES_MIN),
                               n_boot = n_boot, seed = seed)
    select_rotation_estimates(fit, m)
  })
  runtime <- proc.time()[["elapsed"]] - t0
  out <- list(team = team, season = label, generated_at = .rc_time(generated_at),
              fdr_q = ROTATION_FDR_Q, fdr_method = ROTATION_FDR_METHOD,
              bootstrap_n = as.integer(n_boot),
              minutes_options = as.list(opt$options), minutes_default = opt$default,
              options = lapply(seq_along(opt$options), function(i) {
                s <- sels[[i]]
                list(min_minutes = opt$options[i], tests = as.integer(s$tests),
                     dropped = as.integer(s$dropped),
                     clear_of_zero = sum(s$rows$clear_of_zero), strong = sum(s$rows$strong),
                     estimates = lapply(seq_len(nrow(s$rows)), function(k) .re_row(s$rows[k, , drop = FALSE])))
              }))
  path <- .rc_write(out, file.path(out_dir, sprintf("%s_estimates.json", tolower(team))))
  invisible(list(path = path, options = sels, runtime_s = runtime))
}
