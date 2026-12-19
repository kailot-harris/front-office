# ==============================================================================
# tests/testthat/test-research-store.R -- MLB-Analytics#308
#
# Research store fetcher, manifest, failed list, lock, Retrosheet derived
# tables, loader and completeness report, against a fake HTTP layer, temp
# stores and small Retrosheet / Chadwick fixtures built here. Makes no network
# requests, by construction: right after sourcing, http_get_curl (the default
# `http_get` everywhere) is replaced by a function that fails the test, and the
# real one is called only with a `fetch` that fails if it is ever reached.
# Single file: Rscript --vanilla -e 'testthat::test_file("tests/testthat/test-research-store.R")'
# ==============================================================================
source(file.path(Sys.getenv("MLB_PROJECT_DIR", "."), "tools/research_store/store.R"))
source(file.path(Sys.getenv("MLB_PROJECT_DIR", "."), "tools/research_store/run_backfill.R"))
real_http_get_curl <- http_get_curl
real_check_approval <- rs_check_approval_gh
assign("http_get_curl", function(url, ...) stop("network blocked in tests: ", url), envir = environment(run_backfill))
assign("rs_gh_api", function(path) stop("network blocked in tests: gh api ", path), envir = environment(run_backfill))
assign("rs_check_approval_gh", function(issue, line) stop("network blocked in tests: approval check"),
       envir = environment(run_backfill))
ok_approve <- function(issue, line) paste(issue, "https://github.com/x/y/issues/1#issuecomment-1")
ISSUE <- "kailot-harris/MLB-Analytics#999"

new_store <- function() { d <- tempfile("rs-"); dir.create(d); normalizePath(d, winslash = "/") }
quiet <- function(...) invisible(NULL)
j0 <- function() 0
sleeps <- function() { e <- new.env(); e$v <- numeric(0); e$f <- function(s) e$v <- c(e$v, s); e }

have_zip <- requireNamespace("zip", quietly = TRUE) || nzchar(Sys.which("zip"))
mk_zip <- function(contents) {
  d <- tempfile("zsrc-"); dir.create(d)
  for (nm in names(contents)) writeLines(contents[[nm]], file.path(d, nm))
  z <- tempfile(fileext = ".zip")
  if (requireNamespace("zip", quietly = TRUE)) zip::zipr(z, file.path(d, names(contents)))
  else utils::zip(z, file.path(d, names(contents)), flags = "-jq")
  readBin(z, "raw", file.size(z))
}

# ---- fixtures ---------------------------------------------------------------------
# Three 2015 regular-season games; game C has no pitching lines; batter b1
# changes lineup slot in game A; batter b2 has no MLBAM id in the register.
gameinfo <- c("gid,visteam,hometeam,date,number,starttime,gametype,vruns,hruns",
              "BOS201504060,NYA,BOS,20150406,0,1:05PM,regular,2,3",
              "BOS201504070,NYA,BOS,20150407,1,7:10PM,regular,4,1",
              "BOS201504071,NYA,BOS,20150407,2,,regular,0,5",
              "BOS201510050,NYA,BOS,20151005,0,7:05PM,playoff,1,2")
pitching <- c("gid,id,team,vishome,p_seq,stattype,p_ipouts,p_k,p_w,p_hbp,p_h,p_r,p_er,p_hr,p_bfp",
              "BOS201504060,p1,BOS,h,1,value,27,5,1,0,6,2,2,1,30",
              "BOS201504070,p1,BOS,h,1,value,24,4,2,0,8,4,4,0,33",
              "BOS201509990,p1,BOS,h,1,value,27,3,1,0,5,1,1,0,29")     # orphan: no gameinfo row
batting <- c("gid,id,team,vishome,b_lp,b_seq,stattype,b_pa,b_ab,b_h,b_d,b_t,b_hr,b_w,b_hbp,b_sf,b_k",
             "BOS201504060,b1,BOS,h,3,1,value,2,2,1,0,0,0,0,0,0,1",
             "BOS201504060,b1,BOS,h,5,2,value,2,1,1,1,0,0,1,0,0,0",
             "BOS201504060,b2,NYA,v,1,1,value,4,4,0,0,0,0,0,0,0,2",
             "BOS201504070,b1,BOS,h,3,1,value,4,3,2,0,0,1,1,0,0,0",
             "BOS201504071,b1,BOS,h,3,1,value,4,4,1,0,0,0,0,0,0,1",
             "BOS201509980,b1,BOS,h,3,1,value,4,4,1,0,0,0,0,0,0,1")    # orphan: no gameinfo row
reg_header <- "key_person,key_uuid,key_mlbam,key_retro,birth_year,birth_month,birth_day,mlb_played_last"
chadwick_file <- function(h) if (h == "0")
  c(reg_header, "a1,u1,101,p1,1990,5,1,2025", "a2,u2,201,b1,1992,,,2025", "a3,u3,,b2,1995,1,1,2015") else
  c(reg_header, sprintf("z%s,u,,zz%s,1950,1,1,1970", h, h))

ok_raw <- function(body) list(status = 200L, body = body, error = NULL)
ok_resp <- function(txt) ok_raw(charToRaw(paste0(paste(txt, collapse = "\n"), "\n")))

