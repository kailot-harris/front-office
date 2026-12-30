# ==============================================================================
# tools/garbage_time_render.R - fills the write-up and the pull request text of the study
# (NFL_analytics#528) from the committed results, so no figure is typed by hand.
#   Rscript tools/garbage_time_render.R            write the files
#   Rscript tools/garbage_time_render.R --check    exit 1 if one differs, or a template
#                                                     holds a number not in the literals list
# `{{ expr }}` is R code: r = results JSON, ru = rules JSON, n(x, d) = number to d decimals.
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R")
check <- "--check" %in% commandArgs(TRUE)
at <- function(f) file.path("docs/research", paste0("garbage_time_", f))
r <- fromJSON(at("study_results.json")); ru <- fromJSON(at("rules.json"))
literals <- read.csv(at("literals.csv"), colClasses = "character")$text
hand <- read.csv(at("handcheck.csv"), colClasses = "character")
gm <- read.csv(at("study_games.csv"), na.strings = "NA")
gm <- gm[gm$home_score != gm$away_score, ]
ts <- read.csv(at("study_team_seasons.csv"))

n <- function(x, d = 0) {
  if (length(x) != 1 || is.na(x)) stop("expected one number")
  s <- formatC(round(x, d), format = "f", digits = d, big.mark = ",")
  if (grepl("^-0\\.?0*$", s)) s <- sub("^-", "", s)
  sub("^-", "\u2212", s)
}
pc <- function(k, of) sprintf("%s of %s (%s%%)", n(k), n(of), n(100 * k / of, 1))
block_name <- c(home_team_season = "home-club season", season = "season")
main_check <- "all games in the set"
cmp <- r$comparisons
iv_of <- function(x, d = 4) sprintf("%s (%s to %s; %s %s blocks%s)", n(x$estimate, d), n(x$lo, d), n(x$hi, d), n(x$n_blocks),
                                    block_name[[x$block]], if (x$n_blocks < 30) ", optimistic" else "")
pick <- function(t, check, block) { x <- t[t$check == check & t$block == block, ]; stopifnot(nrow(x) == 1); x }
iv <- function(name, check = main_check, block = "home_team_season", d = 4) iv_of(pick(cmp[[name]]$intervals, check, block), d)
verdict <- function(name) paste0(cmp[[name]]$verdict, if (cmp[[name]]$too_few_to_judge) "; too few to judge" else "")
touching <- function(name) { t <- cmp[[name]]$intervals; round(t$lo, 5) <= 0 & round(t$hi, 5) >= 0 }
touching_checks <- function(name) paste(unique(cmp[[name]]$intervals$check[touching(name)]), collapse = ", ")
est_range <- function(name) { t <- cmp[[name]]$intervals; list(lo = min(t$estimate), lo_at = t$check[which.min(t$estimate)], hi = max(t$estimate), hi_at = t$check[which.max(t$estimate)]) }
lines_of <- function(x) paste(x, collapse = "\n")
late_limit <- function(d) ru$definitions[[d]]$margin_over
labels <- c(drop_A_brier = "A left out, Brier (primary)", drop_A_logloss = "A left out, log loss", drop_A_ratings_half_brier = "A left out, ratings half alone, Brier",
            drop_B_brier = "B left out, Brier", drop_B_logloss = "B left out, log loss", drop_C_brier = "C left out, Brier", drop_C_logloss = "C left out, log loss",
            drop_D_brier = "D left out, Brier", drop_D_logloss = "D left out, log loss", halfweight_A_brier = "A at half weight, Brier", halfweight_A_logloss = "A at half weight, log loss",
            off_A_brier = "A left out, offence only, Brier", off_A_logloss = "A left out, offence only, log loss", def_A_brier = "A left out, defence only, Brier", def_A_logloss = "A left out, defence only, log loss",
            off_against_def_brier = "Offence only against defence only, Brier", drop_A_postseason_brier = "Playoff games: A left out, Brier", drop_A_postseason_logloss = "Playoff games: A left out, log loss")
stopifnot(setequal(names(labels), names(cmp)))
cmp_rows <- function(keys) lines_of(vapply(keys, function(k) sprintf("| %s | %s | %s | %s | %s | %s | %s |", labels[[k]], n(cmp[[k]]$old, 5), n(cmp[[k]]$new, 5),
  iv(k, d = 5), iv(k, block = "season", d = 5), n(cmp[[k]]$detectable, 5), verdict(k)), ""))
