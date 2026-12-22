# MLB-Analytics#322: league transaction text (wire items) reaches the
# zero-betting guard in tools/offseason/extract_regex.R. Owner decision:
# narrow the short whole-word patterns when the match is part of the
# transaction's own player name; anything else still stops the run, and the
# stop names only the wire item id and the pattern's position.
#
# Every transaction and name below is invented test input. Banned words are
# built from the guard's own pattern list at run time, so none is written in
# this file.

.load_extract_regex_322 <- function(envir) {
  candidates <- c(
    file.path(getwd(), "tools", "offseason", "extract_regex.R"),
    file.path(getwd(), "..", "..", "tools", "offseason", "extract_regex.R")
  )
  target <- candidates[file.exists(candidates)][1L]
  stopifnot(!is.na(target))
  # extract_regex.R finds the repo root from --file when present (the CI runner
  # passes its own script path), else from getwd(). Hide --file so the walk
  # starts at the test directory, inside the repo.
  envir$commandArgs <- function(trailingOnly = FALSE) character(0)
  # The guard writes an [ERROR] line through log_error() when one exists, and
  # the slot A wrapper relays the first such line in logs/mlb_pipeline.log as a
  # Discord alert. Stub it so a test run in a checkout writes nothing there.
  envir$log_error <- function(...) invisible(NULL)
  source(normalizePath(target, winslash = "/", mustWork = TRUE), local = envir)
}

# The rule, restated here so the tests do not depend on the code under test:
# a single lower-case word wrapped in \b...\b. No spaces, no slash.
.short_322 <- function(env) {
  t <- env$FORBIDDEN_BETTING_TERMS
  t[grepl("^\\\\b[a-z]+\\\\b$", t)]
}

.word_322 <- function(pattern) gsub("\\\\b", "", pattern)
.cap_322 <- function(w) paste0(toupper(substr(w, 1, 1)), substr(w, 2, nchar(w)))

# An invented player whose surname is the given word.
.baseline_322 <- function(name) {
  list(players = list(
    P_900001 = list(
      playerId = "P_900001", mlbamId = 900001L, displayName = name,
      rosterStatus = list(value = "ACTIVE"),
      contractStatus = list(value = "UNDER_CONTRACT"),
      team = list(value = "ZZZ")
    )
  ))
}

.extract_322 <- function(env, text, name, tid = 77000001L) {
  env$extract_regex_from_text(text, .baseline_322(if (is.null(name) || is.na(name)) "Invented Placeholder" else name),
                              as_of_date = "2026-12-01",
                              source_url = "https://example.test/tx",
                              team_id = 999L, transaction_id = tid,
                              mlbam_id = 900001L, player_name = name,
                              type_code = "DFA", type_desc = "Declared Free Agency")
}

test_that("exempt set is exactly the single-word \\b...\\b patterns, never phrases or brands", {
  env <- new.env()
  .load_extract_regex_322(env)
  ex <- env$WIRE_NAME_EXEMPT_PATTERNS
  expect_identical(ex, .short_322(env))
  expect_gte(length(ex), 2L)
  expect_true(all(ex %in% env$FORBIDDEN_BETTING_TERMS))
  for (p in ex) {
    expect_match(p, "^\\\\b[a-z]+\\\\b$")
    expect_false(grepl(" ", p, fixed = TRUE))
  }
  others <- setdiff(env$FORBIDDEN_BETTING_TERMS, ex)
  # every multi-word pattern and every pattern without word boundaries stays out
  expect_true(all(grepl(" |/", others) | !grepl("^\\\\b", others)))
  expect_true(any(grepl(" ", env$FORBIDDEN_BETTING_TERMS) & grepl("^\\\\b", env$FORBIDDEN_BETTING_TERMS)))
  expect_false(any(grepl(" ", ex)))
})

test_that("a short whole-word match inside the player's name is allowed and extracted normally", {
  env <- new.env()
  .load_extract_regex_322(env)
  for (p in .short_322(env)) {
    name <- paste("Invented", .cap_322(.word_322(p)))
    text <- paste(name, "elected free agency.")
    expect_true(grepl(p, text, ignore.case = TRUE))           # the old guard would stop
    expect_no_error(out <- .extract_322(env, text, name))
    expect_gte(length(out), 1L)
    expect_identical(out[[1]]$entity_id, "P_900001")
    expect_identical(out[[1]]$new_val, "FREE_AGENT")
    expect_identical(attr(out, "classification")$status, "DELTA")
    # name written in another case in the text: still the same name
    expect_no_error(.extract_322(env, toupper(text), name))
  }
})