# Fake server: routes by URL and records every request. `override` maps a fixed
# URL fragment to a status code.
fake_server <- function(override = list()) {
  env <- new.env(); env$urls <- character(0)
  season_zip <- if (have_zip) mk_zip(list("2015gameinfo.csv" = gameinfo, "2015pitching.csv" = pitching,
                                          "2015batting.csv" = batting)) else NULL
  bio_zip <- if (have_zip) mk_zip(list("biofile.csv" = c("id,last,first", "p1,One,Pitcher"))) else NULL
  env$get <- function(url) {
    env$urls <- c(env$urls, url)
    for (pat in names(override)) if (grepl(pat, url, fixed = TRUE))
      return(list(status = override[[pat]], body = charToRaw("nope"), error = NULL))
    if (grepl("people-([0-9a-f])\\.csv$", url)) return(ok_resp(chadwick_file(sub(".*people-([0-9a-f])\\.csv$", "\\1", url))))
    if (grepl("biodata\\.zip$", url)) return(ok_raw(bio_zip))
    if (grepl("2015csvs\\.zip$", url)) return(ok_raw(season_zip))
    if (grepl("csvs\\.zip$", url)) return(list(status = 404L, body = charToRaw("not found"), error = NULL))
    if (grepl("statsapi", url)) return(ok_resp(if (grepl("boxscore", url)) "{\"teams\":{\"home\":{},\"away\":{}}}"
                                               else if (grepl("schedule", url)) "{\"copyright\":\"Copyright test\",\"dates\":[1]}"
                                               else "{\"people\":[{\"id\":1}]}"))
    list(status = 500L, body = raw(0), error = NULL)
  }
  env
}
run <- function(root, srv, ...) run_backfill(root, 2015, http_get = srv$get, sleep = quiet, jitter = j0, log = quiet, ...)
one_plan <- function(rel = "raw/statsapi/study/t1/boxscore_1.json", url = "u1", source = "statsapi")
  data.frame(source = source, season = 2015, rel_path = rel, url = url, stringsAsFactors = FALSE)
box_ok <- "{\"teams\":{\"home\":1,\"away\":1}}"

# ---- pacing, cap, resume ----------------------------------------------------------

test_that("the fixed pause comes before every request but the first, retries included", {
  skip_if_not(have_zip, "no zip tool")
  root <- new_store(); srv <- fake_server(); sl <- sleeps()
  res <- run_backfill(root, 2015, pause = 2.5, http_get = srv$get, sleep = sl$f, log = quiet)
  expect_equal(res$sent, 18L)           # biodata, 2015 archive, 16 register files
  expect_equal(sl$v, rep(2.5, 17))
  n <- 0L; sl2 <- sleeps()
  flaky <- function(u) { n <<- n + 1L
    if (n == 1L) list(status = 503L, body = raw(0), error = NULL, retry_after = "0") else ok_resp(box_ok) }
  run_fetch(new_store(), one_plan(), http_get = flaky, sleep = sl2$f, pause = 2, jitter = j0, log = quiet)
  expect_equal(sl2$v, 2)                # Retry-After 0 still waits the 2 s pause
})

test_that("the per-run request cap is honoured", {
  skip_if_not(have_zip, "no zip tool")
  root <- new_store(); srv <- fake_server()
  res <- run(root, srv, cap = 4)
  expect_equal(res$sent, 4L); expect_equal(length(srv$urls), 4L); expect_match(res$stop_reason, "cap")
})

test_that("resume skips files the manifest already has", {
  skip_if_not(have_zip, "no zip tool")
  root <- new_store(); srv <- fake_server()
  run(root, srv, cap = 5)
  srv2 <- fake_server(); res <- run(root, srv2)
  expect_equal(res$sent, 13L)
  expect_false(any(grepl("biodata|2015csvs|people-[0-2]\\.csv", srv2$urls)))
  srv3 <- fake_server(); expect_equal(run(root, srv3)$sent, 0L)
  man <- read_manifest(root)
  expect_equal(nrow(man), 18L); expect_false(any(duplicated(man$rel_path)))
  expect_true(all(nchar(man$sha256) == 64L)); expect_true(all(MANIFEST_COLS %in% names(man)))
  expect_match(man$attribution[man$source == "retrosheet"][1], "obtained free of charge")
  expect_match(man$attribution[man$source == "chadwick"][1], "ODC-By")
})

# ---- failures --------------------------------------------------------------------

test_that("a failed, empty or error-payload response never replaces a good file", {
  root <- new_store()
  good <- file.path(rs_sport_dir(root), "raw/statsapi/study/t1/boxscore_1.json")
  dir.create(dirname(good), recursive = TRUE); writeLines("GOOD", good)
  for (r in list(list(status = 500L, body = raw(0), error = NULL),
                 list(status = 200L, body = raw(0), error = NULL),
                 list(status = 200L, body = charToRaw("<html>"), error = NULL),
                 list(status = 200L, body = charToRaw("{\"messageNumber\":10,\"message\":\"error\"}"), error = NULL),
                 list(status = NA_integer_, body = raw(0), error = "timeout"))) {
    res <- run_fetch(root, one_plan(), http_get = function(u) r, sleep = quiet, jitter = j0, log = quiet)
    expect_equal(res$ok, 0L); expect_equal(readLines(good), "GOOD")
    expect_false(file.exists(paste0(good, ".part")))
  }
  expect_equal(nrow(read_manifest(root)), 0L)
  expect_equal(read_failed(root)$rel_path, "raw/statsapi/study/t1/boxscore_1.json")
})

test_that("429 or 403 stops the run at once and is never retried", {
  for (code in c(429L, 403L)) {
    root <- new_store(); srv <- fake_server(override = setNames(list(code), "people-3.csv"))
    res <- run(root, srv)
    expect_true(res$hard_stop); expect_match(res$stop_reason, as.character(code))
    expect_match(tail(srv$urls, 1), "people-3.csv"); expect_equal(sum(grepl("people-3", srv$urls)), 1L)
  }
})

test_that("consecutive failed files stop the run", {
  root <- new_store(); srv <- fake_server(override = list("people-" = 500L))
  res <- run_backfill(root, integer(0), sources = "chadwick", max_consec_errors = 3, http_get = srv$get,
                      sleep = quiet, jitter = j0, log = quiet)
  expect_true(res$hard_stop); expect_equal(res$sent, 12L); expect_equal(res$retries, 9L)   # 3 files x 4 attempts
})

test_that("404 is not retried, is marked permanent and is not asked for again", {
  root <- new_store(); srv <- fake_server()
  res <- run_backfill(root, 2016, sources = "retrosheet", http_get = srv$get, sleep = quiet, log = quiet)
  expect_equal(sum(grepl("2016csvs", srv$urls)), 1L); expect_equal(res$failed, 1L); expect_false(res$hard_stop)
  f <- read_failed(root); expect_equal(f$permanent, "TRUE"); expect_equal(f$last_status, "404")
  srv2 <- fake_server()
  expect_equal(run_backfill(root, 2016, sources = "retrosheet", http_get = srv2$get, sleep = quiet, log = quiet)$sent, 0L)
  expect_equal(completeness_report(root, 2016)$archive_failed, "404 permanent")
})

