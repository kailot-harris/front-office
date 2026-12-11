# ==============================================================================
# tests/test_offseason.R - offseason.json (front-office#292, PA-6 NFL Offseason page).
# Offline, base R plus jsonlite; writes only to tempdir(). Every rule runs against synthetic
# contracts, schedules and trades; only the committed JSON is read from the repo.
#   1. pending free agents: final contract season, team mapping, per-team cap, ordering
#   2. next-season cap commitments; cap space only once a ceiling is set
#   3. season phase and draft order (not_set -> partial -> complete), ties flagged
#   4. trades: empty before the Super Bowl, only trades dated after it
#   5. a failed fetch carries the section forward from the previous file
#   6. the committed JSON, the pipeline and manifest wiring, the term guard
# Run: Rscript tests/test_offseason.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source("export_offseason.R")
log_warn <- function(msg, ...) invisible(NULL)

# ---- synthetic contracts ------------------------------------------------------------------
hist <- function(team, caps) data.frame(year = c(names(caps), "Total"), team = c(rep(team, length(caps)), "Total"),
                                        cap_number = c(unname(caps), sum(caps)), stringsAsFactors = FALSE)
contract <- function(player, team, year_signed, years, apy, value = apy * years, guaranteed = value,
                     active = TRUE, caps = c("2026" = apy), position = "QB") {
  d <- data.frame(player = player, position = position, team = team, is_active = active,
                  year_signed = year_signed, years = years, value = value, apy = apy,
                  guaranteed = guaranteed, stringsAsFactors = FALSE)
  d$season_history <- list(hist(team, caps))
  d
}
contracts <- rbind(
  contract("Alpha Expiring", "Chiefs", 2023L, 4L, 30, caps = c("2026" = 31)),                  # ends 2026 -> FA
  contract("Beta Expiring", "Chiefs", 2026L, 1L, 5, value = 5, guaranteed = 9),               # ends 2026, guarantee capped
  contract("Gamma Signed", "Chiefs", 2025L, 3L, 20, caps = c("2026" = 18, "2027" = 22.5)),    # ends 2027
  contract("Delta Void", "Browns", 2022L, 5L, 40, caps = c("2026" = 40, "2027" = 12.25)),     # ends 2026, void-year charge in 2027
  contract("Eps Multi", "JAX/ATL", 2026L, 1L, 2),                                              # multi-team label dropped
  contract("Zeta Old", "Bills", 2020L, 3L, 9, active = FALSE),                                 # inactive
  contract("Eta Other", "Chiefs", 2024L, 5L, 10, caps = c("2026" = 10, "2027" = 11))
)
contracts$season_history[[7]]$team[2] <- "Bears"   # a 2027 row on another team is not counted for KC

ct <- build_os_contracts(contracts, season = 2026L, cap_ceiling = NA_real_, fa_per_team = 1L, fa_league_top = 2L)
fa <- ct$free_agents
ok("1a pending FAs: active, mapped, final season 2026", identical(fa$total, 3L))
ok("1b league top sorted by APY, limited", identical(vapply(fa$league_top, `[[`, "", "player"), c("Delta Void", "Alpha Expiring")))
ok("1c team mapped to nflverse abbreviation", identical(fa$league_top[[1]]$team, "CLE"))
ok("1d per-team list limited, highest APY first", length(fa$by_team$KC) == 1L && identical(fa$by_team$KC[[1]]$player, "Alpha Expiring"))
ok("1e every team present in by_team (empty list when none)", length(fa$by_team) == 32L && length(fa$by_team$BUF) == 0L)
beta <- build_os_contracts(contracts, season = 2026L, fa_per_team = 5L)$free_agents$by_team$KC
ok("1f guaranteed capped at value", isTRUE(all.equal(beta[[match("Beta Expiring", vapply(beta, `[[`, "", "player"))]]$guaranteed, 5)))