regular_keys <- grep("postseason", names(cmp), value = TRUE, invert = TRUE)
playoff_keys <- grep("postseason", names(cmp), value = TRUE)
version_name <- c(production = "Production", drop_A = "A left out", drop_B = "B left out", drop_C = "C left out", drop_D = "D left out", halfweight_A = "A at half weight", off_A = "A left out, offence only", def_A = "A left out, defence only")
n1 <- function(x, d = 0) vapply(x, n, "", d = d)
level_rows <- function(g) { t <- r$levels[[g]]; lines_of(sprintf("| %s | %s | %s | %s | %s | %s | %s | %s | %s |", version_name[t$version], n1(t$brier, 5), n1(t$logloss, 5), mapply(pc, t$correct, t$games),
  n1(t$slope, 3), n1(t$intercept, 3), n1(100 * t$mean_move, 2), n1(100 * t$largest_move, 1), n1(t$other_side))) }
removed_rows <- function() { t <- r$removed; lines_of(sprintf("| %s | %s | %s | %s%% (%s%% to %s%%) | %s%% (%s%% to %s%%) |", t$definition, mapply(pc, t$late, t$plays), mapply(pc, t$games_with_late, t$games),
  n1(t$off_median, 1), n1(t$off_min, 1), n1(t$off_max, 1), n1(t$def_median, 1), n1(t$def_min, 1), n1(t$def_max, 1))) }
team_rows <- function() { t <- r$by_team[order(r$by_team$team), ]; lines_of(sprintf("| %s | %s | %s |", t$team, mapply(pc, t$off_late_A, t$off_plays), mapply(pc, t$def_late_A, t$def_plays))) }
season_rows <- function() { t <- r$by_season; lines_of(sprintf("| %d | %s | %s | %s | %s |", t$season, n1(t$games), n1(t$production, 4), n1(t$drop_A, 4), n1(t$difference, 5))) }
cal_rows <- function() { a <- r$calibration$production; b <- r$calibration$drop_A; lines_of(sprintf("| %d | %s | %s%% | %s | %s | %s%% | %s |", a$group, n1(a$games), n1(100 * a$forecast, 1), mapply(pc, a$home_won, a$games), n1(b$games), n1(100 * b$forecast, 1), mapply(pc, b$home_won, b$games))) }

banned <- "\\b(caus\\w+|because|best|edge|value|spread|line|odds|bet\\w*|wager\\w*|slightly|shrunk|leans)\\b"
bad <- FALSE
for (f in c("study.md", "pr_body.md")) {
  tmpl <- paste(readLines(at(paste0(f, ".tmpl")), encoding = "UTF-8", warn = FALSE), collapse = "\n")
  bare <- gsub("\\{\\{.*?\\}\\}", " ", tmpl, perl = TRUE)
  for (l in literals[order(-nchar(literals))]) bare <- gsub(l, " ", bare, fixed = TRUE)
  typed <- regmatches(bare, gregexpr("[^\\s]*[0-9][^\\s]*", bare, perl = TRUE))[[1]]
  if (length(typed)) { bad <- TRUE; message(f, ": typed numbers not in the literals list: ", paste(unique(typed), collapse = " | ")) }
  repeat {
    m <- regexpr("\\{\\{.*?\\}\\}", tmpl, perl = TRUE)
    if (m < 0) break
    e <- substr(tmpl, m + 2, m + attr(m, "match.length") - 3)
    v <- as.character(eval(parse(text = e)))
    if (length(v) != 1 || is.na(v)) stop("{{", e, "}} did not give one value")
    tmpl <- paste0(substr(tmpl, 1, m - 1), v, substr(tmpl, m + attr(m, "match.length"), nchar(tmpl)))
  }
  words <- unique(tolower(regmatches(tmpl, gregexpr(banned, tmpl, ignore.case = TRUE, perl = TRUE))[[1]]))
  cat(f, "- words for the review to rule on:", if (length(words)) paste(words, collapse = ", ") else "none", "\n")
  out <- strsplit(enc2utf8(tmpl), "\n", fixed = TRUE)[[1]]
  if (!check) write_lines_atomic(out, at(f))
  else if (!identical(readLines(at(f), encoding = "UTF-8", warn = FALSE), out)) { bad <- TRUE; message(f, ": differs from the results") }
}
if (bad) quit(status = 1)
cat(if (check) "render check passed\n" else "written\n")