test_that("a redirect is a permanent failure, and the real HTTP layer refuses other hosts", {
  root <- new_store()
  res <- run_fetch(root, one_plan(), http_get = function(u) list(status = 301L, body = raw(0), error = NULL),
                   sleep = quiet, log = quiet)
  expect_equal(res$sent, 1L); expect_equal(read_failed(root)$permanent, "TRUE")
  reached <- FALSE
  expect_match(real_http_get_curl("https://example.com/x", fetch = function(u, h) reached <<- TRUE)$error, "host not allowed")
  expect_false(reached)                                                       # no request made
})

test_that("a transient failure is retried in later runs, then marked permanent", {
  root <- new_store(); srv <- fake_server(override = list("people-5.csv" = 500L))
  for (i in 1:3) run_backfill(root, integer(0), sources = "chadwick", max_retries = 0L, http_get = srv$get,
                              sleep = quiet, log = quiet)
  f <- read_failed(root); expect_equal(f$runs_failed, "3"); expect_equal(f$permanent, "TRUE")
  n <- length(srv$urls)
  run_backfill(root, integer(0), sources = "chadwick", http_get = srv$get, sleep = quiet, log = quiet)
  expect_equal(length(srv$urls), n)
})

test_that("sources are independent: failed Retrosheet files do not block the register", {
  root <- new_store(); srv <- fake_server(override = list("retrosheet" = 404L))
  res <- run(root, srv)
  expect_false(res$hard_stop); expect_equal(res$failed, 2L); expect_equal(res$ok, 16L)
  expect_equal(sum(grepl("chadwickbureau", srv$urls)), 16L)
})

# ---- backoff -----------------------------------------------------------------------

test_that("backoff doubles, adds jitter, caps, never drops below the pause; Retry-After rules", {
  expect_equal(sapply(1:6, backoff_delay, base = 4, ceiling = 60, jitter = j0), c(4, 8, 16, 32, 60, 60))
  expect_equal(backoff_delay(2, base = 4, jitter = function() 0.5), 8.5)
  expect_equal(backoff_delay(1, base = 0.5, jitter = j0, pause = 2), 2)
  expect_equal(backoff_delay(1, retry_after = "30", jitter = j0), 30)
  expect_equal(backoff_delay(1, retry_after = "1", jitter = j0, pause = 2), 2)
  expect_true(is.na(backoff_delay(1, ceiling = 120, retry_after = "900", jitter = j0)))
  expect_equal(backoff_delay(3, base = 4, retry_after = "Wed, 21 Oct 2015 07:28:00 GMT", jitter = j0), 16)
  expect_equal(backoff_delay(1, base = 4, retry_after = "-5", jitter = j0), 4)
})

test_that("a failed request is retried with backoff, then succeeds; retries count against the cap", {
  root <- new_store(); sl <- sleeps(); n <- 0L
  flaky <- function(u) { n <<- n + 1L
    if (n <= 2L) list(status = 503L, body = raw(0), error = NULL, retry_after = if (n == 2L) "7") else ok_resp(box_ok) }
  res <- run_fetch(root, one_plan(), http_get = flaky, sleep = sl$f, backoff_base = 4, jitter = j0, log = quiet)
  expect_equal(res$ok, 1L); expect_equal(res$sent, 3L); expect_equal(res$retries, 2L); expect_equal(sl$v, c(4, 7))
  n <- 0L
  res2 <- run_fetch(new_store(), one_plan(), http_get = flaky, sleep = quiet, cap = 2L, jitter = j0, log = quiet)
  expect_equal(res2$sent, 2L); expect_equal(res2$ok, 0L)
})

test_that("a Retry-After above the ceiling stops the run", {
  res <- run_fetch(new_store(), one_plan(), sleep = quiet, log = quiet,
                   http_get = function(u) list(status = 503L, body = raw(0), error = NULL, retry_after = "3600"))
  expect_true(res$hard_stop); expect_equal(res$sent, 1L); expect_match(res$stop_reason, "3600")
})

# ---- body checks ---------------------------------------------------------------------

test_that("bodies are checked per source and per file kind", {
  expect_null(validate_body("statsapi", charToRaw("{\"dates\":[1]}"), "raw/statsapi/study/t/schedule_2015.json"))
  expect_match(validate_body("statsapi", charToRaw("{\"teams\":{}}"), "raw/statsapi/study/t/schedule_2015.json"), "dates")
  expect_match(validate_body("statsapi", charToRaw("{\"dates\":[1]}"), "raw/statsapi/study/t/boxscore_1.json"), "teams")
  expect_match(validate_body("statsapi", charToRaw("{\"people\":[]}"), "raw/statsapi/study/t/people_ab12.json"), "empty")
  expect_null(validate_body("chadwick", charToRaw(paste0(paste(chadwick_file("0"), collapse = "\n"), "\n"))))
  expect_match(validate_body("chadwick", charToRaw(paste(chadwick_file("0"), collapse = "\n"))), "newline")   # cut off
  expect_match(validate_body("chadwick", charToRaw("a,b\n1,2\n")), "header")
  expect_match(validate_body("chadwick", charToRaw(paste0(reg_header, "\n"))), "no data")
  expect_match(validate_body("retrosheet", charToRaw("<html>")), "not a zip")
  expect_match(validate_body("retrosheet", charToRaw("PK\003\004garbage")), "central directory")
  skip_if_not(have_zip, "no zip tool")
  expect_null(validate_body("retrosheet", mk_zip(list("a.csv" = "x,y"))))
})

# ---- Stats API: per study only -------------------------------------------------------

