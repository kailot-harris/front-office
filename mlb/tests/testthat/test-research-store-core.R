# tests/testthat/test-research-store-core.R -- kailot-harris/MLB-Analytics#312
# The research store's core (tools/research_store/core.R) must stay
# sport-neutral, so it can be shared word for word with the other sports'
# stores; and the sport file must provide the core's interface.

library(testthat)
rs_dir <- file.path(Sys.getenv("MLB_PROJECT_DIR", "."), "tools", "research_store")

# Words that belong to MLB's sources, hosts, endpoints, columns or seasons.
RS_MLB_ONLY <- c("mlb", "retrosheet", "chadwick", "statsapi", "stats api", "mlbam", "gamepk", "game_pk",
                 "pitching", "pitcher", "batting", "batter", "schedule", "boxscore", "people", "register",
                 "biodata", "csvs\\.zip", "githubusercontent", "retro", "baseball", "inning", "\\b(19|20)[0-9]{2}\\b",
                 "mlbstatic", "gdx\\.", "sportid", "gametype", "\\bgid\\b", "hruns", "vruns", "p_ipouts", "b_pa\\b",
                 "key_person", "key_uuid", "\\bkey_", "copyright\\.txt", "advanced media")

# Lines of a file that mention any of `words` (case-insensitive), as "line: text".
mlb_mentions <- function(path, words = RS_MLB_ONLY) {
  x <- readLines(path, warn = FALSE)
  hit <- grepl(paste(words, collapse = "|"), x, ignore.case = TRUE, perl = TRUE)
  sprintf("%d: %s", which(hit), x[hit])
}

test_that("the core names no MLB source, host, endpoint, column or season", {
  expect_equal(mlb_mentions(file.path(rs_dir, "core.R")), character(0))
})

test_that("the check can fail: it finds the MLB words in the sport file and in a planted line", {
  expect_gt(length(mlb_mentions(file.path(rs_dir, "store.R"))), 50L)
  f <- tempfile(fileext = ".R")
  writeLines(c(readLines(file.path(rs_dir, "core.R"), warn = FALSE), 'x <- "www.retrosheet.org"'), f)
  expect_equal(length(mlb_mentions(f)), 1L)
})

test_that("a sport file missing part of the interface, or with a wrong kind, is refused by name", {
  e <- new.env()
  sys.source(file.path(rs_dir, "core.R"), envir = e)
  expect_error(e$rs_check_sport_interface(e), "lacks: RS_SPORT, RS_SCRIPT_VERSION")
  good <- list(RS_SPORT = "x", RS_SCRIPT_VERSION = "v", RS_USER_AGENT = "ua", RS_ALLOWED_HOSTS = c("a.example", "b.example"),
               RS_ATTRIBUTION = list(src = "credit"), validate_body = function(source, body, rel_path) NULL,
               rs_attribution = function(source, body) "credit", rs_not_yet = function(p, status, this_year) FALSE)
  for (n in names(good)) assign(n, good[[n]], envir = e)
  expect_error(e$rs_check_sport_interface(e), "lacks: rs_seed_source_path$")
  assign("rs_seed_source_path", function(src, p) src, envir = e)
  expect_true(e$rs_check_sport_interface(e))
  bad <- list(RS_SPORT = "", RS_SCRIPT_VERSION = 1, RS_USER_AGENT = c("a", "b"), RS_ALLOWED_HOSTS = character(0),
              RS_ATTRIBUTION = list("no name"), validate_body = 1, rs_attribution = "f", rs_not_yet = NULL,
              rs_seed_source_path = list())
  for (n in names(bad)) {
    assign(n, bad[[n]], envir = e)
    expect_error(e$rs_check_sport_interface(e), paste0("wrong kind of: ", n, " \\("))
    assign(n, if (n == "rs_seed_source_path") function(src, p) src else good[[n]], envir = e)
  }
  expect_true(e$rs_check_sport_interface(e))
})

# Names assigned at the top level of an R file.
top_names <- function(path) {
  ex <- parse(path, keep.source = FALSE)
  unlist(lapply(ex, function(x) if (is.call(x) && as.character(x[[1]]) %in% c("<-", "=") && is.name(x[[2]]))
    as.character(x[[2]]) else NULL))
}

test_that("the sport file redefines no name the core defines", {
  core <- top_names(file.path(rs_dir, "core.R"))
  expect_gt(length(core), 50L)
  expect_equal(intersect(top_names(file.path(rs_dir, "store.R")), core), character(0))
  f <- tempfile(fileext = ".R")                         # the check can fail
  writeLines(c(readLines(file.path(rs_dir, "store.R"), warn = FALSE), "RS_MAX_CAP <- 500L"), f)
  expect_equal(intersect(top_names(f), core), "RS_MAX_CAP")
})

test_that("store.R loads the core beside it from any working directory, and refuses any other way", {
  rd <- normalizePath(rs_dir, winslash = "/")
  e <- new.env(); old <- setwd(tempdir()); on.exit(setwd(old), add = TRUE)
  source(file.path(rd, "store.R"), local = e)
  expect_true(is.function(e$run_fetch)); expect_equal(e$RS_SPORT, "mlb")
  expect_error(sys.source(file.path(rd, "store.R"), envir = new.env()),
               "must be loaded with source")
  d <- tempfile(); dir.create(d); file.copy(file.path(rd, "store.R"), d)   # no core.R beside it
  expect_error(source(file.path(d, "store.R"), local = new.env()), "core not found beside store.R")
  f <- tempfile(fileext = ".R"); writeLines(sprintf('source("%s", local = new.env())',
                                                    file.path(rd, "store.R")), f)
  expect_silent(source(f, local = new.env()))            # nested source(): the inner call is the one read
})
