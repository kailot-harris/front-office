# ==============================================================================
# tools/postseason_ratings_render.R - fills the write-up of the study
# (NFL_analytics#517) from the committed results, so no figure is typed by hand.
#   Rscript tools/postseason_ratings_render.R            write the file
#   Rscript tools/postseason_ratings_render.R --check    exit 1 if it differs, or the template
#                                                       holds a number not in the literals list
# `{{ expr }}` is R code: r = results JSON, ru = rules JSON, n(x, d) = number to d decimals.
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R")
check <- "--check" %in% commandArgs(TRUE)
at <- function(f) file.path("docs/research", paste0("postseason_ratings_", f))
r <- fromJSON(at("study_results.json")); ru <- fromJSON(at("rules.json"))
literals <- read.csv(at("literals.csv"), colClasses = "character")$text

n <- function(x, d = 0) {
  if (length(x) != 1 || is.na(x)) stop("expected one number")
  s <- formatC(round(x, d), format = "f", digits = d, big.mark = ",")
  if (grepl("^-0\\.?0*$", s)) s <- sub("^-", "", s)
  sub("^-", "\u2212", s)
}
pc <- function(k, of) sprintf("%s of %s (%s%%)", n(k), n(of), n(100 * k / of, 1))
# Worked out here, after the run, from the per-game file: playoff forecasts with the backup shift taken
# out, because the rules had said no playoff game gets one.
gm <- read.csv(at("study_games.csv"), na.strings = "NA")
config <- new.env(); sys.source("config.R", config)
po <- gm[gm$game_type != "REG" & !is.na(gm$y), ]
no_shift <- function(v) (pnorm((po[[paste0("margin_forecast_", v)]] - po$qb_shift) / config$NFL_MARGIN_SIGMA) - po$y)^2
as_run <- function(v) (po[[paste0("p_", v)]] - po$y)^2
shifted <- list(games = sum(po$qb_shift != 0), wild_card = sum(po$qb_shift != 0 & po$game_type == "WC"),
                from = mean(no_shift("A")), postseason = mean(no_shift("B") - no_shift("A")),
                all = r$comparisons$all_brier$estimate + sum(no_shift("B") - no_shift("A") - as_run("B") + as_run("A")) / r$comparisons$all_brier$n_games)
stopifnot(shifted$games == r$audit$qb$playoff_games_adjusted, abs(mean(as_run("B") - as_run("A")) - r$comparisons$postseason_brier$estimate) < 1e-6)
ends <- function(cmp) { t <- r$comparisons[[cmp]]$intervals; c(min(t$lo), max(t$hi)) }
est_range <- function(cmp) { t <- r$comparisons[[cmp]]$intervals; list(lo = min(t$estimate), lo_at = t$check[which.min(t$estimate)], hi = max(t$estimate), hi_at = t$check[which.max(t$estimate)]) }
turns_positive <- function(cmp) { t <- r$comparisons[[cmp]]$intervals; unique(sub("without season ", "", t$check[t$estimate > 0 & grepl("without season", t$check)])) }
big <- gm[which.max(abs(gm$p_B - gm$p_A)), ]
main_check <- "all games in the set"
row_of <- function(cmp, check = main_check, block = "home_team_season") {
  t <- r$comparisons[[cmp]]$intervals; t[t$check == check & t$block == block, ] }
block_name <- c(home_team_season = "home-club season", season = "season", carry_year = "carry-over year")
# "estimate (low to high; k blocks)"
iv_of <- function(x, d = 5) sprintf("%s (%s to %s; %s %s blocks%s)", n(x$estimate, d), n(x$lo, d), n(x$hi, d), n(x$n_blocks),
                                    block_name[[x$block]], if (x$n_blocks < 30) ", optimistic" else "")
iv <- function(cmp, check = main_check, block = "home_team_season", d = 5) {
  x <- row_of(cmp, check, block); stopifnot(nrow(x) == 1); iv_of(x, d) }
lines_of <- function(x) paste(x, collapse = "\n")

banned <- "\\b(caus\\w+|because|best|edge|value|spread|line|odds|bet\\w*|wager\\w*|slightly|shrunk|leans)\\b"
bad <- FALSE
for (f in "study.md") {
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
