# ==============================================================================
# tools/research_store/store.R -- kailot-harris/MLB-Analytics#308 research data store, MLB sport file
#
# Library only (defines functions, runs nothing). Sources the sport-neutral core
# (tools/research_store/core.R, kailot-harris/MLB-Analytics#312) first, then defines what the
# core's interface asks of a sport (RS_SPORT_INTERFACE) and the MLB parts:
# planners, validation, conversion, loader and completeness report, for the store
# described in docs/research/research_store.md.
# History comes from Retrosheet plus the Chadwick register. The MLB Stats API is
# per-study only (an owner-approved request file of at most 100 requests): its
# notice permits only individual, non-commercial, non-bulk use.
#
# Not sourced by the daily pipeline, the site build or any scheduled entrypoint.
# Needs: jsonlite, digest, curl (curl only for real HTTP; tests inject a fake).
#
# Writes go only under the store root (FO_RESEARCH_STORE), never into cache/,
# data/ or web/public/data/, so R/atomic_write.R (which loads with config.R) is
# not used. Raw files, derived tables, failed.csv, completeness.csv and
# last_run.json are written to a temp file and renamed (rs_commit). Not atomic:
# manifest.csv lines (one append each; a partial last line is repaired at the
# next start), the run log, the lock's owner.txt and a study's provenance_file.
# ==============================================================================

# The core is the core.R beside this file, never another checkout's. This file
# must be read with source("<path>/store.R"): the innermost source() call must
# be reading a file named store.R, and core.R must sit in the same folder;
# anything else stops here.
.rs_core_file <- local({
  f <- NULL
  for (i in rev(seq_len(sys.nframe()))) { o <- sys.frame(i)$ofile; if (is.character(o)) { f <- o; break } }
  if (is.null(f) || !identical(basename(f), "store.R"))
    stop("tools/research_store/store.R must be loaded with source(\"<path>/store.R\"), so it can load the ",
         "core.R beside it", call. = FALSE)
  core <- file.path(dirname(normalizePath(f, winslash = "/")), "core.R")
  if (!file.exists(core)) stop("research store core not found beside store.R: ", core, call. = FALSE)
  core
})
source(.rs_core_file, local = environment())
rm(.rs_core_file)

RS_SPORT <- "mlb"

RS_SCRIPT_VERSION <- "research_store/2.3.0"
RS_USER_AGENT <- paste0(
  "front-office-research-store/2.3 (historical research data, paced; ",
  "https://github.com/kailot-harris/MLB-Analytics/issues/308)")
RS_STATSAPI <- "https://statsapi.mlb.com/api/v1"
RS_ALLOWED_HOSTS <- c("statsapi.mlb.com", "www.retrosheet.org", "raw.githubusercontent.com")

RS_ATTRIBUTION <- list(
  statsapi = paste(
    "Data from the MLB Stats API (statsapi.mlb.com), copyright MLB Advanced Media, L.P.;",
    "use subject to the terms at http://gdx.mlb.com/components/copyright.txt"),
  retrosheet = paste(
    "The information used here was obtained free of charge from and is copyrighted",
    "by Retrosheet. Interested parties may contact Retrosheet at \"www.retrosheet.org\"."),
  chadwick = paste(
    "Chadwick Baseball Bureau register (github.com/chadwickbureau/register),",
    "Open Data Commons Attribution License (ODC-By)")   # version not stated: licence text not yet read
)

# ---- plan -----------------------------------------------------------------------

# Retrosheet: the biographical file plus one parsed-CSV archive per season.
plan_retrosheet <- function(seasons, settled) {
  rel <- c(rs_rel("retrosheet", "all", "biodata.zip"),
           rs_rel("retrosheet", seasons, sprintf("%dcsvs.zip", seasons)))
  url <- c("https://www.retrosheet.org/downloads/biodata.zip",
           sprintf("https://www.retrosheet.org/downloads/%d/%dcsvs.zip", seasons, seasons))
  keep <- !rel %in% settled
  if (!any(keep)) return(NULL)
  data.frame(source = "retrosheet", season = c("all", seasons)[keep], rel_path = rel[keep], url = url[keep],
             origin = "fetched", stringsAsFactors = FALSE)
}

# Chadwick register: 16 people files (Retrosheet id <-> MLBAM id, birth dates).
plan_chadwick <- function(settled) {
  h <- c(0:9, letters[1:6])
  rel <- rs_rel("chadwick", "all", sprintf("people-%s.csv", h))
  url <- sprintf("https://raw.githubusercontent.com/chadwickbureau/register/master/data/people-%s.csv", h)
  keep <- !rel %in% settled
  if (!any(keep)) return(NULL)
  data.frame(source = "chadwick", season = "all", rel_path = rel[keep], url = url[keep],
             origin = "fetched", stringsAsFactors = FALSE)
}

