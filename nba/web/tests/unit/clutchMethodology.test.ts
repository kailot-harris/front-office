import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import { CLUTCH_METHODOLOGY } from '@/lib/clutchMethodology';
import {
  CLUTCH_DEF_MIN_GAMES_FLOOR,
  CLUTCH_DEF_SEASON_SHARE,
  CLUTCH_MIN_FGA,
  computeClutchCiBounds,
} from '@/lib/clutchTypes';

const REPO_ROOT = path.resolve(process.cwd(), '..');

describe('clutch methodology R-to-TS contract', () => {
  it('matches constants in config.R and build_clutch_dataset.R', () => {
    const configR = fs.readFileSync(path.join(REPO_ROOT, 'config.R'), 'utf8');
    const buildR = fs.readFileSync(path.join(REPO_ROOT, 'build_clutch_dataset.R'), 'utf8');

    expect(buildR).toContain(`MIN_CLUTCH_FGA <- ${CLUTCH_METHODOLOGY.floors.minClutchFga}L`);
    expect(CLUTCH_MIN_FGA).toBe(CLUTCH_METHODOLOGY.floors.minClutchFga);

    expect(configR).toContain(`MARGIN_SIGMA        <- ${CLUTCH_METHODOLOGY.wpModel.sigma}`);
    expect(configR).toContain(`HCA_POINTS          <- ${CLUTCH_METHODOLOGY.wpModel.hcaPts.toFixed(2)}`);
    expect(configR).toContain(`CLUTCH_DEF_MIN_GAMES_FLOOR <- ${CLUTCH_METHODOLOGY.floors.defMinGamesFloor}L`);
    expect(configR).toContain(`CLUTCH_DEF_SEASON_SHARE    <- ${CLUTCH_METHODOLOGY.floors.defSeasonShare}`);
    expect(configR).toContain(`CLUTCH_DWPA_EB_PRIOR_GAMES <- ${CLUTCH_METHODOLOGY.floors.ebPriorGames}L`);
    expect(configR).toContain(`CLUTCH_WP_POSS_PTS         <- ${CLUTCH_METHODOLOGY.wpModel.possPts}`);
    expect(configR).toContain(`CLUTCH_HYBRID_EVENT_WEIGHT <- ${CLUTCH_METHODOLOGY.wpModel.hybridEventWeight.toFixed(2)}`);
    expect(configR).toContain(`CLUTCH_BLOCK_STOP_SHARE    <- ${CLUTCH_METHODOLOGY.wpModel.blockStopShare.toFixed(2)}`);

    expect(CLUTCH_DEF_MIN_GAMES_FLOOR).toBe(CLUTCH_METHODOLOGY.floors.defMinGamesFloor);
    expect(CLUTCH_DEF_SEASON_SHARE).toBe(CLUTCH_METHODOLOGY.floors.defSeasonShare);
  });

  it('computes 90%, 95%, and 99% CI bounds deterministically from est and se', () => {
    const lens = { est: 4.5, se: 1.5, ciLow: 1.56, ciHigh: 7.44 };
    const b95 = computeClutchCiBounds(lens, 95);
    expect(b95).toEqual({ est: 4.5, moe: 2.94, low: 1.56, high: 7.44 });

    const b90 = computeClutchCiBounds(lens, 90);
    expect(b90).not.toBeNull();
    expect(b90!.low).toBeGreaterThan(b95!.low);
    // 90% interval is narrower than 95%, which is narrower than 99%
    expect(b90!.moe).toBeLessThan(b95!.moe);

    const b99 = computeClutchCiBounds(lens, 99);
    expect(b99).not.toBeNull();
    expect(b99!.moe).toBeGreaterThan(b95!.moe);

    expect(computeClutchCiBounds({ est: null, se: null, ciLow: null, ciHigh: null }, 95)).toBeNull();
  });

  it('validates three-lens c-dWPA and CI bounds when published JSON uses the new schema', () => {
    const jsonPath = path.join(process.cwd(), 'public', 'data', 'clutch_leverage_metrics.json');
    const payload = JSON.parse(fs.readFileSync(jsonPath, 'utf8'));

    expect(Array.isArray(payload.profiles)).toBe(true);
    if (payload.minDefGames === undefined) return;

    expect(payload.minDefGames).toBeGreaterThanOrEqual(CLUTCH_DEF_MIN_GAMES_FLOOR);
    const defQualified = payload.profiles.filter((p: { qualifiedDef?: boolean }) => p.qualifiedDef === true);
    expect(defQualified.length).toBeGreaterThan(0);

    for (const p of defQualified) {
      for (const key of ['cDwpaHybrid', 'cDwpaEvent', 'cDwpaOnCourt'] as const) {
        const lens = p[key];
        expect(lens).toBeDefined();
        if (lens.est != null) {
          expect(lens.se).toBeGreaterThanOrEqual(0);
          expect(lens.ciLow).toBeLessThanOrEqual(lens.est);
          expect(lens.ciHigh).toBeGreaterThanOrEqual(lens.est);
        }
      }
    }
  });
});
