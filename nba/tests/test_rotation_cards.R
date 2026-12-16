# ==============================================================================
# tests/test_rotation_cards.R
# Tests for build_rotation_cards.R (NBA_analytics#303, R5): the FDR step, card
# ranking and caps, the Impact-only test family (#317), the near-qualifying
# window, per-stat floors, and the rotation map and index files.
#
# Runs without cache/ on CI. Inputs are test-only: model output built in
# tests/fixtures/rotation_cards_fixture.R and the contract fixture
# web/tests/fixtures/rotations/nyk_stints_2026-27.json. Files are written only
# to a temporary directory.
#
# Plain script like the other tests/test_*.R files (PASS/FAIL lines, non-zero
# exit on failure).
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

REPO_ROOT <- normalizePath(".", winslash = "/", mustWork = TRUE)
if (!file.exists(file.path(REPO_ROOT, "build_rotation_cards.R"))) {
  REPO_ROOT <- normalizePath(file.path(REPO_ROOT, ".."), winslash = "/", mustWork = TRUE)
}

checks <- 0L
failures <- 0L
ok <- function(desc, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) {
    cat(sprintf("  PASS  %s\n", desc))
  } else {
    failures <<- failures + 1L
    cat(sprintf("  FAIL  %s\n", desc))
  }
}
is_error <- function(expr) inherits(tryCatch(expr, error = function(e) e), "error")

source(file.path(REPO_ROOT, "config.R"))
source(file.path(REPO_ROOT, "pbp_cache_utils.R"))
source(file.path(REPO_ROOT, "stint_clock_utils.R"))
source(file.path(REPO_ROOT, "rotation_models.R"))
source(file.path(REPO_ROOT, "build_rotation_cards.R"))
source(file.path(REPO_ROOT, "tests", "fixtures", "rotation_cards_fixture.R"))

# Per-stat floor constants may arrive in config.R (#302); these tests set their
# own, so clear any that exist and restore them at the end.
floor_names <- paste0("ROTATION_FLOOR_MINUTES_", toupper(ROTATION_STATS))
saved_floors <- mget(floor_names, envir = globalenv(), ifnotfound = list(NULL))
suppressWarnings(rm(list = floor_names, envir = globalenv()))

# ------------------------------------------------------------------------------
cat("1. The FDR step is p.adjust(method = \"BH\") over the Impact tests\n")
p_fixed <- (seq_len(24) / 25)^5
ok("ROTATION_FDR_METHOD is BH", identical(ROTATION_FDR_METHOD, "BH"))
ok("rotation_fdr_adjust equals p.adjust(BH) exactly on a fixed vector",
   identical(rotation_fdr_adjust(p_fixed), p.adjust(p_fixed, method = "BH")))
fit_p <- make_card_fit(n_pairs = 3L, p_value = rep_len(p_fixed, 33L))
imp_p <- rotation_stat_category(fit_p$stat) == "impact"
sel_p <- select_rotation_cards(fit_p, rotation_floors())
ok("select_rotation_cards corrects every qualified Impact test together, and only those",
   sel_p$tests == 24L && sum(imp_p) == 24L)
bh_ref <- rep(NA_real_, nrow(fit_p))
bh_ref[imp_p] <- p.adjust(fit_p$p_value[imp_p], method = "BH")
pass_ref <- imp_p & bh_ref <= ROTATION_FDR_Q & (fit_p$interval_low > 0 | fit_p$interval_high < 0)
ok("the number passing matches p.adjust(BH) over the Impact tests <= q with an interval excluding zero",
   sel_p$passed == sum(pass_ref, na.rm = TRUE))
got <- rbind(sel_p$cards, sel_p$also_passed)
key <- function(d) paste(d$player_a_id, d$player_b_id, d$stat)
ok("the adjusted p of each shown finding is its p.adjust(BH) value within the Impact family",
   nrow(got) > 0 && identical(got$p_adjusted, bh_ref[match(key(got), key(fit_p))]))