test_that("the Stats API is reachable only through an approved, small study request", {
  expect_error(plan_statsapi_study(NULL), "study-request")
  req <- function(rows) { f <- tempfile(fileext = ".csv"); utils::write.csv(rows, f, row.names = FALSE); f }
  good <- data.frame(study = "home-adv", season = "2024", approval_issue = ISSUE,
                     endpoint = c("schedule?sportId=1&season=2024&gameType=R", "game/745000/boxscore",
                                  "people?personIds=1,2,3"))
  p <- plan_statsapi_study(req(good), approve = ok_approve)
  expect_equal(nrow(p), 3L)
  expect_equal(basename(p$rel_path)[1:2], c("schedule_2024.json", "boxscore_745000.json"))
  expect_true(all(startsWith(p$url, "https://statsapi.mlb.com/api/v1/")))
  expect_error(plan_statsapi_study(req(transform(good, approval_issue = "")), approve = ok_approve), "approval_issue")
  expect_error(plan_statsapi_study(req(transform(good, approval_issue = "approved")), approve = ok_approve), "approval_issue")
  expect_error(plan_statsapi_study(req(transform(good[1, ], endpoint = "game/1/playByPlay")), approve = ok_approve), "not allowed")
  expect_error(plan_statsapi_study(req(transform(good[1, ], endpoint = "../../x")), approve = ok_approve), "not allowed")
  big <- data.frame(study = "big", season = "2024", approval_issue = ISSUE,
                    endpoint = sprintf("game/%d/boxscore", 1:101))
  expect_error(plan_statsapi_study(req(big), approve = ok_approve), "limit is 100")
  expect_error(plan_statsapi_study(req(transform(good, study = "home-adv2"))), "network blocked")   # default checks GitHub
  root <- new_store(); srv <- fake_server()
  res <- run_backfill(root, integer(0), sources = "statsapi", study_request = req(good), http_get = srv$get,
                      sleep = quiet, log = quiet, approve = ok_approve)
  expect_equal(res$ok, 3L)
  sf <- study_files("home-adv", root = root); expect_equal(nrow(sf), 3L)
  expect_match(sf$origin[1], "^fetched; \"approve study home-adv [0-9a-f]{64}\" in ")
  expect_equal(read_manifest(root)$attribution[1], "Copyright test")
  expect_match(read_manifest(root)$origin[1], "^fetched; \"approve study home-adv [0-9a-f]{64}\" in kailot-harris/MLB-Analytics#999 https://")
})

# ---- run control -----------------------------------------------------------------------

test_that("should_stop (deadline, window) halts before the next request", {
  root <- new_store(); srv <- fake_server(); n <- 0L
  stopper <- function() { n <<- n + 1L; if (n > 2L) "deadline 00:45 reached" else NULL }
  res <- run(root, srv, should_stop = stopper)
  expect_equal(res$sent, 2L); expect_match(res$stop_reason, "deadline"); expect_false(res$hard_stop)
  t <- as.POSIXct("2026-12-18 23:00", tz = "")
  st <- make_should_stop(rs_deadline_at("00:45", t), clock = function() t)
  expect_null(st())
  t <- as.POSIXct("2026-12-19 00:50", tz = ""); expect_match(st(), "deadline")
  expect_equal(in_no_run_window(as.POSIXct("2026-12-18 02:10", tz = "")), "01:45-03:00")
  expect_equal(in_no_run_window(as.POSIXct("2026-12-18 18:44", tz = "")), "17:45-18:45")
  expect_null(in_no_run_window(as.POSIXct("2026-12-18 22:30", tz = "")))
  expect_null(in_no_run_window(as.POSIXct("2026-12-18 18:45", tz = "")))
})

test_that("--seasons parsing is strict", {
  expect_equal(parse_seasons("2015"), 2015L)
  expect_equal(parse_seasons("2012:2014"), 2012:2014)
  expect_equal(parse_seasons("2019,2015"), c(2015L, 2019L))
  expect_error(parse_seasons("system('x')"), "must look like")
  expect_error(parse_seasons("2011:2013"), "2012-2026")
})

test_that("the store lock admits one writer and takes over a stale lock", {
  root <- new_store()
  t1 <- rs_lock_acquire(root); expect_false(is.null(t1))
  expect_null(rs_lock_acquire(root))
  rs_lock_release(root, "someone-else"); expect_null(rs_lock_acquire(root))
  Sys.setFileTime(file.path(root, "mlb/.writer-lock"), Sys.time() - 7 * 3600)
  t2 <- rs_lock_acquire(root); expect_false(is.null(t2))
  rs_lock_release(root, t2); expect_false(dir.exists(file.path(root, "mlb/.writer-lock")))
})

test_that("a partial last manifest line is repaired; --verify refetches a corrupted file", {
  root <- new_store(); srv <- fake_server()
  run_backfill(root, integer(0), sources = "chadwick", http_get = srv$get, sleep = quiet, log = quiet)
  p <- manifest_path(root); con <- file(p, "ab"); writeBin(charToRaw("\"mlb\",\"chadwick\",\"al"), con); close(con)
  expect_true(repair_manifest(root)); expect_false(repair_manifest(root))
  expect_equal(nrow(read_manifest(root)), 16L)
  f <- file.path(root, "mlb/raw/chadwick/all/people-4.csv")
  b <- readBin(f, "raw", file.size(f)); b[3] <- as.raw(bitwXor(as.integer(b[3]), 1L)); writeBin(b, f)
  srv2 <- fake_server()
  run_backfill(root, integer(0), sources = "chadwick", verify = TRUE, http_get = srv2$get, sleep = quiet, log = quiet)
  expect_true(file.exists(paste0(f, ".corrupt"))); expect_equal(srv2$urls, "https://raw.githubusercontent.com/chadwickbureau/register/master/data/people-4.csv")
  expect_equal(length(manifest_done(root, read_manifest(root), verify = TRUE)), 16L)
})

