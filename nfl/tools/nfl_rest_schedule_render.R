# Renders the write-up and PR body of the rest and schedule study (NFL_analytics#484) from the committed
# results, so that no figure is typed (stat-study v1.3, recipe 1). Its only new figures are derived from the
# committed per-game file: the exploratory split of the primary comparison at 2014, and the power arithmetic.
#
#   Rscript tools/nfl_rest_schedule_render.R                    write the results summary and both files
#   Rscript tools/nfl_rest_schedule_render.R --check            exit 1 if any committed file differs, or a number is typed
#   Rscript tools/nfl_rest_schedule_render.R --check body.md    also compare the posted PR body
#
# Placeholders: {{key}} or {{key|format}}. Formats: a sprintf format; n (whole number, thousands);
# p (percent, one decimal); s (signed, five decimals); iv ("low to high; N blocks").
suppressPackageStartupMessages(library(jsonlite))
source(file.path("R", "atomic_write.R"))
source(file.path("R", "nfl_rest_schedule.R"))   # the rest-day limits quoted in the text, and the study's bootstrap
DIR <- file.path("docs", "research"); NAME <- "nfl_rest_schedule"
LITERAL_CLASSES <- c("year", "season", "issue", "section")
TERMS <- c("md5", "sha256", "utf-8")
BANNED <- c("caused", "because", "best", "won the game for", "spread", "odds", "line", "value", "edge",
            "slightly better", "a small gain", "leans", "significant")
Z_80 <- qnorm(0.80)   # a gain this many standard errors past the bar is found 80% of the time
FEW_BLOCKS <- 30      # stat-study section 3: fewer blocks is labelled optimistic

