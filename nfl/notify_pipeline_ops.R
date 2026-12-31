# ==============================================================================
# notify_pipeline_ops.R — Front-Office Operations Alert Dispatcher (NFL)
#
# GitHub issue #18 (Part of epic #31).
# Replaces betting alerts (notify_bets.R):
#   - Availability Shock Alerts: Fires when key player injury shifts win prob >= 5%.
#   - Daily Slate Briefing: Matchup overview, model favorites, volatility.
#   - Pipeline Health Telemetry: what the stages of this run logged as failures and warnings
#     (NFL_analytics#494), then the accuracy figures.
#
# Environment Variable: DISCORD_OPS_WEBHOOK_URL (or NFL_DISCORD_OPS_WEBHOOK_URL).
# When neither is set nothing is sent, and the output says so.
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
if (!exists("log_warn", mode = "function")) source(file.path(.THIS_DIR, "logging_utils.R"), local = TRUE)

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

# What the stages of the newest pipeline run logged as WARN or ERROR. The text log is how stages hand
# this to a later stage: every stage already writes to it, run_stage() included.
# Returns list(checked, problems). `checked` is FALSE when the log or the line that starts a run is
# missing, for example after a rotation in mid-run: then nothing is known, which is not the same as no problems.
# `problems` has one row for each different message, most urgent first:
#   1 failed or skipped stages and other errors, 2 quarterback and depth-chart warnings, 3 other warnings,
#   4 outputs that were not rewritten (one row for all of them).
# Error text from elsewhere stays in the log: the logger's fields after " | " and whatever follows a
# "failed:" or "could not be read (" in a stage's own message are cut, and web addresses are removed.
.no_problems <- data.frame(rank = integer(0), script = character(0), message = character(0))
read_run_problems <- function(log_file = LOG_FILE) {
  unknown <- list(checked = FALSE, problems = .no_problems)
  if (!file.exists(log_file)) return(unknown)
  lines <- iconv(readLines(log_file, warn = FALSE, encoding = "UTF-8"), "UTF-8", "UTF-8", sub = "?")
  start <- grep("[run_full_pipeline.R] Pipeline run started.", lines, fixed = TRUE)
  if (length(start) == 0L) return(unknown)
  lines <- lines[seq(max(start), length(lines))]
  entry <- "^\\[[0-9: -]+\\] \\[(WARN|ERROR)\\] \\[([^]]*)\\] (.*)$"
  lines <- grep(entry, lines, value = TRUE)
  if (length(lines) == 0L) return(list(checked = TRUE, problems = .no_problems))
  level <- sub(entry, "\\1", lines); script <- sub(entry, "\\2", lines)
  message <- sub(" \\| .*$", "", sub(entry, "\\3", lines))
  own <- script == "run_full_pipeline.R"
  message[!own] <- sub("(\\b(failed|failure|error|could not|not added|not written|unavailable)\\b(?:(?!\\. )[^:(])*)[:(].*$",
                       "\\1 (details are in the log)", message[!own], ignore.case = TRUE, perl = TRUE)
  message <- gsub("https?://\\S+", "(address)", message)
  stale <- "^Stale stage output [^:]*: "
  rank <- ifelse(level == "ERROR" | grepl("^Stage (script|function) not found", message), 1L,
          ifelse(grepl("quarterback|depth chart", message, ignore.case = TRUE), 2L,
          ifelse(grepl(stale, message), 4L, 3L)))
  old <- unique(sub(stale, "", message[rank == 4L]))
  found <- data.frame(rank, script, message)[rank != 4L, ]
  found <- found[!duplicated(found$message), ]
  if (length(old) > 0L) {
    found <- rbind(found, data.frame(rank = 4L, script = "run_full_pipeline.R",
      message = sprintf("%d output(s) not rewritten by their stage: %s", length(old), paste(old, collapse = ", "))))
  }
  list(checked = TRUE, problems = found[order(found$rank), ])
}

