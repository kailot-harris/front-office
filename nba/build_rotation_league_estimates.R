# ==============================================================================
# build_rotation_league_estimates.R
# League summary grid (Phase 1, NBA_analytics#294).
#
#   build_rotation_league_estimates(publish_dir, ...)  -> R list payload
#   export_rotation_league_estimates(publish_dir, ...) -> <out_dir>/league_estimates.json
#
# Reads each team's <team>_estimates.json from `publish_dir` across
# ROTATION_ALL_TEAMS (30 teams), filters rows with clear_of_zero == TRUE per
# minutes option and stat, ranks by abs(adjusted) descending (tie-break:
# -adjusted, team, player_a_id, player_b_id), keeps at most top_n (8), and
# records total_clear and sorted missing_teams.
#
# Copies values from <team>_estimates.json verbatim (plus `team`): never
# recomputes estimates or refits models.
# ==============================================================================

if (!exists("ROTATION_ALL_TEAMS") && file.exists("config.R")) source("config.R")
if (!exists("ROTATION_STATS")) {
  .rle_here <- if (file.exists("rotation_models.R")) "." else {
    a <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
    if (length(a) == 1L) dirname(normalizePath(a)) else "."
  }
  if (file.exists(file.path(.rle_here, "rotation_models.R"))) {
    source(file.path(.rle_here, "rotation_models.R"))
  }
}

# Fallbacks so the file can be sourced on its own (values mirror config.R / rotation_models.R).
if (!exists("ROTATION_ALL_TEAMS")) {
  ROTATION_ALL_TEAMS <- c("ATL", "BOS", "BKN", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GSW",
                          "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN", "NOP", "NYK",
                          "OKC", "ORL", "PHI", "PHX", "POR", "SAC", "SAS", "TOR", "UTA", "WAS")
}
if (!exists("ROTATION_STATS")) {
  ROTATION_STATS <- c("net_rating", "off_rating", "def_rating", "ast_rate", "ts_pct",
                      "shot_mix", "tov_rate", "oreb_rate", "dreb_rate", "usage",
                      "opp_efg_pct")
}
if (!exists("ROTATION_ESTIMATE_MINUTES_OPTIONS")) {
  ROTATION_ESTIMATE_MINUTES_OPTIONS <- local({ low <- 100; mid <- 250; high <- 450; c(low, mid, high) })
}
if (!exists("ROTATION_ESTIMATE_MINUTES_DEFAULT")) ROTATION_ESTIMATE_MINUTES_DEFAULT <- 250

ROTATION_LEAGUE_TOP_N <- 8L

.rle_label <- function(season) {
  if (is.character(season) && length(season) == 1L && grepl("^[0-9]{4}-[0-9]{2}$", season)) {
    return(season)
  }
  sprintf("%d-%02d", as.integer(season) - 1L, as.integer(season) %% 100L)
}

.rle_time <- function(t = Sys.time()) format(as.POSIXct(t), tz = "UTC", "%Y-%m-%dT%H:%M:%SZ")

.rle_write <- function(obj, path) {
  if (!dir.exists(dirname(path))) dir.create(dirname(path), recursive = TRUE)
  txt <- jsonlite::toJSON(obj, auto_unbox = TRUE, digits = NA, na = "null", null = "null",
                          pretty = TRUE)
  writeLines(txt, path, useBytes = TRUE)
  path
}

.rle_copy_row <- function(r, team) {
  list(
    team          = team,
    player_a_id   = r$player_a_id,
    player_a_name = r$player_a_name,
    player_b_id   = r$player_b_id,
    player_b_name = r$player_b_name,
    stat          = r$stat,
    stat_category = r$stat_category,
    raw           = r$raw,
    adjusted      = r$adjusted,
    interval_low  = r$interval_low,
    interval_high = r$interval_high,
    se            = r$se,
    p_value       = r$p_value,
    p_adjusted    = r$p_adjusted,
    clear_of_zero = r$clear_of_zero,
    strong        = r$strong,
    minutes       = r$minutes,
    possessions   = r$possessions
  )
}

