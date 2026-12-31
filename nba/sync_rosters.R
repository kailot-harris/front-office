# ==============================================================================
# Live NBA Roster Synchronizer (Automated Offseason Trade Tracker)
# ==============================================================================

# This file's own directory, derived rather than hardcoded. A hardcoded
# PROJECT_DIR plus setwd() ran ahead of config.R's worktree-safe derivation, so
# from a git worktree this stage silently relocated into the main checkout and
# read that tree's config, caches and siblings. Siblings below are sourced by
# absolute path; `local = TRUE` is a no-op under run_stage() (which sources
# stages into the global environment) and lets a test load this file into a
# throwaway environment. The block is identical in every stage entrypoint and
# tests/test_stage_bootstrap.R asserts that.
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

suppressPackageStartupMessages({
  library(tidyverse)
  library(httr2)
  library(jsonlite)
})

source(file.path(.THIS_DIR, "config.R"), local = TRUE)
# cd_ss_position_group() (G / F / C, or NA) and the SS_NBA_POSITIONS it needs.
source(file.path(.THIS_DIR, "R", "standard_scores.R"), local = TRUE)
source(file.path(.THIS_DIR, "R", "clutch_defense_standard_scores.R"), local = TRUE)

# One team's roster rows from the ESPN roster response.
#
# ESPN lists nearly every player as G, F or C, but any single listing can be
# finer: on 2026-12-30 one traded player's changed from "F" to "PF", and the raw
# value reached five published files (NBA_analytics#674). Every published
# projection takes its position from this cache, so the group is set here.
# A listing with no group is stored as NA with a [WARN] line, never guessed: a
# bench player's odd listing should not cost the day. A projected player
# without a position is not silent either: build_defense_dataset.R fails on it,
# which the run reports as a [FAIL] line and keeps yesterday's defense file.
roster_rows <- function(athletes, team_name, team_id) {
  raw <- athletes$position$abbreviation
  if (is.null(raw)) raw <- rep(NA_character_, length(athletes$id))
  position <- cd_ss_position_group(raw)

  who <- sprintf("%s (%s, id %s)", athletes$displayName, team_name, athletes$id)
  for (i in which(is.na(position))) {
    message(sprintf(">>> [WARN] sync_rosters.R: %s has position '%s', which is not a guard, forward or center listing; stored as missing.",
                    who[i], raw[i]))
  }
  for (i in which(!is.na(position) & position != raw)) {
    message(sprintf(">>> [ROSTER] %s: position '%s' stored as '%s'.", who[i], raw[i], position[i]))
  }

  tibble(
    team_name   = team_name,
    team_id     = as.integer(team_id),
    player_id   = as.integer(athletes$id),
    player_name = athletes$displayName,
    position    = position,
    jersey      = athletes$jersey
  )
}

sync_active_rosters <- function() {
  cat("\n==================================================================\n")
  cat("        FETCHING LIVE ACTIVE ROSTERS & OFFSEASON TRADES           \n")
  cat("==================================================================\n\n")
  
  # 1. Fetch All 30 NBA Teams and IDs
  teams_url <- "https://site.api.espn.com/apis/site/v2/sports/basketball/nba/teams"
  
  cat("[ROSTER SYNC] Fetching team registry from live CDN...\n")
  teams_resp <- tryCatch({
    request(teams_url) |>
      req_timeout(6) |>
      req_perform() |>
      resp_body_json(simplifyVector = TRUE)
  }, error = function(e) {
    stop("Failed to reach ESPN team endpoint: ", e$message)
  })
  
  teams_data <- teams_resp$sports$leagues[[1]]$teams[[1]]$team
  
  roster_list <- list()
  
  cat(sprintf("[ROSTER SYNC] Querying active rosters for all %d NBA franchises...\n", nrow(teams_data)))
  
  for (i in seq_len(nrow(teams_data))) {
    team_id   <- teams_data$id[i]
    team_name <- teams_data$name[i]
    
    # Standardize Franchise Name
    clean_team <- case_when(
      grepl("Trail Blazers|Portland", team_name, ignore.case = TRUE) ~ "Trail Blazers",
      grepl("76ers|Philadelphia", team_name, ignore.case = TRUE)      ~ "76ers",
      TRUE ~ word(team_name, -1)
    )
    
    # Roster endpoint for this specific team
    roster_url <- sprintf("https://site.api.espn.com/apis/site/v2/sports/basketball/nba/teams/%s/roster", team_id)
    
    roster_resp <- tryCatch({
      request(roster_url) |>
        req_timeout(4) |>
        req_perform() |>
        resp_body_json(simplifyVector = TRUE)
    }, error = function(e) NULL)
    
    if (is.null(roster_resp) || is.null(roster_resp$athletes)) next
    
    athletes <- roster_resp$athletes
    
    roster_list[[i]] <- roster_rows(athletes, clean_team, team_id)
    
    Sys.sleep(0.05) # Polite micro-delay
  }
  
  active_rosters <- bind_rows(roster_list)
  
  cat(sprintf("\n[SUCCESS] Synchronized %d active NBA players across all 30 rosters.\n\n", nrow(active_rosters)))
  
  # Preview latest roster movements
  cat("Preview of live rosters (sample teams):\n")
  print(head(active_rosters |> select(team_name, player_name, position, jersey), 12))
  
  out_path <- file.path(CACHE_DIR, "active_rosters_cache.rds")
  saveRDS(active_rosters, out_path)
  cat(sprintf("\n[CACHE] Saved active rosters to: %s\n", out_path))
  
  return(active_rosters)
}

# Set NBA_SKIP_STAGE_AUTORUN=1 to source this file for its definitions alone;
# run_full_pipeline.R relies on this call, so it stays on by default.
if (!nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN"))) {
  sync_active_rosters()
}
