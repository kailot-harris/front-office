# Every player appears once and on exactly one team.
# Run from repo root: Rscript tests/test_bbref_contracts_dedupe.R
source("tools/bbref_contracts_dedupe.R")

row <- function(player, team, y1, y2, y3, y4, gtd) {
  data.frame(player = player, team = team, salary_y1 = y1, salary_y2 = y2,
             salary_y3 = y3, salary_y4 = y4, salary_y5 = NA_real_,
             salary_y6 = NA_real_, guaranteed_total = gtd)
}
# Figures as Basketball-Reference listed them on 2026-12-03.
contracts <- rbind(
  row("Jonathan Isaac", "ORL", 10449421, NA, NA, NA, 10449421),
  row("Jonathan Isaac", "ORL", 10449421, NA, NA, NA, 10449421),
  row("Damian Lillard", "MIL", 35915403, 36620603, 22516603, 22516603, 90066412),
  row("Damian Lillard", "POR", 35915403, 36620603, 22516603, 22516603, 13398800),
  row("Olivier-Maxence Prosper", "MEM", 3500172, 1002360, NA, NA, 2497812),
  row("Olivier-Maxence Prosper", "DAL", 3500172, 1002360, NA, NA, 2004720),
  row("Kevin Porter Jr.", "MIL", 7822469, 3450720, NA, NA, 5390700),
  row("Kevin Porter Jr.", "ORL", 7822469, 3450720, NA, NA, 2431769),
  row("Solo Player", "BOS", 1e6, NA, NA, NA, 1e6)
)
rosters <- data.frame(
  player_name = c("Damian Lillard", "Olivier-Maxence Prosper", "Kevin Porter Jr."),
  team_name = c("Trail Blazers", "Grizzlies", "Magic")
)

out <- dedupe_bbref_contracts(contracts, rosters)
get <- function(p) out[out$player == p, ]
near <- function(a, b) isTRUE(abs(a - b) <= 10)

stopifnot(nrow(out) == 5L, !anyDuplicated(out$player))
stopifnot(get("Jonathan Isaac")$team == "ORL", near(get("Jonathan Isaac")$salary_y1, 10449421))
l <- get("Damian Lillard")
stopifnot(l$team == "POR", near(l$salary_y1, 13398800), near(l$salary_y2, 14104000), is.na(l$salary_y3), is.na(l$salary_y4))
p <- get("Olivier-Maxence Prosper")
stopifnot(p$team == "MEM", near(p$salary_y1, 2497812), is.na(p$salary_y2))
k <- get("Kevin Porter Jr.")
stopifnot(k$team == "ORL", near(k$salary_y1, 2431769), near(k$salary_y2, 3450720))
stopifnot(near(get("Solo Player")$salary_y1, 1e6))

# Dead money stays with the former team.
dead <- attr(out, "dead_cap")
d <- function(p) dead[dead$player == p, ]
stopifnot(nrow(dead) == 3L, !"Jonathan Isaac" %in% dead$player)
stopifnot(d("Damian Lillard")$team == "MIL", near(d("Damian Lillard")$salary_y1, 22516603), near(d("Damian Lillard")$salary_y2, 22516603))
stopifnot(d("Olivier-Maxence Prosper")$team == "DAL", near(d("Olivier-Maxence Prosper")$salary_y2, 1002360), is.na(d("Olivier-Maxence Prosper")$salary_y3))
stopifnot(d("Kevin Porter Jr.")$team == "MIL", near(d("Kevin Porter Jr.")$salary_y1, 5390700), is.na(d("Kevin Porter Jr.")$salary_y2))

# A multi-team listing that no roster resolves must fail, not guess.
err <- tryCatch(dedupe_bbref_contracts(contracts, rosters[0, ]), error = conditionMessage)
stopifnot(is.character(err), grepl("BBREF_DUPLICATE_UNRESOLVED", err))
cat("PASS: BBRef contracts dedupe\n")