# MLB Stats API, per study only. The MLB notice at gdx.mlb.com/components/copyright.txt
# permits "Only individual, non-commercial, non-bulk use of the Materials", so
# there is no Stats API backfill. A study supplies a request file (CSV) with
# columns study, season, endpoint, approval_issue; endpoint is one of
#   schedule?sportId=1&season=YYYY[&gameType=...][&hydrate=...]
#   game/<gamePk>/boxscore
#   people?personIds=<id>[,<id>...]
# At most RS_STUDY_MAX_REQUESTS rows and RS_STUDY_MAX_IDS ids per people request;
# season must be 2012-2026 (and equal the schedule's season). approval_issue
# (one value, "owner/repo#N") must name an issue in a repository of
# RS_APPROVAL_OWNER carrying a comment by that account with a line reading
# exactly "approve study <study> <SHA-256 of the request file's bytes, 64 hex>"
# (rs_approval_line()); `approve` checks it (rs_check_approval_gh: GitHub,
# through the gh CLI; offline or any error refuses). The check is called by
# run_backfill(), after the no-run-window check; R callers can pass another
# `approve` or call run_fetch() with a plan of their own (a library, not a lock). Nothing limits the number of
# study files or the total across studies. Files land under raw/statsapi/study/<study>/.
RS_STUDY_MAX_REQUESTS <- 100L
RS_STUDY_MAX_IDS <- 50L

# A request file, read once: its bytes are hashed and the same bytes parsed.
rs_read_request <- function(request_file)
  rs_read_request_bytes(request_file, "statsapi needs --study-request=<file>: the Stats API is per-study only (non-bulk)")

RS_STUDY_ENDPOINT <- c(
  schedule = "^schedule\\?sportId=1&season=(20[0-9]{2})(&gameType=[A-Z,]+)?(&hydrate=[a-z,]+)?$",
  boxscore = "^game/([0-9]+)/boxscore$",
  people   = "^people\\?personIds=([0-9]+(,[0-9]+)*)$")

plan_statsapi_study <- function(request_file, settled = character(0), approve = rs_check_approval_gh) {
  req <- rs_read_request(request_file); r <- req$rows
  need <- c("study", "season", "endpoint", "approval_issue")
  if (!setequal(names(r), need) || length(names(r)) != length(need))
    stop("study request needs exactly the columns ", paste(need, collapse = ", "), call. = FALSE)
  if (!nrow(r)) stop("study request is empty", call. = FALSE)
  if (nrow(r) > RS_STUDY_MAX_REQUESTS)
    stop(sprintf("study request has %d rows; the limit is %d", nrow(r), RS_STUDY_MAX_REQUESTS), call. = FALSE)
  if (length(unique(r$study)) != 1L || !grepl("^[a-z0-9][a-z0-9_-]{2,40}$", r$study[1]))
    stop("study request must name one study (lower case, digits, - or _)", call. = FALSE)
  if (length(unique(r$approval_issue)) != 1L || !grepl("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#[0-9]+$", r$approval_issue[1]))
    stop("every row needs the same approval_issue, written owner/repo#123", call. = FALSE)
  if (any(!grepl("^20[0-9]{2}$", r$season)) || any(as.integer(r$season) < 2012L | as.integer(r$season) > 2026L))
    stop("every row needs season 2012-2026", call. = FALSE)
  if (any(duplicated(r$endpoint))) stop("study request repeats an endpoint", call. = FALSE)
  kind <- vapply(r$endpoint, function(e) {
    k <- names(RS_STUDY_ENDPOINT)[vapply(RS_STUDY_ENDPOINT, grepl, TRUE, x = e)]
    if (length(k) != 1L) stop("endpoint not allowed: ", e, call. = FALSE)
    k
  }, "")
  sch <- kind == "schedule"
  if (any(sub(RS_STUDY_ENDPOINT[["schedule"]], "\\1", r$endpoint[sch]) != r$season[sch]))
    stop("a schedule row's season differs from the season in its endpoint", call. = FALSE)
  ids <- lengths(strsplit(sub(RS_STUDY_ENDPOINT[["people"]], "\\1", r$endpoint[kind == "people"]), ",", fixed = TRUE))
  if (any(ids > RS_STUDY_MAX_IDS))
    stop(sprintf("a people request names more than %d ids", RS_STUDY_MAX_IDS), call. = FALSE)
  file <- ifelse(kind == "schedule", sprintf("schedule_%s.json", sub(RS_STUDY_ENDPOINT[["schedule"]], "\\1", r$endpoint)),
          ifelse(kind == "boxscore", sprintf("boxscore_%s.json", sub(RS_STUDY_ENDPOINT[["boxscore"]], "\\1", r$endpoint)),
                 sprintf("people_%s.json", substr(digest::digest(r$endpoint, algo = "sha256", serialize = FALSE), 1, 12))))
  if (any(duplicated(file))) stop("study request has two endpoints mapping to one file", call. = FALSE)
  rel <- file.path("raw", "statsapi", "study", r$study[1], file)
  keep <- !rel %in% settled
  if (!any(keep)) return(NULL)
  line <- rs_approval_line(r$study[1], req$sha256)
  ok <- approve(r$approval_issue[1], line)
  data.frame(source = "statsapi", season = r$season[keep], rel_path = rel[keep],
             url = paste0(RS_STATSAPI, "/", r$endpoint[keep]),
             origin = paste0("fetched; \"", line, "\" in ", ok), stringsAsFactors = FALSE)
}

