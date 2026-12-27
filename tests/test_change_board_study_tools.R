# ==============================================================================
# tests/test_change_board_study_tools.R - Change board study tools: guards and helpers
# (tools/change_board_study_lib.R, tools/change_board_study.R, tools/change_board_minutes_check.R,
# and the lock refusal of every tools/change_board*_*.R script that runs R)
#
# Runs no study. The two study scripts are started only in ways that must stop before any box
# score is read (HP_BOX_DIR points at an empty folder, CB_SYNTHETIC is unset), and the helpers
# run on a few made-up players.
# Usage: Rscript tests/test_change_board_study_tools.R
# ==============================================================================
f <- sub("^--file=", "", commandArgs(FALSE)[grepl("^--file=", commandArgs(FALSE))])
if (length(f) == 1L) setwd(file.path(dirname(normalizePath(f)), ".."))
passes <- 0L; failures <- 0L
ok <- function(label, cond) if (isTRUE(cond)) { passes <<- passes + 1L; cat("  PASS ", label, "\n") } else { failures <<- failures + 1L; cat("  FAIL ", label, "\n") }
err <- function(expr) tryCatch({ force(expr); "" }, error = conditionMessage)
source("R/hot_players.R"); source("R/change_board.R"); source("R/change_board_fields.R"); source("tools/change_board_study_lib.R")
R613 <- "docs/research/change_board_rules.json"; R620 <- "docs/research/change_board_stats_rules.json"

cat("\n[1] Rules\n")
old_rules <- Sys.getenv("CB_RULES_JSON", NA); Sys.unsetenv("CB_RULES_JSON")
ok("default rules file is #613's", identical(cbs_rules_path(), R613))
if (!is.na(old_rules)) Sys.setenv(CB_RULES_JSON = old_rules)
m613 <- err(cbs_read_rules(R613))
ok("the #613 rules are refused, naming pra and stl", grepl("pra, stl", m613) && grepl("does not define", m613))
r620 <- cbs_read_rules(R620)
ok("the #620 rules are read: name, seed, 33 views", identical(r620$name, "change_board_stats") && r620$seed == 620L && r620$views$count == 33L &&
   length(unlist(r620$views$stats)) * length(unlist(r620$views$windows)) == 33L)
ok("the #620 rules' stats are exactly CB_STATS, windows CB_WINDOWS", identical(unlist(r620$views$stats), CB_STATS) && identical(as.integer(unlist(r620$views$windows)), CB_WINDOWS))
tmp <- tempfile(fileext = ".json"); x <- r620; x$views$stats <- c(unlist(x$views$stats), "nope"); jsonlite::write_json(x, tmp, auto_unbox = TRUE)
ok("a rules file naming an unknown stat is refused", grepl("nope", err(cbs_read_rules(tmp))))
cand <- cbs_candidates(r620)
ok("candidates: ft_pct 10/20/40 FTA; ts_pct min_den twice the attempts", identical(cand$ft_pct$min_den, c(10, 20, 40)) && identical(cand$ts_pct$min_den, c(20, 40, 80)) &&
   identical(names(cand), c("ft_pct", "ts_pct")))
V <- cbs_variants(CB_STATS, CB_WINDOWS, cand)
ok("45 variants: 27 views without a minimum, 6 views x 3 candidates", nrow(V) == 45L && sum(is.na(V$min_attempts)) == 27L && !anyDuplicated(V$key))
ok("variant keys (a single NA minimum recycles)", identical(V$key[1], "pts 5") && "ts_pct 18 m40" %in% V$key && identical(cbs_key(c("pts", "reb"), c(5L, 9L), NA_real_), c("pts 5", "reb 9")))
ok("no candidates for a rules file without minimums", length(cbs_candidates(list())) == 0L)