all_ref <- p.adjust(fit_p$p_value, method = "BH")
ok("the family matters: adjusting over all 33 tests would give other values",
   !identical(got$p_adjusted, all_ref[match(key(got), key(fit_p))]))
fit_na <- fit_p
fit_na$p_value[1:5] <- NA
sel_na <- select_rotation_cards(fit_na, rotation_floors())
ok("tests without a p-value are not counted in the correction (4 of the 5 are Impact)",
   sel_na$tests == 20L)

# ------------------------------------------------------------------------------
cat("2. Stat categories and the Impact-only family (#317)\n")
impact_stats <- c("net_rating", "off_rating", "def_rating", "ts_pct", "tov_rate", "oreb_rate",
                  "dreb_rate", "opp_efg_pct")
style_stats <- c("usage", "shot_mix", "ast_rate")
cat_names <- paste0("ROTATION_STAT_CATEGORY_", toupper(ROTATION_STATS))
ok("config.R defines one category constant per stat",
   all(vapply(cat_names, exists, logical(1))))
ok("every category constant is impact or style",
   all(vapply(cat_names, function(n) get(n) %in% ROTATION_CATEGORIES, logical(1))))
ok("the Impact stats are exactly the eight with a better direction",
   setequal(ROTATION_STATS[rotation_stat_category(ROTATION_STATS) == "impact"], impact_stats))
ok("the Style stats are exactly usage, shot_mix and ast_rate",
   setequal(ROTATION_STATS[rotation_stat_category(ROTATION_STATS) == "style"], style_stats))
ok("rotation_stat_category is vectorised and keeps order",
   identical(rotation_stat_category(c("usage", "net_rating", "usage")), c("style", "impact", "style")))
ok("ROTATION_MAX_CARDS is 9, ROTATION_MAX_CARDS_PER_PAIR is 3 and ROTATION_MAX_STYLE_CARDS is gone",
   ROTATION_MAX_CARDS == 9 && ROTATION_MAX_CARDS_PER_PAIR == 3 && !exists("ROTATION_MAX_STYLE_CARDS"))
saved_cat <- ROTATION_STAT_CATEGORY_USAGE
rm("ROTATION_STAT_CATEGORY_USAGE", envir = globalenv())
ok("a missing category constant is an error, not a default", is_error(rotation_stat_category("usage")))
ok("a missing category constant stops card selection",
   is_error(select_rotation_cards(make_card_fit(n_pairs = 1L), rotation_floors())))
assign("ROTATION_STAT_CATEGORY_USAGE", "other", envir = globalenv())
ok("an unknown category value is an error", is_error(rotation_stat_category("usage")))
assign("ROTATION_STAT_CATEGORY_USAGE", saved_cat, envir = globalenv())
ok("an unknown stat is an error", is_error(rotation_stat_category("not_a_stat")))

# Style findings far stronger than every Impact finding are still never tested or carded.
fit_s <- make_card_fit(n_pairs = 5L)
st_rows <- rotation_stat_category(fit_s$stat) == "style"
fit_s$se[st_rows] <- fit_s$se[st_rows] / 100
fit_s$interval_low <- fit_s$adjusted - 1.96 * fit_s$se
fit_s$interval_high <- fit_s$adjusted + 1.96 * fit_s$se
fit_s$p_value <- 2 * stats::pnorm(-fit_s$adjusted / fit_s$se)
sel_s <- select_rotation_cards(fit_s, rotation_floors())
shown_s <- rbind(sel_s$cards, sel_s$also_passed)
ok("a Style finding is never carded: no Style stat in cards or also_passed",
   nrow(sel_s$cards) == ROTATION_MAX_CARDS && !any(shown_s$stat %in% style_stats))