test_that("the same word outside the player's name still stops", {
  env <- new.env()
  .load_extract_regex_322(env)
  for (p in .short_322(env)) {
    w <- .word_322(p)
    # name is someone else; the word stands alone in the text
    expect_error(.extract_322(env, paste("Invented Person elected free agency", w, "."), "Invented Person"),
                 "Zero-betting guard: wire item 77000001 matched pattern")
    # name contains the word, but the word also appears a second time outside it
    name <- paste("Invented", .cap_322(w))
    expect_error(.extract_322(env, paste(name, "and", w, "elected free agency."), name),
                 "Zero-betting guard")
    # the word comes before a later occurrence of the name
    expect_error(.extract_322(env, paste(w, "and", name, "elected free agency."), name),
                 "Zero-betting guard")
    # the name has regex metacharacters: it is searched literally, so a text
    # that a regex reading of the name would match does not count
    dotted <- paste("J.R.", .cap_322(w))
    expect_error(.extract_322(env, paste("JXRY", .cap_322(w), "elected free agency."), dotted),
                 "Zero-betting guard")
    expect_no_error(.extract_322(env, paste(dotted, "elected free agency."), dotted))
    # the name field holds the word, but the name is not in the text
    expect_error(.extract_322(env, paste("Someone", .cap_322(w), "elected free agency."), name),
                 "Zero-betting guard")
  }
})

test_that("a phrase or brand pattern still stops, even next to a player-name match", {
  env <- new.env()
  .load_extract_regex_322(env)
  ex <- .short_322(env)[1]
  name <- paste("Invented", .cap_322(.word_322(ex)))
  others <- setdiff(env$FORBIDDEN_BETTING_TERMS, .short_322(env))
  for (q in others) {
    literal <- gsub("\\\\b", "", q)
    expect_error(.extract_322(env, paste(name, "elected free agency", literal, "."), name),
                 "Zero-betting guard", info = paste("pattern", match(q, env$FORBIDDEN_BETTING_TERMS)))
    # the brand/phrase as the "player name" itself is never exempt
    expect_error(.extract_322(env, paste("Invented", literal, "elected free agency."), paste("Invented", literal)),
                 "Zero-betting guard", info = paste("pattern", match(q, env$FORBIDDEN_BETTING_TERMS)))
  }
})

test_that("a name match plus a different real match stops", {
  env <- new.env()
  .load_extract_regex_322(env)
  ex <- .short_322(env)
  skip_if(length(ex) < 2L, "needs two short whole-word patterns")
  name <- paste("Invented", .cap_322(.word_322(ex[1])))
  text <- paste(name, "elected free agency", .word_322(ex[2]), ".")
  expect_error(.extract_322(env, text, name),
               sprintf("pattern %d of", match(ex[2], env$FORBIDDEN_BETTING_TERMS)))
})

test_that("an empty, NA or missing name source fails closed", {
  env <- new.env()
  .load_extract_regex_322(env)
  w <- .cap_322(.word_322(.short_322(env)[1]))
  text <- paste("Invented", w, "elected free agency.")
  for (nm in list(NULL, NA_character_, "", "   ", character(0), c("Invented", "Other"))) {
    expect_error(env$validate_zero_betting_wire(text, nm, 77000001L), "Zero-betting guard")
  }
})

test_that("the stop names only the item id and pattern position, never the text", {
  env <- new.env()
  .load_extract_regex_322(env)
  logged <- character(0)
  env$log_error <- function(msg, ...) logged <<- c(logged, msg)
  secret <- "Invented Uniquemarker"
  text <- paste(secret, "elected free agency", env$FORBIDDEN_BETTING_TERMS[1], ".")
  err <- tryCatch(env$validate_zero_betting_wire(text, secret, 81234567L), error = function(e) e)
  msg <- conditionMessage(err)
  expect_match(msg, "wire item 81234567 matched pattern 1 of", fixed = TRUE)
  expect_length(logged, 1L)
  expect_identical(logged, msg)
  for (m in c(msg, logged)) {
    expect_false(grepl("Uniquemarker", m, fixed = TRUE))
    expect_false(grepl(env$FORBIDDEN_BETTING_TERMS[1], m, ignore.case = TRUE))
  }
  # the slot A alert relays at most 140 characters after "[ERROR]"
  expect_lt(nchar(paste("[extract_regex.R]", msg)), 140L)
  # no id: still stops
  expect_error(env$validate_zero_betting_wire(text, secret, NULL), "wire item unknown")
  # clean text passes
  expect_no_error(env$validate_zero_betting_wire("Invented Person elected free agency.", "Invented Person", 1L))
})

