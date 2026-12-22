# ==============================================================================
# tools/hot_players_reliability.R - is an n-game average steady enough to rank?
#
# One-off check for the Hot Players board. Rules committed first:
# docs/research/hot_players_reliability_rules.md. Reads completed seasons only;
# fetches nothing. The nightly stage reads the JSON this writes.
#
# Usage: HP_BOX_DIR=<folder of player_box_*.rds> Rscript tools/hot_players_reliability.R
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
source("R/atomic_write.R"); source("R/standard_scores.R"); source("R/hot_players.R")

OUT <- "docs/research/hot_players_reliability.json"
RULES <- "docs/research/hot_players_reliability_rules.md"
SEASONS <- c(2017:2019, 2021:2026)                 # rules: no 2019-20, no 2026-27
CHECK_DAYS <- c(60L, 90L, 120L, 150L)              # rules
MIN_PLAYERS <- 100L                                # rules
N_BOOT <- as.integer(Sys.getenv("HP_N_BOOT", "1000"))
SEED <- 20261221L                                  # rules
MD5 <- c(player_box_2017.rds = "12d0d87e164a0897e13a2dced393c4a3", player_box_2018.rds = "8565404249665dc7386951e9c29e7e22",
         player_box_2019.rds = "8561fc3222f3c8e7935d257bd2727dbe", player_box_2021.rds = "2776f2fa0a9f681c6dce8bb423188de7",
         player_box_2022.rds = "7197f956ef5b56d01d8edc488e30c447", player_box_2023.rds = "2e6a05d81acdc882a96ac8c3e68b446b",
         player_box_2024_2026.rds = "783764ae5cdce1dafa2149a3b2249409")

if (length(system("git status --porcelain --untracked-files=no", intern = TRUE))) stop("commit tracked changes first")
box <- Sys.getenv("HP_BOX_DIR"); files <- file.path(box, names(MD5))
if (!all(file.exists(files))) stop("missing box scores: ", paste(names(MD5)[!file.exists(files)], collapse = ", "))
if (!identical(unname(tools::md5sum(files)), unname(MD5))) stop("a box-score file differs from the rules' copy")

k <- names(HP_STATS)
bySeason <- unlist(lapply(files, function(f) {
  d <- hp_clean_box(readRDS(f)); split(d, d$season) }), recursive = FALSE)
names(bySeason) <- sub(".*\\.", "", names(bySeason))
bySeason <- bySeason[as.character(SEASONS)]
stopifnot(!any(vapply(bySeason, is.null, logical(1))))

# scale_of: per stat, the scale its averages are put on before the halves are compared.
halves <- function(n, day, scale_of) do.call(rbind, lapply(names(bySeason), function(s) {
  d <- bySeason[[s]]; L <- hp_eligible(d, 2L * n, min(d$date) + day)
  if (length(L) < MIN_PLAYERS) return(NULL)
  A <- t(vapply(L, function(g) { w <- as.matrix(utils::tail(g[k], 2L * n)); c(colMeans(w[seq(1, 2 * n, 2), ]), colMeans(w[seq(2, 2 * n, 2), ])) },
                numeric(2L * length(k))))
  for (j in seq_along(k)) for (o in c(0L, length(k))) A[, j + o] <- z_transform(A[, j + o], scale_of[[k[j]]])
  a <- scale(A, scale = FALSE); colnames(a) <- c(paste0("a_", k), paste0("b_", k))
  data.frame(id = names(L), season = s, a, row.names = NULL)
}))
skews <- function(n) unlist(lapply(bySeason, function(d) lapply(CHECK_DAYS, function(day) {
  r <- hp_window_rows(d, n, min(d$date) + day)
  if (is.null(r) || nrow(r) < MIN_PLAYERS) return(NULL)
  vapply(k, function(s) abs(sample_skewness(r[[paste0("now_", s)]])), numeric(1))
})), recursive = FALSE)

sk <- do.call(c, lapply(HP_WINDOWS, skews))
S <- do.call(rbind, sk[!vapply(sk, is.null, logical(1))]); med <- apply(S, 2, stats::median)
z_types <- lapply(stats::setNames(k, k), function(s) if (med[s] > SS_SKEW_LIMIT) "sqrt" else "plain")
raw_scale <- lapply(z_types, function(x) "plain")
by_day <- function(n, scale_of) {
  H <- stats::setNames(lapply(CHECK_DAYS, function(day) halves(n, day, scale_of)), CHECK_DAYS)
  H[!vapply(H, is.null, logical(1))]
}

set.seed(SEED); rows <- list()
for (n in HP_WINDOWS) {
  both <- list(plain = by_day(n, raw_scale), shown = by_day(n, z_types))
  for (s in k) {
    # Amendment 1: the lower of the averages' own r and r on the scale the score uses.
    low_of <- function(H) min(vapply(H, function(h) stats::cor(h[[paste0("a_", s)]], h[[paste0("b_", s)]]), numeric(1)))
    r_plain <- low_of(both$plain); r_shown <- low_of(both$shown)
    H <- if (r_shown < r_plain) both$shown else both$plain
    r <- vapply(H, function(h) stats::cor(h[[paste0("a_", s)]], h[[paste0("b_", s)]]), numeric(1))
    h <- H[[which.min(r)]]; a <- h[[paste0("a_", s)]]; b <- h[[paste0("b_", s)]]
    ix <- split(seq_along(a), h$id)
    bt <- replicate(N_BOOT, { i <- unlist(ix[sample.int(length(ix), replace = TRUE)], use.names = FALSE); stats::cor(a[i], b[i]) })
    low <- min(r)
    rows[[length(rows) + 1L]] <- list(
      window = n, stat = s, r = round(low, 3), r_plain = round(r_plain, 3), r_shown_scale = round(r_shown, 3), r_low = round(unname(stats::quantile(bt, .025)), 3), r_high = round(unname(stats::quantile(bt, .975)), 3),
      spearman_brown = round(2 * low / (1 + low), 3), deciding_day = as.integer(names(r)[which.min(r)]),
      r_by_day = as.list(round(r, 3)), player_seasons = nrow(h), players = length(ix), seasons = length(unique(h$season)),
      status = if (round(low, 3) >= SS_BAR_RANKED) "ranked" else if (round(low, 3) >= SS_BAR_EARLY_READ) "early_read" else "hidden")
  }
}
write_json_atomic(list(
  schema_version = 1L, rules = RULES, skill = "stat-study v1.3", run_date = as.character(Sys.Date()),
  source_commit = system("git rev-parse HEAD", intern = TRUE), seasons = SEASONS, n_boot = N_BOOT, seed = SEED,
  bars = list(ranked = SS_BAR_RANKED, early_read = SS_BAR_EARLY_READ),
  scales = lapply(stats::setNames(k, k), function(s) list(median_abs_skewness = round(unname(med[s]), 2),
    z_type = z_types[[s]])),
  results = rows), OUT, auto_unbox = TRUE, pretty = TRUE)
x <- do.call(rbind, lapply(rows, function(z) as.data.frame(z[c("window", "stat", "r", "r_plain", "r_shown_scale", "r_low", "r_high", "deciding_day", "player_seasons", "seasons", "status")])))
print(x, row.names = FALSE); print(round(med, 2))
