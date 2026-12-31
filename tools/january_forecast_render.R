# ==============================================================================
# tools/january_forecast_render.R - fills the write-up and the pull request text of the study
# (NFL_analytics#535) from the committed results, so no figure is typed by hand.
#   Rscript tools/january_forecast_render.R            write the files
#   Rscript tools/january_forecast_render.R --check    exit 1 if one differs, or a template
#                                                     holds a number not in the literals list
# `{{ expr }}` is R code: r = results JSON, ru = rules JSON, n(x, d) = number to d decimals.
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R")
check <- "--check" %in% commandArgs(TRUE)
at <- function(f) file.path("docs/research", paste0("january_forecast_", f))
r <- fromJSON(at("study_results.json")); ru <- fromJSON(at("rules.json"))
literals <- read.csv(at("literals.csv"), colClasses = "character")$text
hand <- read.csv(at("handcheck.csv"), colClasses = "character")
gm <- read.csv(at("study_games.csv"), na.strings = "NA")
gm <- gm[gm$home_score != gm$away_score, ]
po <- gm[gm$game_type != "REG", ]
hosted <- po[po$game_type != "SB", ]

n <- function(x, d = 0) {
  if (length(x) != 1 || is.na(x)) stop("expected one number")
  s <- formatC(round(x, d), format = "f", digits = d, big.mark = ",")
  if (grepl("^-0\\.?0*$", s)) s <- sub("^-", "", s)
  sub("^-", "\u2212", s)
}
pc <- function(k, of) sprintf("%s of %s (%s%%)", n(k), n(of), n(100 * k / of, 1))
block_name <- c(home_team_season = "home-club season", season = "season", game = "single-game")
main_check <- "all games in the set"
cmp <- r$comparisons
iv_of <- function(x, d = 4) sprintf("%s (%s to %s; %s %s blocks%s)", n(x$estimate, d), n(x$lo, d), n(x$hi, d), n(x$n_blocks),
                                    block_name[[x$block]], if (x$n_blocks < 30) ", optimistic" else "")
pick <- function(t, check, block) { x <- t[t$check == check & t$block == block, ]; stopifnot(nrow(x) == 1); x }
iv <- function(name, check = main_check, block = "home_team_season", d = 4) iv_of(pick(cmp[[name]]$intervals, check, block), d)
level <- function(group, figure, d = 4, k = 1) {
  t <- r$levels[[group]]$intervals; x <- t[t$figure == figure & t$block == "home_team_season", ]; stopifnot(nrow(x) == 1)
  x[c("estimate", "lo", "hi")] <- x[c("estimate", "lo", "hi")] * k
  sprintf("%s (%s to %s)", n(x$estimate, d), n(x$lo, d), n(x$hi, d)) }
cal <- function(group, figure, d = 2, k = 1) {
  t <- r$calibration$lines; x <- t[t$group == group & t$figure == figure, ]; stopifnot(nrow(x) == 1)
  sprintf("%s (%s to %s)", n(k * x$estimate, d), n(k * x$lo, d), n(k * x$hi, d)) }
verdict <- function(name) paste0(cmp[[name]]$verdict, if (cmp[[name]]$too_few_to_judge) "; too few to judge" else "")
touching <- function(name) { t <- cmp[[name]]$intervals; round(t$lo, 5) <= 0 & round(t$hi, 5) >= 0 }
touching_checks <- function(name) paste(unique(cmp[[name]]$intervals$check[touching(name)]), collapse = ", ")
est_range <- function(name) { t <- cmp[[name]]$intervals; list(lo = min(t$estimate), lo_at = t$check[which.min(t$estimate)], hi = max(t$estimate), hi_at = t$check[which.max(t$estimate)]) }
lines_of <- function(x) paste(x, collapse = "\n")
labels <- c(gap_brier = "Brier, playoff minus regular (primary)", gap_logloss = "Log loss, playoff minus regular",
            gap_own = "Brier beyond the forecasts' own expectation, playoff minus regular",
            coin_brier = "Brier, forecast minus coin flip", home_brier = "Brier, forecast minus home record", seed_brier = "Brier, forecast minus better seed",
            coin_logloss = "Log loss, forecast minus coin flip", home_logloss = "Log loss, forecast minus home record", seed_logloss = "Log loss, forecast minus better seed")
gap_rows <- function() lines_of(vapply(grep("^gap", names(cmp), value = TRUE), function(k) sprintf("| %s | %s | %s | %s | %s | %s | %s | %s |",
  labels[[k]], n(cmp[[k]]$postseason, 4), n(cmp[[k]]$regular, 4), iv(k), iv(k, block = "season"), iv(k, block = "game"), n(cmp[[k]]$detectable, 4), verdict(k)), ""))
base_rows <- function() lines_of(vapply(grep("^gap", names(cmp), value = TRUE, invert = TRUE), function(k) sprintf("| %s | %s | %s | %s | %s | %s | %s | %s |",
  labels[[k]], n(cmp[[k]]$forecast, 4), n(cmp[[k]]$baseline, 4), iv(k), iv(k, block = "season"), iv(k, block = "game"), n(cmp[[k]]$detectable, 4), verdict(k)), ""))
group_rows <- function(g) { t <- r$calibration[[g]]; lines_of(sprintf("| %d | %s | %s%% | %s |", t$group, n1(t$games), n1(100 * t$forecast, 1), mapply(pc, t$home_won, t$games))) }
n1 <- function(x, d = 0) vapply(x, n, "", d = d)
season_rows <- function() { t <- r$by_season; lines_of(sprintf("| %d | %s | %s | %s | %s |", t$season, n1(t$games), n1(t$brier, 3), n1(t$expected_brier, 3), mapply(pc, t$correct, t$games))) }
seed_off <- r$audit$seed_check$differs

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