test_that("the monitor passes each wire item's own player name to extraction", {
  roots <- c(getwd(), file.path(getwd(), "..", ".."))
  root <- roots[file.exists(file.path(roots, "build_offseason_monitor.R"))][1L]
  src <- paste(readLines(file.path(root, "build_offseason_monitor.R"), warn = FALSE), collapse = "\n")
  calls <- regmatches(src, gregexpr("extract_regex_from_text\\([^)]*\\)", src))[[1]]
  expect_length(calls, 2L)
  for (cl in calls) expect_match(cl, "player_name = f$player_name", fixed = TRUE)
  xr <- paste(readLines(file.path(root, "tools/offseason/extract_regex.R"), warn = FALSE), collapse = "\n")
  expect_match(xr, "validate_zero_betting_wire(raw_text, player_name, transaction_id)", fixed = TRUE)
})

# ---------------------------------------------------------------------------
# Downstream guards (owner: "Exempt the name"). Shared rules: R/zero_betting_names.R.
# ---------------------------------------------------------------------------

.root_322 <- function() {
  roots <- c(getwd(), file.path(getwd(), "..", ".."))
  normalizePath(roots[file.exists(file.path(roots, "tools", "offseason", "render_memo.R"))][1L],
                winslash = "/", mustWork = TRUE)
}

# Function definitions and the pattern list only: sourcing reconcile_state.R or
# render_memo.R whole runs their command-line block, which writes cache files.
.defs_only_322 <- function(f) {
  e_out <- new.env()
  e_out$log_error <- function(...) invisible(NULL)
  sys.source(file.path(.root_322(), "R", "zero_betting_names.R"), envir = e_out)
  for (e in parse(file.path(.root_322(), f), keep.source = FALSE)) {
    if (!is.call(e) || !as.character(e[[1]])[1] %in% c("<-", "=")) next
    rhs <- e[[3]]
    if ((is.call(rhs) && identical(rhs[[1]], as.name("function"))) ||
        identical(as.character(e[[2]]), "FORBIDDEN_BETTING_TERMS")) eval(e, e_out)
  }
  e_out
}

# publish_web.R's zero-betting gate only. Sourcing the whole file loads
# config.R and logging_utils.R, which write logs/ and cache/ files and, with
# no team cache, fetch the teams table. Here: the helper plus the gate's own
# assignments, evaluated with MLB_ROOT_DIR set to the repo root.
.PW_GATE_NAMES_322 <- c(".PW_FORBIDDEN_BETTING_DOMAINS", ".PW_FORBIDDEN_BETTING_TERMS",
                        ".PW_NAME_EXEMPT_FILES", ".pw_file_player_names",
                        ".pw_run_guard_exempt", ".assert_zero_betting")
.pw_322 <- function() {
  pw <- new.env()
  pw$MLB_ROOT_DIR <- .root_322()
  pw$log_error <- function(...) invisible(NULL)
  sys.source(file.path(.root_322(), "R", "zero_betting_names.R"), envir = pw)
  for (e in parse(file.path(.root_322(), "tools", "publish_web.R"), keep.source = FALSE)) {
    if (is.call(e) && as.character(e[[1]])[1] %in% c("<-", "=") &&
        as.character(e[[2]])[1] %in% .PW_GATE_NAMES_322) eval(e, pw)
  }
  stopifnot(all(vapply(.PW_GATE_NAMES_322, exists, logical(1), envir = pw, inherits = FALSE)))
  pw
}

# An invented 40-man player whose name holds `w`, carried end to end.
.edition_322 <- function(env, name, team = "ZZZ") {
  renv_ <- .defs_only_322("tools/offseason/reconcile_state.R")
  deltas <- .extract_322(env, paste(name, "elected free agency."), name)
  rec <- renv_$reconcile_state(.baseline_322(name), deltas, as_of_timestamp = "2026-12-01T12:00:00Z")
  ev <- rec$confirmed_events
  for (k in seq_along(ev)) ev[[k]]$team <- team
  list(weekNumber = 9L, publishDate = "2026-12-01", confirmedChanges = ev,
       sourcesVisited = list("Invented source"))
}