# ---- validation of a response -------------------------------------------------------

# NULL when the body is what this request should return; otherwise the reason.
# A 200 carrying an error payload fails here (it lacks the expected key).
validate_body <- function(source, body, rel_path = "") {
  if (!length(body)) return("empty body")
  if (source %in% c("statsapi", "chadwick") && any(body == as.raw(0L))) return("body has NUL bytes")
  if (source == "statsapi") {
    j <- tryCatch(jsonlite::parse_json(rs_raw_text(body)), error = function(e) NULL)
    if (is.null(j)) return("body is not JSON")
    key <- if (grepl("/schedule_[0-9]{4}\\.json$", rel_path)) "dates"
           else if (grepl("/boxscore_[0-9]+\\.json$", rel_path)) "teams"
           else if (grepl("/people_[0-9a-f]+\\.json$", rel_path)) "people" else NULL
    if (!is.null(key) && is.null(j[[key]])) return(sprintf("JSON lacks '%s'", key))
    if (identical(key, "teams") && (is.null(j$teams$home) || is.null(j$teams$away))) return("boxscore lacks home/away")
    if (identical(key, "dates") && !length(j$dates)) return("schedule has no dates")
    if (identical(key, "people") && !length(j$people)) return("people list is empty")
    return(NULL)
  }
  if (source == "retrosheet") {
    if (!identical(body[1:2], charToRaw("PK"))) return("body is not a zip")
    tmp <- tempfile(fileext = ".zip"); on.exit(unlink(tmp)); writeBin(body, tmp)
    lst <- tryCatch(utils::unzip(tmp, list = TRUE), error = function(e) NULL, warning = function(w) NULL)
    if (is.null(lst) || !nrow(lst)) return("zip has no readable central directory")
    return(NULL)
  }
  if (source == "chadwick") {
    # Whole body: the header, a final newline (a download cut mid-line has none),
    # and every row parsed with a key_person. A cut exactly at a line end passes.
    if (body[length(body)] != as.raw(10L)) return("register file does not end with a newline (cut off?)")
    x <- tryCatch(utils::read.csv(text = rs_raw_text(body), colClasses = "character", na.strings = ""),
                  error = function(e) NULL, warning = function(w) NULL)
    if (is.null(x)) return("register file does not parse as CSV")
    if (!all(c("key_person", "key_mlbam", "key_retro") %in% names(x))) return("register header not recognised")
    if (!nrow(x)) return("register file has no data rows")
    if (anyNA(x$key_person)) return("register file has rows without key_person")
    return(NULL)
  }
  "unknown source"
}

rs_attribution <- function(source, body) {
  if (source == "statsapi") {
    m <- tryCatch({
      txt <- rs_raw_text(body[seq_len(min(length(body), 4000L))])
      regmatches(txt, regexpr('"copyright"\\s*:\\s*"[^"]*"', txt, useBytes = TRUE))
    }, error = function(e) character(0))
    if (length(m)) return(sub('^"copyright"\\s*:\\s*"', "", sub('"$', "", m, useBytes = TRUE), useBytes = TRUE))
  }
  RS_ATTRIBUTION[[source]]
}

# A 404 for a Retrosheet season archive of this year or last year means "not
# published yet": recorded, retried next run, never made permanent, not a failure.
rs_not_yet <- function(p, status, this_year) {
  identical(as.integer(status), 404L) && p$source == "retrosheet" && grepl("^[0-9]{4}$", p$season) &&
    as.integer(p$season) >= this_year - 1L
}

# Strict --seasons parser: "2015", "2012:2026" or "2012,2015,2019"; 2012-2026 only.
parse_seasons <- function(x) {
  x <- gsub("\\s", "", x)
  s <- if (grepl("^[0-9]{4}:[0-9]{4}$", x)) { r <- as.integer(strsplit(x, ":")[[1]]); seq(r[1], r[2]) }
       else if (grepl("^[0-9]{4}(,[0-9]{4})*$", x)) as.integer(strsplit(x, ",")[[1]])
       else stop("--seasons must look like 2015, 2012:2026 or 2012,2015; got ", x, call. = FALSE)
  if (!length(s) || any(s < 2012L | s > 2026L)) stop("--seasons must be within 2012-2026", call. = FALSE)
  sort(unique(s))
}

