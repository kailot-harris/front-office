/**
 * Match check for NBA on the shared flow layer (front-office#430, epic #419 decision 4,
 * "match first"). Every published flow archive is replayed through the layer with NBA's
 * adapter and model (lib/flow/nbaFlow.ts; the shared contracts' playHomeWps), and each
 * play's win probability must equal what NBA's own code stored when it wrote the archive,
 * within rounding (1e-9). The live half is the shared golden cases in liveWpParity.test.ts
 * (synced from the aggregator), which this file also requires to exist.
 * The same check runs from the aggregator: node tools/flow_match_check.mjs --sport nba.
 */
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { isArchiveFileName } from '@/components/fo-shared/live/flow/archive';
import { adapterProblems, modelProblems, playHomeWps } from '@/components/fo-shared/live/flow/contracts';
import { nbaFlowAdapter, nbaModelVersion, nbaWpModel, parseNbaArchive } from '@/lib/flow/nbaFlow';
import { etDate } from '@/lib/flow/nbaArchive';
import { nbaBurstOf, nbaGameSec } from '@/lib/flow/nbaReplay';
import { parseWpContext } from '@/lib/flow/wpInputs';

const DATA_DIR = path.resolve(import.meta.dirname, '../../../public/data');
const FLOW_DIR = path.join(DATA_DIR, 'flow');
const TOLERANCE = 1e-9;
const liveParams = JSON.parse(readFileSync(path.join(DATA_DIR, 'live_params.json'), 'utf8'));
const ctx = parseWpContext(liveParams, { matchups: [] });

const adapter = nbaFlowAdapter({
  scheduleDate: etDate,
  listGames: async () => ({ ok: true, games: [] }),
  buildArchive: async () => ({ ok: false, error: 'not used' }),
  wpInputsFor: () => null,
  possession: ctx.possession,
  gameSec: nbaGameSec,
  burstOf: nbaBurstOf,
});
const model = nbaWpModel(nbaModelVersion(ctx.modelVersion));
const files = readdirSync(FLOW_DIR).filter(isArchiveFileName).sort();

describe('NBA match check: the shared flow layer reproduces every archived play', () => {
  it('the adapter and model meet the layer contracts', () => {
    expect(adapterProblems(adapter)).toEqual([]);
    expect(modelProblems(model)).toEqual([]);
  });

  it('has archives to check, and the live golden cases are present', () => {
    expect(files.length).toBeGreaterThan(300);
    expect(existsSync(path.resolve(import.meta.dirname, '../liveWpParity.test.ts'))).toBe(true);
  });

  // Under 1.1 s alone; passed 15 s on a loaded machine and blocked the publish gate on 2026-12-13.
  it(`every play of every archive within ${TOLERANCE}`, () => {
    const mismatches: string[] = [];
    let plays = 0;
    let checked = 0;
    for (const f of files) {
      const parsed = parseNbaArchive(JSON.parse(readFileSync(path.join(FLOW_DIR, f), 'utf8')));
      if (!parsed.ok) {
        mismatches.push(`${f}: ${parsed.error}`);
        continue;
      }
      const a = parsed.archive;
      const stored = a.plays.map((p) => p.homeWp);
      const shared = playHomeWps(a, adapter, model);
      if (stored.every((w) => w == null)) {
        if (shared != null) mismatches.push(`${f}: stores no homeWp, the layer gives a curve`);
        continue;
      }
      checked += 1;
      plays += stored.length;
      if (shared == null) {
        mismatches.push(`${f}: stores homeWp, the layer gives none`);
        continue;
      }
      const bad = stored.findIndex((w, i) => w == null || Math.abs(w - shared[i]) > TOLERANCE);
      if (bad >= 0) mismatches.push(`${f}: play ${bad} stored ${stored[bad]}, layer ${shared[bad]}`);
    }
    expect(mismatches).toEqual([]);
    expect(checked).toBeGreaterThan(300);
    expect(plays).toBeGreaterThan(100_000);
  }, 90_000);
});
