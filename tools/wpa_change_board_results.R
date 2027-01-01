# ==============================================================================
# tools/wpa_change_board_results.R - issue 676: reads the night files of tools/wpa_change_board_study.R and writes
# docs/research/wpa_change_board_results.json, _listed.csv, _nightly.csv and _first.csv. The rules decide everything here.
# Usage: Rscript tools/wpa_change_board_results.R <scratch> <output folder>
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
a <- commandArgs(TRUE); S <- normalizePath(a[1], "/"); DIR <- a[2]
for (f in c("R/atomic_write.R", "R/hot_players.R", "R/change_board_fields.R", "R/change_board.R", "tools/change_board_study_lib.R", "tools/wpa_change_board_lib.R")) source(f)
NBOOT <- 2000L
read_group <- function(g) { dir <- file.path(S, "board", g); m <- file.path(dir, "meta.rds"); if (!file.exists(m)) return(NULL)
  m <- readRDS(m); f <- file.path(dir, paste0(m$nights, ".rds")); if (!all(file.exists(f))) stop(g, ": ", sum(!file.exists(f)), " nights missing")
  m$rows <- do.call(rbind, lapply(f, function(x) readRDS(x)$rows)); m }
views <- expand.grid(n = WCB_WINDOWS, stat = names(WCB_STATS), stringsAsFactors = FALSE)[, 2:1]
pick <- function(x, s, n, r = NULL) x[x$stat == s & x$n == n & (if (is.null(r)) TRUE else x$run == r), , drop = FALSE]
boot_sum <- function(id, w, all_ids) { v <- as.numeric(table(factor(id, all_ids))); B <- length(all_ids); if (!B) return(c(NA, NA))
  unname(quantile(vapply(seq_len(NBOOT), function(i) sum(v[sample.int(B, B, TRUE)]), 0), c(.025, .975))) }

season_views <- function(G) {
  x <- G$rows; first_night <- min(as.Date(G$nights)); all_n <- as.Date(G$nights)
  s28 <- seq(first_night, max(all_n), by = 28); s28 <- unique(as.Date(vapply(as.character(s28), function(t) as.character(min(all_n[all_n >= as.Date(t)])), "")))
  set.seed(WCB_SEED)
  lapply(seq_len(nrow(views)), function(i) { s <- views$stat[i]; n <- views$n[i]; v <- pick(x, s, n); rl <- v[v$run == "real", ]
    nt <- length(unique(rl$night)); lis <- function(r, y = v) sum(y$listed[y$run == r]); runs <- names(G$runs)
    real <- lis("real"); ch <- lis("fixden"); oth <- vapply(names(WCB_FIXDEN)[-1], lis, 0L); ver <- wcb_verdict(real, ch, nt, oth)
    per_run <- lapply(setNames(runs, runs), function(r) { z <- v[v$run == r & v$listed, ]; list(listings = nrow(z), players = length(unique(z$id)), first_listings = nrow(wcb_first(z))) })
    v28 <- v[v$night %in% s28, ]; n28 <- length(unique(v28$night[v28$run == "real"])); sh <- mean(vapply(names(WCB_SHUFFLE1), lis, 0L))
    chk <- list(every_28_days = list(nights = n28, real = lis("real", v28), chance = lis("fixden", v28), floor = 10 * n28 / 53, pass = wcb_pass(lis("real", v28), lis("fixden", v28), n28)),
                shuffle_baseline = list(chance = sh, pass = wcb_pass(real, sh, nt)), unscaled_residuals = list(chance = lis("unscaled"), pass = wcb_pass(real, lis("unscaled"), nt)))
    disagree <- ver$result == "pass" && any(!vapply(chk, `[[`, NA, "pass"))
    ids <- unique(rl$id)
    list(stat = s, window = n, exploratory = !n %in% WCB_BOARD_WINDOWS, nights_tested = nt, players_per_night = nrow(rl) / max(nt, 1), players_tested = length(ids),
         floor_plain = 10, floor_scaled = 10 * nt / 53, floor_listings_needed = ceiling(10 * nt / 53 - 1e-9), real = real, chance = ch, ratio = if (ch > 0) real / ch else NULL,
         ratio_met = ch == 0 || real >= 4 * ch, plain_floor_met = real >= 10, scaled_floor_met = real >= 10 * nt / 53, chance_other_draws = unname(oth),
         result = if (!nt) "not tested" else if (disagree) "pass, checks disagree" else ver$result, borderline = nt > 0 && ver$borderline,
         real_interval = boot_sum(rl$id[rl$listed], NULL, ids), chance_interval = boot_sum(v$id[v$run == "fixden" & v$listed], NULL, ids), smallest_p = if (nrow(rl)) min(rl$p) else NULL,
         runs = per_run, checks = chk) })
}
side_group <- function(G) lapply(seq_len(nrow(views)), function(i) { v <- pick(G$rows, views$stat[i], views$n[i]); r <- sum(v$listed & v$run == "real"); c0 <- sum(v$listed & v$run == "fixden"); nt <- length(unique(v$night[v$run == "real"]))
  list(stat = views$stat[i], window = views$n[i], nights_tested = nt, real = r, chance = c0, floor_scaled = 10 * nt / 53, pass = wcb_pass(r, c0, nt)) })