# Plans and fetches every requested source in turn. Sources are independent: a
# failed file in one source is recorded and skipped and the run goes on. Only a
# hard stop, the cap, or should_stop() ends the run early. "statsapi" needs
# `study_request` (see plan_statsapi_study()).
run_backfill <- function(root, seasons = 2012:2025, sources = c("retrosheet", "chadwick"), cap = 200L,
                         pause = RS_MIN_PAUSE, max_consec_errors = 5L, http_get = http_get_curl, sleep = Sys.sleep,
                         sport = "mlb", max_retries = 3L, jitter = function() stats::runif(1, 0, 1),
                         should_stop = function() NULL, verify = FALSE, study_request = NULL,
                         this_year = as.integer(format(Sys.Date(), "%Y")), approve = rs_check_approval_gh,
                         log = function(...) cat(..., "\n", sep = "")) {
  rs_check_limits(pause, cap)
  total <- list(sent = 0L, ok = 0L, failed = 0L, retries = 0L, bytes = 0, not_yet = 0L,
                stop_reason = "nothing left to fetch", hard_stop = FALSE, halted = FALSE, planned = 0L)
  bad <- character(0)
  if (verify) {
    # A file whose SHA-256 no longer matches its manifest line is moved aside to
    # <file>.corrupt (kept, not deleted) and refetched. If the move fails, the
    # file stays but is still refetched (it is kept out of the settled list).
    # Only files this run would fetch are checked, so nothing is moved aside
    # without being fetched again in the same run.
    scope <- c(if ("retrosheet" %in% sources) plan_retrosheet(seasons, character(0))$rel_path,
               if ("chadwick" %in% sources) plan_chadwick(character(0))$rel_path,
               if ("statsapi" %in% sources)   # scope only: the approval is checked once, below
                 plan_statsapi_study(study_request, approve = function(issue, line) "")$rel_path)
    man <- read_manifest(root, sport)
    man <- man[man$rel_path %in% scope, , drop = FALSE]
    bad <- setdiff(manifest_done(root, man, sport), manifest_done(root, man, sport, verify = TRUE))
    for (b in bad) {
      f <- file.path(rs_sport_dir(root, sport), b)
      if (isTRUE(suppressWarnings(file.rename(f, paste0(f, ".corrupt"))))) log("[WARN] --verify: ", b, " failed SHA-256; moved to .corrupt, will be refetched")
      else log("[WARN] --verify: ", b, " failed SHA-256; could NOT be moved aside; will be refetched over it")
    }
  }
  settled <- function() setdiff(c(manifest_done(root, read_manifest(root, sport), sport), permanent_failures(root, sport)), bad)
  first <- TRUE
  fetch <- function(plan) {   # TRUE = keep going
    if (is.null(plan) || !nrow(plan)) return(TRUE)
    total$planned <<- total$planned + nrow(plan)
    res <- run_fetch(root, plan, http_get, sleep, pause, cap - total$sent, max_consec_errors, sport,
                     max_retries = max_retries, jitter = jitter, should_stop = should_stop,
                     first_request = first, this_year = this_year, log = log)
    if (res$sent > 0L) first <<- FALSE
    for (k in c("sent", "ok", "failed", "retries", "bytes", "not_yet")) total[[k]] <<- total[[k]] + res[[k]]
    if (res$hard_stop || res$halted) {
      total$stop_reason <<- res$stop_reason; total$hard_stop <<- res$hard_stop; total$halted <<- res$halted
      return(FALSE)
    }
    TRUE
  }
  if ("retrosheet" %in% sources && !fetch(plan_retrosheet(seasons, settled()))) return(total)
  if ("chadwick" %in% sources && !fetch(plan_chadwick(settled()))) return(total)
  if ("statsapi" %in% sources && !fetch(plan_statsapi_study(study_request, settled(), approve = approve))) return(total)
  total
}

# ---- seeding from a local copy (owner's option C) ----------------------------------------

# Where a raw file sits in a local copy laid out like tools/model_upgrade's
# cache: <src>/retrosheet/biodata.zip, <src>/retrosheet/<YYYY>csvs.zip,
# <src>/chadwick/people-<h>.csv.
rs_seed_source_path <- function(src, p) file.path(src, p$source, basename(p$rel_path))

# Copies the planned Retrosheet and Chadwick files from a local copy into the
# store. The folder checks (rs_seed_source_dir) and the copy loop (rs_seed_copy:
# read the bytes, validate_body() as for a fetched file, .part and rename,
# manifest line with origin "seeded ... from a local copy") are in core.R.
# Files the manifest already holds are skipped. No network request is made.
seed_from_local <- function(root, src, seasons = 2012:2025, sources = c("retrosheet", "chadwick"), sport = "mlb",
                            should_stop = function() NULL, log = function(...) cat(..., "\n", sep = "")) {
  srcn <- rs_seed_source_dir(root, src)
  if (!all(sources %in% c("retrosheet", "chadwick"))) stop("only retrosheet and chadwick files can be seeded", call. = FALSE)
  settled <- manifest_done(root, read_manifest(root, sport), sport)
  plan <- rbind(if ("retrosheet" %in% sources) plan_retrosheet(seasons, settled),
                if ("chadwick" %in% sources) plan_chadwick(settled))
  rs_seed_copy(root, srcn, plan, sport, should_stop, log)
}

