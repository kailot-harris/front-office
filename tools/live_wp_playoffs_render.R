# ==============================================================================
# tools/live_wp_playoffs_render.R - fills the write-up and the pull request text of the study
# (NFL_analytics#516) from the committed results, so no figure is typed by hand.
#   Rscript tools/live_wp_playoffs_render.R                  write both files
#   Rscript tools/live_wp_playoffs_render.R --check          exit 1 if either differs, or a template
#                                                            holds a number not in the literals list
#   Rscript tools/live_wp_playoffs_render.R --check --posted=<file>   also compare the posted pull
#                          request text (gh pr view <pr> --json body -q .body > <file>)
# `{{ expr }}` is R code: r = results JSON, ru = rules JSON, n(x, d) = number to d decimals.
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R")
check <- "--check" %in% commandArgs(TRUE)
at <- function(f) file.path("docs/research", paste0("live_wp_playoffs_", f))
r <- fromJSON(at("study_results.json")); ru <- fromJSON(at("rules.json"))
literals <- read.csv(at("literals.csv"), colClasses = "character")$text
hand <- read.csv(at("handcheck.csv"), colClasses = "character")

n <- function(x, d = 0) {
  if (length(x) != 1 || is.na(x)) stop("expected one number")
  s <- formatC(round(x, d), format = "f", digits = d, big.mark = ",")
  if (grepl("^-0\\.?0*$", s)) s <- sub("^-", "", s)
  sub("^-", "\u2212", s)
}
n1 <- function(x, d = 0) vapply(x, n, "", d = d)
lines_of <- function(x) paste(x, collapse = "\n")
block_name <- c(home_team_season = "home-club season", season = "season", game = "single-game")
cmp <- r$comparisons; cn <- r$audit$counts; lv <- r$descriptive$levels; an <- r$answer
pick <- function(name, check = "all games", block = "home_team_season") {
  t <- cmp[[name]]$intervals; x <- t[t$check == check & t$block == block, ]; stopifnot(nrow(x) == 1); x }
range_of <- function(x, d) sprintf("%s to %s; %s %s blocks%s", n(x$lo, d), n(x$hi, d), n(x$n_blocks), block_name[[x$block]], if (x$n_blocks < 30) ", optimistic" else "")
iv <- function(name, check = "all games", block = "home_team_season", d = 4) { x <- pick(name, check, block); sprintf("%s (%s)", n(x$estimate, d), range_of(x, d)) }
verdict <- function(name) paste0(cmp[[name]]$verdict, if (cmp[[name]]$too_few_to_judge) "; too few to judge" else "")
labels <- c(playoff_advantage = "Live model minus baseline on playoff plays, log loss (primary)",
            advantage_change = "The same difference, playoffs minus regular season",
            own_gap = "Brier beyond the model's own expectation, playoffs minus regular season",
            playoff_advantage_brier = "Live model minus baseline on playoff plays, Brier")
cmp_rows <- function() lines_of(vapply(names(cmp), function(k) sprintf("| %s | %s | %s | %s | %s | %s |", labels[[k]], iv(k), iv(k, block = "season"), iv(k, block = "game"), n(cmp[[k]]$detectable, 4), verdict(k)), ""))
touching <- function(name) { t <- cmp[[name]]$intervals; k <- round(t$lo, 5) <= 0 & round(t$hi, 5) >= 0; c(sum(k), nrow(t)) }
touch_rows <- function() lines_of(vapply(names(cmp), function(k) { t <- cmp[[k]]$intervals; sprintf("| %s | %s | %s | %s of %s |", labels[[k]], n(min(t$lo), 4), n(max(t$hi), 4), n(touching(k)[1]), n(touching(k)[2])) }, ""))
level_rows <- function(t, name) lines_of(sprintf("| %s | %s | %s | %s | %s | %s | %s |", name, n1(t$games), n1(t$plays), n1(t$logloss_model, 4), n1(t$logloss_baseline, 4), n1(t$logloss_model - t$logloss_baseline, 4),
  paste(n1(t$calibration_error_model, 3), n1(t$calibration_error_baseline, 3), sep = " / ")))
