# MLB-Analytics#320: one third-party feed item that matches the zero-betting
# guard used to stop the whole off-season run (2026-11-29 and 2026-12-22).
# In the feed-ingest path the item is now dropped and counted; everywhere the
# site writes its own text the guard still stops.
#
# Every headline below is invented test input, never published. The banned text
# is built from the guard's own pattern list at run time, so no banned word is
# written in this file. No network: httr::GET is mocked.

.load_ingest_sources_320 <- function(envir) {
  candidates <- c(
    file.path(getwd(), "tools", "offseason", "ingest_sources.R"),
    file.path(getwd(), "..", "..", "tools", "offseason", "ingest_sources.R")
  )
  target <- candidates[file.exists(candidates)][1L]
  stopifnot(!is.na(target))
  source(normalizePath(target, winslash = "/", mustWork = TRUE), local = envir)
}

# RSS body from invented (title, description) pairs.
.rss_320 <- function(titles, descs = rep("Invented clean description.", length(titles))) {
  items <- sprintf("<item><title>%s</title><link>https://example.test/%d</link><description>%s</description></item>",
                   titles, seq_along(titles), descs)
  paste0("<?xml version=\"1.0\"?><rss><channel>", paste(items, collapse = ""), "</channel></rss>")
}

# Serve a different invented body per fake source url.
.mock_feeds_320 <- function(bodies, .env = parent.frame()) {
  testthat::local_mocked_bindings(
    GET = function(url, ...) list(url = url),
    status_code = function(x) 200L,
    content = function(x, as = "raw", ...) charToRaw(bodies[[x$url]]),
    .package = "httr",
    .env = .env
  )
}

.sources_320 <- list(
  list(name = "Invented Source A", url = "https://a.example.test/feed", category = "National Beat"),
  list(name = "Invented Source B", url = "https://b.example.test/feed", category = "National Beat")
)

test_that("a matching feed item is dropped and counted; the rest of the run continues", {
  env <- new.env()
  .load_ingest_sources_320(env)
  bad_pattern <- env$FORBIDDEN_BETTING_TERMS[1]
  bad_title <- paste("Invented headline with", bad_pattern, "inside")

  .mock_feeds_320(list(
    "https://a.example.test/feed" = .rss_320(c("Invented clean headline one", bad_title, "Invented clean headline two")),
    "https://b.example.test/feed" = .rss_320(c("Invented clean headline three"))
  ))

  msgs <- character(0)
  res <- withCallingHandlers(
    env$fetch_beat_feeds(sources = .sources_320),
    message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") }
  )

  titles <- vapply(res$items, function(i) i$title, character(1))
  expect_identical(res$items_dropped, 1L)
  expect_length(res$items, 3L)
  expect_false(bad_title %in% titles)
  expect_identical(res$claims_found, 3)           # dropped item not counted as found
  expect_identical(res$sources_succeeded, 2)      # a drop does not fail a source
  expect_identical(res$status, "DEGRADED")        # 2 sources succeeded (< 5), same as without a drop

  # One log line, naming the source and the pattern, never the item's text.
  log_lines <- grep("Dropped", msgs, value = TRUE)
  expect_length(log_lines, 1L)
  expect_match(log_lines, "Invented Source A", fixed = TRUE)
  expect_match(log_lines, bad_pattern, fixed = TRUE)
  expect_false(any(grepl("Invented headline with", msgs, fixed = TRUE)))
  expect_false(any(grepl("Invented clean description", msgs, fixed = TRUE)))
})

test_that("a match in the description alone also drops the item", {
  env <- new.env()
  .load_ingest_sources_320(env)
  bad_desc <- paste("Invented description with", env$FORBIDDEN_BETTING_TERMS[1])
  .mock_feeds_320(list(
    "https://a.example.test/feed" = .rss_320(c("Invented headline one", "Invented headline two"),
                                             c("Invented clean description.", bad_desc)),
    "https://b.example.test/feed" = .rss_320("Invented headline three")
  ))
  res <- suppressMessages(env$fetch_beat_feeds(sources = .sources_320))
  expect_identical(res$items_dropped, 1L)
  expect_length(res$items, 2L)
})

test_that("a feed where every item matches behaves like an empty source", {
  env <- new.env()
  .load_ingest_sources_320(env)
  bad <- paste("Invented headline with", env$FORBIDDEN_BETTING_TERMS[1])

  .mock_feeds_320(list(
    "https://a.example.test/feed" = .rss_320(c(bad, paste(bad, "again"))),
    "https://b.example.test/feed" = .rss_320(character(0))
  ))
  res <- suppressMessages(env$fetch_beat_feeds(sources = .sources_320))

  expect_identical(res$items_dropped, 2L)
  expect_length(res$items, 0L)
  expect_identical(res$claims_found, 0)
  expect_identical(res$sources_succeeded, 2)  # same as the genuinely empty source next to it
  expect_identical(res$status, "DEGRADED")
})