test_that("end to end: a 40-man player whose name holds a short word completes through summary, memo and monitor checks", {
  env <- new.env()
  .load_extract_regex_322(env)
  menv <- .defs_only_322("tools/offseason/render_memo.R")
  for (p in .short_322(env)) {
    name <- paste("Invented", .cap_322(.word_322(p)))
    ed <- .edition_322(env, name)
    expect_identical(ed$confirmedChanges[[1]]$playerName, name)
    expect_identical(ed$confirmedChanges[[1]]$rosterTier, "MAJOR_40_MAN")

    expect_no_error(sop <- menv$build_state_of_play_summary(ed))
    expect_match(sop, name, fixed = TRUE)
    ed$stateOfPlay <- sop
    expect_no_error(memo <- menv$render_memo(ed))
    expect_match(memo, name, fixed = TRUE)
    # the monitor's three checks call zb_validate with the edition's own
    # confirmedChanges names (pinned below); here, the same calls
    names <- menv$zb_change_names(ed$confirmedChanges)
    expect_no_error(menv$zb_validate(memo, menv$FORBIDDEN_BETTING_TERMS, names, "memo", "t"))
    expect_no_error(menv$zb_validate(c(sop, memo), menv$FORBIDDEN_BETTING_TERMS, names, "sop+memo", "t"))
    expect_no_error(menv$zb_validate(sop, menv$FORBIDDEN_BETTING_TERMS, names, "edition sop", "t"))
  }
})

test_that("downstream: the same word outside the name still stops at each site", {
  env <- new.env()
  .load_extract_regex_322(env)
  menv <- .defs_only_322("tools/offseason/render_memo.R")
  for (p in .short_322(env)) {
    w <- .word_322(p)
    name <- paste("Invented", .cap_322(w))
    # summary: the word arrives through another field (team) of the same row
    ed <- .edition_322(env, name, team = w)
    expect_error(menv$build_state_of_play_summary(ed), "Zero-betting guard: State of Play summary matched")
    # memo: the word in another block (a reported claim)
    ed <- .edition_322(env, name)
    ed$stateOfPlay <- menv$build_state_of_play_summary(ed)
    ed$reportedClaims <- list(list(team = "ZZZ", claim = paste("Invented claim", w), daysPending = 1L))
    expect_error(menv$render_memo(ed), "Zero-betting guard: memo for week 9 matched")
    # supplied State of Play text with the word outside the name
    ed$reportedClaims <- NULL
    ed$stateOfPlay <- paste("Invented state of play", w, name)
    expect_error(menv$render_memo(ed), "Zero-betting guard: State of Play for week 9 matched")
    # anchored: a longer name around the listed one does not count
    ed <- .edition_322(env, name)
    expect_error(menv$zb_validate(paste0("Fred", tolower(name), " signed."), menv$FORBIDDEN_BETTING_TERMS,
                                  paste("Ed", .cap_322(w)), "x", "t"), "Zero-betting guard")
    expect_error(menv$zb_validate(paste("Fred", .cap_322(w), "signed."), menv$FORBIDDEN_BETTING_TERMS,
                                  paste("Ed", .cap_322(w)), "x", "t"), "Zero-betting guard")
    # several texts at once (the monitor checks State of Play and memo
    # together): every text is judged, not just the first
    expect_error(menv$zb_validate(c(paste(name, "signed."), paste("Invented note", w)),
                                  menv$FORBIDDEN_BETTING_TERMS, name, "x", "t"), "Zero-betting guard")
    expect_no_error(menv$zb_validate(c(paste(name, "signed."), paste(name, "re-signed.")),
                                     menv$FORBIDDEN_BETTING_TERMS, name, "x", "t"))
    # no names: nothing exempt
    expect_error(menv$zb_validate(paste(name, "signed."), menv$FORBIDDEN_BETTING_TERMS, character(0), "x", "t"),
                 "Zero-betting guard")
  }
})

