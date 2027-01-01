# Study 676 helpers on made-up seasons only. Usage: Rscript tests/test_wpa_change_board.R
source("R/hot_players.R"); source("R/change_board_fields.R"); source("R/change_board.R")
source("tools/change_board_study_lib.R"); source("tools/wpa_change_board_lib.R")
shown <- CB_SHOWN_VIEWS; published <- names(CB_STAT_DEFS)
wcb_add_stats(); wcb_compile(Sys.getenv("WCB_CPP_CACHE", tempdir()))
n_ok <- 0L; ok <- function(x, what) { if (!isTRUE(x)) stop("FAILED: ", what, call. = FALSE); n_ok <<- n_ok + 1L; cat("ok  ", what, "\n") }
ok(identical(shown, CB_SHOWN_VIEWS) && identical(published, CB_STATS), "published views and stats unchanged")

d <- wcb_synth(1, jump = 0.02, players = 40L); R <- wcb_runs(d, 2099L); N <- wcb_nights(d)
gd <- unique(d[c("game_id", "date")]); ok(sum(gd$date <= N[1]) >= 150 && sum(gd$date < N[1]) < 150 && all(diff(N) >= 1), "nights start on the date game 150 is played")
b <- R$fixden; lev <- function(X, s) tapply(X[, s], d$id, sum)
for (s in WCB_STATS) ok(max(abs(lev(b, s) - lev(R$real, s))) < 1e-9 && !identical(b[, s], R$real[, s]), paste("fixed denominator keeps season totals:", s))
ok(identical(b[, "min"], R$real[, "min"]), "fixed denominator keeps minutes in place")
ok(all(vapply(names(WCB_SHUFFLE1), function(r) identical(sort(paste(d$id, R[[r]][, 1], R[[r]][, 2], R[[r]][, 3])), sort(paste(d$id, R$real[, 1], R$real[, 2], R$real[, 3]))), NA)), "plain shuffles move whole rows within a player")
q <- wcb_perm(d, 2L, 2099L, 3L); ix <- which(d$id == d$id[1]); st <- (q[ix] - min(ix)) ; ok(sum(diff(st) == 1) >= 2 * floor(length(ix) / 3) && setequal(q[ix], ix), "3-game runs stay together")
ok(length(unique(vapply(R[c(names(WCB_FIXDEN), names(WCB_SHUFFLE1))], function(X) paste(X[1:40, 2], collapse = " "), ""))) == 8L, "every draw differs")

# The fast night equals the board's own cb_test_view(), run by run and view by view, p for p.
# The second stage runs 10,000 shuffles here, not 200,000, on both sides; the study's own numbers are checked after.
size <- c("b", "b_more", "more_below"); full <- list(cb = cb_shuffle_p, wcb = wcb_p)
ok(identical(formals(wcb_p)[size], formals(cb_shuffle_p)[size]) && identical(formals(wcb_p)$b_more, 200000L), "both sides run the same number of shuffles, 200,000 in the second stage")
formals(cb_shuffle_p)$b_more <- 10000L; formals(wcb_p)$b_more <- 10000L
nt <- N[c(20, length(N))]; checked <- 0L; listed <- 0L
for (t in as.character(nt)) { o <- wcb_night(d, R, t)
  for (r in c("real", "fixden", "shuffle1_2", "shuffle3")) { e <- d; e[c("min", unname(WCB_STATS))] <- as.data.frame(R[[r]])
    for (s in names(WCB_STATS)) for (n in WCB_WINDOWS) {
      a <- cb_test_view(e, s, n, t, cbs_night_seed(WCB_SEED, t)); f <- o[o$run == r & o$stat == s & o$n == n, ]; f <- f[match(a$id, f$id), ]
      if (nrow(a) != sum(o$run == r & o$stat == s & o$n == n) || !identical(a$p, f$p) || !identical(a$listed, f$listed) || (nrow(a) && max(abs(a$change - f$change)) > 1e-9)) stop("FAILED: night ", t, " ", r, " ", s, " ", n)
      checked <- checked + nrow(a); listed <- listed + sum(a$listed) } } }
ok(checked > 1000L && listed > 0L, sprintf("same p and same lists as cb_test_view(): %d tests, %d listings", checked, listed))
cb_shuffle_p <- full$cb; wcb_p <- full$wcb
# One player with a planted jump, and one with a p between the two stages' floors, where a lost shuffle would show.
mid <- o[o$run == "shuffle3" & o$p > 0.002 & o$p < 0.007, ][1, ]; X <- R[c("real", "fixden", "shuffle1_2", "shuffle3")]
pair <- function(id, s, n) { ix <- which(d$id == id); S <- sapply(X, function(x) x[ix, s]); M <- sapply(X, function(x) x[ix, "min"])
  list(cb = vapply(names(X), function(r) as.numeric(cb_shuffle_p(S[, r], M[, r], n, 5L)), 0), wcb = wcb_p(S, M, n, 5L)) }
a <- pair("9001", "wpa_total", 18L); m <- pair(mid$id, WCB_STATS[[mid$stat]], mid$n)
ok(identical(unname(a$cb), unname(a$wcb)) && identical(unname(m$cb), unname(m$wcb)) && any(a$cb < 1e-4) && any(m$cb > 1e-3 & m$cb < 0.01) && any(m$cb >= 0.01), "same p at the full 200,000 shuffles: two players, four runs each")
g <- d[d$id == "9001", ][1:30, ]; bad <- wcb_p(cbind(rev(g$wpa_total)), cbind(g$min), 9L, 5L)
ok(!identical(bad, as.numeric(cb_shuffle_p(g$wpa_total, g$min, 9L, 5L))), "planted: a wrong game order is caught")

v <- function(...) unlist(wcb_verdict(...))
ok(wcb_pass(28, 7, 144) && !wcb_pass(27, 0, 144) && wcb_pass(28, 0, 144) && !wcb_pass(28, 8, 144) && wcb_pass(10, 2, 53), "rule: ratio 4 counts, scaled floor, no chance listings")
ok(v(28, 7, 144)[["borderline"]] == "TRUE" && v(2, 1, 144)[["borderline"]] == "FALSE" && v(60, 5, 144, c(5, 20))[["borderline"]] == "TRUE", "borderline")
x <- data.frame(night = N[1] + c(3, 0, 1), stat = "wpa_raw", n = 5L, id = "9001", change = c(1, 1, -1), earlier = 0)
f <- wcb_first(x); ok(nrow(f) == 2L && f$night[1] == N[1], "first listing per view and direction")
h <- wcb_held(f, d, R$real); z <- d[d$id == "9001" & d$date > N[1], ][1:5, ]
ok(abs(h$next_level[1] - 36 * sum(z$wpa_total) / sum(z$min)) < 1e-12 && identical(h$held, sign(h$next_level) == sign(h$change)), "held-up level uses the next 5 games only")
# Results after a night never change that night.
d2 <- d; late <- d2$date > nt[1]; d2$wpa_total[late] <- d2$wpa_total[late] + 1
a <- wcb_night(d, list(real = R$real), nt[1]); b2 <- wcb_night(d2, list(real = as.matrix(d2[c("min", unname(WCB_STATS))])), nt[1]); ok(identical(a, b2), "real order: later games do not change a night")
cat(n_ok, "checks passed\n")