# ---- derived tables from Retrosheet (re-runnable; reads raw only) ----------------------

# Retrosheet franchise code -> MLB Stats API team id, and game types; copied from
# tools/model_upgrade/history.R (SB-8c), which this file does not source.
RS_TEAM_ID <- c(ANA = 108L, ARI = 109L, ATL = 144L, BAL = 110L, BOS = 111L, CHA = 145L,
                CHN = 112L, CIN = 113L, CLE = 114L, COL = 115L, DET = 116L, HOU = 117L,
                KCA = 118L, LAN = 119L, MIA = 146L, FLO = 146L, MIL = 158L, MIN = 142L,
                NYA = 147L, NYN = 121L, OAK = 133L, ATH = 133L, PHI = 143L, PIT = 134L,
                SDN = 135L, SEA = 136L, SFN = 137L, SLN = 138L, TBA = 139L, TEX = 140L,
                TOR = 141L, WAS = 120L)
# As in history.R, other Retrosheet game types are dropped: "playoff" (tiebreaker
# games, e.g. one in 2013 and two in 2018) and "allstar". The completeness
# report counts what was dropped per season.
RS_GAME_TYPE <- c(regular = "R", wildcard = "F", divisionseries = "D", lcs = "L", worldseries = "W")

# Chadwick register from the raw people files: one row per person with an MLBAM id.
build_register <- function(root, sport = "mlb") {
  fs <- file.path(rs_sport_dir(root, sport), rs_rel("chadwick", "all", sprintf("people-%s.csv", c(0:9, letters[1:6]))))
  if (!all(file.exists(fs))) stop("Chadwick register incomplete in the store (", sum(file.exists(fs)), "/16 files)")
  cols <- c("key_mlbam", "key_retro", "birth_year", "birth_month", "birth_day", "mlb_played_last")
  reg <- do.call(rbind, lapply(fs, function(f) {
    x <- utils::read.csv(f, colClasses = "character", na.strings = "")
    miss <- setdiff(cols, names(x)); if (length(miss)) stop(basename(f), " lacks ", paste(miss, collapse = ", "))
    x[!is.na(x$key_mlbam) & !is.na(x$key_retro), cols]
  }))
  data.frame(mlbam = as.integer(reg$key_mlbam), retro = reg$key_retro,
             birth = as.Date(sprintf("%s-%s-%s", reg$birth_year, ifelse(is.na(reg$birth_month), "7", reg$birth_month),
                                     ifelse(is.na(reg$birth_day), "1", reg$birth_day)), format = "%Y-%m-%d"),
             mlb_played_last = suppressWarnings(as.integer(reg$mlb_played_last)), stringsAsFactors = FALSE)
}

rs_time24 <- function(t) {
  t <- toupper(trimws(t)); out <- rep(NA_character_, length(t))
  ok <- !is.na(t) & grepl("^[0-9]{1,2}:[0-9]{2}(AM|PM)$", t)
  hm <- strsplit(sub("(AM|PM)$", "", t[ok]), ":")
  h <- as.integer(vapply(hm, `[`, "", 1)) %% 12L + ifelse(grepl("PM$", t[ok]), 12L, 0L)
  out[ok] <- sprintf("%02d:%s", h, vapply(hm, `[`, "", 2))
  out
}

