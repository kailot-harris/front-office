# ==============================================================================
# NFL Playoff-Clinching Probability Engine - Single-Trial Season Simulator
# Path: playoff_odds_engine.R
#
# GitHub issue #12 ("Playoff Odds 2: Single-trial remaining-season simulation + real-
# tiebreaker reseed function"). Part of the playoff-clinching-probability feature spec'd in
# docs/SPEC_playoff_odds_table.md (decisions #2 and #4). This file is PURELY the single-trial
# logic: simulate the rest of the regular season once, re-seed the real 14-team field from
# that one hypothetical completed season via the REAL NFL tiebreaker procedure, and return
# the resulting 14 team abbreviations. It deliberately does NOT contain a Monte Carlo loop
# (no N_SEASON_SIMULATIONS usage), no cache write (no CACHE_PLAYOFF_ODDS usage), no
# run_playoff_odds_engine() entry point, and no Discord dispatch - those are separate later
# issues (#13 loops this function N_SEASON_SIMULATIONS times and writes CACHE_PLAYOFF_ODDS,
# #14 adds Discord). No top-level side effects beyond function definitions - safe to
# source() from any script or console, same convention as nfl_tiebreakers.R.
#
# ------------------------------------------------------------------------------------------
# WHY THIS REUSES playoff_simulator.R / nfl_tiebreakers.R RATHER THAN DUPLICATING THEM:
#
#   - .seed_conference() (playoff_simulator.R): turns a 32-team `records` table (with
#     conference/division attached) + a `game_log` into a 7-seed-per-conference field via the
#     real tiebreaker procedure. This file calls it UNMODIFIED against a records/game_log pair
#     built from a HYPOTHETICAL completed season (real completed games union simulated
#     remaining games), rather than playoff_simulator.R's own real-completed-games-so-far
#     season. Same function, different (hypothetical) input - not a copy.
#   - build_tiebreak_data() (nfl_tiebreakers.R): produces the exact game_log/records shapes
#     .seed_conference() expects from a schedule-shaped data.frame, filtering internally to
#     season == CURRENT_SEASON, game_type == "REG", non-NA scores (i.e. "completed" games
#     only). Rather than hand-replicating its column shapes (team/opponent/own_score/
#     opp_score/win/loss/tie/team_conf/opp_conf/team_div/opp_div/is_division_game/
#     is_conference_game for game_log; team/wins/losses/ties/games_played/points_for/
#     points_against/win_pct for records - see that file's header), this file constructs a
#     HYPOTHETICAL schedule data.frame (real completed rows as-is, plus one simulated-outcome
#     row per currently-remaining game, all stamped season = CURRENT_SEASON, game_type =
#     "REG") and feeds THAT into build_tiebreak_data() directly. Every simulated game is
#     therefore "completed" from build_tiebreak_data()'s point of view, so it produces an
#     identically-shaped game_log/records pair with zero duplicated column logic.
#   - .simulate_game() (playoff_simulator.R) implements pnorm((rating_diff + hca) /
#     NFL_MARGIN_SIGMA) for two BRACKET SEED numbers. This file needs the same formula applied
#     to two TEAM ABBREVIATIONS for a regular-season game instead, so it is NOT called
#     directly (its signature is seed-shaped, not team-shaped) - the formula itself is
#     reproduced inline below for team-vs-team, referencing config.R's NFL_HCA /
#     NFL_MARGIN_SIGMA symbols exactly as .simulate_game() does (never a re-typed literal -
#     see CLAUDE.md's constants-single-source-of-truth discipline).
#
# ------------------------------------------------------------------------------------------
# SIMULATED-GAME SCORING CONVENTION (documented choice, not an unstated hack):
#
# A simulated remaining game is recorded as winner 1 - loser 0 (never a tie). Only the
# win/loss outcome matters for seeding purposes here - build_tiebreak_data()/
# resolve_division_ties()/resolve_wildcard_ties() need win_pct and, deeper in the cascade,
# net-points-based criteria, but nfl_tiebreakers.R's own header already documents that its
# final two real-world criteria (net touchdowns, coin toss) are NOT modeled and fall back to
# alphabetical order - so a plausible/realistic point MARGIN for simulated games was never
# going to materially change the result beyond what that documented fallback already covers.
# 1-0 is the simplest winner/loser encoding that resolves win/loss correctly without
# fabricating a fake margin that could be mistaken for a modeled quantity.
# ==============================================================================

suppressPackageStartupMessages({
  library(httr)
  library(jsonlite)
})

source("config.R")
source("logging_utils.R")
.LOG_SCRIPT <- "playoff_odds_engine.R"