test_that("the store root refuses any git checkout, ignored folders included", {
  skip_if(Sys.which("git") == "", "git not available")
  repo <- new_store()
  system2("git", c("-C", shQuote(repo), "init", "-q"), stdout = FALSE, stderr = FALSE)
  writeLines("ignored/", file.path(repo, ".gitignore"))
  expect_error(research_store_root(file.path(repo, "ignored", "store")), "inside a git checkout")
  expect_false(dir.exists(file.path(repo, "ignored")))           # checked before creating
  expect_error(research_store_root(file.path(repo, "ignored", "store"), create = TRUE), "inside a git checkout")
  expect_false(dir.exists(file.path(repo, "ignored")))
  expect_error(research_store_root(""), "FO_RESEARCH_STORE")
})

# ---- derived tables, loader and report ------------------------------------------------

test_that("Retrosheet derived tables, loader with provenance, and completeness", {
  skip_if_not(have_zip, "no zip tool")
  root <- new_store(); srv <- fake_server()
  run(root, srv)
  expect_equal(build_derived_season(root, 2015), "built")
  expect_equal(build_derived_season(root, 2015), "current")        # inputs unchanged: not rebuilt
  expect_equal(build_derived_season(root, 2016), "missing inputs")
  m <- read_manifest(root); z <- m[m$rel_path == "raw/retrosheet/2015/2015csvs.zip", ]
  good_sha <- z$sha256
  z$sha256 <- strrep("0", 64); append_manifest(root, as.list(z))   # manifest no longer matches the tables
  expect_error(load_research_store("schedule", 2015, root = root), "do not match")
  expect_error(build_derived_season(root, 2015), "differ from their manifest")   # nor the bytes on disk
  z$sha256 <- good_sha; append_manifest(root, as.list(z))
  expect_equal(build_derived_season(root, 2015), "current")
  mf <- rs_meta_path(root, 2015); m <- readRDS(mf); m$inputs[["script"]] <- "research_store/0.0.0"; saveRDS(m, mf)
  expect_equal(build_derived_season(root, 2015), "built")         # new script version: rebuilt
  pf <- tempfile(fileext = ".csv")
  sc <- load_research_store("schedule", 2015, root = root, provenance_file = pf)
  expect_equal(nrow(sc), 3L); expect_equal(sc$game_type, rep("R", 3)); expect_equal(sc$local_start, c("13:05", NA, "19:10"))   # blank time sorts as 19:00, as in history.R
  expect_equal(sc$home_team_id[1], 111L); expect_equal(sc$double_header, c("N", "Y", "Y"))
  prov <- utils::read.csv(pf)
  expect_equal(sum(prov$kind == "raw"), 17L)                   # 2015 archive + 16 register files
  expect_true(all(prov$origin[prov$kind == "raw"] == "fetched")); expect_true(all(prov$origin[prov$kind == "derived"] == "derived"))
  expect_true(all(nchar(prov$sha256) == 64L))
  pit <- load_research_store("pitching", 2015, root = root)
  expect_equal(pit$pitcher_id, c(101L, 101L))
  bat <- load_research_store("batting", 2015, root = root)
  a <- bat[bat$game_pk == sc$game_pk[1] & bat$retro_id == "b1", ]
  expect_equal(nrow(a), 1L); expect_equal(a$pa, 4); expect_equal(a$slot, 3L)   # slot change summed
  expect_equal(nrow(load_research_store("register", root = root)), 2L)   # b2 has no MLBAM id
  expect_error(load_research_store("schedule", c(2015, 2016, 2019), root = root), "2016, 2019")
  rep <- completeness_report(root, 2015:2016)
  expect_equal(rep$archive, c(TRUE, FALSE)); expect_equal(rep$games, c(3L, NA))
  expect_equal(rep$orphan_pitching_games[1], 1L); expect_equal(rep$orphan_batting_games[1], 1L)
  expect_equal(rep$team_regular_min[1], 3L); expect_equal(rep$team_regular_max[1], 3L)
  expect_equal(rep$dropped_games[1], "playoff:1"); expect_equal(rep$no_pitching_lines[1], 1L)
  expect_equal(rep$no_batting_lines[1], 0L); expect_equal(rep$duplicate_gids[1], 0L)
  expect_equal(rep$unmapped_player_lines[1], 1L); expect_equal(rep$register_files, c(16L, 16L))
})

# ---- review round 2 (N1-N7) -------------------------------------------------------------

cli <- function(args, ...) { out <- NULL; st <- NULL
  out <- utils::capture.output(st <- rs_cli(args, sleep = quiet, ...)); st }
at <- function(hhmm) function() as.POSIXct(paste("2026-12-18", hhmm), tz = "")

test_that("CLI exit codes: 3 in a no-run window, 6 when locked, 5 on a failed file, 0 when done", {
  skip_if_not(have_zip, "no zip tool")
  root <- new_store(); srv <- fake_server()
  expect_equal(cli(c("--seasons=2015"), http_get = srv$get, clock = at("02:10"), store = root), 3L)
  expect_equal(cli(c("--report-only"), http_get = srv$get, clock = at("18:00"), store = root), 3L)
  expect_length(srv$urls, 0L)
  expect_equal(cli(c("--nope"), http_get = srv$get, clock = at("22:00"), store = root), 1L)
  expect_equal(cli(c("--pause=1"), http_get = srv$get, clock = at("22:00"), store = root), 1L)
  t <- rs_lock_acquire(root)
  expect_equal(cli(c("--seasons=2015"), http_get = srv$get, clock = at("22:00"), store = root), 6L)
  rs_lock_release(root, t)
  srv5 <- fake_server(override = list("people-5.csv" = 404L))
  expect_equal(cli(c("--seasons=2015"), http_get = srv5$get, clock = at("22:00"), store = root), 5L)
  expect_false(dir.exists(file.path(root, "mlb/.writer-lock")))
  expect_equal(cli(c("--seasons=2015", "--report-only"), http_get = srv$get, clock = at("22:00"), store = root), 0L)
  rep <- utils::read.csv(file.path(root, "mlb/completeness.csv"))
  expect_true(rep$archive); expect_equal(rep$register_files, 15L)     # people-5 failed: not derived
})

