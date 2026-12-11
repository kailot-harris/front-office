# ==============================================================================
# tools/build_halftime_comebacks.R - web/public/data/halftime_comebacks.json
# (front-office#380)
#
# Builds the published file behind the "Halftime comebacks" section of the
# methodology page from the study results
# (docs/research/halftime_comeback_study_results.json, written by
# tools/halftime_comeback_study.R). Copies, never recomputes: every number is
# the study's. Not a run_full_pipeline.R stage; data_manifest.json marks the
# file static (re-run the study and this script to refresh it).
#
# Reliability rule (owner, 2026-12-09): a measure is ranked at split-half 0.7 or
# higher, shown greyed as "early read" from 0.5 to 0.7, hidden below 0.5. Team
# figures are published only for a measure that reaches a tier; `teams` stays
# empty otherwise.
#
# Usage: Rscript tools/build_halftime_comebacks.R
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))

hc_season_label <- function(end_year) sprintf("%d-%02d", end_year - 1L, end_year %% 100L)

# Games per half shown from the study curves (every 5th within a season,
# every 10th over two seasons pooled).
HC_SHOW_WITHIN <- seq(5L, 20L, by = 5L)
HC_SHOW_POOLED <- seq(10L, 40L, by = 10L)

HC_MEASURE_LABELS <- c(
  wins_over_expected = "Wins minus expected wins",
  sh_margin_over_expected = "Second-half margin minus expected")
HC_STATE_LABELS <- c(trailing = "Trailing at halftime", leading = "Leading at halftime",
                     any = "Every game not tied at halftime (strength control)")