ok("Style tests are not counted in the correction", sel_s$tests == 40L && sel_s$passed == 40L)
fl_style <- rotation_floors()
fl_style[rotation_stat_category(names(fl_style)) == "impact"] <- 10000
sel_only <- select_rotation_cards(make_card_fit(n_pairs = 3L), fl_style)
ok("only Style stats qualify: no test, no card, nothing also passed",
   sel_only$tests == 0L && nrow(sel_only$cards) == 0L && nrow(sel_only$also_passed) == 0L)

# ------------------------------------------------------------------------------
cat("3. Ranking and both caps\n")
fit_c <- make_card_fit(n_pairs = 5L)
fit_ci <- fit_c[rotation_stat_category(fit_c$stat) == "impact", ]
sel <- select_rotation_cards(fit_c, rotation_floors())
pk <- function(d) paste(d$player_a_id, d$player_b_id, sep = "|")
score <- function(d) abs(d$adjusted) / d$se
ok("all 40 Impact tests pass", sel$passed == 40L && sel$tests == 40L)
ok(sprintf("at most ROTATION_MAX_CARDS (%d) cards", ROTATION_MAX_CARDS),
   nrow(sel$cards) == ROTATION_MAX_CARDS)
ok(sprintf("at most ROTATION_MAX_CARDS_PER_PAIR (%d) cards per pair", ROTATION_MAX_CARDS_PER_PAIR),
   max(table(pk(sel$cards))) == ROTATION_MAX_CARDS_PER_PAIR)
ok("every passing test not shown goes to also_passed",
   nrow(sel$also_passed) == 40L - ROTATION_MAX_CARDS)
ok("cards are ranked by |adjusted| / se, largest first, ranks 1..n",
   !is.unsorted(rev(score(sel$cards))) && identical(sel$cards$rank, seq_len(nrow(sel$cards))))
ok("also_passed ranks continue after the cards",
   identical(sel$also_passed$rank, nrow(sel$cards) + seq_len(nrow(sel$also_passed))))
ok("no card or also-passed entry carries a category column",
   !("category" %in% names(sel$cards)) && !("category" %in% names(sel$also_passed)))
# The fixture's best five Impact findings are all pair 1, so the pair cap bites first.
top5 <- fit_ci[order(-score(fit_ci)), ][1:5, ]
ok("fixture: the top five Impact findings belong to one pair", length(unique(pk(top5))) == 1L)
ok("the 4th and 5th of that pair are cut by the pair cap (ranks 10 and 11)",
   all(key(top5[4:5, ]) %in% key(sel$also_passed)) &&
     all(sel$also_passed$rank[match(key(top5[4:5, ]), key(sel$also_passed))] %in% c(10L, 11L)))
cut_ok <- vapply(seq_len(nrow(sel$also_passed)), function(i) {
  nrow(sel$cards) >= ROTATION_MAX_CARDS ||
    sum(pk(sel$cards) == pk(sel$also_passed[i, ])) >= ROTATION_MAX_CARDS_PER_PAIR
}, logical(1))
ok("every also_passed entry was cut by a cap", all(cut_ok))
ok("a written card has no category field",
   !("category" %in% names(.rc_card(sel$cards[1, , drop = FALSE], "2026-27"))))

fit_small <- make_card_fit(n_pairs = 2L)
sel_small <- select_rotation_cards(fit_small, rotation_floors())
ok("with 16 passing Impact tests over 2 pairs: 6 cards (3 per pair), 10 also passed",
   nrow(sel_small$cards) == 2L * ROTATION_MAX_CARDS_PER_PAIR && nrow(sel_small$also_passed) == 10L)
fit_bad <- fit_small
fit_bad$interval_low[1] <- fit_bad$adjusted[1] + 1
fit_bad$interval_high[1] <- fit_bad$adjusted[1] + 2
fit_bad$raw[2] <- NA
sel_bad <- select_rotation_cards(fit_bad, rotation_floors())
ok("a passing test with no raw figure or an estimate outside its interval is dropped",
   nrow(sel_bad$dropped) == 2L &&
     nrow(sel_bad$cards) + nrow(sel_bad$also_passed) == 14L)
