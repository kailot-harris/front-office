# Arena-effect study (NBA_analytics#626). Rules: docs/research/arena_effect_rules.json.
# Do a team's opponents' shot zones and accuracy agree between its home and road
# games as well as they agree between odd and even games? Research only.
# Usage: Rscript tools/arena_effect_study.R   (ARENA_N_BOOT shrinks resamples for a smoke run)
suppressPackageStartupMessages(library(jsonlite))
for (f in c("defensive_onoff", "team_shot_defence", "arena_effect", "atomic_write")) source(file.path("R", paste0(f, ".R")))
# ARENA_REHEARSAL=<folder> runs the same code on synthetic files (tools/arena_effect_rehearsal.R):
# rules, data and results all live in that folder, and any real data file is refused.
REH <- Sys.getenv("ARENA_REHEARSAL"); real <- fromJSON("docs/research/arena_effect_rules.json")
OUT <- if (nzchar(REH)) REH else "docs/research"
rules <- if (nzchar(REH)) fromJSON(file.path(REH, "arena_effect_rules.json")) else real
N_BOOT <- as.integer(Sys.getenv("ARENA_N_BOOT", rules$n_boot)); set.seed(rules$seed)

git <- function(...) system2("git", shQuote(c(...)), stdout = TRUE)
if (!nzchar(REH)) {
  if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files; commit first")
  for (f in c("tools/arena_effect_study.R", "R/arena_effect.R", "docs/research/arena_effect_rules.json"))
    if (!length(git("ls-files", f))) stop(f, " is not committed")
}
DIR <- if (nzchar(REH)) REH else rules$data_dir
for (i in seq_len(nrow(rules$data_files))) { f <- file.path(DIR, rules$data_files$file[i])
  if (!file.exists(f)) stop("missing data file ", f)
  m <- unname(tools::md5sum(f)); if (m != rules$data_files$md5[i]) stop("md5 differs from the rules: ", f)
  if (nzchar(REH) && m %in% real$data_files$md5) stop("rehearsal refuses a real data file: ", f) }

FRESH <- rules$seasons_fresh; SEEN <- rules$season_explored; NOW <- rules$season_in_progress
espn_file <- function(y) file.path(DIR, if (y >= 2026) sprintf("nba_pbp_%d.rds", y) else sprintf("pbp_%d.rds", y))
quality <- list(); espn <- list(); nba <- list()
for (y in c(FRESH, SEEN, NOW)) {
  cat("loading", y, "\n"); s <- ae_shots_espn(readRDS(espn_file(y)), y); espn[[as.character(y)]] <- s
  q <- list(season = y, shots = nrow(s), games = length(unique(s$g)), teams = length(unique(s$home)),
            dropped_exhibition_shots = attr(s, "dropped")[["exhibition"]], dropped_no_zone = attr(s, "dropped")[["no_zone"]],
            default_location_share = mean(s$default_xy))
  if (y <= SEEN) { n <- ae_shots_nba(readRDS(file.path(DIR, sprintf("drs_shots_%d.rds", y))), y, s); nba[[as.character(y)]] <- n
    q$nba_games <- attr(n, "match")[["games"]]; q$nba_games_matched <- attr(n, "match")[["matched"]] }
  quality[[length(quality) + 1]] <- q
}
bind <- function(l, ys) do.call(rbind, l[as.character(ys)])
tg_all <- ae_team_games(bind(espn, c(FRESH, SEEN, NOW))); tg_nba <- ae_team_games(bind(nba, c(FRESH, SEEN)))
nodef <- bind(espn, FRESH); tg_nodef <- ae_team_games(nodef[!nodef$default_xy, ])
pick <- function(tg, ys) tg[tg$season %in% ys, , drop = FALSE]