# One season from <season>gameinfo.csv / pitching.csv / batting.csv (inside the
# raw zip) into schedule / pitching / batting, the columns the SB-8 tables use.
# game_pk is a surrogate (season * 100000 + order), ordered exactly as
# history.R orders it (date, start time, game number, game id), so the same
# Retrosheet file gives the same game_pk in both; it is NOT the MLB gamePk.
# retro_gid is the Retrosheet game id. Player ids are MLBAM ids via the register
# (NA if unmapped). `source_types` counts every game type in gameinfo.csv.
convert_retrosheet_season <- function(dir, season, reg) {
  rd <- function(x) {
    f <- file.path(dir, sprintf("%d%s.csv", season, x))
    if (!file.exists(f)) stop("Retrosheet archive for ", season, " lacks ", basename(f))
    utils::read.csv(f, colClasses = "character", na.strings = "")
  }
  gi <- rd("gameinfo")
  source_types <- table(gi$gametype)
  all_gid <- gi$gid
  gi <- gi[gi$gametype %in% names(RS_GAME_TYPE), , drop = FALSE]
  bad <- setdiff(c(gi$hometeam, gi$visteam), names(RS_TEAM_ID))
  if (length(bad)) stop("unmapped team code(s) in ", season, ": ", paste(bad, collapse = ", "))
  date <- as.Date(gi$date, "%Y%m%d")
  t24 <- rs_time24(gi$starttime)
  start <- paste0(format(date), "T", ifelse(is.na(t24), "19:00", t24), ":00")   # history.R's default for a blank time
  ord <- order(date, start, as.integer(gi$number), gi$gid)
  gi <- gi[ord, ]; date <- date[ord]
  pk <- season * 100000L + seq_len(nrow(gi)); pk_of <- setNames(pk, gi$gid)
  sched <- data.frame(
    game_pk = pk, retro_gid = gi$gid, season = as.integer(season), game_type = unname(RS_GAME_TYPE[gi$gametype]),
    official_date = format(date), local_start = rs_time24(gi$starttime), status = "Final",
    double_header = ifelse(gi$number == "0", "N", "Y"), game_number = pmax(1L, as.integer(gi$number)),
    home_team_id = unname(RS_TEAM_ID[gi$hometeam]), away_team_id = unname(RS_TEAM_ID[gi$visteam]),
    home_team = gi$hometeam, away_team = gi$visteam,
    home_score = as.integer(gi$hruns), away_score = as.integer(gi$vruns), stringsAsFactors = FALSE)
  idmap <- setNames(reg$mlbam, reg$retro)
  num <- function(x) suppressWarnings(as.numeric(x))
  pt <- rd("pitching")
  orphan_pitching <- length(setdiff(unique(pt$gid), all_gid))   # games with lines but no gameinfo row
  pt <- pt[pt$gid %in% gi$gid & pt$stattype == "value", , drop = FALSE]
  pitching <- data.frame(
    game_pk = unname(pk_of[pt$gid]), side = ifelse(pt$vishome == "h", "home", "away"),
    team_id = unname(RS_TEAM_ID[pt$team]), pitcher_id = unname(idmap[pt$id]), retro_id = pt$id,
    appearance = as.integer(pt$p_seq), outs = num(pt$p_ipouts), k = num(pt$p_k), bb = num(pt$p_w),
    hbp = num(pt$p_hbp), h = num(pt$p_h), r = num(pt$p_r), er = num(pt$p_er), hr = num(pt$p_hr),
    bf = num(pt$p_bfp), stringsAsFactors = FALSE)
  pitching <- pitching[order(pitching$game_pk, pitching$side, pitching$appearance), , drop = FALSE]
  bt <- rd("batting")
  orphan_batting <- length(setdiff(unique(bt$gid), all_gid))
  bt <- bt[bt$gid %in% gi$gid & bt$stattype == "value", , drop = FALSE]
  batting <- data.frame(
    game_pk = unname(pk_of[bt$gid]), side = ifelse(bt$vishome == "h", "home", "away"),
    team_id = unname(RS_TEAM_ID[bt$team]), batter_id = unname(idmap[bt$id]), retro_id = bt$id,
    slot = ifelse(bt$b_seq == "1", as.integer(bt$b_lp), NA_integer_),
    pa = num(bt$b_pa), ab = num(bt$b_ab), h = num(bt$b_h), d2 = num(bt$b_d), d3 = num(bt$b_t),
    hr = num(bt$b_hr), bb = num(bt$b_w), hbp = num(bt$b_hbp), sf = num(bt$b_sf), so = num(bt$b_k),
    stringsAsFactors = FALSE)
  # A batter who changes lineup slot appears more than once; sum to one row per game.
  key <- paste(batting$game_pk, batting$side, batting$retro_id)
  first <- !duplicated(key)
  stat <- c("pa", "ab", "h", "d2", "d3", "hr", "bb", "hbp", "sf", "so")
  agg <- rowsum(as.matrix(batting[stat]), key, reorder = FALSE)
  bt1 <- batting[first, , drop = FALSE]; bt1[stat] <- agg[key[first], , drop = FALSE]
  st <- tapply(batting$slot, key, function(v) if (all(is.na(v))) NA_integer_ else min(v, na.rm = TRUE))
  bt1$slot <- as.integer(st[key[first]])
  rownames(bt1) <- NULL; rownames(pitching) <- NULL
  list(schedule = sched, pitching = pitching, batting = bt1,
       duplicate_gids = sum(duplicated(gi$gid)), source_types = c(source_types),
       orphan_pitching_games = orphan_pitching, orphan_batting_games = orphan_batting)
}


RS_REGISTER_REL <- rs_rel("chadwick", "all", sprintf("people-%s.csv", c(0:9, letters[1:6])))