fit_none <- fit_small
fit_none$interval_low <- -abs(fit_none$adjusted)
sel_none <- select_rotation_cards(fit_none, rotation_floors())
ok("intervals including zero: nothing passes and the reason is set",
   nrow(sel_none$cards) == 0L && nchar(rotation_unavailable_reason(sel_none, rotation_floors())) > 20)
ok("with a card the reason is null", is.null(rotation_unavailable_reason(sel_small, rotation_floors())))

# ------------------------------------------------------------------------------
cat("4. Near-qualifying window\n")
fl <- rotation_floors()
mins <- fl[["net_rating"]] - seq(from = 0.5, to = 120, length.out = 9)
fit_n <- make_card_fit(n_pairs = 9L, minutes = mins)
sel_n <- select_rotation_cards(fit_n, fl)
in_window <- mins >= fl[["net_rating"]] - ROTATION_NEAR_QUALIFYING_MINUTES
ok("ROTATION_NEAR_QUALIFYING_MINUTES is 100", ROTATION_NEAR_QUALIFYING_MINUTES == 100)
ok("no pair under the floor is tested", sel_n$tests == 0L)
ok("near_qualifying holds exactly the pair x Impact-stat rows within 100 minutes under the floor",
   nrow(sel_n$near_qualifying) == sum(in_window) * length(impact_stats))
ok("near_qualifying covers Impact stats only",
   nrow(sel_n$near_qualifying) > 0 && all(sel_n$near_qualifying$stat %in% impact_stats))
nq <- sel_n$near_qualifying
ok("minutes_needed = floor - minutes, always positive and at most 100",
   all(abs(nq$minutes_needed - (nq$floor - nq$minutes)) < 1e-9) && all(nq$minutes_needed > 0) &&
     all(nq$minutes_needed <= ROTATION_NEAR_QUALIFYING_MINUTES))
ok("near_qualifying is ordered by minutes needed", !is.unsorted(nq$minutes_needed))
edge <- make_card_fit(n_pairs = 1L, minutes = fl[["net_rating"]] - ROTATION_NEAR_QUALIFYING_MINUTES)
ok("a pair exactly 100 minutes short is included (its 8 Impact stats)",
   nrow(select_rotation_cards(edge, fl)$near_qualifying) == length(impact_stats))
edge2 <- make_card_fit(n_pairs = 1L, minutes = fl[["net_rating"]] - ROTATION_NEAR_QUALIFYING_MINUTES - 0.01)
ok("a pair 100.01 minutes short is not",
   nrow(select_rotation_cards(edge2, fl)$near_qualifying) == 0L)
ok("rotation_unavailable_reason explains that no pair reached the floor",
   grepl("minimum", rotation_unavailable_reason(sel_n, fl), fixed = TRUE))
fl_mixed <- fl
fl_mixed[["shot_mix"]] <- ROTATION_FLOOR_MINUTES_MIN
fl_mixed[["ts_pct"]] <- 800
ok("the reason quotes the Impact floors only, not a lower Style floor",
   grepl("300 to 800 shared minutes", rotation_unavailable_reason(sel_n, fl_mixed), fixed = TRUE))

# ------------------------------------------------------------------------------
cat("5. rotation_floors()\n")
f0 <- rotation_floors()
ok("all 11 stats, in contract order", identical(names(f0), ROTATION_STATS))
ok("no per-stat constant: every floor is ROTATION_FLOOR_MINUTES_DEFAULT",
   all(f0 == ROTATION_FLOOR_MINUTES_DEFAULT))