# Brings in .seed_conference() / .simulate_game() and, transitively, nfl_tiebreakers.R's
# build_tiebreak_data() / resolve_division_ties() / resolve_wildcard_ties() / order_by_record()
# - same "source the file, call its top-level functions directly" pattern playoff_simulator.R
# itself uses for nfl_tiebreakers.R. Also brings dplyr into scope via its own library() call.
source("playoff_simulator.R")
source("tools/forecast_engine.R")     # -> rating_diff_home_prob()

# ------------------------------------------------------------------------------------------
# .simulate_one_season(): simulates every not-yet-played CURRENT_SEASON REG game once, using
# each game's two teams' real power_rating (CACHE_TEAM_RATINGS) + NFL_HCA/NFL_MARGIN_SIGMA via
# pnorm() - the same win-probability formula playoff_simulator.R's .simulate_game() uses for
# bracket games, applied here to real regular-season matchups instead of bracket seeds.
# Combines those simulated outcomes with the REAL completed games (never re-simulated - their
# real recorded scores stand) into one hypothetical full-season schedule, reseeds both
# conferences via the real tiebreaker procedure (.seed_conference(), sourced above), and
# returns just the resulting 14 team abbreviations (7 AFC + 7 NFC) that made that one
# hypothetical season's field - no bracket simulation, no round-by-round odds.
#
# Returns NULL (and logs an error) if required caches are missing, mirroring
# run_playoff_simulator()'s non-stop()ping error contract. Returns a character vector of
# length 14 on success. Pass `seed` to seed a standalone single trial deterministically
# (restoring .Random.seed on exit); leave NULL when called inside a Monte Carlo loop.
#
# `detail = TRUE` (used by run_playoff_odds_engine(), issue #251) returns the same trial as a
# list instead: `seeds` = the 14-row team/seed/role table from .seed_conference() (so the
# caller can tally division winners and #1 seeds per trial, the same tally
# tools/playoff_odds_history_backfill.R makes), and `wins` = every team's final regular-season
# win total in that hypothetical season (real completed wins plus simulated wins), named by
# team. The default (FALSE) keeps the flat 14-abbreviation return.
# ------------------------------------------------------------------------------------------
.simulate_one_season <- function(seed = NULL, detail = FALSE) {
  if (!is.null(seed)) {
    had_seed <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
    if (had_seed) old_seed <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
    on.exit({
      if (had_seed) {
        assign(".Random.seed", old_seed, envir = .GlobalEnv)
      } else if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) {
        rm(".Random.seed", envir = .GlobalEnv)
      }
    }, add = TRUE)
    set.seed(seed)
  }
  if (!file.exists(CACHE_TEAM_RATINGS)) {
    log_error("CACHE_TEAM_RATINGS does not exist - run_team_ratings() must run before .simulate_one_season().",
              call = ".simulate_one_season()")
    return(NULL)
  }
  if (!file.exists(CACHE_SCHEDULES)) {
    log_error("CACHE_SCHEDULES does not exist - ingestion must run before .simulate_one_season().",
              call = ".simulate_one_season()")
    return(NULL)
  }

  team_ratings <- readRDS(CACHE_TEAM_RATINGS)
  sch          <- readRDS(CACHE_SCHEDULES)
  pm_prob_lookup <- NULL
  if (exists("CACHE_PROJECTED_MATCHUPS", inherits = TRUE) && file.exists(CACHE_PROJECTED_MATCHUPS)) {
    pm_df <- readRDS(CACHE_PROJECTED_MATCHUPS)
    if (is.data.frame(pm_df) && all(c("game_id", "home_win_prob") %in% names(pm_df))) {
      valid_pm <- !is.na(pm_df$game_id) & is.finite(pm_df$home_win_prob)
      pm_prob_lookup <- setNames(pm_df$home_win_prob[valid_pm], pm_df$game_id[valid_pm])
    }
  }

  # Same documented fallback run_playoff_simulator() uses: league-mean power_rating for any
  # team missing a rating, so a gap in CACHE_TEAM_RATINGS can't crash the simulation.
  rating_lookup <- setNames(team_ratings$power_rating, team_ratings$team)
  league_mean_rating <- mean(team_ratings$power_rating, na.rm = TRUE)
  if (!is.finite(league_mean_rating)) league_mean_rating <- 0

  .rating_for <- function(tm) {
    r <- rating_lookup[[tm]]
    if (is.null(r) || length(r) == 0 || is.na(r)) league_mean_rating else r
  }

  reg_season <- sch |> dplyr::filter(season == CURRENT_SEASON, game_type == "REG")

  completed <- reg_season |> dplyr::filter(!is.na(home_score), !is.na(away_score))
  remaining <- reg_season |> dplyr::filter(is.na(home_score) | is.na(away_score))

  # ---- Simulate every remaining game once ----
  # Prefer CACHE_PROJECTED_MATCHUPS$home_win_prob (matched by game_id) so the season
  # simulation and projected_wins share the exact same per-game win probabilities. Fall back
  # to the ratings-only pnorm() formula only when CACHE_PROJECTED_MATCHUPS is absent or a
  # game has no entry (e.g. minimal unit-test fixtures).
  has_game_id <- "game_id" %in% names(remaining)
  n_fallback <- 0L
  if (nrow(remaining) > 0) {
    neutral <- neutral_site_flags(remaining)
    sim_home_win <- vapply(seq_len(nrow(remaining)), function(i) {
      p_home_win <- NA_real_
      if (has_game_id && !is.null(pm_prob_lookup)) {
        gid <- remaining$game_id[i]
        if (!is.na(gid) && gid %in% names(pm_prob_lookup)) {
          p_home_win <- pm_prob_lookup[[gid]]
        }
      }
      if (!is.finite(p_home_win)) {
        n_fallback <<- n_fallback + 1L
        home <- remaining$home_team[i]
        away <- remaining$away_team[i]
        rating_diff <- .rating_for(home) - .rating_for(away)
        p_home_win <- rating_diff_home_prob(rating_diff, neutral[i])
      }
      runif(1) < p_home_win
    }, logical(1))

    # Winner 1 - loser 0 (see header's documented scoring convention) - win/loss resolves
    # correctly; no fabricated point margin.
    remaining$home_score <- ifelse(sim_home_win, 1, 0)
    remaining$away_score <- ifelse(sim_home_win, 0, 1)
  }

  # ---- Hypothetical full season: real completed games UNION simulated remaining games ----
  # Feeding this into build_tiebreak_data() (nfl_tiebreakers.R) directly reuses that function's
  # exact game_log/records column shapes rather than hand-duplicating them (see header).
  keep_cols <- c("season", "game_type", "home_team", "away_team", "home_score", "away_score")
  hypothetical_sch <- dplyr::bind_rows(completed[, keep_cols], remaining[, keep_cols])

  tiebreak_data <- build_tiebreak_data(hypothetical_sch)
  records  <- tiebreak_data$records
  game_log <- tiebreak_data$game_log

  conf_div <- NFL_DIVISIONS[records$team]
  records$conference <- sub(" .*$", "", conf_div)
  records$division   <- conf_div

  if (any(is.na(records$conference))) {
    missing <- records$team[is.na(records$conference)]
    log_error(sprintf("NFL_DIVISIONS missing entries for: %s - cannot seed hypothetical playoff field.",
                       paste(missing, collapse = ", ")), call = ".simulate_one_season()")
    return(NULL)
  }

  afc_seeds <- .seed_conference(records, game_log, "AFC")
  nfc_seeds <- .seed_conference(records, game_log, "NFC")

  if (isTRUE(detail)) {
    seeds <- dplyr::bind_rows(afc_seeds, nfc_seeds)[, c("team", "seed", "role")]
    return(list(
      seeds = as.data.frame(seeds, stringsAsFactors = FALSE),
      wins  = setNames(as.integer(records$wins), records$team),
      n_remaining = nrow(remaining),
      n_fallback  = n_fallback
    ))
  }

  c(afc_seeds$team, nfc_seeds$team)
}