test_that("downstream: brand and phrase patterns are never exempt, even as the player's name", {
  env <- new.env()
  .load_extract_regex_322(env)
  menv <- .defs_only_322("tools/offseason/render_memo.R")
  others <- setdiff(menv$FORBIDDEN_BETTING_TERMS, .short_322(env))
  for (q in others) {
    literal <- gsub("\\\\b", "", q)
    nm <- paste("Invented", literal)
    expect_error(menv$zb_validate(paste(nm, "signed."), menv$FORBIDDEN_BETTING_TERMS, nm, "x", "t"),
                 "Zero-betting guard", info = paste("pattern", match(q, menv$FORBIDDEN_BETTING_TERMS)))
  }
})

test_that("downstream stops write one [ERROR] line with position only", {
  menv <- .defs_only_322("tools/offseason/render_memo.R")
  logged <- character(0)
  menv$log_error <- function(msg, ...) logged <<- c(logged, msg)
  t1 <- menv$FORBIDDEN_BETTING_TERMS[1]
  err <- tryCatch(menv$zb_validate(paste("Invented Uniquemarker", t1), menv$FORBIDDEN_BETTING_TERMS,
                                   "Invented Uniquemarker", "memo for week 9", "render_memo.R"),
                  error = function(e) conditionMessage(e))
  expect_identical(logged, err)
  expect_match(err, "memo for week 9 matched pattern 1 of", fixed = TRUE)
  expect_false(grepl("Uniquemarker", err, fixed = TRUE))
  expect_false(grepl(t1, err, ignore.case = TRUE))
  # longest identifier the monitor uses, at the largest numbers: the slot A
  # alert relays at most 140 characters after "[ERROR]"
  long <- tryCatch(menv$zb_stop("State of Play for edition week 52", 15L, 15L, "x"),
                   error = function(e) conditionMessage(e))
  expect_lt(nchar(paste("[build_offseason_monitor.R]", long)), 140L)
})

# The two published files, built the way the run writes them: the monitor's
# names sit in editions[].confirmedChanges[], payroll's in teams[].contracts[].
.pw_monitor_322 <- function(rows, extra = list()) {
  c(list(editions = list(list(weekNumber = 9L, confirmedChanges = rows))), extra)
}
.pw_payroll_322 <- function(rows, extra = list()) {
  c(list(teams = list(list(teamId = "ZZZ", contracts = rows))), extra)
}
.pw_build_322 <- function(base, rows, extra = list()) {
  if (identical(base, "offseason_monitor.json")) .pw_monitor_322(rows, extra) else .pw_payroll_322(rows, extra)
}
.pw_write_322 <- function(dir, base, obj) {
  f <- file.path(dir, base)
  writeLines(jsonlite::toJSON(obj, auto_unbox = TRUE, pretty = TRUE), f)
  f
}

test_that("publish gate: a confirmed player's name passes; anything else still fails", {
  env <- new.env()
  .load_extract_regex_322(env)
  pw <- .pw_322()
  pw_terms <- pw$.PW_FORBIDDEN_BETTING_TERMS
  dir <- withr::local_tempdir()
  for (p in .short_322(env)) {
    w <- .word_322(p)
    name <- paste("Invented", .cap_322(w))
    pos <- match(p, pw_terms)
    for (base in c("offseason_monitor.json", "cbt_payroll_sheet.json")) {
      row <- list(playerId = "P_900001", playerName = name)
      ok <- .pw_write_322(dir, base, .pw_build_322(base, list(row)))
      expect_true(pw$.assert_zero_betting(ok)$pass, info = base)
      bad <- .pw_write_322(dir, base, .pw_build_322(base, list(row), list(note = paste("Invented note", w))))
      z <- pw$.assert_zero_betting(bad)
      expect_false(z$pass, info = base)
      expect_identical(z$violations, sprintf("%s: forbidden betting term (pattern %d of %d)", base, pos, length(pw_terms)))
      expect_false(any(grepl(w, z$violations, ignore.case = TRUE)))
    }
    # any other file keeps the plain check
    # (in either file's layout, the word only inside the confirmed name)
    for (base in c("offseason_monitor.json", "cbt_payroll_sheet.json")) {
      other <- .pw_write_322(dir, "teams_index.json",
                             .pw_build_322(base, list(list(playerId = "P_900001", playerName = name))))
      expect_false(pw$.assert_zero_betting(other)$pass, info = base)
    }
  }
  # brand/phrase as the payroll player's name still fails
  for (q in setdiff(pw_terms, pw$zb_name_exempt_patterns(pw_terms))) {
    nm <- paste("Invented", gsub("\\\\b", "", q))
    f <- .pw_write_322(dir, "cbt_payroll_sheet.json", .pw_payroll_322(list(list(playerId = "P_900001", playerName = nm))))
    expect_false(pw$.assert_zero_betting(f)$pass, info = q)
  }
})