cat("\n[2] Run windows\n")
w <- c("17:45-18:45", "01:45-03:00", "08:30-09:00")
ok("inside: 17:45, 18:44, 01:45, 02:59, 08:30, 08:59", all(vapply(c("17:45", "18:44", "01:45", "02:59", "08:30", "08:59"), cbs_in_window, TRUE, windows = w)))
ok("outside the fixed windows: 17:44, 18:45, 01:44, 03:00, 08:29, 09:00, 12:00", !any(vapply(c("17:44", "18:45", "01:44", "03:00", "08:29", "09:00", "12:00"), cbs_in_window, TRUE, windows = w)))
ok("a window across midnight", cbs_in_window("23:30", "23:00-01:00") && cbs_in_window("00:30", "23:00-01:00") && !cbs_in_window("01:00", "23:00-01:00"))
ok("the library's fixed windows are the owner's", identical(CBS_RUN_WINDOWS, w))
ok("the #620 rules' windows after Amendment 2 are the owner's", identical(cbs_windows(r620), w))
# Amendment 2 (fix round 1): margin and the morning pipeline rule, with the task query stubbed.
at <- function(hm) as.POSIXct(paste("2026-12-23", hm), format = "%Y-%m-%d %H:%M")
mo <- list(from = "08:30", after = "09:00", give_up = "11:00", tasks = c("NBA Analytics Daily Pipeline", "WNBA Analytics Schedule Daily"))
sch <- function(m = 30L) list(windows = w, margin_min = m, morning = mo)
finished <- function(name) list(status = "Ready", last_run = at("09:00") + 5)
running <- function(name) if (grepl("^WNBA", name)) list(status = "Running", last_run = at("09:00")) else finished(name)
yesterday <- function(name) list(status = "Ready", last_run = at("09:00") - 86400)
failed <- function(name) NULL
garbled <- function(name) list(status = "Ready", last_run = as.POSIXct(NA))   # a date that cannot be parsed
no_proc <- function() FALSE; a_proc <- function() TRUE; cant_tell <- function() NA
no_call <- function() stop("the process check must not be called here")
never <- function(name) stop("the task query must not be called here")
blocked <- function(hm, q, m = 30L, pr = no_call) { b <- cbs_blocked(sch(m), at(hm), q, pr); !is.null(b$why) || !is.null(b$skip) }
ok("margin: 17:10 may start a night, 17:20 may not (17:45 opens within 30 minutes)", !blocked("17:10", finished) && blocked("17:20", finished))
ok("margin 0: 17:44 may start; CBS_NIGHT_MARGIN_MIN=90 blocks 16:20", !blocked("17:44", finished, 0L) && blocked("16:20", finished, 90L))
ok("margin: 08:05 may not start (the morning window opens at 08:30)", blocked("08:05", never) && !blocked("07:55", never))
ok("morning: pipelines finished today -> 09:05 may start", !blocked("09:05", finished))
ok("morning: a pipeline still Running -> blocked at 09:05 and still at 11:30", blocked("09:05", running) && blocked("11:30", running))
# Amendment 3: the 11:00 rule. Four cases.
b_fin <- cbs_blocked(sch(), at("11:05"), finished, no_call)
ok("11:00 rule, confirmed finished: go, no warning, no process check", is.null(b_fin$why) && is.null(b_fin$skip) && is.null(b_fin$warn))
b_np <- cbs_blocked(sch(), at("11:00"), failed, no_proc)
ok("11:00 rule, unconfirmed and no pipeline process: go with a warning",
   is.null(b_np$why) && is.null(b_np$skip) && grepl("not confirmed.*no pipeline process is running, going on", b_np$warn))
b_p <- cbs_blocked(sch(), at("11:00"), failed, a_proc)
ok("11:00 rule, unconfirmed and a pipeline process running: skip this morning", grepl("a pipeline process is running: skipping this morning", b_p$skip))
b_ct <- cbs_blocked(sch(), at("11:00"), failed, cant_tell)
ok("11:00 rule, unconfirmed and cannot tell: skip this morning", grepl("cannot tell .*skipping this morning", b_ct$skip))
ok("before 11:00 unconfirmed stays blocked with no process check; each unconfirmed kind reaches the check at 11:00",
   blocked("10:59", failed) && blocked("10:00", yesterday) && blocked("10:00", garbled) &&
   all(vapply(list(failed, yesterday, garbled), function(q) !is.null(cbs_blocked(sch(), at("11:00"), q, a_proc)$skip), logical(1))))
rpt <- tempfile(fileext = ".log"); s_r <- sch(); s_r$report <- rpt; wl2 <- tempfile()
lk2 <- file.path(tempdir(), "cbs_skip_lock"); unlink(lk2, recursive = TRUE); slept <- 0L
sk <- err(with_lock(lk2, cbs_wait_windows(s_r, log = wl2, query = failed, process = cant_tell, sleep = function(x) slept <<- slept + 1L,
                                          now = function() at("11:10")), label = "t"))
ok("skipped morning: the run stops at once (no wait, no retry), the lock is released, a report line says why",
   grepl("skipping this morning", sk) && slept == 0L && !dir.exists(lk2) && any(grepl("SKIPPED .*cannot tell", readLines(rpt))) &&
   any(grepl("cannot tell", readLines(wl2))))