cap <- setNames(ct$cap$teams, vapply(ct$cap$teams, `[[`, "", "team"))
ok("2a cap season is next season", identical(ct$cap$season, 2027L))
ok("2b KC commitments: only 2027 rows on KC", isTRUE(all.equal(cap$KC$committed, 22.5)))
ok("2c CLE void-year charge counted, player not under contract", isTRUE(all.equal(cap$CLE$committed, 12.25)) && cap$CLE$players_under_contract == 0L)
ok("2d KC players under contract for 2027", identical(cap$KC$players_under_contract, 2L))
ok("2e KC pending FA count and APY", identical(cap$KC$pending_fa_count, 2L) && isTRUE(all.equal(cap$KC$pending_fa_apy, 35)))
ok("2f no cap space without a ceiling", is.na(cap$KC$cap_space) && is.na(ct$cap$cap_ceiling))
ct2 <- build_os_contracts(contracts, season = 2026L, cap_ceiling = 300)
ok("2g cap space once a ceiling is set", isTRUE(all.equal(setNames(ct2$cap$teams, vapply(ct2$cap$teams, `[[`, "", "team"))$KC$cap_space, 277.5)))
ok("2h team full name", identical(cap$KC$name, "Kansas City Chiefs"))

# ---- synthetic schedule: 32 teams, a round robin is overkill; one game per pair of neighbours --
teams <- sort(names(NFL_TEAMS))
game <- function(id, type, day, away, home, as = NA, hs = NA)
  data.frame(season = 2026L, game_id = id, game_type = type, gameday = day, away_team = away,
             home_team = home, away_score = as, home_score = hs, stringsAsFactors = FALSE)
# Team i (alphabetical) beats teams with a lower index in a 3-game slate -> distinct records.
reg <- do.call(rbind, lapply(seq_along(teams), function(i) {
  do.call(rbind, lapply(1:3, function(k) {
    j <- ((i + k - 1L) %% 32L) + 1L
    game(sprintf("2026_%02d_%s_%s", k, teams[j], teams[i]), "REG", "2027-01-03", teams[j], teams[i],
         as = if (j > i) 20 else 10, hs = if (j > i) 10 else 20)
  }))
}))
unplayed <- reg; unplayed$home_score[1] <- NA
ok("3a regular season in progress -> phase regular_season, draft not_set",
   identical(os_phase(unplayed, 2026L), "regular_season") && identical(build_os_draft_order(unplayed, 2026L)$status, "not_set"))
rec <- os_team_records(reg)
ok("3b records add up (96 games, 3 per team at home)", sum(rec$w) == nrow(reg) && sum(rec$l) == nrow(reg))
# Playoff field: the 14 best by win pct (any 14 distinct teams will do for the rule).
best <- rec$team[order(-rec$win_pct, rec$team)][1:14]
wc <- do.call(rbind, lapply(0:5, function(k) game(sprintf("2026_19_%s_%s", best[2 * k + 2], best[2 * k + 1]), "WC", "2027-01-10",
                                                   best[2 * k + 2], best[2 * k + 1], 10, 20)))
ok("3c regular season over but playoff field incomplete -> not_set",
   identical(build_os_draft_order(rbind(reg, wc), 2026L)$status, "not_set"))
div_unplayed <- rbind(game("2026_20_A", "DIV", "2027-01-17", best[13], best[1]), game("2026_20_B", "DIV", "2027-01-17", best[14], best[3]),
                      game("2026_20_C", "DIV", "2027-01-17", best[5], best[7]), game("2026_20_D", "DIV", "2027-01-17", best[9], best[11]))
s2 <- rbind(reg, wc, div_unplayed)
d2 <- build_os_draft_order(s2, 2026L)
ok("3d field known: picks 1-18 non-playoff, plus WC losers once WC final", identical(d2$status, "partial") &&
     length(d2$picks) == 24L && all(vapply(d2$picks[1:18], `[[`, "", "group") == "non_playoff") &&
     all(vapply(d2$picks[19:24], `[[`, "", "group") == "wild_card_loser"))