hc_build_payload <- function(study, now = Sys.time()) {
  `%||%` <- function(a, b) if (is.null(a)) b else a
  cal <- study$calibration
  rel <- study$reliability
  cov <- study$coverage
  cur_season <- study$seasons$displayed
  cur_cov <- Filter(function(r) r$season == cur_season, cov)[[1]]
  table_rows <- function(rows) lapply(rows, function(r) list(
    deficit = r$bin, games = r$games, comeback_wins = r$wins,
    win_rate = round(r$actual_win_rate, 3), expected_win_rate = round(r$predicted_win_rate, 3),
    second_half_margin = round(r$actual_sh_margin, 2),
    expected_second_half_margin = round(r$predicted_sh_margin, 2)))
  pick_point <- function(curve, n) {
    p <- Filter(function(x) x$n == n, curve)
    if (!length(p) || is.null(p[[1]]$r)) return(NULL)
    p <- p[[1]]
    list(n = n, team_seasons = p$keys, r = round(p$r, 2),
         r_lo = if (is.null(p$r_lo)) NULL else round(p$r_lo, 2),
         r_hi = if (is.null(p$r_hi)) NULL else round(p$r_hi, 2))
  }
  measures <- lapply(Filter(function(s) s$state %in% c("trailing", "leading", "any"), rel$summary), function(s) {
    key <- paste(s$state, s$measure, sep = ".")
    cv <- rel$curves[[key]]
    yty <- Filter(function(y) y$state == s$state && y$measure == s$measure, rel$year_to_year)
    best <- suppressWarnings(max(vapply(cv$within, function(p) p$r %||% NA_real_, numeric(1)), na.rm = TRUE))
    tier <- if (!is.null(s$within_cross_0.7)) "ranked" else if (!is.null(s$within_cross_0.5)) "early_read" else "hidden"
    list(
      state = s$state, measure = s$measure,
      label = sprintf("%s: %s", HC_STATE_LABELS[[s$state]], tolower(HC_MEASURE_LABELS[[s$measure]])),
      tier = tier,
      games_for_early_read = s$within_cross_0.5 %||% NULL,
      games_for_ranked = s$within_cross_0.7 %||% NULL,
      best_r_within_season = round(best, 2),
      within_season = Filter(Negate(is.null), lapply(HC_SHOW_WITHIN, function(n) pick_point(cv$within, n))),
      two_seasons_pooled = Filter(Negate(is.null), lapply(HC_SHOW_POOLED, function(n) pick_point(cv$across, n))),
      season_to_season = if (length(yty)) list(pairs = yty[[1]]$pairs, r = round(yty[[1]]$r, 2),
                                               r_lo = round(yty[[1]]$r_lo, 2), r_hi = round(yty[[1]]$r_hi, 2)) else NULL)
  })
  any_shown <- any(vapply(measures, function(m) m$state != "any" && m$tier != "hidden", logical(1)))
  ch <- study$chance
  past_all <- Filter(function(r) r$bin == "all", cal$past_loso)[[1]]
  cur_all  <- Filter(function(r) r$bin == "all", cal$current)[[1]]
  pct <- function(x) sprintf("%.1f%%", 100 * x)
  finding <- list(
    headline = if (any_shown) "Some comeback measures reach the early-read bar." else
      "Comeback performance is not a reliable team trait: it is team strength plus chance.",
    points = c(
      sprintf("In %s, teams trailing at halftime won %d of %d games (%s); the expectation fit on earlier seasons gave %s.",
              hc_season_label(cur_season), cur_all$wins, cur_all$games, pct(cur_all$actual_win_rate),
              pct(cur_all$predicted_win_rate)),
      sprintf("Across the %d earlier seasons, each predicted from the other seasons only, trailing teams won %s against %s expected.",
              length(study$seasons$fit), pct(past_all$actual_win_rate), pct(past_all$predicted_win_rate)),
      sprintf("No measure reaches split-half agreement of 0.5 within a season, for trailing or leading teams. A team's figure in one season says almost nothing about the next (season-to-season r between %.2f and %.2f).",
              min(vapply(rel$year_to_year, function(y) y$r, 0)), max(vapply(rel$year_to_year, function(y) y$r, 0))),
      sprintf("This season the gap between the best and worst team in comeback wins minus expected is %.1f wins; a league where every game is decided by chance alone produces a gap at least that large %s of the time.",
              ch$current_trailing_range_observed, sprintf("%.0f%%", 100 * ch$share_of_chance_ranges_at_or_above_observed)),
      "So team comeback figures are not shown: under the reliability rule a measure below 0.5 is hidden."))
  list(
    generated_at = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    study_generated_at = study$generated_at,
    study_source_commit = study$source_commit,
    issue = "front-office#380",
    season = hc_season_label(cur_season),
    through_date = cur_cov$through,
    games = list(current = cur_cov$games_used, tied_at_half_current = cur_cov$tied_at_half,
                 fit = sum(vapply(Filter(function(r) r$season %in% study$seasons$fit, cov), function(r) r$games_used, 0))),
    model = list(
      fit_seasons = vapply(study$seasons$fit, hc_season_label, ""),
      inputs = c("halftime margin", "pre-game Elo margin (home court included)", "home, away or neutral site"),
      why_earlier_seasons = "The expectation needs thousands of games to fit; one season in progress has a few hundred. Earlier seasons are used only to fit it; every number shown is for the current season unless labelled otherwise.",
      calibration = list(
        past = list(trailing_win_rate = round(past_all$actual_win_rate, 3),
                    expected_trailing_win_rate = round(past_all$predicted_win_rate, 3),
                    slope = round(cal$line_past$slope, 2), intercept = round(cal$line_past$intercept, 2)),
        current = list(trailing_win_rate = round(cur_all$actual_win_rate, 3),
                       expected_trailing_win_rate = round(cur_all$predicted_win_rate, 3),
                       slope = round(cal$line_current$slope, 2), intercept = round(cal$line_current$intercept, 2)),
        first_look_expected_trailing_win_rate = round(cal$quick_rule$trailing_predicted_current, 3))),
    deficit_table = list(current = table_rows(cal$current), past_seasons = table_rows(cal$past_loso)),
    reliability = list(
      rule = "Ranked at split-half agreement 0.7 or higher; 0.5 to 0.7 shown greyed as an early read; below 0.5 hidden (owner, 2026-12-09).",
      method = "Each team-season's trailing (or leading) games in date order, odd games against even games; agreement is the correlation across team-seasons at each number of games per half, with 1,000 team-season bootstrap resamples. Same method as the leader reliability study.",
      measures = measures),
    finding = finding,
    teams = list()
  )
}

if (sys.nframe() == 0L) {
  study <- jsonlite::fromJSON(file.path("docs", "research", "halftime_comeback_study_results.json"),
                              simplifyVector = FALSE)
  payload <- hc_build_payload(study)
  out <- file.path("web", "public", "data", "halftime_comebacks.json")
  writeLines(jsonlite::toJSON(payload, auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null"), out)
  message("wrote ", out)
}