# One measure: point figures, intervals for both block choices, and each season left out.
ORIENT <- c("r_odd_even", "r_home_road", "diff", "r_gap", "shrink", "r_home_road_adj", "adj_gain", "adj_diff")
run <- function(d) {
  est <- ae_stats(d); ys <- sort(unique(d$season)); ci <- list()
  ci$team <- ae_ci(ae_boot(d, d$team, N_BOOT)); ci$team_season <- ae_ci(ae_boot(d, paste(d$season, d$team), N_BOOT))
  if (length(ys) > 2) for (y in ys) { e <- d[d$season != y, ]
    ci[[paste0("team_without_", y)]] <- ae_ci(ae_boot(e, e$team, N_BOOT))
    ci[[paste0("team_season_without_", y)]] <- ae_ci(ae_boot(e, paste(e$season, e$team), N_BOOT)) }
  for (k in names(ci)) dimnames(ci[[k]]) <- list(ORIENT, c("lo", "hi"))
  list(est = est, ci = ci, n = nrow(d))
}
ci_of <- function(r, stat) do.call(rbind, lapply(r$ci, function(m) m[stat, ]))
show <- function(r) { o <- lapply(setNames(ORIENT, ORIENT), function(k) list(est = r$est[[k]], ci_team = unname(r$ci$team[k, ]), ci_team_season = unname(r$ci$team_season[k, ])))
  o$team_seasons <- r$n; o }
detect <- function(r, stat) max((r$ci$team[stat, 2] - r$ci$team[stat, 1]) / 2, (r$ci$team_season[stat, 2] - r$ci$team_season[stat, 1]) / 2)

SMALL <- rules$smallest_difference$r
main <- list(); rows <- list(); extra <- list()
for (m in AE_MEASURES) { cat("scoring", m, "\n")
  d <- ae_team_seasons(tg_all, m); f <- d[d$season %in% FRESH, ]; r <- run(f)
  nd <- ae_team_seasons(tg_nodef, m); rn <- run(nd)      # check: without shots at ESPN's default location
  extra[[m]] <- rn
  # previous-season gap (other games entirely) against this season's opponents' gap
  prev <- f$own_gap[match(paste(f$season - 1, f$team), paste(f$season, f$team))]
  pv <- f[!is.na(prev), ]; pg <- ae_centre(prev[!is.na(prev)], pv$season); og <- ae_centre(pv$opp_gap, pv$season)
  pb <- replicate(N_BOOT, { i <- unlist(split(seq_along(pg), pv$team)[sample.int(length(unique(pv$team)), replace = TRUE)]); cor(pg[i], og[i]) })
  nba_d <- ae_team_seasons(tg_nba, m); nf <- nba_d[nba_d$season %in% FRESH, ]; rb <- run(nf)
  j <- match(paste(f$season, f$team), paste(nf$season, nf$team))
  ci_diff <- rbind(ci_of(r, "diff"), nodefault_team = rn$ci$team["diff", ], nodefault_team_season = rn$ci$team_season["diff", ])
  ci_gain <- rbind(ci_of(r, "adj_gain"), nodefault_team = rn$ci$team["adj_gain", ], nodefault_team_season = rn$ci$team_season["adj_gain", ])
  x <- show(r); lo <- min(x$r_odd_even$est, x$r_home_road$est); la <- min(x$r_odd_even$est, x$r_home_road_adj$est)
  tier <- function(v) if (v >= .7) "ranked" else if (v >= .5) "early read" else "hidden"
  main[[m]] <- c(x, list(verdict_diff = ae_verdict(ci_diff, SMALL), detectable_diff = detect(r, "diff"),
    verdict_adj_gain = ae_verdict(ci_gain, SMALL), detectable_adj_gain = detect(r, "adj_gain"),
    tier_odd_even = tier(x$r_odd_even$est), tier_lower_of_both = tier(lo), tier_adjusted = tier(la),
    gap_sd = sd(ae_centre(f$own_gap, f$season)), largest_change = max(abs(x$shrink$est * ae_centre(f$own_gap, f$season) * f$n_home / (f$n_home + f$n_road))),
    mean_change = mean(abs(x$shrink$est * ae_centre(f$own_gap, f$season) * f$n_home / (f$n_home + f$n_road))),
    previous_season_gap = list(est = cor(pg, og), ci_team = quantile(pb, c(.025, .975), names = FALSE), team_seasons = length(pg)),
    without_default_location = list(diff = rn$est[["diff"]], r_gap = rn$est[["r_gap"]]),
    nba_stats = c(show(rb), list(verdict_diff = ae_verdict(ci_of(rb, "diff"), SMALL), detectable_diff = detect(rb, "diff"),
      r_gap_with_espn = cor(ae_centre(f$own_gap, f$season), ae_centre(nf$own_gap[j], nf$season[j])))),
    explored_season = as.list(ae_stats(d[d$season == SEEN, ])), season_in_progress = as.list(ae_stats(d[d$season == NOW, ])),
    by_season = lapply(setNames(FRESH, FRESH), function(y) as.list(ae_stats(f[f$season == y, ]))),
    checks_diff = lapply(setNames(rownames(ci_diff), rownames(ci_diff)), function(k) unname(ci_diff[k, ]))))
  rows[[m]] <- cbind(measure = m, rbind(cbind(source = "ESPN", d), cbind(source = "NBA Stats", nba_d)))
}

