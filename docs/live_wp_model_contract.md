### Interface contract: live WP model export (v1)

Shared by the R model research (#281), the TS evaluator (#281) and the QB-change work (#282).
Do not change this contract on your own; if it cannot work, return `blocked` and say why.

#### 1. Live state (one per poll, home perspective)
| name | type | meaning |
|---|---|---|
| lead | number | home score − away score |
| period | int | 1–4 regulation, 5+ overtime |
| clockSec | number | seconds left in the current period |
| pregameMargin | number | our projected home margin (points) for this game, after any QB-change adjustment (section 5) |
| poss | 'home' \| 'away' | team with the ball |
| down | 1–4 | down |
| ydsToGo | number | yards to go (≥1) |
| yardline100 | number | yards from the offense to the opponent's end zone (1–99), nflfastR `yardline_100` semantics |
| homeTimeouts, awayTimeouts | 0–3 \| null | timeouts remaining; null = unknown -> evaluate the `no_timeouts` variant |

If poss/down/ydsToGo/yardline100 is unknown (no situation block), the client does NOT call this model; it uses today's score-and-clock formula.

#### 2. Canonical features (the ONLY features a model may use)
R and TS must both implement exactly these, by these names. `C` = the `feature_constants` object in the export.
- `lead` = lead
- `sec_left` = period ≤ 4: (4 − period)·900 + clockSec; period ≥ 5: clockSec
- `frac_left` = sec_left / 3600
- `is_ot` = period ≥ 5 ? 1 : 0
- `lead_scaled` = lead / sqrt(frac_left + C.frac_eps)
- `pregame_margin` = pregameMargin
- `pregame_x_frac` = pregameMargin · frac_left
- `poss_home` = poss = 'home' ? 1 : −1
- `down`, `ydstogo` = ydsToGo, `yardline_100` = yardline100
- `ep_off` = expected points of (down, ydsToGo, yardline100) for the offense, from the exported `ep_table` (section 3)
- `ep_home` = poss_home · ep_off
- `home_timeouts`, `away_timeouts`, `timeouts_diff` = home − away (only in the `full` variant)
- Products: a feature name of the form `a*b` (or `a*b*c`) means the product of those canonical features. Allowed in every family.

#### 3. `ep_table`
`{ "ydstogo_breaks": number[], "yardline_breaks": number[], "values": number[4][len(ydstogo_breaks)][len(yardline_breaks)] }`
values[down−1][i][j] = EP at ydstogo_breaks[i], yardline_breaks[j]. Bilinear interpolation within a down; inputs clamped to the break range.
Fitted by the R research from training seasons only (nflfastR `ep` may be used as the target to smooth; it is a play-by-play model output, not a market-derived field).

#### 4. File `web/public/data/live_wp_model.json`
```json
{
  "schema_version": 1,
  "generated_at": "ISO-8601 UTC",
  "code_commit": "40-char sha",
  "status": "shipped | not_shipped",
  "selected_family": "logistic | gam | xgboost | nnet",
  "feature_constants": { "frac_eps": 0.0 },
  "ep_table": { },
  "variants": { "full": ModelSpec, "no_timeouts": ModelSpec },
  "gate": { "test_season": 2026, "n_games": 0, "n_plays": 0, "metric": "log_loss",
            "new_log_loss": 0, "old_log_loss": 0, "diff_ci95": [0, 0],
            "new_calibration_error": 0, "old_calibration_error": 0, "passed": false },
  "cv": [ { "season": 2018, "family": "logistic", "log_loss": 0, "brier": 0 } ],
  "parity_sample": [ { "state": LiveState, "p_full": 0, "p_no_timeouts": 0 } ]
}
```
`status` is "shipped" only when `gate.passed` is true. `parity_sample` holds about 200 states drawn across game situations (including OT, red zone, 4th down, all timeout counts) with R's predicted home win probability for each variant.
Every number comes from computed artifacts; no TS file may contain a typed model figure.

ModelSpec, one of (all output a home-win logit z; probability = 1/(1+e^−z)):
- logistic: `{ "family": "logistic", "intercept": n, "coef": { "<feature>": n } }`
- gam: `{ "family": "gam", "intercept": n, "terms": [ {"type":"linear","feature":f,"coef":n} | {"type":"smooth1d","feature":f,"x":[...],"y":[...]} | {"type":"smooth2d","features":[f,g],"x":[...],"y":[...],"z":[[...]]} ] }` with linear / bilinear interpolation, inputs clamped to the grid; z[i][j] at (x[i], y[j]).
- xgboost: `{ "family": "xgboost", "base_margin": n, "features": [f...], "trees": [ XgbNode ] }` where XgbNode is xgboost's JSON dump node: `{nodeid, split, split_condition, yes, no, missing, children}` or `{nodeid, leaf}`; go `yes` when x < split_condition, `missing` when x is null/NaN; `split` is a feature name from `features`. z = base_margin + Σ leaves.
- nnet: `{ "family": "nnet", "features": [f...], "center": [...], "scale": [...], "W1": [[...]] /* hidden × inputs */, "b1": [...], "W2": [...], "b2": n }`; x' = (x − center)/scale; h = logistic(W1·x' + b1); z = W2·h + b2.

Overtime ending tied settles at 0.5 (state 'post' handling stays in the existing client code).

#### 5. QB-change adjustment (#282) — `web/public/data/live_qb_rosters.json`
```json
{
  "schema_version": 1, "generated_at": "...", "code_commit": "...", "season": 2026, "week": 13,
  "status": "shipped | not_shipped",
  "qb_change": { "margin_shift_pts": 0.0, "min_consecutive_passes": 2, "backtest": { } },
  "teams": { "KC": { "starter": "P.Mahomes", "qbs": [ { "gsis_id": "...", "name": "Patrick Mahomes", "short": "P.Mahomes", "espn_short": ["P.Mahomes"] } ] } }
}
```
Keys are nflverse team abbreviations (the ones in matchups game ids, e.g. LA, not LAR). `short` is the play-text form ESPN and nflverse use ("P.Mahomes").
When a team's QB change is active, the client lowers that team's pregame margin by `margin_shift_pts` (home: pregameMargin − shift; away: pregameMargin + shift) before calling either today's formula or the new model. Fitted on the same leakage rules; ships only if `status` is "shipped" (its own back-test passed).