at <- function(x) file.path(DIR, paste0(NAME, "_", x))
json <- function(x) fromJSON(at(x), simplifyVector = FALSE)
gather <- function() {
  rules_commit <- json("rules.json")$rules_commit   # stored, not looked up: a squash merge replaces the commit that added the rules
  if (!is.character(rules_commit) || !grepl("^[0-9a-f]{40}$", rules_commit)) stop("rules.json has no full rules_commit sha")
  fit <- json("fit_results.json"); hold <- json("holdout_results.json"); base <- json("baseline.json")
  checks <- read.csv(at("data_checks.csv")); weights <- read.csv(at("weights.csv")); games <- read.csv(at("study_games.csv"))
  hand <- read.csv(at("handcheck.csv"))
  prim <- fit$compare$rest_schedule_travel
  half <- prim$detectable_brier; bar <- fit$settings$smallest_difference; seasons <- fit$population$seasons
  main <- games[games$game_type == "REG" & games$home_margin != 0, ]
  main$move <- abs(main$adj_rest_schedule_travel)
  main$diff <- (main$p_rest_schedule_travel - main$home_win)^2 - (main$prod_p - main$home_win)^2
  late <- main[main$season >= 2014, ]; early <- main[main$season < 2014, ]
  split_intervals <- function(d) lapply(setNames(nm = c("season_week", "home_team_season", "season")), function(b)
    nrs_interval(d$diff, nrs_block_id(d, b), fit$settings$n_boot, fit$settings$seed))
  block_sum <- tapply(main$diff - mean(main$diff), nrs_block_id(main, "season_week"), sum)
  first_season <- tapply(main$season, nrs_block_id(main, "season_week"), min)
  early_noise <- sum(block_sum[first_season < 2014]^2) / sum(block_sum^2)
  by <- lapply(fit$by_season, function(s) {
    m <- main$move[main$season == s$season]
    w <- weights[weights$candidate == "rest_schedule_travel" & weights$test_season == s$season, ]
    list(season = s$season, games = s$games, difference = s$primary - s$production, mean_move = mean(m), largest_move = max(m),
         penalty = if (is.infinite(w$penalty[1])) "no adjustment" else sprintf("%.3g", w$penalty[1]))
  })
  names(by) <- vapply(fit$by_season, function(s) as.character(s$season), "")
  era <- checks[checks$season >= 2003 & checks$season <= 2025, ]
  test <- checks[checks$season >= 2009 & checks$season <= 2025, ]
  list(
    settings = fit$settings, audit = list(
      skill_version = fit$audit$skill_version, run_date = fit$audit$run_date, r_version = fit$audit$r_version,
      fit_commit = substr(fit$audit$source_commit, 1, 8), holdout_commit = substr(hold$audit$source_commit, 1, 8),
      rules_commit = substr(rules_commit, 1, 8), receipts = length(readLines(at("holdout_receipt.log")))),
    limits = list(cap = NRS_REST_CAP, short = NRS_SHORT_MAX, bye = NRS_BYE_MIN),
    decision = fit$decision, candidates_tried = fit$candidates_tried, population = fit$population[setdiff(names(fit$population), "training_games")],
    production = fit$production[c("n", "brier", "logloss", "correct", "accuracy", "slope")], move = fit$primary_move,
    tenths = Map(function(a, b) c(a, list(primary_n = b$n, primary_forecast = b$forecast, primary_won = b$won, primary_share = b$share)), fit$production$tenths, fit$primary_tenths),
    compare = lapply(fit$compare, function(x) {
      keep <- if (identical(x, prim)) names(x$brier) else "all"
      list(verdict = x$verdict, verdict_logloss = x$verdict_logloss, detectable_brier = x$detectable_brier, detectable_logloss = x$detectable_logloss,
           scores = x$scores, brier = x$brier[keep], logloss = x$logloss["all"])
    }),
    by_season = by,
    after_2013 = list(n = nrow(late), difference = mean(late$diff), mean_move = mean(late$move), brier = split_intervals(late)),
    before_2014 = list(n = nrow(early), difference = mean(early$diff), mean_move = mean(early$move), brier = split_intervals(early), share_of_noise = early_noise),
    power = list(
      typical_move_points = 100 * sqrt(bar), half_bars = half / bar, half_width = half, gain_half_chance = bar + half, gain_80 = bar + half + Z_80 * half / qnorm(0.975),
      lowest_end = min(vapply(prim$brier$all, function(b) b$low, 0)), largest_half_width_late = max(vapply(split_intervals(late), function(b) (b$high - b$low) / 2, 0))),
    elo_k = c(fit$elo_k["all_seasons"], list(earlier_low = min(unlist(fit$elo_k$earlier_seasons$k)), earlier_high = max(unlist(fit$elo_k$earlier_seasons$k)),
              earlier = fit$elo_k$earlier_seasons[c("production", "primary", "production_against_k28")])),
    postseason = fit$postseason, holdout = hold[setdiff(names(hold), c("settings", "audit"))],
    baseline = list(n = base$harness$n_games, harness_brier = base$harness$brier, brier = base$reproduced$brier,
                    harness_logloss = base$harness$logloss, logloss = base$reproduced$logloss, largest_gap = base$per_game_gap$largest),
    data = list(
      completed = sum(era$completed), dropped = sum(era$not_scored_by_harness), dropped_other = sum(era$not_scored_other_reason),
      missing = sum(checks$missing_date + checks$missing_kickoff_time), weekday = sum(checks$weekday_disagrees_with_date),
      neutral_test = sum(test$neutral_regular), neutral_2026 = checks$neutral_regular[checks$season == 2026],
      moved = sum(checks$home_listed_but_other_stadium), nflverse = sum(checks$team_rest_differs_from_nflverse),
      fatigue_2026 = sum(checks$team_rest_differs_from_fatigue_file), fatigue_before = sum(checks$team_rest_differs_from_fatigue_file[checks$season < 2026])),
    handcheck = list(read = nrow(hand), wrong = sum(hand$verdict != "correct"))
  )
}

get_key <- function(x, path) {
  for (k in strsplit(path, ".", fixed = TRUE)[[1]]) {
    if (grepl("^[0-9]+$", k) && is.null(names(x))) {
      if (as.integer(k) > length(x)) stop("no JSON key: ", path)
      x <- x[[as.integer(k)]]
    } else {
      if (!k %in% names(x)) stop("no JSON key: ", path)
      x <- x[[k]]
    }
    if (is.null(x)) stop("JSON key is null: ", path)
  }
  x
}
show_as <- function(v, f) switch(f,
  n = formatC(v, format = "d", big.mark = ","), p = sprintf("%.1f%%", 100 * v), s = sprintf("%+.5f", v),
  iv = sprintf("%+.5f to %+.5f; %s blocks%s", v$low, v$high, v$blocks, if (v$blocks < FEW_BLOCKS) ", optimistic" else ""),
  sprintf(f, v))