first_all <- function(G) { l <- G$rows[G$rows$listed & G$rows$run %in% c("real", names(WCB_SHUFFLE1)), ]
  do.call(rbind, lapply(split(l, l$run), function(z) { f <- wcb_held(wcb_first(z), G$d, G$runs[[z$run[1]]]); f })) }
held_table <- function(f) { set.seed(WCB_SEED)
  one <- function(z) { z <- z[!is.na(z$held), ]; if (!nrow(z)) return(list(held = 0, of = 0)); id <- paste(z$run, z$id); s <- tapply(z$held, id, sum); k <- tapply(z$held, id, length); B <- length(s)
    q <- quantile(vapply(seq_len(NBOOT), function(i) { j <- sample.int(B, B, TRUE); sum(s[j]) / sum(k[j]) }, 0), c(.025, .975)); list(held = sum(z$held), of = nrow(z), share = mean(z$held), interval = unname(q), players = B, optimistic = B < 30) }
  both <- function(z) list(real = one(z[z$run == "real", ]), no_change = one(z[z$run != "real", ]), real_too_few_later_games = sum(is.na(z$held) & z$run == "real"))
  list(per_view = lapply(seq_len(nrow(views)), function(i) c(as.list(views[i, ]), both(f[f$stat == views$stat[i] & f$n == views$n[i], ]))),
       pooled = lapply(names(WCB_STATS), function(s) { z <- f[f$stat == s & f$n %in% WCB_BOARD_WINDOWS, ]; list(stat = s, all = both(z), up = both(z[z$direction == "up", ]), down = both(z[z$direction == "down", ])) })) }

# The first measurement's unverified figures, as Amendment 8 defines them.
swing <- function(G) { d <- G$d; k <- table(d$id); mp <- tapply(d$min, d$id, mean); reg <- names(k)[k >= 20 & mp[names(k)] >= HP_MIN_MPG]; e <- d[d$id %in% reg, ]
  need <- function(sd1, n) { r <- pick(G$rows, "wpa_raw", n, "real"); if (!nrow(r)) return(NULL); m <- nrow(r) / length(unique(r$night)); g <- median(r$games); list(tests = m, games = g, change = qnorm(1 - 0.10 / (2 * m)) * sd1 * sqrt(1 / n + 1 / (g - n))) }
  list(regulars = length(reg), stats = lapply(names(WCB_STATS), function(s) { x <- e[[WCB_STATS[[s]]]]; p36 <- 36 * x / e$min
    lev <- 36 * tapply(x, e$id, sum) / tapply(e$min, e$id, sum); avg <- tapply(x, e$id, mean); sg <- median(tapply(x, e$id, sd)); s36 <- median(tapply(p36, e$id, sd))
    l <- G$rows[G$rows$run == "real" & G$rows$stat == s & G$rows$listed, ]
    list(stat = s, per_game = list(swing = sg, averages_sd = sd(avg)), per_36 = list(swing = s36, averages_sd = sd(lev)), need_per_36 = setNames(lapply(WCB_BOARD_WINDOWS, function(n) need(s36, n)), WCB_BOARD_WINDOWS),
         need_per_game_18 = need(sg, 18L), smallest_listed_change_per_36 = if (nrow(l)) min(abs(l$change)) else NULL) })) }