ok("skipped morning at the start: cbs_refuse_in_window stops too", grepl("skipping this morning", err(cbs_refuse_in_window(s_r, at("11:00"), failed, process = a_proc))))
ok("the schedule's report file is gitignored cache/<name>_run_safety.log", identical(cbs_schedule(r620)$report, "cache/change_board_stats_run_safety.log"))
ok("morning rule does not reach past midnight: 04:00 may start with no query", !blocked("04:00", never))
ok("afternoon: a pipeline still Running at 14:00 blocks; finished ones do not", blocked("14:00", running) && !blocked("14:00", finished))
ok("refusal message names the reason", grepl("still running: WNBA", err(cbs_refuse_in_window(sch(), at("09:05"), running, process = no_call))))
wl <- tempfile(); cbs_refuse_in_window(sch(), at("11:00"), failed, log = wl, process = no_proc)
ok("the give-up warning is logged", any(grepl("WARNING .*WNBA Analytics Schedule Daily \\(query failed", readLines(wl))))
tick <- 0L; clock <- function() at(c("09:02", "09:03", "09:04")[min(tick + 1L, 3L)])
q3 <- function(name) if (tick < 2L) running(name) else finished(name)
cbs_wait_windows(sch(), log = wl, query = q3, sleep = function(s) tick <<- tick + 1L, now = clock)
ok("wait: sleeps while a pipeline runs, starts once both finished", tick == 2L && sum(grepl("waiting: morning", readLines(wl))) == 2L)
old_m <- Sys.getenv("CBS_NIGHT_MARGIN_MIN", unset = NA)
Sys.setenv(CBS_NIGHT_MARGIN_MIN = "45"); m45 <- cbs_schedule(r620)$margin_min
Sys.setenv(CBS_NIGHT_MARGIN_MIN = "-5"); bad <- err(cbs_schedule(r620))
Sys.unsetenv("CBS_NIGHT_MARGIN_MIN"); m30 <- cbs_schedule(r620)$margin_min
if (!is.na(old_m)) Sys.setenv(CBS_NIGHT_MARGIN_MIN = old_m)
ok("CBS_NIGHT_MARGIN_MIN: 45 read, default 30, a negative value refused", m45 == 45L && m30 == 30L && grepl("whole number", bad))
ok("the #620 schedule names both pipeline tasks and the 11:00 give-up", identical(cbs_schedule(r620)$morning, mo))

cat("\n[3] Compute lock\n")
old_lock <- Sys.getenv("FO_COMPUTE_LOCK", NA); Sys.unsetenv("FO_COMPUTE_LOCK")
ok("FO_COMPUTE_LOCK unset: stop", grepl("FO_COMPUTE_LOCK is not set", err(cbs_lock_path())))
lk <- file.path(tempdir(), "cbs_test_lock")
ran <- with_lock(lk, { dir.exists(lk) }, label = "t")
ok("with_lock: the lock exists while the work runs and is removed after", isTRUE(ran) && !dir.exists(lk))
dir.create(lk)
ok("with_lock: a lock held by someone else stops before the work", grepl("is held or cannot be created", err(with_lock(lk, stop("work ran"), label = "t"))) && dir.exists(lk))
writeLines("other_job OTHERBOX 1234 1766500000", file.path(lk, "owner.txt"))
hm <- err(with_lock(lk, stop("work ran"), label = "change_board_stats"))
ok("with_lock: the refusal names the holder, says not to remove the lock and to report it; no removal instruction",
   grepl("held by: other_job OTHERBOX 1234", hm) && grepl("Do not remove it, even if it looks stale. Report it to the owner.", hm, fixed = TRUE) &&
   !grepl("rmdir|unlink|tasklist|To clear|remove the folder", hm) && identical(readLines(file.path(lk, "owner.txt")), "other_job OTHERBOX 1234 1766500000"))
ok("with_lock: the refusal names the lock's basename only, never its full path", grepl("'cbs_test_lock'", hm, fixed = TRUE) && !grepl(dirname(lk), hm, fixed = TRUE))
ran_again <- FALSE; invisible(err(with_lock(lk, ran_again <- TRUE, label = "t")))
ok("with_lock: not acquired -> the work never runs (no fallback)", !ran_again && dir.exists(lk))
ok("with_lock: takes the lock non-recursively (a missing parent folder is not created)",
   nzchar(err(with_lock(file.path(tempdir(), "no_such_parent", "lock"), NULL, label = "t"))) && !dir.exists(file.path(tempdir(), "no_such_parent")))
