# WNBA Analytics — Quantitative Front-Office Research Platform

Analyzing WNBA games, lineups, and players to deliver pure statistical game projections, Bayesian player evaluations, tactical matchup hubs, and a Monte Carlo season simulation pipeline that projects full-season win totals, playoff seeding, and series outcomes.

> [!NOTE]
> **Betting-Free Platform Declaration:** This platform is 100% free of commercial betting, gambling apparatuses, odds devigging, Kelly staking, bankroll units, and odds-feed API keys. All pipelines and models operate with pure endogenous statistical mechanics, open-data schedule providers, forecast calibration governance (`accuracy_governance.R`), and operational telemetry (`notify_pipeline_ops.R`).

## Pipeline & Architecture

The analytical pipeline executes as a deterministic, reproducible workflow orchestrated by `run_full_pipeline.R`:
1. **Ingest & Data Sync:** Real-time and historical box-score feeds via `wehoop`.
2. **Ratings & Models:** Endogenous team ratings, margin projections, and Poisson/normal game models.
3. **Forecast Governance:** `accuracy_governance.R` calculates Straight-Up Accuracy (STD and rolling 30-game), Brier Skill Score against standard baselines, log-loss, and Expected Calibration Error (ECE) with decile bins.
4. **Operations Telemetry:** `notify_pipeline_ops.R` dispatches non-betting health reports, slate summaries, and injury/availability alerts via `DISCORD_OPS_WEBHOOK_URL` (clean no-op if unset).

## Setup & Dependencies

1. **Clone and open the repo:** Open the project root in RStudio or your terminal.
2. **Install R:** Ensure R (>= 4.5.0) is installed.
3. **Restore environment:** Dependencies are pinned via `renv`:
   ```r
   renv::restore()
   ```

## Running the Pipeline

Execute the full daily quantitative pipeline:
```bash
Rscript run_full_pipeline.R
```

Render the comprehensive research report:
```r
rmarkdown::render("WNBA_Analysis_Project.Rmd")
```
*(PDF output requires `tinytex`).*

## Aggregator checks for the forecast ledger and WPA files

The front-office site's deploy runs two checks over every sport: the forecast-ledger check (gate 5) and the Win Probability Added check (gate 6). A failure in one sport stops the deploy for all four, so this repo runs the same checks first (front-office#357):

- **Where:** `tools/fo-contract-checks/` holds exact copies of front-office's `scripts/forecast_ledger_check.mjs`, `scripts/wpa_check.mjs` and their four schemas, at one pinned commit. `manifest.json` records that commit and each file's sha256. `tests/test_fo_contract_checks_vendor.R` and `node tools/fo-contract-checks/sync.mjs --check` fail if any copy was edited.
- **Publish:** `tools/publish_web.R` runs both as assertion V. If `forecast_ledger.json` fails, it goes back to its last committed version and everything else publishes. The same happens to `player_wpa.json` and `wpa_games/` if the WPA check fails. Rejected copies are saved under `fo_contract_rejected/` in the backup root (`WNBA_BACKUP_ROOT`, default `%USERPROFILE%\front-office-backups\wnba`). If the restored file still fails, nothing is published. `tests/test_publish_fo_contract_checks.R` covers these cases on throwaway git repos.
- **CI:** the `fo-contract-checks` job in `.github/workflows/ci.yml` runs both on the committed files (with 30 commits of history for the ledger's git comparison).
- **Run by hand:** `node tools/fo-contract-checks/scripts/forecast_ledger_check.mjs --sport wnba --repo .` and `node tools/fo-contract-checks/scripts/wpa_check.mjs --sport wnba --repo .` (exit 0 ok, 1 failure, 2 bad arguments). WNBA publishes no WPA files yet, so the WPA check passes with a warning.
- **Updating the pin:** never edit the copies. Change the files in front-office, then run `node tools/fo-contract-checks/sync.mjs <40-character front-office commit>`. It downloads the six files at that commit and rewrites `manifest.json`. Commit the result on its own.
