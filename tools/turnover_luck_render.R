# ==============================================================================
# tools/turnover_luck_render.R - fills the write-up and the pull request text of the study
# (NFL_analytics#527) from the committed results, so no figure is typed by hand.
#   Rscript tools/turnover_luck_render.R            write the files
#   Rscript tools/turnover_luck_render.R --check    exit 1 if one differs, or a template
#                                                     holds a number not in the literals list
# `{{ expr }}` is R code: r = results JSON, ru = rules JSON, n(x, d) = number to d decimals.
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R")
check <- "--check" %in% commandArgs(TRUE)
at <- function(f) file.path("docs/research", paste0("turnover_luck_", f))
r <- fromJSON(at("study_results.json")); ru <- fromJSON(at("rules.json"))
literals <- read.csv(at("literals.csv"), colClasses = "character")$text
hand <- read.csv(at("handcheck.csv"), colClasses = "character")
muffs <- read.csv(at("muffs.csv")); near <- read.csv(at("near_miss_counts.csv"))
gm <- read.csv(at("study_games.csv"), na.strings = "NA")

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
lines_of <- function(x) paste(x, collapse = "\n")
blocks_of <- function(k, name) sprintf("%s %s blocks%s", n(k), name, if (k < 30) ", optimistic" else "")
iv_of <- function(x, d = 5) sprintf("%s (%s to %s; %s)", n(x$estimate, d), n(x$lo, d), n(x$hi, d), blocks_of(x$n_blocks, block_name[[x$block]]))
one <- function(t) { stopifnot(nrow(t) == 1); t }
iv <- function(name, check = main_check, block = "home_team_season", d = 5) { t <- cmp[[name]]$intervals; iv_of(one(t[t$check == check & t$block == block, ]), d) }
verdict <- function(name) paste0(cmp[[name]]$verdict, if (cmp[[name]]$too_few_to_judge) "; too few to judge" else "")
excluding <- function(name) { t <- cmp[[name]]$intervals; sum(round(t$lo, 5) > 0 | round(t$hi, 5) < 0) }
label <- function(m) r$verdicts$label[r$verdicts$measure == m]
turnover_measures <- setdiff(r$verdicts$measure, "point_diff")

# Reliability figures: 95% range over team-seasons first, over seasons second.
at_n <- function(m, k = 8, check = "all seasons") one(r$curve[r$curve$measure == m & r$curve$check == check & r$curve$n == k, ])
half <- function(m, k = 8, check = "all seasons", d = 2) { x <- at_n(m, k, check); sprintf("%s (%s to %s; %s)", n(x$r, d), n(x$lo, d), n(x$hi, d), blocks_of(x$units, "team-season")) }
share <- function(m, seasons = "1999-2025") { x <- one(r$chance[r$chance$measure == m & r$chance$seasons == seasons, ]); sprintf("%s%% (%s%% to %s%%; %s)", n(100 * x$chance), n(100 * x$lo), n(100 * x$hi), blocks_of(x$units, "team-season")) }
row_of <- function(t, m) one(t[t$measure == m, ])
year <- function(m) { x <- row_of(r$year_to_year, m); sprintf("%s (%s to %s; %s)", n(x$r, 2), n(x$lo, 2), n(x$hi, 2), blocks_of(x$franchises, "franchise")) }
rest <- function(m) { x <- row_of(r$rest_of_season, m); sprintf("%s (%s to %s; %s)", n(x$r, 2), n(x$lo, 2), n(x$hi, 2), blocks_of(x$units, "team-season")) }
below <- function(m) { x <- r$curve[r$curve$measure == m & r$curve$check == "all seasons", ]; paste(x$n[round(x$hi, 2) < 0], collapse = " and ") }
tri <- function(x, d = 2) sprintf("%s (%s to %s)", n(x$r, d), n(x$lo, d), n(x$hi, d))
reliability_rows <- function() lines_of(vapply(r$verdicts$measure, function(m) { x <- at_n(m); sprintf("| %s | %s | %s to %s | %s | %s | %s |", label(m), tri(x),
  n(x$season_lo, 2), n(x$season_hi, 2), n(x$plain_r, 2), n(x$spearman_brown, 2), r$verdicts$verdict[r$verdicts$measure == m]) }, ""))
curve_rows <- function() lines_of(vapply(1:8, function(k) { x <- at_n("margin", k); y <- at_n("point_diff", k); sprintf("| %s | %s | %s | %s |", n(k), n(x$units), tri(x), tri(y)) }, ""))
other_rows <- function() lines_of(vapply(r$verdicts$measure, function(m) { y <- row_of(r$year_to_year, m); x <- row_of(r$rest_of_season, m); ends <- function(z) paste(n(z$season_lo, 2), "to", n(z$season_hi, 2))
  sprintf("| %s | %s | %s | %s | %s | %s |", label(m), tri(x), ends(x), tri(y), ends(y), n(y$plain_r, 2)) }, ""))
chance_rows <- function() lines_of(vapply(r$verdicts$measure, function(m) { x <- one(r$chance[r$chance$measure == m & r$chance$seasons == "1999-2025", ])
  sprintf("| %s | %s%% | %s%% to %s%% | %s%% to %s%% | %s |", label(m), n(100 * x$chance), n(100 * x$lo), n(100 * x$hi), n(100 * x$season_lo), n(100 * x$season_hi), x$word) }, ""))
