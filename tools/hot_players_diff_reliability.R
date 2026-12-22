# ==============================================================================
# tools/hot_players_diff_reliability.R - is the difference column steady enough to sort?
#
# Amendment 2 of docs/research/hot_players_reliability_rules.md. Same data, seed
# and bars as tools/hot_players_reliability.R; reads its scales from that file's
# results. Fetches nothing.
#
# Usage: HP_BOX_DIR=<folder of player_box_*.rds> Rscript tools/hot_players_diff_reliability.R
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R"); source("R/standard_scores.R"); source("R/hot_players.R")

OUT <- "docs/research/hot_players_diff_reliability.json"
MAIN <- "docs/research/hot_players_reliability.json"
SEASONS <- c(2017:2019, 2021:2026)
CHECK_DAYS <- c(60L, 90L, 120L, 150L); MIN_PLAYERS <- 100L; EARLIER <- 20L
N_BOOT <- as.integer(Sys.getenv("HP_N_BOOT", "1000")); SEED <- 20261221L
MD5 <- c(player_box_2017.rds = "12d0d87e164a0897e13a2dced393c4a3", player_box_2018.rds = "8565404249665dc7386951e9c29e7e22",
         player_box_2019.rds = "8561fc3222f3c8e7935d257bd2727dbe", player_box_2021.rds = "2776f2fa0a9f681c6dce8bb423188de7",
         player_box_2022.rds = "7197f956ef5b56d01d8edc488e30c447", player_box_2023.rds = "2e6a05d81acdc882a96ac8c3e68b446b",
         player_box_2024_2026.rds = "783764ae5cdce1dafa2149a3b2249409")

if (length(system("git status --porcelain --untracked-files=no", intern = TRUE))) stop("commit tracked changes first")
files <- file.path(Sys.getenv("HP_BOX_DIR"), names(MD5))
if (!all(file.exists(files))) stop("missing box scores")
if (!identical(unname(tools::md5sum(files)), unname(MD5))) stop("a box-score file differs from the rules' copy")
main <- fromJSON(MAIN, simplifyVector = FALSE)
k <- names(HP_STATS)
z_types <- lapply(stats::setNames(k, k), function(s) main$scales[[s]]$z_type)
ranked <- Filter(function(r) r$status == "ranked", main$results)

bySeason <- unlist(lapply(files, function(f) { d <- hp_clean_box(readRDS(f)); split(d, d$season) }), recursive = FALSE)
names(bySeason) <- sub(".*\\.", "", names(bySeason)); bySeason <- bySeason[as.character(SEASONS)]
stopifnot(!any(vapply(bySeason, is.null, logical(1))))

# Per season and date: each player's difference in the odd half and the even half.
halves <- function(n, day, s, type) do.call(rbind, lapply(names(bySeason), function(sn) {
  d <- bySeason[[sn]]; L <- hp_eligible(d, 2L * n, min(d$date) + day)
  L <- Filter(function(g) nrow(g) >= 2L * n + EARLIER, L)
  if (length(L) < MIN_PLAYERS) return(NULL)
  M <- t(vapply(L, function(g) {
    w <- utils::tail(g[[s]], 2L * n); u <- utils::head(g[[s]], nrow(g) - 2L * n)
    c(mean(w[c(TRUE, FALSE)]), mean(u[c(TRUE, FALSE)]), mean(w[c(FALSE, TRUE)]), mean(u[c(FALSE, TRUE)]))
  }, numeric(4)))
  M[] <- z_transform(as.vector(M), type)
  da <- (M[, 1] - M[, 2]) / stats::sd(M[, 1]); db <- (M[, 3] - M[, 4]) / stats::sd(M[, 3])
  data.frame(id = names(L), season = sn, a = da - mean(da), b = db - mean(db))
}))

set.seed(SEED); rows <- list()
for (x in ranked) {
  n <- x$window; s <- x$stat
  low_of <- function(type) {
    H <- Filter(Negate(is.null), stats::setNames(lapply(CHECK_DAYS, function(day) halves(n, day, s, type)), CHECK_DAYS))
    r <- vapply(H, function(h) stats::cor(h$a, h$b), numeric(1)); list(H = H, r = r, low = min(r))
  }
  P <- low_of("plain"); S <- if (z_types[[s]] == "plain") P else low_of(z_types[[s]])
  use <- if (S$low < P$low) S else P
  h <- use$H[[which.min(use$r)]]; ix <- split(seq_len(nrow(h)), h$id)
  bt <- replicate(N_BOOT, { i <- unlist(ix[sample.int(length(ix), replace = TRUE)], use.names = FALSE); stats::cor(h$a[i], h$b[i]) })
  low <- round(use$low, 3)
  rows[[length(rows) + 1L]] <- list(window = n, stat = s, r = low, r_plain = round(P$low, 3), r_shown_scale = round(S$low, 3),
    r_low = round(unname(stats::quantile(bt, .025)), 3), r_high = round(unname(stats::quantile(bt, .975)), 3),
    spearman_brown = round(2 * low / (1 + low), 3),  # reported only; the bars use r
    deciding_day = as.integer(names(use$r)[which.min(use$r)]), r_by_day = as.list(round(use$r, 3)),
    player_seasons = nrow(h), seasons = length(unique(h$season)),
    status = if (low >= SS_BAR_RANKED) "ranked" else if (low >= SS_BAR_EARLY_READ) "early_read" else "hidden")
}
write_json_atomic(list(schema_version = 1L, rules = "docs/research/hot_players_reliability_rules.md (amendment 2)",
  skill = "stat-study v1.3", run_date = as.character(Sys.Date()), source_commit = system("git rev-parse HEAD", intern = TRUE),
  seasons = SEASONS, earlier_games = EARLIER, n_boot = N_BOOT, seed = SEED, results = rows), OUT, auto_unbox = TRUE, pretty = TRUE)
print(do.call(rbind, lapply(rows, function(z) as.data.frame(z[c("window", "stat", "r", "r_plain", "r_shown_scale", "r_low", "r_high", "deciding_day", "player_seasons", "status")]))), row.names = FALSE)
