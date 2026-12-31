# Parts 2-4 of docs/research/nov17_forecast_split_rules.md. Read-only on its inputs.
suppressPackageStartupMessages(library(dplyr))
P <- Sys.getenv("FO_ROOT"); stopifnot(nzchar(P)); set.seed(515); NB <- 2000
rules <- jsonlite::fromJSON("docs/research/nov17_forecast_split_rules.json")
now <- tools::md5sum(file.path(P, rules$data_files$file))
if (any(is.na(now)) || any(now != rules$data_files$md5)) stop("a listed input is missing or changed")
if (length(system("git status --porcelain --untracked-files=no", intern = TRUE))) stop("uncommitted changes to tracked files")
R <- list(source_commit = system("git rev-parse HEAD", intern = TRUE))
ll <- function(p, y) { p <- pmin(pmax(p, 1e-6), 1 - 1e-6); -(y * log(p) + (1 - y) * log(1 - p)) }
wk <- function(d) as.integer(as.Date(d) - as.Date("2026-10-20")) %/% 7
g <- read.csv("docs/research/nov17/games.csv", colClasses = c(espn_id = "character")); g$late <- as.logical(g$late)
s <- read.csv(file.path(P, "backtest_515/bt/scored_games.csv"), colClasses = c(game_id = "character"))
g$week <- wk(g$game_date); s$week <- wk(s$day); s$late <- as.Date(s$day) >= as.Date("2026-11-17")
j <- match(g$espn_id, s$game_id); g$pA <- s$pA[j]; g$pB <- s$pB[j]; g$ha <- s$ha[j]; g$aa <- s$aa[j]
m <- g[!is.na(j), ]; stopifnot(all(m$y == s$y[j[!is.na(j)]]))
cat("paired games", nrow(m), " early", sum(!m$late), " late", sum(m$late), "\n")

boot <- function(d, f, block) { ids <- split(seq_len(nrow(d)), d[[block]]); k <- length(ids)
  v <- replicate(NB, tryCatch(f(d[unlist(ids[sample.int(k, k, TRUE)], use.names = FALSE), ]), error = function(e) NA_real_))
  c(quantile(v, c(.025, .975), na.rm = TRUE, names = FALSE), k) }
rep1 <- function(lab, d, f, dcol) { a <- boot(d, f, dcol); b <- boot(d, f, "week"); e <- f(d)
  cat(sprintf("%-44s n=%3d %+.4f  dates (%+.4f, %+.4f; %d)  weeks (%+.4f, %+.4f; %d)\n", lab, nrow(d), e, a[1], a[2], a[3], b[1], b[2], b[3]))
  R[[lab]] <<- list(n = nrow(d), est = e, date = a, week = b); invisible(e) }
drop1 <- function(p) function(d) mean(ll(d[[p]], d$y)[d$late]) - mean(ll(d[[p]], d$y)[!d$late])
D <- function(q) function(d) drop1("p")(d) - drop1(q)(d)

cat("\n== Part 2: same games, logged (W) vs fixed code\n")
print(m %>% group_by(late) %>% summarise(n = n(), W = mean(ll(p, y)), A = mean(ll(pA, y)), B = mean(ll(pB, y)),
  slopeW = coef(glm(y ~ qlogis(p), binomial))[2], slopeB = coef(glm(y ~ qlogis(pB), binomial))[2]) %>% as.data.frame(), digits = 4)