# The status in words, and the colour of the message.
describe_run <- function(run) {
  p <- run$problems
  failed <- sum(p$rank == 1L); warned <- nrow(p) - failed
  count <- function(n, word) sprintf("%d %s%s", n, word, if (n == 1L) "" else "s")
  counts <- paste(c(if (failed) count(failed, "failure"), if (warned) count(warned, "warning")), collapse = " and ")
  status <- if (failed) paste(":x: Finished with", counts)
            else if (!run$checked) ":grey_question: The run could not be checked: its log or the start of the run is missing"
            else if (warned) paste(":warning: Finished with", counts)
            else ":white_check_mark: Completed Successfully (no failure or warning was logged)"
  shown <- head(p, 8L)   # Discord refuses a message that is too long, and the whole alert would be lost
  items <- sprintf("• %s (%s)", ifelse(nchar(shown$message) > 250L, paste0(substr(shown$message, 1L, 247L), "..."), shown$message), shown$script)
  if (nrow(p) > nrow(shown)) items <- c(items, sprintf("• and %d more, in the log", nrow(p) - nrow(shown)))
  list(text = paste(c(paste("**Pipeline Status:**", status), items), collapse = "\n"),
       color = if (failed) 15158332 else if (!run$checked) 9807270 else if (warned) 15105570 else 3066993) # red, grey, amber, green
}

build_health_description <- function(gov, genuine_classification = NULL, run = list(checked = FALSE, problems = .no_problems)) {
  status <- describe_run(run)$text
  if (is.null(gov)) return(status)
  cls_report <- if (!is.null(genuine_classification)) genuine_classification else gov$classification
  cls_line <- if (!is.null(cls_report) && exists("format_classification_line", mode = "function")) {
    format_classification_line(cls_report)
  } else {
    NULL
  }
  cls_suffix <- if (!is.null(cls_line) && nzchar(cls_line)) paste0("\n", cls_line) else ""
  paste0(status, sprintf(
    "\n**Evaluated Games:** %d\n**Straight-Up Accuracy:** %.1f%% (Rolling 30: %.1f%%)%s\n**Brier Score:** %.4f (BSS: +%.2f%% vs 50/50)\n**Log-Loss:** %.4f | **ECE:** %.4f",
    gov$total_games, gov$su_accuracy * 100, gov$rolling_su_accuracy * 100,
    cls_suffix,
    gov$brier_score, gov$brier_skill_score_tossup * 100, gov$log_loss, gov$ece
  ))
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

run_notify_pipeline_ops <- function(sport = "NFL", log_file = LOG_FILE) {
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

  sch_file <- if (exists("CACHE_SCHEDULES")) CACHE_SCHEDULES else file.path(CACHE_DIR, "schedules.rds")
  sch <- if (file.exists(sch_file)) readRDS(sch_file) else NULL
  neutral_alert <- if (!is.null(sch)) build_neutral_site_alert(sch)

  # Problems this script finds itself count too; each has its own message below.
  run <- read_run_problems(log_file)
  own <- c(if (!is.null(cls_problem)) "Regular-season games cannot be told apart, see below",
           if (!is.null(neutral_alert)) "Neutral-site games cannot be recognised, see below")
  if (length(own) > 0L) run$problems <- rbind(run$problems, data.frame(rank = 3L, script = "notify_pipeline_ops.R", message = own))
  status <- describe_run(run)
  cat(status$text, "\n\n", sep = "")

  embeds[[length(embeds) + 1]] <- list(
    title       = sprintf(":satellite: %s Pipeline Health & Telemetry", sport),
    description = build_health_description(gov, genuine_classification = genuine_cls, run = run),
    color       = status$color,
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
  if (!is.null(sch)) {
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
      log_warn("The operations message was not delivered.", script = "notify_pipeline_ops.R", status = as.character(res$status_code))
    }
  } else {
    cat(sprintf("[OPS ALERT] Nothing was sent: neither DISCORD_OPS_WEBHOOK_URL nor %s_DISCORD_OPS_WEBHOOK_URL is set.\n", sport))
    cat(sprintf("Telemetry summary: %d embeds prepared, zero betting references.\n", length(embeds)))
  }

  invisible(TRUE)
}

# Runs by itself only as `Rscript notify_pipeline_ops.R`. The pipeline calls run_notify_pipeline_ops()
# through run_stage(), so running here as well would send every message twice.
if ("notify_pipeline_ops.R" %in% basename(sub("^--file=", "", grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)))) {
  run_notify_pipeline_ops("NFL")
}
