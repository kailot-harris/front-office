/**
 * R/TS parity for the situation-aware live WP model (NFL_analytics#281).
 *
 * When web/public/data/live_wp_model.json exists, every `parity_sample` state
 * must reproduce R's predicted home win probability within 1e-9, for both the
 * `full` and the `no_timeouts` variant. The file is written by the R research;
 * until it is on the branch this test is skipped (the test name says so).
 */
import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { isComplete, parseLiveWpModel, variantHomeWp } from '@/components/fo-shared/live/wp/nflSituationWp';

const MODEL_PATH = resolve(__dirname, '..', '..', '..', 'public', 'data', 'live_wp_model.json');
const present = existsSync(MODEL_PATH);
const TOL = 1e-9;

describe('live_wp_model.json parity with R', () => {
  it.skipIf(!present)(
    present
      ? 'reproduces every parity_sample probability within 1e-9 for both variants'
      : 'reproduces every parity_sample probability within 1e-9 (SKIPPED: web/public/data/live_wp_model.json is absent)',
    () => {
      const parsed = parseLiveWpModel(JSON.parse(readFileSync(MODEL_PATH, 'utf8')));
      if (!parsed.ok) throw new Error(`live_wp_model.json fails the contract: ${parsed.error}`);
      const model = parsed.model;
      const sample = model.parity_sample ?? [];
      expect(sample.length).toBeGreaterThan(0);
      const misses: string[] = [];
      sample.forEach(({ state, p_full, p_no_timeouts }, i) => {
        if (!isComplete(state)) throw new Error(`parity_sample[${i}] has an incomplete state`);
        // The full variant applies only when both timeout counts are known.
        if (state.homeTimeouts != null && state.awayTimeouts != null) {
          const full = variantHomeWp(state, model, 'full');
          if (!(full != null && p_full != null && Math.abs(full - p_full) <= TOL)) misses.push(`[${i}] full: ts=${full} r=${p_full}`);
        }
        const noTo = variantHomeWp(state, model, 'no_timeouts');
        if (!(noTo != null && Math.abs(noTo - p_no_timeouts) <= TOL)) misses.push(`[${i}] no_timeouts: ts=${noTo} r=${p_no_timeouts}`);
      });
      expect(misses).toEqual([]);
    },
  );
});