assign("ROTATION_FLOOR_MINUTES_TS_PCT", 200, envir = globalenv())
f1 <- rotation_floors()
ok("a per-stat constant is used for its stat", f1[["ts_pct"]] == 200)
ok("the other stats keep the default", all(f1[names(f1) != "ts_pct"] == ROTATION_FLOOR_MINUTES_DEFAULT))
fit_f <- make_card_fit(n_pairs = 2L, minutes = 250)
sel_f <- select_rotation_cards(fit_f, f1)
ok("a pair at 250 minutes is tested only on the stat with a 200 floor",
   sel_f$tests == 2L && all(c(sel_f$cards$stat, sel_f$also_passed$stat) == "ts_pct"))
assign("ROTATION_FLOOR_MINUTES_TS_PCT", ROTATION_FLOOR_MINUTES_MIN - 1, envir = globalenv())
ok("a floor under ROTATION_FLOOR_MINUTES_MIN is an error", is_error(rotation_floors()))
rm("ROTATION_FLOOR_MINUTES_TS_PCT", envir = globalenv())
ok("removing the constant falls back to the default again",
   rotation_floors()[["ts_pct"]] == ROTATION_FLOOR_MINUTES_DEFAULT)

# ------------------------------------------------------------------------------
cat("6. Map on the contract stints fixture\n")
fx_path <- file.path(REPO_ROOT, "web", "tests", "fixtures", "rotations", "nyk_stints_2026-27.json")
fx <- fromJSON(fx_path, simplifyVector = FALSE)
margins <- fixture_minute_margins(fx)
mp <- rotation_map_from_stints(fx, margins)
glen <- function(g) game_length_minutes(g$periods)
ok("one map game per stints game", length(mp$games) == length(fx$games))
ok("margin and every on_court have one entry per game minute",
   all(vapply(mp$games, function(g) length(g$margin) == glen(g) &&
                all(vapply(g$players, function(p) length(p$on_court) == glen(g), logical(1))),
              logical(1))))
ok("the last margin entry is the final margin",
   all(vapply(seq_along(mp$games), function(i)
     mp$games[[i]]$margin[glen(mp$games[[i]])] == fx$games[[i]]$team_points - fx$games[[i]]$opponent_points,
     logical(1))))
on_sums <- unlist(lapply(mp$games, function(g) Reduce(`+`, lapply(g$players, `[[`, "on_court"))))
ok("on-court fractions add up to 5 in every minute", all(abs(on_sums - 5) < 0.01))
oc <- unlist(lapply(mp$games, function(g) lapply(g$players, `[[`, "on_court")))
ok("on-court fractions are between 0 and 1", all(oc >= 0 & oc <= 1))
ok("a mid-minute substitution splits the minute", any(oc > 0 & oc < 1))
shares <- do.call(rbind, lapply(mp$players, `[[`, "share"))
ok("every player has 48 shares that add up to 5 per minute",
   ncol(shares) == 48L && all(abs(colSums(shares) - 5) < 0.01))
mean_ok <- vapply(seq_along(mp$players), function(k) {
  pid <- mp$players[[k]]$player_id
  per <- vapply(mp$games, function(g) {
    q <- Filter(function(p) p$player_id == pid, g$players)
    if (length(q)) q[[1]]$on_court[1:48] else numeric(48)
  }, numeric(48))
  all(abs(rowMeans(per) - mp$players[[k]]$share) < 0.01)
}, logical(1))
ok("season share is the mean of the per-game values", all(mean_ok))
ots <- vapply(mp$players, function(p) if (is.null(p$ot_share)) NA_real_ else p$ot_share, numeric(1))
ok("with an overtime game, every ot_share is set and they add up to 5",
   !anyNA(ots) && abs(sum(ots) - 5) < 0.01)
fx_reg <- fx
fx_reg$games <- fx$games[1]
fx_reg$stints <- Filter(function(s) s$game_id == fx$games[[1]]$game_id, fx$stints)
mp_reg <- rotation_map_from_stints(fx_reg, margins[fx$games[[1]]$game_id])
ok("with no overtime, ot_share is null for every player",
   all(vapply(mp_reg$players, function(p) is.null(p$ot_share), logical(1))))