unlink(lk, recursive = TRUE)
msg <- character(); withCallingHandlers(with_lock(lk, writeLines("someone else", file.path(lk, "owner.txt")), label = "t"), message = function(m) { msg <<- conditionMessage(m); invokeRestart("muffleMessage") })
ok("with_lock: a lock whose tag changed is not removed", dir.exists(lk) && grepl("not removed", msg))
unlink(lk, recursive = TRUE)
ok("with_lock: owner.txt missing in a folder this process created: the lock is still released",
   { with_lock(lk, unlink(file.path(lk, "owner.txt")), label = "t"); !dir.exists(lk) })
ok("with_lock: writing the tag fails: the lock is still released", {
   e <- new.env(); assign("writeLines", function(...) stop("disk full"), envir = e); wl_ <- with_lock; environment(wl_) <- e
   m <- err(wl_(lk, "never", label = "t")); grepl("disk full", m) && !dir.exists(lk) })
ok("with_lock: the lock is removed when the work fails", nzchar(err(with_lock(lk, stop("boom"), label = "t"))) && !dir.exists(lk))
ok("with_lock: the lock is removed when the work stops at a no-run window",
   grepl("no-run window", err(with_lock(lk, cbs_refuse_in_window(c("00:00-12:00", "12:00-24:00")), label = "t"))) && !dir.exists(lk))
ok("with_lock: the lock is removed on an interrupt", {
   tryCatch(with_lock(lk, signalCondition(structure(class = c("interrupt", "condition"), list(message = "", call = NULL))), label = "t"), interrupt = function(i) NULL)
   !dir.exists(lk) })

cat("\n[4] The study scripts refuse to start\n")
rs <- file.path(R.home("bin"), "Rscript")
empty <- file.path(tempdir(), "no_box_files"); dir.create(empty, showWarnings = FALSE)
run_script <- function(script, envs) {
  keep <- c("CB_RULES_JSON", "FO_COMPUTE_LOCK", "HP_BOX_DIR", "CB_SYNTHETIC", "CB_N_BOOT", "CBS_NIGHT_MARGIN_MIN")
  old <- Sys.getenv(keep, unset = NA, names = TRUE)
  on.exit(for (k in keep) if (is.na(old[[k]])) Sys.unsetenv(k) else do.call(Sys.setenv, stats::setNames(list(old[[k]]), k)), add = TRUE)
  Sys.unsetenv(keep); Sys.setenv(HP_BOX_DIR = empty)              # never real data, never made-up seasons
  if (length(envs)) do.call(Sys.setenv, as.list(envs))
  out <- suppressWarnings(system2(rs, script, stdout = TRUE, stderr = TRUE))
  list(status = if (is.null(attr(out, "status"))) 0L else attr(out, "status"), text = paste(out, collapse = "\n"))
}
held <- file.path(tempdir(), "cbs_held_lock"); dir.create(held, showWarnings = FALSE); writeLines("another job", file.path(held, "owner.txt"))
for (sc in c("tools/change_board_study.R", "tools/change_board_minutes_check.R")) {
  a <- run_script(sc, character())
  ok(sprintf("%s: default (#613) rules refused, naming pra and stl", basename(sc)), a$status != 0L && grepl("pra, stl", a$text))
  b <- run_script(sc, c(CB_RULES_JSON = R620))
  ok(sprintf("%s: no FO_COMPUTE_LOCK: refused", basename(sc)), b$status != 0L && grepl("FO_COMPUTE_LOCK is not set", b$text))
  c3 <- run_script(sc, c(CB_RULES_JSON = R620, FO_COMPUTE_LOCK = held))
  ok(sprintf("%s: lock held by another job: refused, the other job's lock untouched", basename(sc)),
     c3$status != 0L && grepl("is held or cannot be created", c3$text) && identical(readLines(file.path(held, "owner.txt")), "another job"))
  d <- run_script(sc, c(CB_RULES_JSON = tmp, FO_COMPUTE_LOCK = held))
  ok(sprintf("%s: a rules file with an unknown stat: refused before the lock", basename(sc)), d$status != 0L && grepl("nope", d$text))
  ok(sprintf("%s: no run started (no box score read, no output folder)", basename(sc)),
     !any(grepl("missing box scores|wrote ", c(a$text, b$text, c3$text, d$text))))
}
for (sc in "tools/change_board_rederive.R") {   # fix round 1: the rederive tool takes the lock too
  b <- run_script(sc, c(CB_RULES_JSON = R620))
  ok("change_board_rederive.R: no FO_COMPUTE_LOCK: refused", b$status != 0L && grepl("FO_COMPUTE_LOCK is not set", b$text))
  c3 <- run_script(sc, c(CB_RULES_JSON = R620, FO_COMPUTE_LOCK = held))
  ok("change_board_rederive.R: lock held by another job: refused, the other job's lock untouched",
     c3$status != 0L && grepl("is held or cannot be created", c3$text) && identical(readLines(file.path(held, "owner.txt")), "another job"))
  ok("change_board_rederive.R: nothing read or written", !any(grepl("box file missing|cannot open|_rederive.json", c(b$text, c3$text))))
}
# A rules copy whose Amendment 2 windows cover the whole day: every script refuses on the clock,
# whenever the test runs, and leaves no lock behind.
jw <- jsonlite::fromJSON(R620, simplifyVector = FALSE); jw$amendment_2$run_windows <- list("00:00-12:00", "12:00-24:00")
tw <- tempfile(fileext = ".json"); jsonlite::write_json(jw, tw, auto_unbox = TRUE)
fresh <- file.path(tempdir(), "cbs_fresh_lock")
for (sc in c("tools/change_board_study.R", "tools/change_board_minutes_check.R", "tools/change_board_rederive.R",
             "tools/change_board_stats_crosscheck.R")) {
  unlink(fresh, recursive = TRUE)
  wv <- run_script(sc, c(CB_RULES_JSON = tw, FO_COMPUTE_LOCK = fresh))
  ok(sprintf("%s: inside a no-run window: refused, no lock left, nothing read", basename(sc)),
     wv$status != 0L && grepl("no-run window", wv$text) && !dir.exists(fresh) && !grepl("box file missing|missing box scores|wrote ", wv$text))
  # The lock comes before the clock (CI, 2026-12-24): with the lock held and the clock inside a
  # window, the refusal is the lock's. With the clock check first this fails on every machine,
  # not only where the morning check cannot reach the Windows scheduler.
  hw <- run_script(sc, c(CB_RULES_JSON = tw, FO_COMPUTE_LOCK = held))
  ok(sprintf("%s: lock held, clock inside a window: refused for the lock, the other job's lock untouched", basename(sc)),
     hw$status != 0L && grepl("is held or cannot be created", hw$text) && !grepl("no-run window", hw$text) &&
       identical(readLines(file.path(held, "owner.txt")), "another job"))
}
unlink(tw)
unlink(held, recursive = TRUE)
if (is.na(old_lock)) Sys.unsetenv("FO_COMPUTE_LOCK") else Sys.setenv(FO_COMPUTE_LOCK = old_lock)

