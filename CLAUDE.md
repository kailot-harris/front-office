# front-office (aggregator) — Working Notes

## Keep the main checkout on `main`

Scheduled refresh tasks (`tools/run_refresh_slot.ps1`) run from this repo's
primary checkout, so:

- Do feature work in a `git worktree`, not in the primary checkout.
- Leave the primary checkout on `main` with a clean tree.
- Never run two builds or test suites in the same checkout at once.
- Never clear a dirty tree with `git checkout -- .` or `git clean`. Stash it
  (`git stash -u`) instead.

`run_refresh_slot.ps1` enforces this with `Assert-ScheduledCheckoutSafety`,
which stashes (never discards) and fails loudly if it can't restore `main`.
Background and follow-ups: issue #105.

## Betting-term policy

Owner decisions 2026-12-03 and 2026-12-04 (issue #250). The site shows no
betting data. Banned words are only words for actual bets. Ordinary sports
words that overlap with betting talk are allowed. In new UI text, still avoid
"playoff odds" style phrasing; say "playoff chances" or "probability".

`scripts/predeploy_gate.mjs` gate 4 (hard gate, run by
`.github/workflows/deploy.yml`) checks every published JSON file under
`{mlb,nba,nfl,wnba}/web/public/data/**`, including per-game `wp_curves/`.
It reads object keys and string values, splits snake_case, camelCase,
hyphens and slashes, and matches whole words. Keep this list and the lists
in the gate in sync. Tests: `node tools/test_predeploy_betting_terms.mjs`.

**Banned:**

- Bet-price forms of odds: "betting odds", "odds-on", `american_odds`,
  `decimal_odds`, `fractional_odds`, `market_odds`, `implied_probability`
  (any case style).
- wager(s), stake(s) (as bets), moneyline, parlay, sportsbook, bookmaker,
  vig, vigorish, spread(s), over/under (`over_under`, `overUnder`),
  bet/bets/betting, gambling. The gate also catches close variants
  (wagered, wagering, staked, bettor(s), gamble, gambler(s)).

**Allowed (do not ban):** odds (bare), log_odds / log-odds, "playoff odds",
"postseason odds", favorite(s), upset(s), juice (a player is named Juice
Scruggs).

The sport repos keep their own scans (`mlb/tools/publish_web.R`,
`nba/rotation_file_checks.R`, NFL `config.R`); change those in their own
repos, not here.
