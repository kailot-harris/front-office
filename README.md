# NFL Analytics — Quantitative Front-Office Research Platform

A production quantitative sports analytics platform for the National Football League, providing pure game-level statistical modeling, situational EPA metrics, power ratings, Monte Carlo playoff simulations, and front-office decision support.

> [!NOTE]
> **Betting-Free Platform Declaration:** This platform is 100% free of commercial betting, gambling apparatuses, odds devigging, Kelly staking, bankroll units, and `ODDS_API_KEY`. All pipelines and models operate with pure endogenous statistical mechanics, open-data schedule providers, forecast calibration governance (`accuracy_governance.R`), and operational telemetry (`notify_pipeline_ops.R`).

## Pipeline & Architecture

The analytical pipeline executes as a deterministic, reproducible DAG orchestrated by `run_full_pipeline.R`:
1. **Ingest & Data Sync:** Play-by-play, schedules, rosters, and depth charts via `nflreadr`.
2. **EPA & Ratings Engines:** Situational EPA/CPOE engines, Elo ratings, Ridge models, and fatigue metrics.
3. **Playoff Simulator & Projections:** Monte Carlo bracket simulations and division/conference race projections.
4. **Forecast Governance:** `accuracy_governance.R` computes Straight-Up Accuracy (STD and rolling 30-game), Brier Skill Score against baselines, log-loss, and Expected Calibration Error (ECE) across 10 deciles, stored in `cache/accuracy_governance.rds`.
5. **Web Exporter:** `export_web_datasets.R` outputs JSON datasets for the web application to `web/public/data/`.
6. **Operations Telemetry:** `notify_pipeline_ops.R` dispatches non-betting health reports, slate summaries, and injury/availability alerts via `DISCORD_OPS_WEBHOOK_URL` (clean no-op if unset).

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

## Aggregator checks: forecast ledger and Win Probability Added

The front-office site's deploy checks every sport's `web/public/data/forecast_ledger.json` (gate 5) and `player_wpa.json` + `wpa_games/` (gate 6). One sport's bad file used to block the deploy for all four, so this repo runs the same two checks itself first (front-office#357):

- **Vendored, pinned copies.** `tools/fo-contract-checks/scripts/` and `schemas/` are byte-for-byte copies from kailot-harris/front-office. `tools/fo-contract-checks/manifest.json` records the front-office commit and each file's sha256; `tests/test_fo_contract_checks_vendor.R` and the CI step `node tools/fo-contract-checks/sync.mjs --verify` fail if a copy changes. Never edit the copies.
- **Run them by hand:**
  ```bash
  node tools/fo-contract-checks/scripts/forecast_ledger_check.mjs --sport nfl --repo .
  node tools/fo-contract-checks/scripts/wpa_check.mjs --sport nfl --repo .
  ```
  Exit 0 is ok, 1 is a failure, 2 is bad arguments. Until this repo publishes WPA files, the WPA check passes with a warning.
- **Publish step.** `tools/publish_web.R` assertion J runs both checks before anything else. A failing ledger, or failing WPA files, is put back to its last committed version (`git checkout HEAD --` on those paths only; the rejected copy is kept in `logs/fo_contract_rejected/`), the reason is printed, and the rest of the payload publishes. If the committed version fails too, the publish is blocked.
- **CI.** The `fo-contract-checks` job in `.github/workflows/ci.yml` runs both checks on the committed files with 30 commits of history (the ledger check compares with up to 20).
- **Updating the pin.** After a change to the checks lands in front-office, re-pin in its own commit:
  ```bash
  node tools/fo-contract-checks/sync.mjs <40-character front-office commit sha>
  ```
  This downloads the six files at that commit and rewrites `manifest.json`. Run `Rscript tests/test_publish_fo_contract_checks.R` afterwards.