cat("\n[5] Helpers on made-up players\n")
set.seed(1)
D0 <- as.Date("2026-10-20")
mkp <- function(id, n = 40L, team = "LAL") {
  fga <- rpois(n, 12); fta <- rpois(n, 4); data.frame(season = 2101L, game_id = sprintf("%s-%03d", team, seq_len(n)), date = D0 + seq_len(n), id = id, name = id,
    team = team, position = "G", min = round(runif(n, 18, 38)), pts = rpois(n, 15), reb = rpois(n, 5), ast = rpois(n, 4), fg3m = rpois(n, 2), stl = 1, blk = rpois(n, 1),
    pra = 0, fgm = pmin(fga, rpois(n, 6)), fga = fga, ftm = rbinom(n, fta, 0.75), fta = fta, oreb = rpois(n, 1), dreb = rpois(n, 4), tov = rpois(n, 2),
    ts_den = 2 * (fga + 0.44 * fta), usg_num = fga + 0.44 * fta, usg_den = runif(n, 60, 90), stringsAsFactors = FALSE)
}
d <- do.call(rbind, lapply(sprintf("p%02d", 1:12), mkp)); d$usg_num <- d$usg_num + d$tov
d$usg_num[d$id == "p01"][1:3] <- NA; d$usg_den[d$id == "p01"][1:3] <- NA     # a short team-game
fx <- cbs_fixed_den(d, 2101L, 620L, CB_STATS)
ord <- d[order(d$id, d$date, d$game_id), ]
same_sum <- function(s) { k <- CB_STAT_DEFS[[s]]$num; isTRUE(all.equal(tapply(fx[[s]][[k]], fx[[s]]$id, sum), tapply(ord[[k]], ord$id, sum))) }
ok("fixed denominator: each count stat's season total per player is kept", all(vapply(c("pts", "reb", "oreb", "dreb", "ast", "fg3m", "blk", "tov"), same_sum, TRUE)))
ok("fixed denominator: ts_pct shares points (total kept)", same_sum("ts_pct"))
ok("fixed denominator: makes never exceed attempts", all(fx$ft_pct$ftm <= fx$ft_pct$fta))
ok("fixed denominator: denominators, minutes and dates unchanged", identical(fx$ft_pct$fta, ord$fta) && identical(fx$usg$usg_den, ord$usg_den) &&
   identical(fx$pts$min, ord$min) && identical(fx$pts$date, ord$date))