test_that("an uncaught error ends the run with status 1 and releases the lock", {
  root <- new_store()
  st <- cli(c("--sources=chadwick"), http_get = function(u) stop("boom"), clock = at("22:00"), store = root)
  expect_equal(st, 1L)
  expect_false(dir.exists(file.path(root, "mlb/.writer-lock")))
  expect_false(is.null(rs_lock_acquire(root)))
})

test_that("bodies with NUL bytes are refused, never an error", {
  b <- c(charToRaw("key_person,key_mlbam,key_retro\n"), as.raw(0L), charToRaw("a,1,b\n"))
  expect_match(validate_body("chadwick", b), "NUL")
  expect_match(validate_body("statsapi", c(charToRaw("{\"dates\":[1]}"), as.raw(0L)), "x/schedule_2015.json"), "NUL")
  expect_equal(rs_attribution("statsapi", c(as.raw(0L), charToRaw("{\"copyright\":\"C\"}"))), "C")
  res <- run_fetch(new_store(), one_plan(), http_get = function(u) ok_raw(c(charToRaw("{"), as.raw(0L))),
                   sleep = quiet, log = quiet)
  expect_equal(res$failed, 1L)
})

test_that("the library itself enforces the pause and the cap", {
  expect_error(run_fetch(new_store(), one_plan(), http_get = function(u) stop("no"), pause = 0.5, log = quiet), "pause")
  expect_error(run_fetch(new_store(), one_plan(), http_get = function(u) stop("no"), cap = 201, log = quiet), "cap")
  expect_error(run_backfill(new_store(), 2015, pause = 0, http_get = function(u) stop("no"), log = quiet), "pause")
})

test_that("a 404 for this or last year's archive is 'not available yet', not a failure", {
  skip_if_not(have_zip, "no zip tool")
  root <- new_store(); srv <- fake_server()
  res <- run_backfill(root, 2026, sources = "retrosheet", http_get = srv$get, sleep = quiet, log = quiet, this_year = 2026L)
  expect_equal(res$failed, 0L); expect_equal(res$not_yet, 1L)
  f <- read_failed(root); f26 <- f[f$rel_path == "raw/retrosheet/2026/2026csvs.zip", ]
  expect_equal(f26$permanent, "FALSE"); expect_equal(f26$runs_failed, "0")
  expect_equal(completeness_report(root, 2026)$archive_failed, "404 not available yet")
  srv2 <- fake_server(); run_backfill(root, 2026, sources = "retrosheet", http_get = srv2$get, sleep = quiet, log = quiet, this_year = 2026L)
  expect_equal(sum(grepl("2026csvs", srv2$urls)), 1L)                   # asked again next run
})

test_that("Stats API study limits: ids per request, season", {
  req <- function(rows) { f <- tempfile(fileext = ".csv"); utils::write.csv(rows, f, row.names = FALSE); f }
  row <- function(...) data.frame(study = "s01", season = "2024", approval_issue = ISSUE, ..., stringsAsFactors = FALSE)
  pl <- function(f) plan_statsapi_study(f, approve = ok_approve)
  expect_error(pl(req(row(endpoint = paste0("people?personIds=", paste(1:51, collapse = ","))))), "more than 50")
  expect_equal(nrow(pl(req(row(endpoint = paste0("people?personIds=", paste(1:50, collapse = ",")))))), 1L)
  expect_error(pl(req(row(endpoint = "schedule?sportId=1&season=2023"))), "differs")
  expect_error(pl(req(transform(row(endpoint = "game/1/boxscore"), season = "1999"))), "2012-2026")
  expect_error(pl(req(rbind(row(endpoint = "game/1/boxscore"),
                            transform(row(endpoint = "game/2/boxscore"), approval_issue = "kailot-harris/x#2")))), "same approval_issue")
})

test_that("the approval check needs the owner's own line for this exact file; any doubt refuses", {
  issue <- list(number = 12L)
  com <- function(login, body) list(user = list(login = login), body = body, html_url = "https://github.com/c/1")
  gh <- function(comments) function(path) if (grepl("/comments", path)) comments else issue
  f <- tempfile(fileext = ".csv")
  utils::write.csv(data.frame(study = "home-adv", season = "2024", approval_issue = ISSUE, endpoint = "game/1/boxscore"),
                   f, row.names = FALSE)
  sha <- function(f) rs_read_request(f)$sha256
  line <- rs_approval_line("home-adv", sha(f))
  expect_match(line, "^approve study home-adv [0-9a-f]{64}$")
  expect_equal(sha(f), digest::digest(file = f, algo = "sha256"))
  ok <- function(body) real_check_approval(ISSUE, line, gh_api = gh(list(com("kailot-harris", body))))
  expect_match(ok(paste0("Looks right.\r\n  ", toupper(line), "  \nthanks")), "MLB-Analytics#999 https://github.com/c/1")
  expect_match(ok(paste0("```\n", line, "\n```")), "https://github.com/c/1")         # a code fence: the line itself is plain
  expect_error(ok(paste0("> ", line)), "no comment by")                             # a quoted line is refused
  expect_error(ok(paste0("`", line, "`")), "no comment by")                         # a backticked line is refused
  expect_error(ok(paste("I do not", line)), "no comment by")                        # negation: not the whole line
  expect_error(ok("approve study home-adv"), "no comment by")                       # no hash
  expect_error(ok(sub("home-adv", "home-adv2", line)), "no comment by")              # other study (prefix)
  expect_error(real_check_approval(ISSUE, sub("home-adv", "home-adv2", line),
                                   gh_api = gh(list(com("kailot-harris", line)))), "no comment by")
  cat("\n", file = f, append = TRUE)                                                # the file changed: new hash
  expect_false(identical(rs_approval_line("home-adv", sha(f)), line))
  expect_error(real_check_approval(ISSUE, line, gh_api = gh(list(com("someone-else", line)))), "no comment by")
  expect_error(real_check_approval(ISSUE, line, gh_api = gh(list())), "no comment by")
  expect_error(real_check_approval("someone/repo#1", line, gh_api = gh(list(com("someone", line)))),
               "repository of kailot-harris")
  expect_error(real_check_approval("kailot-harris/x", line, gh_api = gh(list())), "owner/repo#123")
  offline <- function(path) stop("gh api failed (offline)")
  expect_error(real_check_approval(ISSUE, line, gh_api = offline), "approval not verified")
  expect_error(real_check_approval(ISSUE, line, gh_api = function(path) list(message = "Not Found")), "not found")
})