rep1("drop W", m, drop1("p"), "game_date"); rep1("drop B", m, drop1("pB"), "game_date"); rep1("drop A", m, drop1("pA"), "game_date")
rep1("PRIMARY D (W-B)", m, D("pB"), "game_date"); rep1("check D (W-A)", m, D("pA"), "game_date")
old <- m$batch %in% c("10-17", "10-22", "10-24", "10-25")
rep1("check D without 17-25 Oct batches", m[!old, ], D("pB"), "game_date")
rep1("check D without week of 23 Nov", m[m$batch != "11-24", ], D("pB"), "game_date")
rep1("check D without unwitnessed", m[m$witness == "yes", ], D("pB"), "game_date")
for (z in c("p", "pB")) rep1(paste("drop without 17-25 Oct batches", z), m[!old, ], drop1(z), "game_date")
lo <- sapply(sort(unique(m$ha)), function(t) D("pB")(m[m$ha != t & m$aa != t, ])); cat("D leaving each team out:", round(range(lo), 4), "\n"); R$D_team_range <- range(lo)
cat("mean/max |W-B| in points by batch\n")
print(as.data.frame(m %>% group_by(late, batch) %>% summarise(n = n(), mean = 100 * mean(abs(p - pB)), max = 100 * max(abs(p - pB)), .groups = "drop")), digits = 3)
v <- g[g$late & !is.na(g$comp_schedule), ]; v$p0 <- pnorm((v$margin - v$comp_schedule) / v$sigma_game)
cat("recomputed p vs logged, max diff:", max(abs(pnorm(v$margin / v$sigma_game) - v$p)), " mean |travel term|", mean(abs(v$comp_schedule)), "\n")
rep1("late: without minus with travel term", v, function(d) mean(ll(d$p0, d$y) - ll(d$p, d$y)), "game_date")

cat("\n== Part 3: age, fixed code, all replayed games", nrow(s), "\n")
s$t30 <- as.integer(as.Date(s$day) - as.Date("2026-10-20")) / 30
tr <- function(q) function(d) unname(coef(lm(ll(d[[q]], d$y) ~ d$t30))[2])
rep1("trend per 30 days B", s, tr("pB"), "day"); rep1("trend per 30 days A", s, tr("pA"), "day")
rep1("trend B without week of 23 Nov", s[s$week != 5, ], tr("pB"), "day")
sc <- as.data.frame(readRDS(file.path(P, "NBA Analytics/cache/matchups_schedule_2027.rds")))
sc <- sc[as.Date(sc$game_date) < as.Date("2026-12-24") & sc$status_type_completed %in% TRUE, ]
R$n_results <- nrow(sc); hs <- as.numeric(sc$home_score); as_ <- as.numeric(sc$away_score)
G <- data.frame(d = as.Date(rep(sc$game_date, 2)), t = c(sc$home_abbreviation, sc$away_abbreviation), mg = c(hs - as_, as_ - hs))
std <- function(t, day) { z <- G$mg[G$t == t & G$d < as.Date(day)]; sum(z) / (length(z) + 10) }
s$std <- mapply(std, s$ha, s$day) - mapply(std, s$aa, s$day)
stopifnot(all(s$ha %in% G$t), all(s$aa %in% G$t))
ad <- function(q) function(d) unname(coef(glm(d$y ~ qlogis(d[[q]]) + d$std, family = binomial))[3])
for (q in c("pB", "pA")) for (l in c(FALSE, TRUE)) rep1(paste("added season-margin term", q, if (l) "late" else "early"), s[s$late == l, ], ad(q), "day")

cat("\n== Part 4: chance, all 448 logged\n")
sl <- function(d) unname(coef(suppressWarnings(glm.fit(cbind(1, qlogis(d$p)), d$y, family = binomial())))[2])
scan <- function(d, o) { r <- match(d$game_date, o); n <- cumsum(tabulate(r, length(o))); c0 <- which(n >= 60 & nrow(d) - n >= 60)
  v <- sapply(c0, function(k) sl(d[r <= k, ]) - sl(d[r > k, ])); list(o = o[c0 + 1], v = v) }
dts <- sort(unique(g$game_date)); ob <- scan(g, dts); b <- which.max(abs(ob$v))
cat("largest slope change", round(ob$v[b], 3), "at", ob$o[b], " at 17 Nov", round(ob$v[ob$o == "2026-11-17"], 3), "\n")
pm <- replicate(NB, max(abs(scan(g, sample(dts))$v))); R$scan <- list(max = ob$v[b], at = ob$o[b], p = mean(pm >= abs(ob$v[b])))
cat("share of shuffles at least as big:", R$scan$p, "\n")
write.csv(m, "docs/research/nov17/paired.csv", row.names = FALSE)
jsonlite::write_json(R, "docs/research/nov17/results.json", auto_unbox = TRUE, digits = 6, pretty = TRUE)