ok("fixed denominator: each copy changes only its own numerator", identical(fx$pts$reb, ord$reb) && identical(fx$ts_pct$ftm, ord$ftm) && identical(fx$ft_pct$pts, ord$pts))
ok("fixed denominator: NA usage games stay NA; usage total of FGA + 0.44 FTA + TOV kept",
   identical(is.na(fx$usg$usg_num), is.na(ord$usg_num)) && isTRUE(all.equal(sum(fx$usg$usg_num, na.rm = TRUE), sum(ord$usg_num, na.rm = TRUE))))
ok("fixed denominator: same seed, same draw; another season, another draw", identical(cbs_fixed_den(d, 2101L, 620L, CB_STATS)$pts$pts, fx$pts$pts) &&
   !identical(cbs_fixed_den(d, 2102L, 620L, CB_STATS)$pts$pts, fx$pts$pts))
ok("fixed denominator: per-minute draw matches #613 Amendment 1's (rmultinom by minutes, ids sorted, one seed a season)", {
  set.seed(620L + 1000L * (2101L - 2000L) + 5L); y <- ord
  for (ix in split(seq_len(nrow(y)), y$id)) for (s in c("pts", "reb")) y[[s]][ix] <- as.vector(rmultinom(1L, sum(y[[s]][ix]), prob = y$min[ix] / sum(y$min[ix])))
  identical(cbs_fixed_den(d, 2101L, 620L, c("pts", "reb"))$reb$reb, y$reb) })
ok("cbs_share refuses a fractional total", nzchar(err(cbs_share(2.5, c(1, 1)))))
sh <- cbs_shuffle_season(d, 1L, 2101L, 620L)
ok("shuffle: each game's fields move together; dates and ids stay", identical(sh$date, ord$date) && identical(sh$id, ord$id) &&
   setequal(paste(sh$id, sh$min, sh$pts, sh$fta, sh$usg_den), paste(ord$id, ord$min, ord$pts, ord$fta, ord$usg_den)))
thr <- D0 + 40
vr <- V[V$stat == "ft_pct" & V$window == 9L, ]
vv <- cbs_test_variants(d, "ft_pct", 9L, thr, 77L, vr)
eq <- vapply(seq_len(nrow(vr)), function(k) { a <- vv[[vr$key[k]]]; b <- cb_test_view(d, "ft_pct", 9L, thr, 77L, min_den = vr$min_den[k])
  identical(a$id, b$id) && identical(a$p, b$p) && identical(a$listed, b$listed) }, TRUE)
ok("minimums from one test equal cb_test_view(min_den) at each candidate", all(eq) && nrow(vv[[vr$key[1]]]) > nrow(vv[[vr$key[3]]]))
ok("... and the denominators kept are the stretch sums", all(vv[[vr$key[3]]]$den_recent >= 40 & vv[[vr$key[3]]]$den_earlier >= 40))
vt <- cbs_test_variants(d, "usg", 5L, thr, 77L, V[V$stat == "usg" & V$window == 5L, ])
ok("usage: one variant, no minimum", length(vt) == 1L && names(vt) == "usg 5")
ok("block bootstrap mean: equals mean when blocks are all the same", {
  b <- cbs_boot_mean(rep(c(1, 0), 20), rep(1:4, each = 10), c(0.025, 0.975), 200); isTRUE(all.equal(b$q, c(0.5, 0.5))) && b$blocks == 4L })
ok("block bootstrap mean: blocks with different means give an interval around the mean, within the block means", {
  set.seed(1L); b <- cbs_boot_mean(rep(c(0, 0.2, 0.8, 1), each = 10), rep(1:4, each = 10), c(0.025, 0.975), 500)
  b$q[1] < 0.5 && b$q[2] > 0.5 && b$q[1] >= 0 && b$q[2] <= 1 && b$blocks == 4L })