test_that("plan_statsapi_study() with the real line check: wrong hash, changed file and extra columns refused", {
  issue <- list(number = 12L)
  gh <- function(body) function(path) if (grepl("/comments", path))
    list(list(user = list(login = "kailot-harris"), body = body, html_url = "https://github.com/c/2")) else issue
  f <- tempfile(fileext = ".csv")
  utils::write.csv(data.frame(study = "home-adv", season = "2024", approval_issue = ISSUE, endpoint = "game/1/boxscore"),
                   f, row.names = FALSE)
  line <- rs_approval_line("home-adv", digest::digest(file = f, algo = "sha256"))
  real <- function(body) function(issue, l) real_check_approval(issue, l, gh_api = gh(body))
  expect_match(plan_statsapi_study(f, approve = real(line))$origin, "https://github.com/c/2", fixed = TRUE)
  expect_error(plan_statsapi_study(f, approve = real(sub("[0-9a-f]$", "x", line))), "no comment by")   # wrong hash
  cat("\n", file = f, append = TRUE)
  expect_error(plan_statsapi_study(f, approve = real(line)), "no comment by")                         # changed file
  g <- tempfile(fileext = ".csv")
  utils::write.csv(data.frame(study = "home-adv", season = "2024", approval_issue = ISSUE, endpoint = "game/1/boxscore",
                              note = "x"), g, row.names = FALSE)
  expect_error(plan_statsapi_study(g, approve = ok_approve), "exactly the columns")
})

test_that("the CLI checks approval only after the window check, never under --report-only", {
  f <- tempfile(fileext = ".csv")
  utils::write.csv(data.frame(study = "home-adv", season = "2024", approval_issue = ISSUE, endpoint = "game/1/boxscore"),
                   f, row.names = FALSE)
  calls <- 0L; appr <- function(issue, line) { calls <<- calls + 1L; stop("refused") }
  out <- capture.output(st <- rs_cli(c("--sources=statsapi", paste0("--study-request=", f)), clock = at("02:00"),
                                     store = new_store(), approve = appr))
  expect_equal(st, 3L); expect_equal(calls, 0L)
  expect_true(any(grepl(rs_approval_line("home-adv", rs_read_request(f)$sha256), out, fixed = TRUE)))   # the line to post is printed
  root <- new_store()
  capture.output(st <- rs_cli(c("--sources=statsapi", paste0("--study-request=", f), "--report-only"),
                              clock = at("22:00"), store = root, approve = appr))
  expect_equal(st, 0L); expect_equal(calls, 0L)
})

test_that("a manifest from another version is refused, not appended to", {
  root <- new_store(); dir.create(file.path(root, "mlb"), recursive = TRUE)
  writeLines(c(paste(head(MANIFEST_COLS, -1), collapse = ","), paste(rep("x", length(MANIFEST_COLS) - 1), collapse = ",")),
             manifest_path(root))
  expect_error(read_manifest(root), "columns differ")
})

test_that("--verify still refetches a corrupted file when it cannot be moved aside", {
  root <- new_store(); srv <- fake_server()
  run_backfill(root, integer(0), sources = "chadwick", http_get = srv$get, sleep = quiet, log = quiet)
  f <- file.path(root, "mlb/raw/chadwick/all/people-4.csv")
  b <- readBin(f, "raw", file.size(f)); b[3] <- as.raw(bitwXor(as.integer(b[3]), 1L)); writeBin(b, f)
  dir.create(paste0(f, ".corrupt"))                                     # makes the move fail
  msgs <- character(0); srv2 <- fake_server()
  run_backfill(root, integer(0), sources = "chadwick", verify = TRUE, http_get = srv2$get, sleep = quiet,
               log = function(...) msgs <<- c(msgs, paste0(...)))
  expect_true(any(grepl("could NOT be moved", msgs))); expect_false(any(grepl("moved to .corrupt", msgs)))
  expect_equal(length(srv2$urls), 1L)
  expect_equal(length(manifest_done(root, read_manifest(root), verify = TRUE)), 16L)
})

test_that("a manifest left as manifest.csv.old by a killed replace is put back", {
  root <- new_store(); srv <- fake_server()
  run_backfill(root, integer(0), sources = "chadwick", http_get = srv$get, sleep = quiet, log = quiet)
  p <- manifest_path(root); file.rename(p, paste0(p, ".old"))
  expect_true(repair_manifest(root)); expect_equal(nrow(read_manifest(root)), 16L)
  expect_false(file.exists(paste0(p, ".old")))
})

# ---- review round 3 ----------------------------------------------------------------------

test_that("CLI exit codes 2 (hard stop) and 4 (derived tables not built)", {
  skip_if_not(have_zip, "no zip tool")
  srv <- fake_server(override = list("people-3.csv" = 429L))
  expect_equal(cli(c("--seasons=2015"), http_get = srv$get, clock = at("22:00"), store = new_store()), 2L)
  root <- new_store(); srv <- fake_server()
  bad_zip <- mk_zip(list("2015gameinfo.csv" = gameinfo, "2015batting.csv" = batting))   # no pitching file
  get <- function(u) if (grepl("2015csvs", u)) ok_raw(bad_zip) else srv$get(u)
  expect_equal(cli(c("--seasons=2015"), http_get = get, clock = at("22:00"), store = root), 4L)
  expect_false(dir.exists(file.path(root, "mlb/.writer-lock")))
})