test_that("publish gate: names come only from confirmed player rows with a real player id", {
  env <- new.env()
  .load_extract_regex_322(env)
  pw <- .pw_322()
  dir <- withr::local_tempdir()
  for (p in .short_322(env)) {
    name <- paste("Invented", .cap_322(.word_322(p)))
    # monitor: a name held anywhere but confirmedChanges (a winter-league note)
    f <- .pw_write_322(dir, "offseason_monitor.json",
                       list(winterLeagueNotes = list(list(playerId = "P_900001", playerName = name, note = paste(name, "homered.")))))
    expect_false(pw$.assert_zero_betting(f)$pass)
    # rows without a real player id: a team update, a payroll label row, none
    # ...including ids that only contain the player-id form
    for (id in list("TEAM_ZZZ", "DEPTH_ZZZ", "P_123abc", "X_P_1", NULL)) {
      row <- list(playerName = name)
      row$playerId <- id
      for (base in c("offseason_monitor.json", "cbt_payroll_sheet.json")) {
        f <- .pw_write_322(dir, base, .pw_build_322(base, list(row)))
        expect_false(pw$.assert_zero_betting(f)$pass, info = paste(base, if (is.null(id)) "no id" else id))
      }
    }
    # payroll: the name outside teams[].contracts[]
    f <- .pw_write_322(dir, "cbt_payroll_sheet.json",
                       list(notes = list(list(playerId = "P_900001", playerName = name))))
    expect_false(pw$.assert_zero_betting(f)$pass)
    # a real-id row in another list of the same edition or team
    f <- .pw_write_322(dir, "offseason_monitor.json",
                       list(editions = list(list(confirmedChanges = list(),
                                                 reportedClaims = list(list(playerId = "P_900001", playerName = name))))))
    expect_false(pw$.assert_zero_betting(f)$pass)
    f <- .pw_write_322(dir, "cbt_payroll_sheet.json",
                       list(teams = list(list(teamId = "ZZZ", contracts = list(),
                                              notes = list(list(playerId = "P_900001", playerName = name))))))
    expect_false(pw$.assert_zero_betting(f)$pass)
  }
  expect_true(env$zb_is_player_id("P_900001"))
  expect_true(env$zb_is_player_id("B_1"))
  for (id in c("P_123abc", "X_P_1", "p_1", "P_")) expect_false(env$zb_is_player_id(id), info = id)
})

test_that("a name made only of exemptable words, even two different ones, never exempts", {
  env <- new.env()
  .load_extract_regex_322(env)
  menv <- .defs_only_322("tools/offseason/render_memo.R")
  pw <- .pw_322()
  ws <- vapply(.short_322(env), .word_322, character(1), USE.NAMES = FALSE)
  expect_gte(length(ws), 2L)
  nm <- paste(.cap_322(ws[1]), .cap_322(ws[2]))
  txt <- paste(nm, "signed.")
  expect_error(menv$zb_validate(txt, menv$FORBIDDEN_BETTING_TERMS, nm, "x", "t"), "Zero-betting guard")
  expect_error(env$validate_zero_betting_wire(txt, nm, 77000001L), "Zero-betting guard")
  dir <- withr::local_tempdir()
  f <- .pw_write_322(dir, "offseason_monitor.json",
                     .pw_monitor_322(list(list(playerId = "P_900001", playerName = nm))))
  expect_false(pw$.assert_zero_betting(f)$pass)
  # with a real first name added, the same two words pass
  nm2 <- paste("Invented", nm)
  expect_no_error(menv$zb_validate(paste(nm2, "signed."), menv$FORBIDDEN_BETTING_TERMS, nm2, "x", "t"))
  f <- .pw_write_322(dir, "offseason_monitor.json",
                     .pw_monitor_322(list(list(playerId = "P_900001", playerName = nm2))))
  expect_true(pw$.assert_zero_betting(f)$pass)
})

