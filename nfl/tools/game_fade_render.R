# ==============================================================================
# tools/game_fade_render.R - fills the write-up and the pull request text of the study
# (NFL_analytics#536) from the committed results, so no figure is typed by hand.
#   Rscript tools/game_fade_render.R            write the files
#   Rscript tools/game_fade_render.R --check    exit 1 if one differs, or a template
#                                                     holds a number not in the literals list
# `{{ expr }}` is R code: r = results JSON, ru = rules JSON, n(x, d) = number to d decimals.
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R")
check <- "--check" %in% commandArgs(TRUE)
at <- function(f) file.path("docs/research", paste0("game_fade_", f))
r <- fromJSON(at("study_results.json")); ru <- fromJSON(at("rules.json"))
literals <- read.csv(at("literals.csv"), colClasses = "character")$text
hand <- read.csv(at("handcheck.csv"), colClasses = "character")
gm <- read.csv(at("study_games.csv"), na.strings = "NA")
sd <- fromJSON(at("seeds.json"))
window <- (function() { e <- new.env(); sys.source("config.R", envir = e); e$ROLLING_WINDOW_SIZE })()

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
lines_of <- function(x) paste(x, collapse = "\n")
version_name <- c(picked = "Picked each season", production = "Last four games (today)", half_1 = "Half-life 1", half_2 = "Half-life 2", half_4 = "Half-life 4",
                  half_8 = "Half-life 8", half_16 = "Half-life 16", no_fade = "No fade, this season only")
label <- function(k) {
  s <- if (grepl("logloss", k)) "log loss" else "Brier"
  if (k == "picked_ratings_half_brier") return("Picked fade, ratings half alone, Brier")
  part <- regmatches(k, regexpr("early|middle|late|postseason", k))
  v <- sub("_(early|middle|late|postseason)?_?(brier|logloss)$", "", k)
  paste0(if (v == "picked") "Picked fade" else version_name[[v]], if (length(part)) paste0(", ", part, if (part != "postseason") " season"), ", ", s, if (k == ru$primary$name) " (primary)")
}
stopifnot(setequal(names(cmp), c(ru$primary$name, names(ru$secondary))))
cmp_rows <- function(keys) lines_of(vapply(keys, function(k) sprintf("| %s | %s | %s | %s | %s | %s | %s | %s |", label(k), n(cmp[[k]]$old, 5), n(cmp[[k]]$new, 5),
  iv(k, d = 5), iv(k, block = "season", d = 5), n(cmp[[k]]$detectable, 5), verdict(k), paste(n(sd[[k]]$same), "of", n(sd[[k]]$seeds))), ""))
playoff_keys <- grep("postseason", names(cmp), value = TRUE)
part_keys <- grep("early|middle|late", names(cmp), value = TRUE)
regular_keys <- setdiff(names(cmp), c(playoff_keys, part_keys))
picks <- r$stability$picks
picked_in <- function(v) { s <- picks$season[picks$pick == v]; stopifnot(length(s) == max(s) - min(s) + 1); sprintf("%d to %d", min(s), max(s)) }
share <- function(v, block, through = max(r$stability$shares$through)) { x <- r$stability$shares; x <- x[x$through == through & x$block == block, ]; stopifnot(nrow(x) == 1); paste0(n(100 * x[[v]], 1), "%") }
versions <- names(ru$versions)
share_rows <- function() { x <- r$stability$shares; x <- x[x$block == "home_team_season", ]
  lines_of(sprintf("| %d | %s | %s |", x$through + 1L, version_name[picks$pick[match(x$through + 1L, picks$season)]], apply(x[versions], 1, function(z) paste(n1(100 * z, 1), collapse = " | ")))[x$through < max(x$through)]) }
season_rows <- function() { x <- r$stability$by_season; pk <- ifelse(is.na(x$pick), "none, fitting only", version_name[x$pick])
  d <- vapply(seq_len(nrow(x)), function(i) if (is.na(x$pick[i])) "" else n(x[[x$pick[i]]][i] - x$production[i], 5), "")
  lines_of(sprintf("| %d | %s | %s | %s | %s | %s |", x$season, n1(x$games), apply(x[versions], 1, function(z) paste(n1(z, 4), collapse = " | ")), version_name[x$lowest], pk, d)) }
seasons_ahead <- function(v) { x <- r$stability$by_season; x <- x[x$season >= ru$score_seasons[1], ]; pcless(sum(x[[v]] < x$production), nrow(x)) }
pcless <- function(k, of) paste(n(k), "of", n(of))
n1 <- function(x, d = 0) vapply(x, n, "", d = d)
level_rows <- function(g) { t <- r$levels[[g]]; lines_of(sprintf("| %s | %s | %s | %s | %s | %s | %s | %s | %s |", version_name[t$version], n1(t$brier, 5), n1(t$logloss, 5), mapply(pc, t$correct, t$games),
  n1(t$slope, 3), n1(t$intercept, 3), n1(100 * t$mean_move, 2), n1(100 * t$largest_move, 1), n1(t$other_side))) }
cal_rows <- function() { a <- r$calibration$production; b <- r$calibration$picked; lines_of(sprintf("| %d | %s | %s%% | %s | %s | %s%% | %s |", a$group, n1(a$games), n1(100 * a$forecast, 1), mapply(pc, a$home_won, a$games), n1(b$games), n1(100 * b$forecast, 1), mapply(pc, b$home_won, b$games))) }

if (any(grepl("PLACEHOLDER", c(readLines(at("study.md.tmpl"), warn = FALSE), readLines(at("pr_body.md.tmpl"), warn = FALSE))))) stop("unfinished text in a template")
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