test_that("building and the report are skipped once the clock enters a no-run window", {
  skip_if_not(have_zip, "no zip tool")
  root <- new_store(); srv <- fake_server()
  expect_equal(cli(c("--seasons=2015"), http_get = srv$get, clock = at("22:00"), store = root), 0L)
  unlink(file.path(root, "mlb/derived"), recursive = TRUE); unlink(file.path(root, "mlb/completeness.csv"))
  n <- 0L; clk <- function() { n <<- n + 1L; as.POSIXct(paste("2026-12-18", if (n <= 3L) "17:44" else "17:46"), tz = "") }
  expect_equal(cli(c("--seasons=2015", "--report-only"), clock = clk, store = root), 0L)
  expect_false(dir.exists(file.path(root, "mlb/derived/schedule")))
  expect_false(file.exists(file.path(root, "mlb/completeness.csv")))
  lg <- unlist(lapply(list.files(file.path(root, "mlb/logs"), "^run_", full.names = TRUE), readLines))
  expect_true(any(grepl("\\[STOP\\] no-run window 17:45-18:45", lg)))
})

test_that("rs_commit falls back to moving the old file aside, and puts it back if that fails", {
  d <- new_store(); dest <- file.path(d, "f.txt"); writeLines("OLD", dest)
  tmp <- file.path(d, "f.txt.part"); writeLines("NEW", tmp)
  calls <- 0L; flaky <- function(a, b) { calls <<- calls + 1L; if (calls == 1L) FALSE else file.rename(a, b) }
  rs_commit(tmp, dest, rename = flaky)
  expect_equal(readLines(dest), "NEW"); expect_false(file.exists(paste0(dest, ".old"))); expect_equal(calls, 3L)
  writeLines("NEWER", tmp); calls <- 0L
  fail23 <- function(a, b) { calls <<- calls + 1L; if (calls %in% c(1L, 3L)) FALSE else file.rename(a, b) }
  expect_error(rs_commit(tmp, dest, rename = fail23), "could not rename")
  expect_equal(readLines(dest), "NEW"); expect_false(file.exists(tmp))   # old file put back
})

# ---- seeding from a local copy (owner's option C) ------------------------------------------

mk_local_copy <- function() {
  src <- new_store(); srv <- fake_server()
  dir.create(file.path(src, "retrosheet")); dir.create(file.path(src, "chadwick"))
  writeBin(srv$get("https://www.retrosheet.org/downloads/biodata.zip")$body, file.path(src, "retrosheet/biodata.zip"))
  writeBin(srv$get("https://www.retrosheet.org/downloads/2015/2015csvs.zip")$body, file.path(src, "retrosheet/2015csvs.zip"))
  for (h in c(0:9, letters[1:6])) writeLines(chadwick_file(h), file.path(src, sprintf("chadwick/people-%s.csv", h)))
  src
}

test_that("seeding copies, validates and records the local copy, then builds tables; the source is untouched", {
  skip_if_not(have_zip, "no zip tool")
  src <- mk_local_copy(); root <- new_store()
  before <- tools::md5sum(list.files(src, recursive = TRUE, full.names = TRUE))
  st <- cli(c("--seasons=2015", paste0("--seed-from=", src)), http_get = function(u) stop("no network"),
            clock = at("22:00"), store = root)
  expect_equal(st, 0L)
  expect_equal(tools::md5sum(list.files(src, recursive = TRUE, full.names = TRUE)), before)   # read only
  man <- read_manifest(root)
  expect_equal(nrow(man), 18L); expect_true(all(grepl("^seeded .* from a local copy", man$origin)))
  expect_true(all(man$http_status == "")); expect_true(all(nchar(man$sha256) == 64L))
  f <- file.path(src, "chadwick/people-0.csv")
  expect_equal(man$fetched_at_utc[man$rel_path == "raw/chadwick/all/people-0.csv"],
               format(file.mtime(f), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
  pf <- tempfile(fileext = ".csv")
  expect_equal(nrow(load_research_store("schedule", 2015, root = root, provenance_file = pf)), 3L)
  pv <- utils::read.csv(pf, colClasses = "character")
  expect_true(all(grepl("^seeded .* from a local copy; fetched_at_utc is the source file's modification time$",
                        pv$origin[pv$kind == "raw"])))
  expect_equal(cli(c("--seasons=2015", paste0("--seed-from=", src)), clock = at("22:00"), store = root), 0L)  # nothing left
  expect_equal(nrow(read_manifest(root)), 18L)
  cat("x", file = file.path(root, "mlb/raw/chadwick/all/people-0.csv"), append = TRUE)   # a separate copy:
  expect_equal(tools::md5sum(list.files(src, recursive = TRUE, full.names = TRUE)), before)  # source unchanged
})

test_that("seeding refuses invalid or missing files and an overlapping store", {
  skip_if_not(have_zip, "no zip tool")
  src <- mk_local_copy(); root <- new_store()
  writeBin(charToRaw("<html>"), file.path(src, "retrosheet/2015csvs.zip"))
  unlink(file.path(src, "chadwick/people-7.csv"))
  res <- seed_from_local(root, src, 2015, log = quiet)
  expect_equal(res$ok, 16L); expect_equal(res$failed, 2L)
  expect_false(file.exists(file.path(root, "mlb/raw/retrosheet/2015/2015csvs.zip")))
  expect_error(seed_from_local(root, file.path(root, "mlb"), 2015, log = quiet), "overlap")
  good <- tempfile(fileext = ".csv")
  utils::write.csv(data.frame(study = "home-adv", season = "2024", approval_issue = ISSUE, endpoint = "game/1/boxscore"),
                   good, row.names = FALSE)
  expect_equal(cli(c("--sources=retrosheet,statsapi", paste0("--study-request=", good)), clock = at("02:00"), store = root), 3L)
  expect_equal(cli(c(paste0("--seed-from=", src), "--sources=statsapi", paste0("--study-request=", good)),
                   clock = at("22:00"), store = root), 1L)                     # an otherwise valid request: refused for the seed rule
  expect_equal(cli(c(paste0("--seed-from=", src), "--verify"), clock = at("22:00"), store = root), 1L)
  expect_equal(cli(c(paste0("--seed-from=", src), "--report-only"), clock = at("22:00"), store = root), 1L)
})