# Player on-floor minus off-floor rim share, 2025-26: how far does the building effect move it?
p26 <- as.data.frame(readRDS(espn_file(SEEN))); st <- as.data.frame(readRDS(file.path(DIR, "stint_lineups.rds")))
g <- player_game_onoff(join_shots_to_stints(rim_shift_opponent_shots(p26), st[as.integer(st$season) == SEEN, ]))
d26 <- ae_team_seasons(pick(tg_all, SEEN), "share_rim"); eff <- setNames(main$share_rim$shrink$est * (d26$own_gap - mean(d26$own_gap)), d26$team)
hm <- unique(espn[[as.character(SEEN)]][, c("g", "home")]); e <- setNames(eff[hm$home], hm$g); g <- g[g$game_id %in% names(e), ]
pc <- ae_player_shift_change(g, e); pc <- pc[pc$on_all >= rules$player_min_shots & pc$off_all > 0, ]
player <- list(season = SEEN, players = nrow(pc), min_on_floor_shots = rules$player_min_shots, sd_shift = sd(pc$shift), sd_change = sd(pc$change),
               largest_change = max(abs(pc$change)), r_shift_adjusted = cor(pc$shift, pc$shift - pc$change))

prim <- main[[rules$primary$measure]]
res <- list(settings = list(issue = rules$issue, seed = rules$seed, n_boot = N_BOOT, level = 95, smallest_difference = SMALL,
              seasons_fresh = FRESH, season_explored = SEEN, season_in_progress = NOW, blocks_team = 30, blocks_team_season = prim$team_seasons),
  audit = list(skill_version = "stat-study v1.3", source_commit = git("rev-parse", "HEAD"),
               rules_commit = tail(git("log", "--format=%H", "--", "docs/research/arena_effect_rules.json"), 1),
               run_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), data_files = rules$data_files),
  data_quality = quality, primary = c(list(measure = rules$primary$measure), prim), measures = main, player_rim_shift = player,
  verdicts = list(primary = prim$verdict_diff, diff = lapply(main, `[[`, "verdict_diff"), adj_gain = lapply(main, `[[`, "verdict_adj_gain"),
                  nba_stats_diff = lapply(main, function(m) m$nba_stats$verdict_diff)))
write_atomic(file.path(OUT, "arena_effect_study_results.json"), function(p) write_json(res, p, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE))
write_csv_atomic(do.call(rbind, rows), file.path(OUT, "arena_effect_team_seasons.csv"), row.names = FALSE)
tab <- t(sapply(main, function(m) c(OE = m$r_odd_even$est, HR = m$r_home_road$est, diff = m$diff$est, lo = m$diff$ci_team[1], hi = m$diff$ci_team[2], gap = m$r_gap$est,
  prev = m$previous_season_gap$est, adjHR = m$r_home_road_adj$est, nbaOE = m$nba_stats$r_odd_even$est, nbaHR = m$nba_stats$r_home_road$est, nbaGap = m$nba_stats$r_gap$est, src = m$nba_stats$r_gap_with_espn)))
print(round(tab, 2)); print(unlist(res$verdicts)); str(player)