ok("3e phase postseason", identical(os_phase(s2, 2026L), "postseason"))
wp <- vapply(d2$picks[1:18], `[[`, 0, "win_pct")
ok("3f worse record picks first", all(diff(wp) >= 0))
ok("3g pick numbers sequential with names", identical(vapply(d2$picks, `[[`, 0L, "pick"), 1:24) && !is.null(d2$picks[[1]]$name))
ok("3h playoff teams excluded from 1-18", !any(vapply(d2$picks[1:18], `[[`, "", "team") %in% c(best)))
# Ties: two non-playoff teams with identical win pct and SOS are flagged.
tie_rec <- data.frame(team = c("ARI", "ATL"), w = 1L, l = 2L, t = 0L, win_pct = 1/3, sos = 0.5, stringsAsFactors = FALSE)
tr <- .os_group_rows(c("ARI", "ATL"), tie_rec, "non_playoff")
ok("3i unresolved tie flagged", isTRUE(tr[[1]]$tie_unresolved) && isTRUE(tr[[2]]$tie_unresolved))
div <- div_unplayed; div$away_score <- 10; div$home_score <- 20
con <- rbind(game("2026_21_A", "CON", "2027-01-24", best[3], best[1], 10, 20), game("2026_21_B", "CON", "2027-01-24", best[11], best[7], 10, 20))
sb <- game("2026_22_SB", "SB", "2027-02-07", best[7], best[1], 24, 20)
s3 <- rbind(reg, wc, div, con, sb)
d3 <- build_os_draft_order(s3, 2026L)
ok("3j complete after the Super Bowl: 32 picks", identical(d3$status, "complete") && length(d3$picks) == 32L)
ok("3k Super Bowl winner picks last, loser 31st", identical(d3$picks[[32]]$team, best[7]) && identical(d3$picks[[31]]$team, best[1]) &&
     identical(d3$picks[[32]]$group, "super_bowl_winner"))
ok("3l every team once", setequal(vapply(d3$picks, `[[`, "", "team"), teams))
ok("3m phase offseason", identical(os_phase(s3, 2026L), "offseason"))

# ---- trades -------------------------------------------------------------------------------
trades <- data.frame(trade_id = rep(1:2, times = 2:3), season = 2026L,
                     trade_date = as.Date(c("2026-10-30", "2026-10-30", "2027-03-12", "2027-03-12", "2027-03-12")),
                     gave = c("KC", "NYJ", "DAL", "GB", "GB"), received = c("NYJ", "KC", "GB", "DAL", "DAL"),
                     pick_season = as.integer(c(NA, "2027", NA, "2027", "2028")), pick_round = as.integer(c(NA, "3", NA, "1", "2")),
                     pick_number = c(NA, NA, NA, 20L, NA), conditional = as.integer(c(NA, "0", NA, "0", "1")),
                     pfr_id = c("x", NA, "y", NA, NA), pfr_name = c("Player One", NA, "Player Two", NA, NA),
                     stringsAsFactors = FALSE)
t0 <- build_os_trades(trades, s2, 2026L)
ok("4a before the Super Bowl: no window, no trades, latest source date", is.na(t0$window_start) &&
     length(t0$trades) == 0L && identical(t0$latest_source_date, "2027-03-12"))
t1 <- build_os_trades(trades, s3, 2026L)
ok("4b after the Super Bowl: only later trades", identical(t1$window_start, "2027-02-07") && length(t1$trades) == 1L &&
     identical(t1$trades[[1]]$trade_id, 2L))
it <- t1$trades[[1]]$items
ok("4c items: player and picks, conditional flagged", length(it) == 3L && identical(it[[1]]$kind, "player") &&
     identical(it[[1]]$player, "Player Two") && identical(it[[2]]$pick_round, 1L) && isTRUE(it[[3]]$conditional))
ok("4d no trades data -> unavailable", identical(build_os_trades(NULL, s3, 2026L)$available, FALSE))

# ---- whole payload and carry-forward -----------------------------------------------------
NOW <- as.POSIXct("2026-12-10 12:00:00", tz = "UTC")
full <- build_offseason(contracts, reg, trades = trades, season = 2026L, now = NOW, contracts_fetched_at = "2026-12-10T11:00:00Z")
ok("5a payload header", identical(full$schema_version, 1L) && identical(full$next_season, 2027L) &&
     identical(full$generated_at, "2026-12-10T12:00:00Z"))
