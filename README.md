# NBA Analytics — Quantitative Front-Office Research Platform

A production quantitative sports analytics platform for the National Basketball Association, providing game-level statistical modeling, tactical matchup hubs, Monte Carlo playoff simulations, and front-office decision support.

> [!NOTE]
> **Betting-Free Platform Declaration:** This platform is 100% free of commercial betting, gambling apparatuses, odds devigging, Kelly staking, bankroll units, and odds API keys. All pipelines and models operate with pure endogenous statistical mechanics, open-data schedule providers, forecast calibration governance (`accuracy_governance.R`), and operational telemetry (`notify_pipeline_ops.R`).

## Pipeline & Architecture

The analytical pipeline executes as a deterministic, reproducible workflow orchestrated by `run_full_pipeline.R`:
1. **Ingest & Rosters:** Box scores, active rosters, and injury feeds via `hoopR` and ESPN feeds.
2. **Ratings & Models:** Endogenous team ratings, margin projections, and stacking ensembles.
3. **Forecast Governance:** `accuracy_governance.R` computes Straight-Up Accuracy (STD and rolling 30-game), Brier Skill Score against 50/50 and home baselines, log-loss, and Expected Calibration Error (ECE) across 10 deciles, stored in `cache/accuracy_governance.rds`.
4. **Operations Telemetry:** `notify_pipeline_ops.R` dispatches non-betting health reports, slate summaries, and injury/availability alerts via `DISCORD_OPS_WEBHOOK_URL` (clean no-op if unset).

## Setup & Execution

1. **Environment Setup:** Ensure R (>= 4.5.0) is installed.
2. **Optional Telemetry Configuration:** Add your Discord webhook to `.Renviron` if alert broadcasting is desired:
   ```ini
   DISCORD_OPS_WEBHOOK_URL="https://discord.com/api/webhooks/..."
   ```
   *(If unset, the pipeline runs cleanly with operations telemetry as a silent no-op).*
3. **Run Pipeline:**
   ```bash
   Rscript run_full_pipeline.R
   ```
4. **Web Application:** The accompanying Next.js web application is located under `web/`:
   ```bash
   cd web && npm install && npm run dev
   ```

## Aggregator checks for the forecast ledger and WPA files

The front-office site's deploy runs two checks over every sport: the forecast-ledger check (gate 5) and the Win Probability Added check (gate 6). A failure in one sport stops the deploy for all four, so this repo runs the same checks first (front-office#357):

- **Where:** `tools/fo-contract-checks/` holds exact copies of front-office's `scripts/forecast_ledger_check.mjs`, `scripts/wpa_check.mjs` and their four schemas, at one pinned commit. `manifest.json` records that commit and each file's sha256. `tests/test_fo_contract_checks_vendor.R` and `node tools/fo-contract-checks/sync.mjs --check` fail if any copy was edited.
- **Publish:** `tools/publish_web.R` runs both as assertion V. If `forecast_ledger.json` fails, it goes back to its last committed version and everything else publishes. The same happens to `player_wpa.json` and `wpa_games/` if the WPA check fails. Rejected copies are saved under `cache/fo_contract_rejected/`. If the restored file still fails, nothing is published.
- **CI:** the `fo-contract-checks` job in `.github/workflows/ci.yml` runs both on the committed files (with 30 commits of history for the ledger's git comparison).
- **Run by hand:** `node tools/fo-contract-checks/scripts/forecast_ledger_check.mjs --sport nba --repo .` and `node tools/fo-contract-checks/scripts/wpa_check.mjs --sport nba --repo .` (exit 0 ok, 1 failure, 2 bad arguments).
- **Updating the pin:** never edit the copies. Change the files in front-office, then run `node tools/fo-contract-checks/sync.mjs <40-character front-office commit>`. It downloads the six files at that commit and rewrites `manifest.json`. Commit the result on its own.

## Published and shadow forecasts

- **Published:** `web/public/data/forecast_ledger.json` and the prediction log. Only these forecasts are graded on the site.
- **Shadow:** forecasts that are saved for comparison and never published. They are kept outside the repository, and nothing on the site reads them. The headers of `tools/shadow_timing_log.R` and `tools/weekly_shadow_forecast.R` say how they are made.