# Build the league_estimates.json object from <team>_estimates.json files in `publish_dir`.
build_rotation_league_estimates <- function(publish_dir,
                                            season = CURRENT_SEASON,
                                            teams = ROTATION_ALL_TEAMS,
                                            top_n = ROTATION_LEAGUE_TOP_N,
                                            options = ROTATION_ESTIMATE_MINUTES_OPTIONS,
                                            default = ROTATION_ESTIMATE_MINUTES_DEFAULT,
                                            stats = ROTATION_STATS,
                                            generated_at = Sys.time()) {
  top_n <- as.integer(top_n)
  if (length(top_n) != 1L || is.na(top_n) || top_n < 1L) {
    stop("top_n must be a positive integer")
  }
  options <- as.numeric(options)
  if (!length(options) || any(!is.finite(options)) || any(options <= 0) || is.unsorted(options, strictly = TRUE)) {
    stop("ROTATION_ESTIMATE_MINUTES_OPTIONS must be positive and strictly increasing")
  }
  default <- as.numeric(default)
  if (!(length(default) == 1L && default %in% options)) {
    stop("ROTATION_ESTIMATE_MINUTES_DEFAULT must be one of ROTATION_ESTIMATE_MINUTES_OPTIONS")
  }

  teams <- toupper(as.character(teams))
  missing_teams <- character(0)
  team_data <- list()
  for (tm in teams) {
    path <- file.path(publish_dir, sprintf("%s_estimates.json", tolower(tm)))
    if (!file.exists(path)) {
      missing_teams <- c(missing_teams, tm)
      next
    }
    j <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
    if (is.null(j) || !is.list(j) || !is.list(j$options)) {
      missing_teams <- c(missing_teams, tm)
      next
    }
    team_data[[tm]] <- j
  }
  missing_teams <- sort(unique(missing_teams))

  opt_list <- lapply(options, function(m) {
    # Index each team's matching option once for this min_minutes.
    team_ests <- lapply(names(team_data), function(tm) {
      opts <- team_data[[tm]]$options
      hit <- NULL
      for (o in opts) {
        if (is.list(o) && is.numeric(o$min_minutes) && length(o$min_minutes) == 1L && o$min_minutes == m) {
          hit <- o$estimates
          break
        }
      }
      if (is.list(hit)) hit else list()
    })
    names(team_ests) <- names(team_data)

    stat_buckets <- list()
    for (st in stats) {
      qualifying <- list()
      for (tm in names(team_ests)) {
        ests <- team_ests[[tm]]
        if (!length(ests)) next
        for (r in ests) {
          if (!is.list(r)) next
          if (!identical(r$stat, st)) next
          if (!isTRUE(r$clear_of_zero)) next
          if (!is.numeric(r$adjusted) || length(r$adjusted) != 1L || !is.finite(r$adjusted)) next
          qualifying[[length(qualifying) + 1L]] <- .rle_copy_row(r, tm)
        }
      }
      total_clear <- as.integer(length(qualifying))
      if (total_clear > 0L) {
        adj <- vapply(qualifying, function(x) as.numeric(x$adjusted), numeric(1))
        tms <- vapply(qualifying, function(x) as.character(x$team), character(1))
        pa  <- vapply(qualifying, function(x) as.character(x$player_a_id), character(1))
        pb  <- vapply(qualifying, function(x) as.character(x$player_b_id), character(1))
        ord <- order(-abs(adj), -adj, tms, pa, pb, method = "radix")
        qualifying <- qualifying[ord]
        if (length(qualifying) > top_n) qualifying <- qualifying[seq_len(top_n)]
      } else {
        qualifying <- list()
      }
      stat_buckets[[st]] <- list(
        total_clear = total_clear,
        rows        = unname(qualifying)
      )
    }
    list(min_minutes = m, stats = stat_buckets)
  })

  list(
    generated_at    = .rle_time(generated_at),
    season          = .rle_label(season),
    top_n           = top_n,
    minutes_options = as.list(options),
    minutes_default = default,
    missing_teams   = as.list(missing_teams),
    options         = unname(opt_list)
  )
}

# Writes <out_dir>/league_estimates.json from <publish_dir>/<team>_estimates.json.
export_rotation_league_estimates <- function(publish_dir,
                                             out_dir = publish_dir,
                                             season = CURRENT_SEASON,
                                             teams = ROTATION_ALL_TEAMS,
                                             top_n = ROTATION_LEAGUE_TOP_N,
                                             options = ROTATION_ESTIMATE_MINUTES_OPTIONS,
                                             default = ROTATION_ESTIMATE_MINUTES_DEFAULT,
                                             stats = ROTATION_STATS,
                                             generated_at = Sys.time()) {
  obj <- build_rotation_league_estimates(
    publish_dir  = publish_dir,
    season       = season,
    teams        = teams,
    top_n        = top_n,
    options      = options,
    default      = default,
    stats        = stats,
    generated_at = generated_at
  )
  path <- .rle_write(obj, file.path(out_dir, "league_estimates.json"))
  invisible(list(
    path          = path,
    missing_teams = as.character(unlist(obj$missing_teams)),
    data          = obj
  ))
}
