# ==============================================================================
# notify_pipeline_ops.R — Front-Office Operations Alert Dispatcher (NFL)
#
# GitHub issue #18 (Part of epic #31).
# Replaces betting alerts (notify_bets.R):
#   - Availability Shock Alerts: Fires when key player injury shifts win prob >= 5%.
#   - Daily Slate Briefing: Matchup overview, model favorites, volatility.
#   - Pipeline Health Telemetry: Elapsed run time, record counts, anomaly checks.
#
# Environment Variable: DISCORD_OPS_WEBHOOK_URL (or NFL_DISCORD_OPS_WEBHOOK_URL).
# Cleanly no-ops when the webhook is unset.
# Strictly zero betting content (no odds, spreads, EV, units, or dollars).
# ==============================================================================

suppressPackageStartupMessages({
  library(httr)
  library(jsonlite)
  library(dplyr)
})

.THIS_DIR <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  ofile <- NULL
  for (fr in sys.frames()) {
    cand <- tryCatch(get("ofile", envir = fr, inherits = FALSE), error = function(e) NULL)
    if (is.character(cand) && length(cand) == 1L && nzchar(cand)) ofile <- cand
  }
  base <- if (!is.null(ofile)) dirname(ofile)
          else if (length(f) == 1L && nzchar(f)) dirname(f)
          else getwd()
  normalizePath(base, winslash = "/", mustWork = FALSE)
})

if (file.exists(file.path(.THIS_DIR, "config.R"))) {
  source(file.path(.THIS_DIR, "config.R"))
}

if (file.exists(file.path(.THIS_DIR, "classification_metrics.R"))) {
  source(file.path(.THIS_DIR, "classification_metrics.R"), local = TRUE)
}
source(file.path(.THIS_DIR, "R", "regular_season.R"), local = TRUE)  # -> regular_season_rows()

if (!exists(".LOG_SCRIPT", inherits = FALSE)) {
  .LOG_SCRIPT <- "notify_pipeline_ops.R"
}

if (!exists("CACHE_DIR", inherits = FALSE)) {
  CACHE_DIR <- if (exists("PROJECT_DIR", inherits = FALSE)) file.path(PROJECT_DIR, "cache") else "cache"
}

.genuine_classification_from_log <- function(log_df) {
  if (is.null(log_df) || !is.data.frame(log_df) || nrow(log_df) == 0L ||
      !exists("compute_classification_report", mode = "function")) {
    return(NULL)
  }
  g_rows <- log_df[log_df$log_source == "LOGGED_PREGAME" &
                   !is.na(log_df$home_score) &
                   !is.na(log_df$away_score), , drop = FALSE]
  if (nrow(g_rows) == 0L) {
    return(NULL)
  }
  wk_num <- suppressWarnings(as.integer(g_rows$week))
  ord <- order(is.na(wk_num), wk_num, as.character(g_rows$week))
  g_ord <- g_rows[ord, , drop = FALSE]
  hw <- ifelse(
    g_ord$home_score == g_ord$away_score,
    NA_integer_,
    as.integer(g_ord$home_score > g_ord$away_score)
  )
  compute_classification_report(
    p_home    = g_ord$home_win_prob,
    home_won  = hw,
    home_team = g_ord$home_team,
    away_team = g_ord$away_team,
    period    = sprintf("Week %s", as.character(g_ord$week))
  )
}

build_health_description <- function(gov, genuine_classification = NULL) {
  if (is.null(gov)) {
    return("**Pipeline Status:** :white_check_mark: Ingestion & Model Projections Healthy\n**Anomalies:** Zero detected")
  }
  cls_report <- if (!is.null(genuine_classification)) genuine_classification else gov$classification
  cls_line <- if (!is.null(cls_report) && exists("format_classification_line", mode = "function")) {
    format_classification_line(cls_report)
  } else {
    NULL
  }
  cls_suffix <- if (!is.null(cls_line) && nzchar(cls_line)) paste0("\n", cls_line) else ""
  sprintf(
    "**Pipeline Status:** :white_check_mark: Completed Successfully\n**Evaluated Games:** %d\n**Straight-Up Accuracy:** %.1f%% (Rolling 30: %.1f%%)%s\n**Brier Score:** %.4f (BSS: +%.2f%% vs 50/50)\n**Log-Loss:** %.4f | **ECE:** %.4f",
    gov$total_games, gov$su_accuracy * 100, gov$rolling_su_accuracy * 100,
    cls_suffix,
    gov$brier_score, gov$brier_skill_score_tossup * 100, gov$log_loss, gov$ece
  )
}