test_that("a one-word name, or a name made only of the word, never exempts", {
  env <- new.env()
  .load_extract_regex_322(env)
  menv <- .defs_only_322("tools/offseason/render_memo.R")
  pw <- .pw_322()
  for (p in .short_322(env)) {
    w <- .cap_322(.word_322(p))
    for (nm in c(w, paste(w, w), "Ed", "Invented")) {
      txt <- paste(w, "signed.")
      expect_false(menv$zb_matches_inside_names(txt, p, nm), info = nm)
      expect_error(menv$zb_validate(txt, menv$FORBIDDEN_BETTING_TERMS, nm, "x", "t"), "Zero-betting guard", info = nm)
      expect_error(env$validate_zero_betting_wire(txt, nm, 77000001L), "Zero-betting guard", info = nm)
    }
    expect_identical(menv$zb_clean_names(c(w, "Ed", paste("Invented", w))), paste("Invented", w))
    dir <- withr::local_tempdir()
    for (nm in c(w, paste(w, w))) {
      f <- .pw_write_322(dir, "offseason_monitor.json",
                         .pw_monitor_322(list(list(playerId = "P_900001", playerName = nm))))
      expect_false(pw$.assert_zero_betting(f)$pass, info = nm)
    }
  }
})

test_that("the name must end where the text's word ends: a longer word after it does not count", {
  env <- new.env()
  .load_extract_regex_322(env)
  menv <- .defs_only_322("tools/offseason/render_memo.R")
  for (p in .short_322(env)) {
    w <- .cap_322(.word_322(p))
    nm <- paste(w, "Ed")                       # the word first in the name
    txt <- paste(w, "Edgar signed.")           # text runs past the name's end
    expect_false(menv$zb_matches_inside_names(txt, p, nm))
    expect_error(menv$zb_validate(txt, menv$FORBIDDEN_BETTING_TERMS, nm, "x", "t"), "Zero-betting guard")
    expect_error(env$validate_zero_betting_wire(txt, nm, 77000001L), "Zero-betting guard")
    # the same name, ending at a word boundary, passes
    expect_true(menv$zb_matches_inside_names(paste(nm, "signed."), p, nm))
  }
})

test_that("publish exempts only the words the run guards can exempt", {
  env <- new.env()
  .load_extract_regex_322(env)
  pw <- .pw_322()
  pw_terms <- pw$.PW_FORBIDDEN_BETTING_TERMS
  pw_short <- pw_terms[grepl("^\\\\b[a-z]+\\\\b$", pw_terms)]
  run_short <- .short_322(env)
  expect_identical(sort(pw$.pw_run_guard_exempt()), sort(run_short))
  only_publish <- setdiff(pw_short, run_short)
  expect_gt(length(only_publish), 0L)  # today: one word the run guards never exempt
  dir <- withr::local_tempdir()
  for (q in only_publish) {
    nm <- paste("Invented", .cap_322(gsub("\\\\b", "", q)))
    f <- .pw_write_322(dir, "offseason_monitor.json",
                       .pw_monitor_322(list(list(playerId = "P_900001", playerName = nm))))
    z <- pw$.assert_zero_betting(f)
    expect_false(z$pass)
    expect_identical(z$violations, sprintf("offseason_monitor.json: forbidden betting term (pattern %d of %d)",
                                           match(q, pw_terms), length(pw_terms)))
  }
})

test_that("every downstream site that can carry a confirmed name calls the name-aware guard", {
  root <- .root_322()
  calls_in <- function(f, fn) {
    n <- 0L
    walk <- function(e) {
      if (is.call(e)) {
        if (identical(e[[1]], as.name(fn))) n <<- n + 1L
        for (a in as.list(e)) walk(a)
      }
    }
    for (e in parse(file.path(root, f), keep.source = FALSE)) walk(e)
    n
  }
  expect_identical(calls_in("build_offseason_monitor.R", "zb_validate"), 3L)
  expect_identical(calls_in("build_offseason_monitor.R", "validate_zero_betting"), 0L)
  expect_identical(calls_in("tools/offseason/render_memo.R", "zb_validate"), 3L)
  # fixed text (freeze, quiet week) and the frozen memo keep the plain guard
  expect_identical(calls_in("tools/offseason/render_memo.R", "validate_zero_betting"), 4L)
  src <- paste(readLines(file.path(root, "build_offseason_monitor.R"), warn = FALSE), collapse = "\n")
  expect_match(src, "zb_change_names(edition_obj$confirmedChanges)", fixed = TRUE)
  expect_match(src, "zb_change_names(ed$confirmedChanges)", fixed = TRUE)
})
