# Run from the repo root: Rscript tests/test_overconfidence_holdout.R   (made-up seasons and a throwaway git repo; no real result is read)
for (f in c("lib", "fix_lib", "holdout_lib")) source(sprintf("tools/overconfidence_%s.R", f))
ok <- function(x, msg) { if (!isTRUE(x)) stop("FAIL: ", msg); cat("ok  ", msg, "\n") }
says <- function(e) { r <- try(e, silent = TRUE); if (inherits(r, "try-error")) as.character(r) else "" }
set.seed(637)

# ---- the frozen file and the code agree ----
fz <- jsonlite::read_json("docs/research/overconfidence_holdout_frozen.json", simplifyVector = TRUE)
ok(ho_same_as_frozen(fz), "code and frozen settings agree")
for (k in c("weight", "smallest_gain", "season_worse_limit", "home", "sigma")) { b <- fz; b[[k]] <- b[[k]] + .5; ok(!ho_same_as_frozen(b), paste("a changed", k, "is noticed")) }

# ---- made-up holdout: the current gap is k times too wide, the update has the right one ----
fake <- function(good = .5, seasons = 2025:2026) { d <- do.call(rbind, lapply(seasons, function(s) { n <- 1231; g0 <- if (length(good) > 1) good[[as.character(s)]] else good
  h <- sample(30, n, TRUE); a <- (h + sample(29, n, TRUE) - 1) %% 30 + 1; day <- sort(sample(0:172, n, TRUE)); r <- rnorm(30, 0, 5); g <- round(2 * (r[h] - r[a]), 2)
  y <- rbinom(n, 1, pnorm((g0 * g + 2.4) / 12.5))
  data.frame(season = s, game_id = paste(s, seq_len(n)), game_date = as.Date(sprintf("%d-10-21", s - 1)) + day, home = paste0("T", h), away = paste0("T", a), y = y, cup_final = seq_len(n) == 400,
             home_on = 1, sched = 0, gap = g, sigma = 12.5, dl = 0, p = .fx_p(g + 2.4, 12.5), gap_12 = round(.5 * g, 2), sigma_12 = 12.5, dl_12 = 0) })); ho_prepare(d) }
hot <- fake(.5)
ok(grepl("outside", says(ho_prepare({ z <- hot; z$season[1] <- 2024L; z }))) && grepl("outside", says(oc_prepare(hot))), "only the two holdout seasons enter, and the old guard still refuses them")
s <- ho_score(hot, hot, n_boot = 60)
ok(s$passes && !s$zero_inside && s$passes_weekly && s$slope$fixed > s$slope$now, "planted overconfidence that the update cures: passes")
ok(setequal(unique(s$intervals$check), HO_CHECKS) && all(table(s$intervals$check, s$intervals$block, s$intervals$stat) == 1), "every pre-set check and block is run once")
ok(s$parts$games[s$parts$part == "both seasons, daily" & s$parts$forecast == "now"] == 2460, "the two Cup finals are left out of the main run")
m <- !hot$cup_final; hand <- mean(-log(ifelse(hot$y == 1, hot$p, 1 - hot$p))[m]) - mean(-log(ifelse(hot$y == 1, pnorm((hot$gap_12 + 2.4) / 12.5), 1 - pnorm((hot$gap_12 + 2.4) / 12.5)))[m])
ok(abs(s$gain - hand) < 1e-4, "the gain equals a hand calculation")
w <- says(ho_score(hot, hot[-1, ], n_boot = 60)); ok(grepl("different games", w), "daily and weekly must cover the same games")
bad <- fake(1); b <- ho_score(bad, bad, n_boot = 60); ok(!b$passes && grepl("^worse", b$verdict), "when the current forecast is right, the update fails and is called worse")
fl <- hot; fl$y[fl$season == 2026] <- 1 - fl$y[fl$season == 2026]; fl <- ho_prepare(fl[, setdiff(names(fl), c("x", "t30", "week", "min_played", "ll", "excess"))]); f <- ho_score(fl, fl, n_boot = 60)
ok(identical(f$forecasts$p_update, s$forecasts$p_update) && !identical(f$gain, s$gain), "changed 2025-26 results alter no forecast, only the score")

# ---- the bar ----
P <- function(g, a, b, s1, s0 = .6) ho_pass(g, c(a, b), s1, s0)
ok(P(.001, .003, -.002, .7) && !P(.00099, .003, 0, .7) && !P(.01, .03, -.0021, .7) && !P(.01, .01, .01, .6) && !P(.01, .01, .01, 1.5), "gain, each season and slope are all needed")
v <- function(lo, hi) ho_verdict(data.frame(lo = lo, hi = hi))
ok(v(c(.0015, .003), c(.01, .01)) == "better" && v(c(.0008, .003), c(.01, .01)) == "better, by less than the difference that matters" && v(c(-.001, .003), c(.01, .01)) == "cannot be told apart (checks disagree)" && v(c(-.01, -.01), c(-.003, -.004)) == "worse", "verdict words use 0.001")

# ---- one look only: a throwaway repo with docs/ ignored, as here ----
here <- getwd(); repo <- function() { d <- tempfile("ho"); dir.create(file.path(d, "docs/research"), recursive = TRUE); setwd(d); g <- function(...) invisible(system2("git", c(...), stdout = TRUE, stderr = TRUE))
  g("init", "-q"); g("config", "user.email", "t@example.com"); g("config", "user.name", "t"); writeLines("docs/", ".gitignore"); writeLines("{}", "docs/research/t_frozen.json"); writeLines("{}", "docs/research/t_fit_results.json")
  g("add", "-f", ".gitignore", "docs/research/t_frozen.json", "docs/research/t_fit_results.json"); g("commit", "-q", "-m", "x") }
seen <- 0; run <- function(crash = "none") says(ho_stage("t", load_fn = function() 1, score_fn = function(h) { seen <<- seen + 1; "scored" }, crash = crash))
lines <- function() length(readLines("docs/research/t_receipt.log")); tracked <- function(f) length(system2("git", c("ls-files", f), stdout = TRUE)) == 1
repo(); ok(run() == "" && seen == 1 && lines() == 1 && all(vapply(paste0("docs/research/t_", c("receipt.log", "scoring", "run.log")), tracked, NA)), "a clean run scores once and commits receipt, marker and log")
ok(grepl("holdout seen once", run()) && seen == 1, "a second run is refused")
unlink("docs/research/t_scoring"); system2("git", c("commit", "-aqm", "gone"), stdout = TRUE); ok(grepl("holdout seen once", run()) && seen == 1, "also when the marker was deleted later")
repo(); ok(grepl("simulated", run("during_load")) && seen == 1 && tracked("docs/research/t_run.log") && run() == "" && seen == 2 && lines() == 2, "a crash while loading may be rerun, with a new receipt line")
repo(); ok(grepl("simulated", run("after_scoring")) && grepl("holdout seen once", run()) && seen == 3, "a crash after scoring burns the holdout")
repo(); writeLines("{1}", "docs/research/t_frozen.json"); ok(grepl("not committed", run()) && seen == 3, "changed frozen settings are refused")
repo(); writeLines("x", "loose.txt"); ok(grepl("not clean", run()) && seen == 3, "an unclean tree is refused")
setwd(here); cat("all passed\n")