# Builds derived/{schedule,pitching,batting}/<season>.rds and derived/register/all.rds
# from raw files only, when the season's zip and all 16 register files are held.
# Each build records its inputs' SHA-256 (and the script version) in
# derived/meta/<name>.rds; a table is rebuilt whenever those differ, so a
# refetched raw file or a new script version is never hidden by an old table.
# Returns "built", "current" or "missing inputs".
build_derived_season <- function(root, season, sport = "mlb") {
  done <- manifest_done(root, read_manifest(root, sport), sport)
  zip_rel <- rs_rel("retrosheet", season, sprintf("%dcsvs.zip", season))
  if (!zip_rel %in% done || !all(RS_REGISTER_REL %in% done)) return("missing inputs")
  reg_file <- file.path(rs_sport_dir(root, sport), "derived", "register", "all.rds")
  if (!rs_derived_current(root, "register", sport) || !file.exists(reg_file)) {
    reg_in <- c(rs_disk_hashes(root, RS_REGISTER_REL, sport), script = RS_SCRIPT_VERSION)
    rs_save_derived(root, "register", "all", build_register(root, sport), sport)
    rs_save_derived(root, "meta", "register", list(inputs = reg_in, built_at_utc = rs_now()), sport)
  }
  tbl <- file.path(rs_sport_dir(root, sport), "derived", c("schedule", "pitching", "batting"), paste0(season, ".rds"))
  if (rs_derived_current(root, season, sport) && all(file.exists(tbl))) return("current")
  s_in <- c(rs_disk_hashes(root, c(zip_rel, RS_REGISTER_REL), sport), script = RS_SCRIPT_VERSION)
  reg <- readRDS(reg_file)
  zip <- file.path(rs_sport_dir(root, sport), zip_rel)
  want <- sprintf("%d%s.csv", season, c("gameinfo", "pitching", "batting"))
  members <- utils::unzip(zip, list = TRUE)$Name
  members <- members[basename(members) %in% want]          # only the 3 files used, not plays.csv
  tmp <- tempfile("rs-unzip-"); dir.create(tmp); on.exit(unlink(tmp, recursive = TRUE))
  if (length(members)) utils::unzip(zip, files = members, exdir = tmp, junkpaths = TRUE)
  out <- convert_retrosheet_season(tmp, season, reg)
  for (nm in c("schedule", "pitching", "batting")) rs_save_derived(root, nm, season, out[[nm]], sport)
  rs_save_derived(root, "meta", season, list(inputs = s_in, source_types = out$source_types,
                                             orphan_pitching_games = out$orphan_pitching_games,
                                             orphan_batting_games = out$orphan_batting_games,
                                             built_at_utc = rs_now()), sport)
  "built"
}

# ---- loader for studies (read-only) ----------------------------------------------------

# Reads derived tables from the store. Never fetches. Stops naming every missing
# season, and every season whose tables no longer match their raw inputs (a raw
# file refetched since, or a newer script version): rebuild those first. table: "schedule", "pitching", "batting" (per season) or "register".
# The result carries attr "provenance": the derived files read, with SHA-256;
# `provenance_file` also writes the raw files behind them (path, sha256,
# fetched_at) to CSV, so a study can record exactly what it read.
load_research_store <- function(table, seasons = NULL, sport = "mlb", root = Sys.getenv("FO_RESEARCH_STORE"),
                                provenance_file = NULL) {
  root <- research_store_root(root)
  stopifnot(length(table) == 1L, table %in% c("schedule", "pitching", "batting", "register"))
  sd <- rs_sport_dir(root, sport)
  if (table == "register") {
    files <- file.path(sd, "derived", "register", "all.rds")
    if (!file.exists(files)) stop("research store has no Chadwick register yet; this loader never fetches.", call. = FALSE)
    if (!rs_derived_current(root, "register", sport))
      stop("the register table does not match its raw files; rebuild it (run_backfill.R --report-only).", call. = FALSE)
  } else {
    if (!length(seasons)) stop("name the seasons to load", call. = FALSE)
    files <- file.path(sd, "derived", table, paste0(seasons, ".rds"))
    miss <- seasons[!file.exists(files)]
    if (length(miss))
      stop(sprintf("research store has no %s %s for season(s) %s. The store is filled from Retrosheet ",
                   sport, table, paste(miss, collapse = ", ")),
           "(docs/research/research_store.md); this loader never fetches.", call. = FALSE)
    stale <- seasons[!vapply(seasons, function(s) rs_derived_current(root, s, sport), TRUE)]
    if (length(stale))
      stop(sprintf("%s tables for season(s) %s do not match their raw files; rebuild them ", table,
                   paste(stale, collapse = ", ")), "(run_backfill.R --report-only).", call. = FALSE)
  }
  out <- do.call(rbind, lapply(files, readRDS)); rownames(out) <- NULL
  prov <- data.frame(kind = "derived", file = sub(paste0("^", root, "/"), "", files),
                     sha256 = vapply(files, function(f) digest::digest(file = f, algo = "sha256"), ""),
                     fetched_at_utc = NA_character_, origin = "derived", stringsAsFactors = FALSE, row.names = NULL)
  attr(out, "provenance") <- prov
  if (!is.null(provenance_file)) {
    man <- read_manifest(root, sport)
    man <- man[!duplicated(man$rel_path, fromLast = TRUE), , drop = FALSE]
    use <- man$source == "chadwick" |
      (man$source == "retrosheet" & man$season %in% as.character(seasons))
    rawp <- data.frame(kind = "raw", file = file.path(sport, man$rel_path[use]), sha256 = man$sha256[use],
                       fetched_at_utc = man$fetched_at_utc[use], origin = man$origin[use], stringsAsFactors = FALSE)
    utils::write.csv(rbind(prov, rawp), provenance_file, row.names = FALSE)
  }
  out
}