# ------------------------------------------------------------------------------------------
# run_playoff_odds_engine()
#
# GitHub issue #13 ("Playoff Odds 3: Monte Carlo loop + run_playoff_odds_engine() cache write
# (no Discord yet)"). Sole exposed entry point for this file (no sys.nframe()/interactive()
# auto-run guard, per this repo's call_fn convention - see CLAUDE.md). No required args.
#
# Runs N_SEASON_SIMULATIONS trials of .simulate_one_season() (each trial re-reads
# CACHE_SCHEDULES/CACHE_TEAM_RATINGS fresh - an accepted inefficiency for now; issue #16 tunes
# performance, not this issue), tallies how many trials each of the 32 real NFL_TEAMS team
# abbreviations appears in the returned 14-team field, and writes a 32-row
# team/conference/division/playoff_prob result to CACHE_PLAYOFF_ODDS. Mirrors
# run_playoff_simulator()'s structure and non-stop()ping TRUE/FALSE return contract.
#
# Issue #251: the same loop also tallies, per trial, which team won each division
# (role == "division_winner") and which team took each conference's #1 seed (the only
# first-round bye), and keeps every team's final win total per trial. The field table
# therefore also carries division_win_prob, bye_prob and wins_p10 / wins_p90 (the 10th and
# 90th percentiles of the simulated final win totals, quantile() type 7). All of these are
# plain counts or percentiles over the seeded trials - nothing is rescaled afterwards.
#
# A single .simulate_one_season() call returning NULL (its own documented failure path when a
# required cache is missing) aborts the whole run immediately (log + return FALSE) rather than
# silently skipping that trial and undercounting.
# ------------------------------------------------------------------------------------------
run_playoff_odds_engine <- function(seed = 42L) {
  log_info(sprintf("Starting NFL playoff odds engine (%d season simulations)...", N_SEASON_SIMULATIONS),
            call = "run_playoff_odds_engine()")

  if (!is.null(seed)) {
    had_seed <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
    if (had_seed) old_seed <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
    on.exit({
      if (had_seed) {
        assign(".Random.seed", old_seed, envir = .GlobalEnv)
      } else if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) {
        rm(".Random.seed", envir = .GlobalEnv)
      }
    }, add = TRUE)
    set.seed(seed)
  }

  result <- tryCatch({
    team_abbrs <- names(NFL_TEAMS)
    appearance_counts <- setNames(integer(length(team_abbrs)), team_abbrs)
    division_counts   <- setNames(integer(length(team_abbrs)), team_abbrs)
    bye_counts        <- setNames(integer(length(team_abbrs)), team_abbrs)
    # One row per team, one column per trial: final regular-season wins in that trial.
    trial_wins <- matrix(NA_integer_, nrow = length(team_abbrs), ncol = N_SEASON_SIMULATIONS,
                         dimnames = list(team_abbrs, NULL))

    n_remaining_games <- NA_integer_
    n_fallback_games  <- NA_integer_

    for (trial in seq_len(N_SEASON_SIMULATIONS)) {
      sim <- .simulate_one_season(detail = TRUE)

      if (is.null(sim)) {
        log_error(sprintf(".simulate_one_season() returned NULL on trial %d of %d - aborting run_playoff_odds_engine().",
                           trial, N_SEASON_SIMULATIONS),
                  call = "run_playoff_odds_engine()")
        return(FALSE)
      }

      if (trial == 1L) {
        n_remaining_games <- sim$n_remaining
        n_fallback_games  <- sim$n_fallback
      }

      seeds <- sim$seeds
      appearance_counts[seeds$team] <- appearance_counts[seeds$team] + 1L
      div_teams <- seeds$team[seeds$role == "division_winner"]
      division_counts[div_teams] <- division_counts[div_teams] + 1L
      bye_teams <- seeds$team[seeds$seed == 1]
      bye_counts[bye_teams] <- bye_counts[bye_teams] + 1L
      trial_wins[, trial] <- unname(sim$wins[team_abbrs])
    }

    log_info(sprintf("Remaining games simulated: %d total, %d ratings-only fallback (%d matched CACHE_PROJECTED_MATCHUPS).",
                     n_remaining_games, n_fallback_games, n_remaining_games - n_fallback_games),
             call = "run_playoff_odds_engine()")
    if (is.finite(n_fallback_games) && n_fallback_games > 0L) {
      log_warn(sprintf("Ratings-only fallback used for %d of %d remaining game(s) - check CACHE_PROJECTED_MATCHUPS game_id coverage.",
                       n_fallback_games, n_remaining_games),
               call = "run_playoff_odds_engine()")
    }

    win_quantile <- function(p) {
      apply(trial_wins, 1, function(w) {
        if (all(is.na(w))) NA_real_ else unname(stats::quantile(w, probs = p, type = 7, na.rm = TRUE))
      })
    }

    conf_div <- NFL_DIVISIONS[team_abbrs]
    field_table <- data.frame(
      team         = team_abbrs,
      conference   = sub(" .*$", "", conf_div),
      division     = conf_div,
      playoff_prob = appearance_counts[team_abbrs] / N_SEASON_SIMULATIONS,
      division_win_prob = division_counts[team_abbrs] / N_SEASON_SIMULATIONS,
      bye_prob     = bye_counts[team_abbrs] / N_SEASON_SIMULATIONS,
      wins_p10     = win_quantile(0.10)[team_abbrs],
      wins_p25     = win_quantile(0.25)[team_abbrs],
      wins_p75     = win_quantile(0.75)[team_abbrs],
      wins_p90     = win_quantile(0.90)[team_abbrs],
      stringsAsFactors = FALSE,
      row.names = NULL
    )

    playoff_odds <- list(
      season        = CURRENT_SEASON,
      generated_at  = Sys.time(),
      n_simulations = N_SEASON_SIMULATIONS,
      field         = field_table
    )

    saveRDS(playoff_odds, CACHE_PLAYOFF_ODDS)
    log_info(sprintf("Wrote playoff odds (%d season simulations) to CACHE_PLAYOFF_ODDS.",
                      N_SEASON_SIMULATIONS),
             call = "run_playoff_odds_engine()", out_path = CACHE_PLAYOFF_ODDS)

    # --------------------------------------------------------------------------------------
    # Discord dispatch (GitHub issue #14) — reuses accuracy_tracker.R's exact
    # webhook/payload/fallback pattern verbatim (same NFL_DISCORD_WEBHOOK env var, same
    # nzchar()-gated POST()/console-only branching). NO hardcoded webhook URL, live or dummy,
    # anywhere in this file.
    #
    # Payload shape per docs/SPEC_playoff_odds_table.md decision #7 / issue #14: exactly TWO
    # embed fields (AFC, NFC), NOT one field per team (32 fields would blow past readability and
    # risk bumping into Discord's 25-field-per-embed cap). Each field is a compact newline-
    # joined list of that conference's 16 teams, sorted descending by playoff_prob.
    webhook_url <- Sys.getenv("NFL_DISCORD_WEBHOOK", "")

    .conf_field_value <- function(conf_name) {
      conf_rows <- field_table[field_table$conference == conf_name, ]
      conf_rows <- conf_rows[order(-conf_rows$playoff_prob), ]
      lines <- sprintf("`%s` — %.1f%%", conf_rows$team, conf_rows$playoff_prob * 100)
      paste(lines, collapse = "\n")
    }

    afc_value <- .conf_field_value("AFC")
    nfc_value <- .conf_field_value("NFC")

    embed_fields <- list(
      list(name = "\U0001F3C8 AFC", value = afc_value, inline = TRUE),
      list(name = "\U0001F3C8 NFC", value = nfc_value, inline = TRUE)
    )

    payload <- list(
      username = "NFL Quant Terminal",
      avatar_url = "https://cdn-icons-png.flaticon.com/512/3211/3211244.png",
      embeds = list(
        list(
          title = paste("\U0001F3C6 NFL Playoff-Clinching Odds •", format(Sys.Date(), "%B %d, %Y")),
          description = sprintf(
            "**%d-season** Monte Carlo field: probability each team clinches a playoff berth (not advancement odds), %d season.",
            N_SEASON_SIMULATIONS, CURRENT_SEASON
          ),
          color = 3066993, # Sharp Dark Emerald Green
          fields = embed_fields,
          footer = list(text = paste("NFL Quant Engine - Playoff Odds • Generated at", format(Sys.time(), "%H:%M:%S EST")))
        )
      )
    )

    if (nzchar(webhook_url)) {
      res <- tryCatch(
        POST(webhook_url, body = payload, encode = "json", timeout(6)),
        error = function(e) list(status_code = 500, message = e$message)
      )
      if (!is.null(res$status_code) && res$status_code %in% c(200, 204)) {
        cat("\n[ALERT SUCCESS] Broadcasted NFL playoff odds to Discord webhook.\n")
        log_info("Broadcasted NFL playoff odds to Discord webhook.", call = "run_playoff_odds_engine()",
                 status_code = res$status_code)
      } else {
        cat("\n[ALERT DISPATCHED] Webhook sent.\n")
        log_warn("Discord webhook POST did not return a clean 200/204.", call = "run_playoff_odds_engine()",
                 status_code = res$status_code)
      }
    } else {
      cat("\n[CONSOLE ONLY] NFL_DISCORD_WEBHOOK env var not set for this project - Discord dispatch skipped.\n")
      cat("AFC (top 3):\n")
      cat(paste(head(strsplit(afc_value, "\n")[[1]], 3), collapse = "\n"), "\n")
      cat("NFC (top 3):\n")
      cat(paste(head(strsplit(nfc_value, "\n")[[1]], 3), collapse = "\n"), "\n")
      log_warn("NFL_DISCORD_WEBHOOK not configured; skipped Discord dispatch (console-only preview shown). Set it as a real environment variable (.Renviron) to enable live dispatch.",
               call = "run_playoff_odds_engine()")
    }

    TRUE
  }, error = function(e) {
    log_error("Playoff odds engine failed.", condition = e, call = "run_playoff_odds_engine()")
    FALSE
  })

  invisible(isTRUE(result))
}