bin_rows <- function() { t <- r$descriptive$calibration$model; lines_of(sprintf("| %d | %s | %s | %s%% | %s%% |", t$group, n1(t$plays), n1(t$games), n1(100 * t$chance, 1), n1(100 * t$home_won, 1))) }
kept_limit <- as.numeric(sub("why_", "", grep("^why_", names(ru$pass_mark), value = TRUE)))   # the rules JSON names the limit in this key
met <- function(x) if (isTRUE(x)) "yes" else "**no**"
first_rows <- function() lines_of(vapply(names(cmp), function(k) sprintf("| %s | %s | %s | %s |", labels[[k]], iv(k), n(cmp[[k]]$detectable, 4), verdict(k)), ""))
round_name <- c(WC = "Wild card", DIV = "Divisional", CON = "Conference championship", SB = "Super Bowl")
round_n <- function(k) n(cn$postseason_by_round[[k]])
over_text <- function() {   # leave-out checks whose range of the change passes the kept-half limit
  t <- cmp$advantage_change$intervals; o <- t[t$hi >= kept_limit, ]
  if (!nrow(o)) return("No leave-out check goes past that limit either.")
  paste0("In ", n(nrow(o)), " of the ", n(sum(t$check != "all games")), " leave-out ranges the end is past ", n(kept_limit, 3), ": ",
         paste(sprintf("%s (%s blocks, %s to %s)", o$check, block_name[o$block], n1(o$lo, 4), n1(o$hi, 4)), collapse = "; "), ".")
}
ot_part <- with(r$descriptive$overtime$reached, (logloss_model - logloss_baseline) * plays) / cn$plays_postseason   # share of the primary from games that reached overtime
sb_all <- r$descriptive$by_round; sb <- sb_all[sb_all$game_type == "SB", ]
games <- read.csv(at("study_games.csv")); neutral_sb <- sum(games$neutral & games$game_type == "SB")
match_rows <- function() { t <- r$audit$bakeoff_match; lines_of(sprintf("| %d | %s | %s | %s |", t$season, n1(t$here, 4), n1(t$published, 4), n1(t$gap, 4))) }

banned <- "\\b(caus\\w+|because|best|edge|value|spread|line|odds|bet\\w*|wager\\w*|slightly|shrunk|leans)\\b"
bad <- FALSE
fail <- function(...) { bad <<- TRUE; message(...) }
read_text <- function(path) readLines(path, encoding = "UTF-8", warn = FALSE)
render_one <- function(f) {
  tmpl <- paste(read_text(at(paste0(f, ".tmpl"))), collapse = "\n")
  bare <- gsub("\\{\\{.*?\\}\\}", " ", tmpl, perl = TRUE)
  for (l in literals[order(-nchar(literals))]) bare <- gsub(l, " ", bare, fixed = TRUE)
  typed <- regmatches(bare, gregexpr("[^\\s]*[0-9][^\\s]*", bare, perl = TRUE))[[1]]
  if (length(typed)) fail(f, ": typed numbers not in the literals list: ", paste(unique(typed), collapse = " | "))
  repeat {
    m <- regexpr("\\{\\{.*?\\}\\}", tmpl, perl = TRUE)
    if (m < 0) break
    e <- substr(tmpl, m + 2, m + attr(m, "match.length") - 3)
    v <- as.character(eval(parse(text = e), envir = globalenv()))
    if (length(v) != 1 || is.na(v)) stop(f, ": {{", e, "}} did not give one value")
    tmpl <- paste0(substr(tmpl, 1, m - 1), v, substr(tmpl, m + attr(m, "match.length"), nchar(tmpl)))
  }
  words <- unique(tolower(regmatches(tmpl, gregexpr(banned, tmpl, ignore.case = TRUE, perl = TRUE))[[1]]))
  cat(f, "- words for the review to rule on:", if (length(words)) paste(words, collapse = ", ") else "none", "\n")
  out <- strsplit(enc2utf8(tmpl), "\n", fixed = TRUE)[[1]]
  if (!check) write_lines_atomic(out, at(f)) else if (!file.exists(at(f)) || !identical(read_text(at(f)), out)) fail(f, " differs from the results")
  out
}
rendered <- lapply(c(study = "study.md", body = "pr_body.md"), render_one)
posted <- sub("^--posted=", "", grep("^--posted=", commandArgs(TRUE), value = TRUE))
if (length(posted) == 1) {
  tidy <- function(x) trimws(paste(sub("\r$", "", x), collapse = "\n"))
  if (!identical(tidy(read_text(posted)), tidy(rendered$body))) fail("the posted pull request text differs from pr_body.md")
}
if (bad) quit(status = 1)
cat(if (check) "render check passed\n" else "written\n")