M <- read_group("main"); H <- read_group("home"); E <- read_group("g20"); C <- read_group("now"); stopifnot(!is.null(M))
pack <- function(G) { f <- first_all(G); list(views = season_views(G), held = held_table(f), swing = swing(G), first = f, counts = G$counts, nights = length(G$nights), first_night = min(as.character(G$nights)), last_night = max(as.character(G$nights)), player_games = nrow(G$d), players = length(unique(G$d$id)), commit = G$commit, wpa_md5 = G$wpa_md5) }
P <- list(`2025-26` = pack(M)); if (!is.null(C)) P$`2026-27` <- pack(C)
CK <- list(fixed_home_margins = if (!is.null(H)) side_group(H), from_game_20 = if (!is.null(E)) side_group(E))
for (nm in names(CK)) for (i in seq_len(nrow(views))) { b <- P[[1]]$views[[i]]; if (b$result == "pass" && !is.null(CK[[nm]]) && !CK[[nm]][[i]]$pass) P[[1]]$views[[i]]$result_note <- c(b$result_note, paste("fails under", nm)) }
csv <- function(G, season, keep) { x <- G$rows; x <- x[x$listed & keep(x), ]; x$season <- season; m <- match(x$id, G$d$id); x$name <- G$d$name[m]; x[order(x$run, x$stat, x$n, x$night, x$id), ] }
listed <- rbind(csv(M, "2025-26", function(x) TRUE), if (!is.null(C)) csv(C, "2026-27", function(x) TRUE))
nightly <- do.call(rbind, lapply(Filter(Negate(is.null), list(M, C)), function(G) { x <- G$rows; z <- aggregate(cbind(tested = 1, listed = as.integer(x$listed)), x[c("night", "run", "stat", "n")], sum); z$season <- if (G$season == 2026L) "2025-26" else "2026-27"; z }))
firsts <- do.call(rbind, lapply(names(P), function(s) { f <- P[[s]]$first; if (!nrow(f)) return(NULL); f$season <- s; G <- if (s == "2025-26") M else C; f$name <- G$d$name[match(f$id, G$d$id)]; f }))
for (s in names(P)) P[[s]]$first <- NULL
fl <- file.path(S, "floor.json")
res <- list(skill = "stat-study v1.3", issue = 676, settings = list(seed = WCB_SEED, boot = NBOOT, windows = WCB_WINDOWS, stats = names(WCB_STATS)), seasons = P, checks_2025_26 = CK, floor_count = if (file.exists(fl)) fromJSON(fl),
            audit = list(source_commit = system2("git", c("rev-parse", "HEAD"), stdout = TRUE), dirty = length(system2("git", c("status", "--porcelain", "--untracked-files=no"), stdout = TRUE)) > 0))
f <- function(x) file.path(DIR, paste0("wpa_change_board_", x))
write_json_atomic(res, f("results.json"), auto_unbox = TRUE, pretty = TRUE, digits = 6, null = "null", na = "null")
write_csv_atomic(listed, f("listed.csv"), row.names = FALSE); write_csv_atomic(nightly, f("nightly.csv"), row.names = FALSE); write_csv_atomic(firsts, f("first.csv"), row.names = FALSE)
for (s in names(P)) { cat(s, "nights", P[[s]]$nights, "\n"); for (v in P[[s]]$views) cat(sprintf("%-12s %2d nights %3d per night %5.1f real %3d chance %3d (others %s) floor %4.1f need %2d %s%s\n", v$stat, v$window, v$nights_tested, v$players_per_night, v$real, v$chance, paste(v$chance_other_draws, collapse = ","), v$floor_scaled, v$floor_listings_needed, v$result, if (v$borderline) " (borderline)" else "")) }