fill <- function(tmpl, res) {
  m <- gregexpr("\\{\\{[^}]+\\}\\}", tmpl)
  regmatches(tmpl, m) <- lapply(regmatches(tmpl, m), function(ph) vapply(ph, function(p) {
    parts <- strsplit(gsub("^\\{\\{|\\}\\}$", "", p), "|", fixed = TRUE)[[1]]
    v <- get_key(res, parts[1])
    out <- if (length(parts) > 1) show_as(v, parts[2]) else as.character(v)
    if (length(out) != 1 || is.na(out)) stop("not one figure: ", p)
    out
  }, ""))
  tmpl
}
typed_numbers <- function(tmpl) {
  bare <- gsub("\\{\\{[^}]+\\}\\}", " ", tmpl)
  bare <- gsub(paste0("\\b(", paste(TERMS, collapse = "|"), ")\\b"), " ", bare, ignore.case = TRUE)
  hits <- regmatches(bare, gregexpr("[-+]?[0-9]+(,[0-9]{3})*(\\.[0-9]+)?", bare))
  data.frame(line = rep(seq_along(hits), lengths(hits)), token = as.character(unlist(hits)))
}
check_literals <- function(t, literals, res, f) {
  l <- literals[literals$file == f, ]; bad <- character()
  if (any(!l$class %in% LITERAL_CLASSES)) bad <- c(bad, "a literal has a class that is not allowed")
  v <- suppressWarnings(as.numeric(unlist(res[setdiff(names(res), c("settings", "audit"))]))); v <- v[is.finite(v)]
  for (tk in grep(".", l$token, fixed = TRUE, value = TRUE)) {
    d <- nchar(sub("^[^.]*\\.", "", tk))
    if (any(abs(round(abs(v), d) - abs(as.numeric(gsub(",", "", tk)))) < 1e-12)) bad <- c(bad, paste("a literal equals a result:", tk))
  }
  miss <- t[!paste(t$line, t$token) %in% paste(l$line, l$token), ]
  if (nrow(miss)) bad <- c(bad, paste0("typed number, line ", miss$line, ": ", miss$token))
  bad
}
banned_hits <- function(lines, f) unlist(lapply(BANNED, function(w) {
  i <- grep(paste0("\\b", w, "\\b"), lines, ignore.case = TRUE)
  if (length(i)) sprintf("%s: '%s' on line %d", f, w, i)
}))

render_study <- function(check = FALSE, posted = NULL) {
  res <- gather(); problems <- hits <- character()
  put <- function(lines, f) {
    path <- file.path(DIR, f)
    if (!check) return(write_lines_atomic(lines, path))
    if (!file.exists(path) || !identical(lines, readLines(path, warn = FALSE, encoding = "UTF-8"))) problems <<- c(problems, paste(f, "differs from a fresh render"))
  }
  put(strsplit(toJSON(res, auto_unbox = TRUE, digits = 8, na = "null", pretty = TRUE), "\n")[[1]], paste0(NAME, "_study_results.json"))
  literals <- read.csv(at("literals.csv"), colClasses = "character")
  for (f in paste0(NAME, c("_study.md", "_pr_body.md"))) {
    tmpl <- readLines(file.path(DIR, paste0(f, ".tmpl")), warn = FALSE, encoding = "UTF-8")
    bad <- check_literals(typed_numbers(tmpl), literals, res, f)
    if (length(bad)) problems <- c(problems, paste0(f, ": ", bad))
    out <- fill(tmpl, res); hits <- c(hits, banned_hits(out, f)); put(out, f)
    if (!is.null(posted) && grepl("pr_body", f) && !identical(trimws(paste(gsub("\r", "", posted), collapse = "\n")), trimws(paste(out, collapse = "\n"))))
      problems <- c(problems, "the posted PR body differs from the rendered file")
  }
  structure(problems, banned = hits)
}

if (sys.nframe() == 0L) {
  args <- commandArgs(TRUE)
  check <- "--check" %in% args; body <- setdiff(args, "--check")
  problems <- render_study(check, if (length(body)) readLines(body[1], warn = FALSE, encoding = "UTF-8"))
  if (length(attr(problems, "banned"))) message("words for the review to rule on:\n  ", paste(attr(problems, "banned"), collapse = "\n  "))
  if (length(problems)) { message("PROBLEMS:\n  ", paste(problems, collapse = "\n  ")); quit(save = "no", status = 1) }
  message(if (check) "OK: committed files match a fresh render" else "written")
}