cat("\n[6] Study-script pieces (its definitions only; the final with_lock(main()) call is not evaluated)\n")
ex <- parse("tools/change_board_study.R")
last <- deparse(ex[[length(ex)]])
ok("the script's last expression is the locked main() call", identical(last, "with_lock(LOCK, main(), label = NAME)"))
se <- new.env()
old_env <- Sys.getenv(c("CB_RULES_JSON", "FO_COMPUTE_LOCK"), unset = NA, names = TRUE)
Sys.setenv(CB_RULES_JSON = R620, FO_COMPUTE_LOCK = file.path(tempdir(), "never_taken"))
for (e in ex[-length(ex)]) eval(e, se)
for (k in names(old_env)) if (is.na(old_env[[k]])) Sys.unsetenv(k) else do.call(Sys.setenv, stats::setNames(list(old_env[[k]]), k))
ok("settings from the #620 rules: family 33, upper quantile 1 - 0.025/33, 20000 resamples, fixed denominator on",
   se$FAMILY == 33L && isTRUE(all.equal(se$PROBS[["hiF"]], 1 - 0.025 / 33)) && se$N_RESAMPLE == 20000L && se$FIXDEN && se$FAMILY_RULE && nrow(se$VARIANTS) == 45L)
ok("outputs prefixed change_board_stats_", identical(se$out_file("results.json"), "docs/research/change_board_stats_results.json"))
g <- data.frame(date = D0 + 1:30, ftm = c(rep(c(2, 0), 10), rep(3, 10)), fta = c(rep(c(4, 0), 10), rep(3, 10)), min = 30)
# Every game after any possible start includes the last 10, all makes, so up is impossible. Seed 4 draws
# "up" first (runif < 0.5 after the start draw), so the plant must flip down; seed 3 draws down itself.
set.seed(4); pl <- se$plant_one(g, "ft_pct", 20)
ok("planted ft_pct, seed 4: an up change that would put makes above attempts is flipped down",
   is.null(pl$why) && pl$dir == -1 && identical(pl$flipped, "down") && pl$fct < 1 && all(pl$x <= g$fta + 1e-9))
set.seed(3); pl3 <- se$plant_one(g, "ft_pct", 20)
ok("planted ft_pct, seed 3: drawn down, no flip", is.null(pl3$why) && pl3$dir == -1 && identical(pl3$flipped, "no"))
ok("planted ft_pct: the true start is counted over games with attempts", is.null(pl$why) && pl$k_true <= sum(g$fta > 0) - se$START_MIN_EARLIER)
g2 <- data.frame(date = D0 + 1:30, pts = rep(10, 30), min = 30)
set.seed(4); p2 <- se$plant_one(g2, "pts", 3)
ok("planted pts: numerator multiplied from the true start on, minutes untouched", is.null(p2$why) &&
   isTRUE(all.equal(p2$x, c(rep(10, 30 - p2$k_true), rep(10 * p2$fct, p2$k_true)))) && identical(p2$den, g2$min))
ok("planted: zero rate before the start is skipped", identical(se$plant_one(transform(g2, pts = c(rep(0, 29), 1)), "pts", 3)$why, "zero rate before the start"))
cdf <- data.frame(stat = c("ft_pct", "ft_pct", "pts"), window = c(5L, 5L, 5L), min_attempts = c(10, 20, NA), listed = 1:3)
ok("of_variant picks the candidate's rows only", identical(se$of_variant(cdf, which(se$VARIANTS$key == "ft_pct 5 m20"))$listed, 2L) &&
   identical(se$of_variant(cdf, which(se$VARIANTS$key == "pts 5"))$listed, 3L))