# Paths and SHA-256 of one study's Stats API files (raw JSON, read-only).
study_files <- function(study, sport = "mlb", root = Sys.getenv("FO_RESEARCH_STORE")) {
  root <- research_store_root(root)
  man <- read_manifest(root, sport)
  man <- man[startsWith(man$rel_path, file.path("raw", "statsapi", "study", study, "")), , drop = FALSE]
  if (!nrow(man)) stop("research store has no files for study ", study, call. = FALSE)
  data.frame(path = file.path(rs_sport_dir(root, sport), man$rel_path), sha256 = man$sha256,
             url = man$url, fetched_at_utc = man$fetched_at_utc, origin = man$origin, stringsAsFactors = FALSE)
}

# ---- completeness report -----------------------------------------------------------

# One row per season: Retrosheet archive held / failed; games kept; regular
# season games; the fewest and most regular games (home plus away) of any team
# (informational: a team short of 162 usually means a game never made up); game
# types dropped; games with lines in pitching.csv or batting.csv but no
# gameinfo.csv row (orphans: they are left out of the tables); kept games
# without pitching or batting lines; duplicate Retrosheet game ids; player lines
# not mapped to an MLBAM id; whether the derived tables are current.
# No per-season count is typed in. NOTHING here can detect an archive published
# short, i.e. a game missing from all three files alike.
# "not available yet" below is the wording core.R's run_fetch() writes to
# failed.csv for rs_not_yet() files; change both together.
completeness_report <- function(root, seasons = 2012:2025, sport = "mlb") {
  sd <- rs_sport_dir(root, sport)
  done <- manifest_done(root, read_manifest(root, sport), sport)
  fl <- read_failed(root, sport)
  reg_files <- sum(RS_REGISTER_REL %in% done)
  do.call(rbind, lapply(seasons, function(s) {
    zip_rel <- rs_rel("retrosheet", s, sprintf("%dcsvs.zip", s))
    f <- fl[fl$rel_path == zip_rel, , drop = FALSE]
    built <- file.exists(file.path(sd, "derived", "schedule", paste0(s, ".rds"))) && rs_derived_current(root, s, sport)
    row <- data.frame(season = s, archive = zip_rel %in% done,
                      archive_failed = if (nrow(f)) paste0(f$last_status, if (f$permanent == "TRUE") " permanent"
                                                           else if (grepl("not available yet", f$reason)) " not available yet"
                                                           else " retrying") else "",
                      register_files = reg_files, derived = built, games = NA_integer_, regular_games = NA_integer_,
                      team_regular_min = NA_integer_, team_regular_max = NA_integer_, dropped_games = NA_character_,
                      orphan_pitching_games = NA_integer_, orphan_batting_games = NA_integer_,
                      no_pitching_lines = NA_integer_, no_batting_lines = NA_integer_, duplicate_gids = NA_integer_,
                      unmapped_player_lines = NA_integer_, stringsAsFactors = FALSE)
    meta <- rs_read_meta(root, s, sport)
    if (built && !is.null(meta)) {
      sc <- readRDS(file.path(sd, "derived", "schedule", paste0(s, ".rds")))
      pt <- readRDS(file.path(sd, "derived", "pitching", paste0(s, ".rds")))
      bt <- readRDS(file.path(sd, "derived", "batting", paste0(s, ".rds")))
      row$games <- nrow(sc); row$regular_games <- sum(sc$game_type == "R")
      st <- meta$source_types
      row$orphan_pitching_games <- as.integer(meta$orphan_pitching_games %||% NA)
      row$orphan_batting_games <- as.integer(meta$orphan_batting_games %||% NA)
      reg_g <- sc[sc$game_type == "R", , drop = FALSE]
      if (nrow(reg_g)) {
        tg <- table(c(reg_g$home_team_id, reg_g$away_team_id))
        row$team_regular_min <- as.integer(min(tg)); row$team_regular_max <- as.integer(max(tg))
      }
      dr <- st[!names(st) %in% names(RS_GAME_TYPE)]
      row$dropped_games <- if (length(dr)) paste(sprintf("%s:%d", names(dr), as.integer(dr)), collapse = ";") else ""
      row$no_pitching_lines <- sum(!sc$game_pk %in% pt$game_pk)
      row$no_batting_lines <- sum(!sc$game_pk %in% bt$game_pk)
      row$duplicate_gids <- sum(duplicated(sc$retro_gid))
      row$unmapped_player_lines <- sum(is.na(pt$pitcher_id)) + sum(is.na(bt$batter_id))
    }
    row
  }))
}

# Everything the core asks of a sport file is now defined.
rs_check_sport_interface()