test_that("ingest_all carries the dropped count into the manifest and the log line", {
  env <- new.env()
  .load_ingest_sources_320(env)
  bad <- paste("Invented headline with", env$FORBIDDEN_BETTING_TERMS[1])
  # every real beat source url gets the same invented body: 2 clean items + 1 match
  bodies <- setNames(
    rep(list(.rss_320(c("Invented clean headline one", bad, "Invented clean headline two"))), length(env$BEAT_FEED_SOURCES)),
    vapply(env$BEAT_FEED_SOURCES, function(s) s$url, character(1))
  )
  .mock_feeds_320(bodies)

  tmp <- tempfile("beat_guard_")
  dir.create(file.path(tmp, "cache"), recursive = TRUE)
  snapshot <- file.path(tmp, "wire.json")
  writeLines('{"copyright": "x", "transactions": []}', snapshot)
  env$PROJECT_DIR <- tmp
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)

  msgs <- character(0)
  res <- withCallingHandlers(
    suppressWarnings(env$ingest_all(
      start_date = as.Date("2026-12-09"), end_date = as.Date("2026-12-09"),
      replay_snapshot = snapshot, mock_teams_fail = TRUE
    )),
    message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") }
  )

  n_src <- length(env$BEAT_FEED_SOURCES)
  beat <- jsonlite::fromJSON(file.path(tmp, "cache", "ingestion_manifest.json"))$adapters$beat_feeds
  expect_identical(as.integer(beat$items_dropped), n_src)
  expect_identical(as.integer(beat$claims_found), 2L * n_src)
  expect_identical(as.integer(beat$sources_succeeded), n_src)
  expect_identical(beat$status, "HEALTHY")
  expect_true(any(grepl(sprintf("dropped by zero-betting guard: %d", n_src), msgs, fixed = TRUE)))
})

test_that("matching ignores case, and word-boundary patterns match whole words only", {
  env <- new.env()
  .load_ingest_sources_320(env)
  terms <- env$FORBIDDEN_BETTING_TERMS
  plain <- terms[1]                                   # a plain (non-regex) pattern
  word_pat <- terms[startsWith(terms, "\\b")][1]       # a \b...\b pattern
  word <- gsub("\\b", "", word_pat, fixed = TRUE)

  upper_title <- paste("Invented headline with", toupper(plain), "inside")
  whole_title <- paste("Invented headline with", word, "inside")
  inside_title <- paste0("Invented headline with pre", word, "post inside")  # same letters, longer word

  .mock_feeds_320(list(
    "https://a.example.test/feed" = .rss_320(c(upper_title, whole_title, inside_title, "Invented clean headline")),
    "https://b.example.test/feed" = .rss_320("Invented clean headline two")
  ))
  res <- suppressMessages(env$fetch_beat_feeds(sources = .sources_320))

  titles <- vapply(res$items, function(i) i$title, character(1))
  expect_identical(res$items_dropped, 2L)
  expect_false(upper_title %in% titles)     # capitalised term is dropped
  expect_false(whole_title %in% titles)     # whole word is dropped
  expect_true(inside_title %in% titles)     # the same letters inside a longer word are kept
  expect_length(res$items, 3L)
})

test_that("downstream guards still stop on a match", {
  roots <- c(getwd(), file.path(getwd(), "..", ".."))
  root <- normalizePath(roots[file.exists(file.path(roots, "tools", "offseason", "ingest_sources.R"))][1L],
                        winslash = "/", mustWork = TRUE)
  guard_files <- c(
    "tools/offseason/ingest_sources.R", "tools/offseason/extract_regex.R",
    "tools/offseason/extract_llm.R", "tools/offseason/reconcile_state.R",
    "tools/offseason/render_memo.R", "build_offseason_monitor.R"
  )
  for (f in guard_files) {
    exprs <- parse(file.path(root, f), keep.source = FALSE)
    is_guard <- vapply(exprs, function(e) {
      is.call(e) && identical(as.character(e[[1]]), "<-") &&
        identical(as.character(e[[2]]), "validate_zero_betting")
    }, logical(1))
    is_terms <- vapply(exprs, function(e) {
      is.call(e) && identical(as.character(e[[1]]), "<-") &&
        identical(as.character(e[[2]]), "FORBIDDEN_BETTING_TERMS")
    }, logical(1))
    genv <- new.env()
    for (e in exprs[is_terms | is_guard]) eval(e, genv)
    expect_true(is.function(genv$validate_zero_betting), info = f)
    banned <- paste("Invented text with", genv$FORBIDDEN_BETTING_TERMS[1])
    expect_error(genv$validate_zero_betting(c("Invented clean text", banned)),
                 "(Zero-Betting Guard|Zero-betting policy)", info = f)
    expect_no_error(genv$validate_zero_betting("Invented clean text"))
  }

  # The stopping call sites still exist: count calls to the guard in the parsed
  # source (the definition is an assignment, not a call).
  count_guard_calls <- function(e) {
    if (is.call(e)) {
      # MLB-Analytics#322: the wire-item call in extract_regex.R is the
      # stopping wire variant, which still stops on any non-exempt match.
      n <- if (identical(e[[1]], quote(validate_zero_betting)) ||
               identical(e[[1]], quote(validate_zero_betting_wire)) ||
               identical(e[[1]], quote(zb_validate))) 1L else 0L
      return(n + sum(vapply(as.list(e), count_guard_calls, integer(1))))
    }
    0L
  }
  expected_calls <- c(
    "build_offseason_monitor.R" = 3L, "tools/offseason/extract_llm.R" = 2L,
    "tools/offseason/extract_regex.R" = 1L, "tools/offseason/render_memo.R" = 7L
  )
  for (f in names(expected_calls)) {
    exprs <- parse(file.path(root, f), keep.source = FALSE)
    n <- sum(vapply(as.list(exprs), count_guard_calls, integer(1)))
    expect_gte(n, expected_calls[[f]])
  }
  # The feed path no longer calls the stopping guard.
  feed_exprs <- parse(file.path(root, "tools/offseason/ingest_sources.R"), keep.source = FALSE)
  expect_identical(sum(vapply(as.list(feed_exprs), count_guard_calls, integer(1))), 0L)

  # None of the stopping call sites was switched to the dropping helper.
  for (f in setdiff(guard_files, "tools/offseason/ingest_sources.R")) {
    src <- paste(readLines(file.path(root, f), warn = FALSE), collapse = "\n")
    expect_false(grepl("first_betting_match", src, fixed = TRUE), info = f)
  }
})