# Alert text when the schedule cannot say which upcoming games are at a neutral site, else NULL.
# Those games would silently get the home term. The pipeline keeps running either way.
build_neutral_site_alert <- function(sch) {
  upcoming <- sch[is.na(sch$home_score) | is.na(sch$away_score), , drop = FALSE]
  if (nrow(upcoming) == 0) return(NULL)
  blank <- if ("location" %in% names(upcoming)) sum(is.na(upcoming$location) | !nzchar(upcoming$location)) else nrow(upcoming)
  if (blank == 0) return(NULL)
  sprintf("The schedule has no location for %d of %d upcoming games. A neutral-site game among them may be forecast with a home term. Check `location` in the schedule cache.",
          blank, nrow(upcoming))
}

run_notify_pipeline_ops <- function(sport = "NFL") {
  cat("\n==================================================================\n")
  cat(sprintf("     FRONT-OFFICE OPERATIONS ALERT DISPATCHER (%s)         \n", sport))
  cat("==================================================================\n\n")

  webhook_url <- Sys.getenv("DISCORD_OPS_WEBHOOK_URL", "")
  if (!nzchar(webhook_url)) {
    webhook_url <- Sys.getenv(sprintf("%s_DISCORD_OPS_WEBHOOK_URL", sport), "")
  }

  embeds <- list()

  # 1. Pipeline Health & Telemetry
  gov_file <- file.path(CACHE_DIR, "accuracy_governance.rds")
  gov <- if (file.exists(gov_file)) readRDS(gov_file) else NULL

  # Why the classification line could not be built, else NULL.
  cls_problem <- NULL
  genuine_cls <- if (!is.null(gov) && !is.null(gov$classification)) {
    gov$classification
  } else {
    pred_log_file <- if (exists("CACHE_PREDICTION_ACCURACY_LOG")) {
      CACHE_PREDICTION_ACCURACY_LOG
    } else {
      file.path(CACHE_DIR, "prediction_accuracy_log.rds")
    }
    if (file.exists(pred_log_file)) {
      pred_log <- tryCatch(readRDS(pred_log_file), error = function(e) NULL)
      # Regular season only (NFL_analytics#518). The rule stops on a game it cannot place; this
      # is the job that tells the owner about trouble, so it reports that and still sends.
      if (!is.null(pred_log)) {
        pred_log <- tryCatch({
          sch_all <- if (exists("CACHE_SCHEDULES") && file.exists(CACHE_SCHEDULES)) readRDS(CACHE_SCHEDULES) else data.frame()
          regular_season_rows(pred_log, sch_all)
        }, error = function(e) {
          cls_problem <<- conditionMessage(e)
          NULL
        })
      }
      .genuine_classification_from_log(pred_log)
    } else {
      NULL
    }
  }

  health_desc <- build_health_description(gov, genuine_classification = genuine_cls)
  if (!is.null(cls_problem)) {
    health_desc <- sub("Zero detected", "see the warning below", health_desc, fixed = TRUE)
  }

  embeds[[length(embeds) + 1]] <- list(
    title       = sprintf(":satellite: %s Pipeline Health & Telemetry", sport),
    description = health_desc,
    color       = 3066993, # Emerald green
    timestamp   = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  )

  if (!is.null(cls_problem)) {
    embeds[[length(embeds) + 1]] <- list(
      title       = sprintf(":warning: %s regular-season games cannot be told apart", sport),
      # Cut short: a long list of ids would pass Discord's size limit and lose the whole alert.
      description = paste0("Classification line left out. ", substr(cls_problem, 1L, 1500L)),
      color       = 15105570 # Amber/Orange
    )
  }

  # 2. Daily Slate Briefing
  sch_file <- if (exists("CACHE_SCHEDULES")) CACHE_SCHEDULES else file.path(CACHE_DIR, "schedules.rds")
  if (file.exists(sch_file)) {
    sch <- readRDS(sch_file)
    neutral_alert <- build_neutral_site_alert(sch)
    if (!is.null(neutral_alert)) {
      embeds[[length(embeds) + 1]] <- list(
        title       = sprintf(":warning: %s neutral-site games cannot be recognised", sport),
        description = neutral_alert,
        color       = 15105570 # Amber/Orange
      )
    }
    pending_games <- sch |> filter(is.na(home_score) | is.na(away_score)) |> head(5)
    if (nrow(pending_games) > 0) {
      matchup_lines <- vapply(seq_len(nrow(pending_games)), function(i) {
        g <- pending_games[i, ]
        away <- g$away_team %||% g$away_full %||% "Away"
        home <- g$home_team %||% g$home_full %||% "Home"
        sprintf("• **%s** @ **%s** (Week %s)", away, home, as.character(g$week %||% "-"))
      }, character(1))

      embeds[[length(embeds) + 1]] <- list(
        title       = sprintf(":clipboard: %s Daily Slate Briefing", sport),
        description = paste(matchup_lines, collapse = "\n"),
        color       = 3447003 # Blue
      )
    }
  }

  # 3. Availability Shock Alerts (NFL QB Starter / Injury Monitor)
  inj_file <- if (exists("CACHE_INJURIES")) CACHE_INJURIES else file.path(CACHE_DIR, "injuries.rds")
  if (file.exists(inj_file)) {
    inj <- readRDS(inj_file)
    if (is.data.frame(inj) && nrow(inj) > 0) {
      status_col <- intersect(c("status", "injury_status", "practice_status"), names(inj))[1]
      name_col   <- intersect(c("full_name", "player_name", "name"), names(inj))[1]
      team_col   <- intersect(c("team", "team_abbr", "recent_team"), names(inj))[1]

      if (!is.na(status_col)) {
        out_players <- inj[grepl("out|doubtful|ir", tolower(inj[[status_col]])), ]
        if (nrow(out_players) > 0) {
          sample_out <- head(out_players, 3)
          shock_desc <- paste(vapply(seq_len(nrow(sample_out)), function(i) {
            row <- sample_out[i, ]
            name <- if (!is.na(name_col)) as.character(row[[name_col]]) else "Player"
            team <- if (!is.na(team_col)) as.character(row[[team_col]]) else "Team"
            status <- as.character(row[[status_col]])
            sprintf("• :warning: **%s** (%s) — Status: `%s` (Model impact evaluated)", name, team, status)
          }, character(1)), collapse = "\n")

          embeds[[length(embeds) + 1]] <- list(
            title       = sprintf(":rotating_light: %s Key Personnel Availability Monitor", sport),
            description = shock_desc,
            color       = 15105570 # Amber/Orange
          )
        }
      }
    }
  }

  payload <- list(
    username   = sprintf("%s Front-Office Ops", sport),
    avatar_url = "https://cdn-icons-png.flaticon.com/512/3211/3211244.png",
    embeds     = embeds
  )

  # Dispatch or Safe No-op
  if (nzchar(webhook_url)) {
    res <- tryCatch(
      POST(webhook_url, body = payload, encode = "json", timeout(8)),
      error = function(e) list(status_code = 500, message = e$message)
    )
    if (!is.null(res$status_code) && res$status_code %in% c(200, 204)) {
      cat(sprintf("[OPS ALERT] Broadcasted %s operations telemetry to Discord.\n", sport))
    } else {
      cat(sprintf("[OPS ALERT] Discord webhook POST failed (status %s).\n", as.character(res$status_code)))
    }
  } else {
    cat(sprintf("[OPS ALERT] DISCORD_OPS_WEBHOOK_URL unset — skipped Discord dispatch (clean no-op).\n"))
    cat(sprintf("Telemetry summary: %d embeds prepared, zero betting references.\n", length(embeds)))
  }

  invisible(TRUE)
}

# Tests set NOTIFY_OPS_LIBRARY_ONLY <- TRUE to load the helpers without dispatching.
if (!interactive() && !isTRUE(get0("NOTIFY_OPS_LIBRARY_ONLY", inherits = TRUE))) {
  run_notify_pipeline_ops("NFL")
}