cat("\n[7] Which check each rules file selects (fix round 1: #620's amendment_1 is not #613's)\n")
# Evaluates a script's top-level settings, stopping once `until` is defined; nothing is run.
settings_of <- function(script, rules, until) {
  env <- new.env(); old <- Sys.getenv(c("CB_RULES_JSON", "FO_COMPUTE_LOCK"), unset = NA, names = TRUE)
  on.exit(for (k in names(old)) if (is.na(old[[k]])) Sys.unsetenv(k) else do.call(Sys.setenv, stats::setNames(list(old[[k]]), k)), add = TRUE)
  Sys.setenv(CB_RULES_JSON = rules, FO_COMPUTE_LOCK = file.path(tempdir(), "never_taken"))
  for (e in parse(script)) { eval(e, env); if (all(until %in% ls(env))) break }
  env
}
# #613's rules name pra and stl, which the #620 board does not define; a copy without them keeps
# its fixed-minutes amendment_1 (with stats) and exercises the #613 path.
j613 <- jsonlite::fromJSON(R613, simplifyVector = FALSE)
j613$views$stats <- setdiff(unlist(j613$views$stats), c("pra", "stl")); j613$amendment_1$stats <- setdiff(unlist(j613$amendment_1$stats), "pra")
t613 <- tempfile(fileext = ".json"); jsonlite::write_json(j613, t613, auto_unbox = TRUE)
mc620 <- settings_of("tools/change_board_minutes_check.R", R620, c("PREFIX", "STATS", "FAMILY_RULE", "VARIANTS"))
ok("minutes_check, #620 rules: fixed-denominator check on all 11 stats, prefix change_board_stats_fixden, family rule on",
   identical(mc620$PREFIX, "change_board_stats_fixden") && setequal(mc620$STATS, CB_STATS) && length(mc620$STATS) == 11L &&
   isTRUE(mc620$FAMILY_RULE) && is.null(mc620$AM) && nrow(mc620$VARIANTS) == 45L)
mc613 <- settings_of("tools/change_board_minutes_check.R", t613, c("PREFIX", "STATS", "FAMILY_RULE"))
ok("minutes_check, #613 rules: fixed-minutes check on amendment_1's stats, prefix change_board_minutes, no family rule",
   identical(mc613$PREFIX, "change_board_minutes") && identical(mc613$STATS, j613$amendment_1$stats |> unlist()) && identical(mc613$FAMILY_RULE, FALSE))
ok("minutes_rederive: #620 -> change_board_stats_fixden, #613 -> change_board_minutes",
   identical(settings_of("tools/change_board_minutes_rederive.R", R620, "PREFIX")$PREFIX, "change_board_stats_fixden") &&
   identical(settings_of("tools/change_board_minutes_rederive.R", R613, "PREFIX")$PREFIX, "change_board_minutes"))
ok("render: the fixed-minutes section and its -Samendment_1 receipt are #613's only",
   identical(settings_of("tools/change_board_render.R", R620, "MINUTES_STUDY")$MINUTES_STUDY, FALSE) &&
   identical(settings_of("tools/change_board_render.R", R613, "MINUTES_STUDY")$MINUTES_STUDY, TRUE))
unlink(t613)

cat("\n[7] Every study script that runs R takes the lock (owner 2026-12-24)\n")
outs <- list.files("docs/research", pattern = "^change_board_stats_", full.names = TRUE); md5_before <- tools::md5sum(outs)
held <- file.path(tempdir(), "cbs_held_lock7"); dir.create(held, showWarnings = FALSE); writeLines("another job", file.path(held, "owner.txt"))
for (sc in c("tools/change_board_addendum.R", "tools/change_board_handcheck.R", "tools/change_board_minutes_rederive.R",
             "tools/change_board_render.R", "tools/change_board_stats_handcheck_rate.R", "tools/change_board_stats_crosscheck.R",
             "tools/change_board_rederive.R", "tools/change_board_stats_owner_decision.R")) {
  b <- run_script(sc, c(CB_RULES_JSON = R620))
  ok(sprintf("%s: no FO_COMPUTE_LOCK: refused", basename(sc)), b$status != 0L && grepl("FO_COMPUTE_LOCK is not set", b$text))
  h <- run_script(sc, c(CB_RULES_JSON = R620, FO_COMPUTE_LOCK = held))
  ok(sprintf("%s: lock held by another job: refused, the other job's lock untouched", basename(sc)),
     h$status != 0L && grepl("is held or cannot be created", h$text) && identical(readLines(file.path(held, "owner.txt")), "another job"))
}
ok("the refused scripts wrote nothing under docs/research", identical(tools::md5sum(outs), md5_before))
unlink(held, recursive = TRUE)
ok("cbs_exit() inside a locked script releases the lock and keeps the status", {
  lk2 <- file.path(tempdir(), "cbs_exit_lock"); sc2 <- tempfile(fileext = ".R")
  writeLines(c('source("tools/change_board_study_lib.R")', sprintf('cbs_lock_script("%s", "t")', gsub("\\\\", "/", sc2)),
               'stopifnot(dir.exists(Sys.getenv("FO_COMPUTE_LOCK")))', 'cbs_exit(3L)'), sc2)
  r <- run_script(sc2, c(FO_COMPUTE_LOCK = lk2))
  r$status == 3L && !dir.exists(lk2) })

cat(sprintf("\n%d passed, %d failed\n", passes, failures))
if (failures > 0L) quit(status = 1L)