check_rows <- function() lines_of(vapply(r$verdicts$measure, function(m) sprintf("| %s | %s | %s |", label(m), tri(at_n(m, 8, "without 2020")), tri(at_n(m, 8, "2002 on"))), ""))
ball_name <- c(all = "All loose balls", pass = "Lost by the offence on a pass play", run = "Lost by the offence on a run", other = "Lost by the team with the ball on kicks and other plays", defence = "Lost by the other team, returns included")
ball_rows <- function() lines_of(mapply(function(k, l, x, a, b, u) sprintf("| %s | %s | %s%% to %s%% | %s |", ball_name[[k]], pc(x, l), n(100 * a, 1), n(100 * b, 1), n(u)),
  r$recoveries$kind, r$recoveries$loose, r$recoveries$lost, r$recoveries$lo, r$recoveries$hi, r$recoveries$blocks))

version_name <- c(production = "Production", recovery = "Recoveries at the league rate", fumbles = "Offence's fumbles lost at the league rate", interceptions = "Interceptions at the league rate", turnovers = "Both at the league rate")
name_of <- function(k) { v <- names(version_name)[vapply(names(version_name), function(v) grepl(v, k), TRUE)]
  paste0(version_name[[v]], ", ", if (grepl("ratings_half", k)) "ratings half alone, Brier" else if (grepl("logloss", k)) "log loss" else "Brier", if (k == "recovery_brier") " (main forecast comparison)" else "") }
cmp_rows <- function(post) lines_of(vapply(names(cmp)[startsWith(names(cmp), "post_") == post], function(k) sprintf("| %s | %s | %s | %s | %s | %s | %s |", name_of(k),
  n(cmp[[k]]$old, 5), n(cmp[[k]]$new, 5), iv(k), iv(k, block = "season"), n(cmp[[k]]$detectable, 5), verdict(k)), ""))
version_rows <- function(g) { t <- r$levels[[g]]; lines_of(vapply(seq_len(nrow(t)), function(i) { x <- t[i, ]; sprintf("| %s | %s | %s | %s | %s | %s | %s | %s | %s |", version_name[[x$version]],
  n(x$brier, 5), n(x$logloss, 5), pc(x$correct, x$games), n(x$slope, 3), n(x$intercept, 3), n(100 * x$mean_move, 2), n(100 * x$largest_move, 1), n(x$other_side)) }, "")) }
cal_rows <- function() { a <- r$calibration$production; b <- r$calibration$recovery; lines_of(vapply(seq_len(nrow(a)), function(i) sprintf("| %d | %s%% | %s | %s%% | %s |", i,
  n(100 * a$forecast[i], 1), pc(a$home_won[i], a$games[i]), n(100 * b$forecast[i], 1), pc(b$home_won[i], b$games[i])), "")) }

now <- r$current; teams <- now$teams[order(now$teams$team), ]
sg <- function(x, d = 0) paste0(if (round(x, d) > 0) "+" else "", n(x, d))
team_rows <- function() lines_of(vapply(seq_len(nrow(teams)), function(i) { x <- teams[i, ]; sprintf("| %s | %s%s | %s | %s and %s | %s and %s | %s of %s | %s | %s | %s |", x$team, n(x$wins), if (x$ties > 0) sprintf(" (%s tie)", n(x$ties)) else "",
  sg(x$margin), n(x$int_caught), n(x$int_thrown), n(x$fumbles_taken), n(x$fumbles_lost), n(x$kept + x$won), n(x$loose_own + x$loose_opp), n(x$kept_expected + x$won_expected, 1), sg(x$recovery_wins, 1), sg(x$low_repeat_wins, 1)) }, ""))
quality_rows <- function() { q <- r$quality; lines_of(vapply(seq_len(nrow(q)), function(i) { x <- q[i, ]; sprintf("| %d | %s | %s | %s | %s | %s | %s | %s | %s | %s |", x$season, n(x$games), n(x$plays), n(x$no_flag), n(x$interceptions), n(x$fumbles), n(x$forced), n(x$lost), n(x$out_of_bounds), n(x$two_fumbles)) }, "")) }
bars <- ru$reliability$bars; first_season <- min(r$quality$season); last_season <- max(r$quality$season)
point_first <- one(r$crossing[r$crossing$measure == "point_diff" & r$crossing$bar == "early_read", ])$first_n
point_cross <- one(r$crossing[r$crossing$measure == "point_diff" & r$crossing$bar == "early_read", ])
old_muffs <- colSums(muffs[muffs$season < 2026, -1])
muff_share <- function(s) { x <- muffs[muffs$season %in% s, ]; pc(sum(x$not_called), sum(x$muffs)) }
wilson_top <- function(k, of) prop.test(k, of, correct = FALSE)$conf.int[2]
words_changed <- function() { x <- r$chance; main <- x[x$seasons == "1999-2025", ]; y <- x[x$seasons %in% c("without 2020", "2002 on"), ]; length(unique(y$measure[y$word != main$word[match(y$measure, main$measure)]])) }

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