g1 <- fx$games[[1]]
ok("a margin series that does not end at the final score is an error",
   is_error(rotation_minute_margins(60 * seq_len(48), seq_len(48), numeric(48), TRUE, 4L,
                                    g1$team_points - g1$opponent_points)))
tl <- rotation_minute_margins(t = 60 * seq_len(53) - 30, home_score = 2 * seq_len(53),
                              away_score = seq_len(53), is_home = FALSE, periods = 5L,
                              final_margin = -53)
ok("away margins are from this team's side", tl[53] == -53 && tl[1] == -1)

# ------------------------------------------------------------------------------
cat("7. Files written by the exporters\n")
out_dir <- file.path(tempdir(), "rotation_cards_test")
unlink(out_dir, recursive = TRUE)
dir.create(out_dir, recursive = TRUE)
res <- export_rotation_cards("NYK", CURRENT_SEASON, out_dir, stints_path = fx_path, n_boot = 20L, seed = 3L)
cf <- fromJSON(res$path, simplifyVector = FALSE)
ok("cards file has the contract's top-level fields",
   identical(sort(names(cf)), sort(c("team", "season", "generated_at", "fdr_q", "bootstrap_n", "floors",
                                     "cards", "also_passed", "near_qualifying", "unavailable_reason"))))
ok("floors carry all 11 stats", identical(names(cf$floors), ROTATION_STATS))
ok("fixture pairs are under the 300 floor: no cards, a reason, no near-qualifying",
   length(cf$cards) == 0L && is.character(cf$unavailable_reason) && length(cf$near_qualifying) == 0L)
ok("fdr_q and bootstrap_n are written", cf$fdr_q == ROTATION_FDR_Q && cf$bootstrap_n == 20L)
ok("a stints file for another team is refused",
   is_error(export_rotation_cards("LAL", CURRENT_SEASON, out_dir, stints_path = fx_path, n_boot = 0L)))
ix_path <- export_rotation_index(out_dir)
ix <- fromJSON(ix_path, simplifyVector = FALSE)
teams <- vapply(ix$teams, `[[`, character(1), "team")
active <- teams[vapply(ix$teams, `[[`, logical(1), "pilot_active")]
ok("index: 30 distinct teams", length(teams) == 30L && !anyDuplicated(teams))
ok("index: pilot_active exactly for ROTATION_PILOT_TEAMS", setequal(active, ROTATION_PILOT_TEAMS))
ok("index: current season first", identical(ix$seasons[[1]], season_label(CURRENT_SEASON)))
ok("index: the current season only while no other season has a stint file",
   identical(unlist(ix$seasons), season_label(CURRENT_SEASON)))
invisible(file.create(file.path(out_dir, sprintf("nyk_stints_%s.json", season_label(CURRENT_SEASON - 1L)))))
ix2 <- fromJSON(export_rotation_index(out_dir), simplifyVector = FALSE)
ok("index: seasons with stint files, newest first",
   identical(unlist(ix2$seasons), c(season_label(CURRENT_SEASON), season_label(CURRENT_SEASON - 1L))))
mp_list <- mp
mp_path <- file.path(out_dir, "nyk_map.json")
invisible(.rc_write(mp_list, mp_path))
mp_back <- fromJSON(mp_path, simplifyVector = FALSE)
ok("map file: ot_share and on_court survive the JSON round trip",
   length(mp_back$games[[2]]$players[[1]]$on_court) == glen(fx$games[[2]]) &&
     is.numeric(mp_back$players[[1]]$ot_share))
unlink(out_dir, recursive = TRUE)

for (nm in names(saved_floors)) if (!is.null(saved_floors[[nm]])) assign(nm, saved_floors[[nm]], envir = globalenv())

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0L) quit(status = 1L)