prev <- fromJSON(as.character(os_to_json(full)), simplifyVector = FALSE)
carried <- build_offseason(NULL, reg, trades = NULL, season = 2026L, now = NOW + 86400, prev = prev,
                           contracts_fetched_at = "2026-12-11T12:00:00Z", trades_fetched_at = "2026-12-11T12:00:00Z")
ok("5b failed contracts fetch: sections and stamp carried forward",
   identical(carried$free_agents$total, 3L) && identical(carried$sources$contracts_fetched_at, "2026-12-10T11:00:00Z"))
ok("5c failed trades fetch: trades carried forward", identical(carried$trades$latest_source_date, "2027-03-12"))
ok("5d no contracts and no previous file -> stop",
   inherits(tryCatch(build_offseason(NULL, reg, season = 2026L), error = function(e) e), "error"))
old <- prev; old$season <- 2025L
ok("5e previous file from another season is not carried forward",
   inherits(tryCatch(build_offseason(NULL, reg, season = 2026L, prev = old), error = function(e) e), "error"))
tmp_out <- file.path(tempdir(), "offseason_test.json")
tmp_sched <- file.path(tempdir(), "sched_test.rds"); saveRDS(reg, tmp_sched)
r <- run_export_offseason(out_file = tmp_out, schedule_file = tmp_sched, contracts_loader = function() contracts,
                          trades_loader = function() stop("offline"), now = NOW)
js <- fromJSON(tmp_out, simplifyVector = FALSE)
ok("5f run_export writes JSON; failed trades fetch without a previous file -> unavailable",
   identical(js$free_agents$total, 3L) && identical(js$trades$available, FALSE) && is.null(js$cap$teams[[1]]$cap_space))

# ---- committed JSON and wiring ------------------------------------------------------------
committed <- file.path("web", "public", "data", "offseason.json")
ok("6a committed offseason.json exists", file.exists(committed))
if (file.exists(committed)) {
  cj <- fromJSON(committed, simplifyVector = FALSE)
  ok("6b schema_version and sport", identical(cj$schema_version, 1L) && identical(cj$sport, "nfl"))
  ok("6c phase and draft status are known values", cj$phase %in% c("regular_season", "postseason", "offseason") &&
       cj$draft_order$status %in% c("not_set", "partial", "complete"))
  ok("6d 32 teams in the cap table", length(cj$cap$teams) == 32L)
  ok("6e pending free agents listed", cj$free_agents$total > 0L && length(cj$free_agents$league_top) > 0L)
}
pipe <- paste(readLines("run_full_pipeline.R", warn = FALSE), collapse = "\n")
ok("6f pipeline stage registered, strict output",
   grepl('run_stage("export_offseason.R"', pipe, fixed = TRUE) && grepl('call_fn = "run_export_offseason"', pipe, fixed = TRUE) &&
     grepl("output = WEB_JSON_OFFSEASON, strict_output = TRUE", pipe, fixed = TRUE))
ok("6g config declares WEB_JSON_OFFSEASON", exists("WEB_JSON_OFFSEASON") && basename(WEB_JSON_OFFSEASON) == "offseason.json")
mf <- paste(readLines(file.path("tools", "write_data_manifest.R"), warn = FALSE), collapse = "\n")
ok("6h manifest description and spec", lengths(regmatches(mf, gregexpr('"offseason.json"', mf))) >= 2L)
banned <- "\\b(bet|bets|betting|wager|moneyline|parlay|sportsbook|bookmaker|vig|spread|spreads|gambling)\\b|over/under|implied_probability"
src <- paste(readLines("export_offseason.R", warn = FALSE), collapse = "\n")
ok("6i no banned term in the stage or its output",
   !grepl(banned, src, ignore.case = TRUE) && (!file.exists(committed) ||
     !grepl(banned, paste(readLines(committed, warn = FALSE), collapse = "\n"), ignore.case = TRUE)))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
