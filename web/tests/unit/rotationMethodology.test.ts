/**
 * Every number on /rotations/methodology lives in lib/rotationMethodology.ts.
 * This checks each one against its source: config.R (ROTATION_* block),
 * docs/rotation_floor_study.md (data counts, rule, floor table),
 * rotation_models.R (ridge prior, bootstrap percentiles),
 * tests/test_rotation_models.R section 4 (no-effect share and seeds) and
 * lib/rotationSplits.ts (explorer interval).
 */
import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import {
  ROTATION_FLOOR_ROWS,
  ROTATION_METHODOLOGY as M,
  ROTATION_STUDY_BANDS,
  formatReliability,
  oneIn,
} from '@/lib/rotationMethodology';
import { ROTATION_INTERVAL_Z, ROTATION_SMALL_SAMPLE_MINUTES, ROTATION_STAT_ORDER } from '@/lib/rotationSplits';

const REPO = path.resolve(import.meta.dirname, '..', '..', '..');
const read = (rel: string): string => fs.readFileSync(path.join(REPO, rel), 'utf8').replace(/\r\n/g, '\n');

const configR = read('config.R');
const studyDoc = read('docs/rotation_floor_study.md');
const modelsR = read('rotation_models.R');
const modelTests = read('tests/test_rotation_models.R');
const studyR = read('tools/study_rotation_pvalue_calibration.R');

/** Parse simple `NAME <- value` lines (numbers, strings, c("A", "B")) from an R file. */
function rAssignments(src: string): Map<string, string> {
  const out = new Map<string, string>();
  for (const line of src.split('\n')) {
    const m = /^([A-Z][A-Z0-9_]*)\s*<-\s*(.+?)\s*(#.*)?$/.exec(line);
    if (m) out.set(m[1], m[2]);
  }
  return out;
}
const rNum = (vars: Map<string, string>, name: string): number => {
  const raw = vars.get(name);
  if (raw === undefined) throw new Error(`${name} not found`);
  const v = Number(raw.replace(/L$/, ''));
  if (!Number.isFinite(v)) throw new Error(`${name} is not numeric: ${raw}`);
  return v;
};
const rStr = (vars: Map<string, string>, name: string): string => {
  const raw = vars.get(name);
  const m = raw ? /^"([^"]*)"$/.exec(raw) : null;
  if (!m) throw new Error(`${name} is not a string: ${raw}`);
  return m[1];
};
/**
 * A character vector `NAME <- c("A", "B", ...)` from an R source, which may span
 * several lines; `NAME <- OTHER` (one upper-case name) is followed to OTHER.
 */
const rStrVec = (src: string, name: string, depth = 0): string[] => {
  const alias = new RegExp(`^${name}\\s*<-\\s*([A-Z][A-Z0-9_]*)\\s*(#.*)?$`, 'm').exec(src);
  if (alias && depth < 3) return rStrVec(src, alias[1], depth + 1);
  const m = new RegExp(`^${name}\\s*<-\\s*c\\(([^)]*)\\)`, 'm').exec(src);
  if (!m) throw new Error(`${name} is not a c() vector`);
  return m[1].split(',').map((x) => x.trim().replace(/^"|"$/g, ''));
};

const cfg = rAssignments(configR);
const models = rAssignments(modelsR);
const tests = rAssignments(modelTests);

/** Parse a count like "1,229" from the first match of a regex in the doc. */
function docCount(re: RegExp): number {
  const m = re.exec(studyDoc);
  if (!m) throw new Error(`not found in study doc: ${re}`);
  return Number(m[1].replace(/,/g, ''));
}

let checked = 0;
const check = (actual: unknown, expected: unknown, what: string) => {
  expect(actual, what).toEqual(expected);
  checked += 1;
};

describe('rotation methodology numbers match config.R', () => {
  it('scalars and the list of teams with live pages', () => {
    check(M.fdrQ, rNum(cfg, 'ROTATION_FDR_Q'), 'ROTATION_FDR_Q');
    check(M.fdrMethod, rStr(cfg, 'ROTATION_FDR_METHOD'), 'ROTATION_FDR_METHOD');
    check(M.fdrMethodName, 'Benjamini-Hochberg', 'BH plain name');
    check(M.bootstrapN, rNum(cfg, 'ROTATION_BOOTSTRAP_N'), 'ROTATION_BOOTSTRAP_N');
    check(M.maxCards, rNum(cfg, 'ROTATION_MAX_CARDS'), 'ROTATION_MAX_CARDS');
    check(M.maxCardsPerPair, rNum(cfg, 'ROTATION_MAX_CARDS_PER_PAIR'), 'ROTATION_MAX_CARDS_PER_PAIR');
    check(M.smallSampleMinutes, rNum(cfg, 'ROTATION_SMALL_SAMPLE_MINUTES'), 'ROTATION_SMALL_SAMPLE_MINUTES');
    check(M.floorDefault, rNum(cfg, 'ROTATION_FLOOR_MINUTES_DEFAULT'), 'ROTATION_FLOOR_MINUTES_DEFAULT');
    check(M.floorMin, rNum(cfg, 'ROTATION_FLOOR_MINUTES_MIN'), 'ROTATION_FLOOR_MINUTES_MIN');
    check([...M.pilotTeams], rStrVec(configR, 'ROTATION_PILOT_TEAMS'), 'ROTATION_PILOT_TEAMS');
    check(rStrVec(configR, 'ROTATION_PILOT_TEAMS'), rStrVec(configR, 'ROTATION_ALL_TEAMS'), 'all 30 teams are live');
    check(M.pilotTeams.length, 30, '30 teams');
  });

  it('one floor per stat, in contract order, equal to ROTATION_FLOOR_MINUTES_<STAT>', () => {
    check(ROTATION_FLOOR_ROWS.map((r) => r.stat), [...ROTATION_STAT_ORDER], 'floor rows cover the 11 stats in order');
    for (const r of ROTATION_FLOOR_ROWS) {
      check(r.floor, rNum(cfg, `ROTATION_FLOOR_MINUTES_${r.stat.toUpperCase()}`), `floor ${r.stat}`);
      expect(r.floor).toBeGreaterThanOrEqual(M.floorMin);
    }
  });
});

describe('rotation methodology numbers match docs/rotation_floor_study.md', () => {
  it('the floor table: floor, tier, reliability and band, best reliability and band', () => {
    const rows = new Map<string, string[]>();
    for (const line of studyDoc.split('\n')) {
      const m = /^\|\s*`([a-z_]+)`\s*\|(.*)\|\s*$/.exec(line);
      if (m && /\(/.test(m[2])) rows.set(m[1], m[2].split('|').map((c) => c.trim()));
    }
    check(rows.size, ROTATION_FLOOR_ROWS.length, 'floor table has 11 rows');
    for (const r of ROTATION_FLOOR_ROWS) {
      const cells = rows.get(r.stat);
      expect(cells, `doc row for ${r.stat}`).toBeDefined();
      const [floor, tier, atFloor, best] = cells!;
      const parse = (cell: string) => {
        const m = /^([0-9.]+) \(([^)]+)\)$/.exec(cell);
        if (!m) throw new Error(`bad cell "${cell}" for ${r.stat}`);
        return { rel: Number(m[1]), text: m[1], band: m[2] };
      };
      const f = parse(atFloor);
      const b = parse(best);
      check(r.floor, Number(floor), `doc floor ${r.stat}`);
      check(r.tier, tier, `doc tier ${r.stat}`);
      check(r.reliability, f.rel, `doc reliability ${r.stat}`);
      check(formatReliability(r.reliability), f.text, `printed reliability ${r.stat}`);
      check(r.band, f.band, `doc band ${r.stat}`);
      check(r.bestReliability, b.rel, `doc best reliability ${r.stat}`);
      check(formatReliability(r.bestReliability), b.text, `printed best reliability ${r.stat}`);
      check(r.bestBand, b.band, `doc best band ${r.stat}`);
      check(ROTATION_STUDY_BANDS.includes(r.band), true, `band ${r.band} is a study band`);
    }
  });

  it('the data counts and run date', () => {
    check(M.study.season, /- Season: (\d{4}-\d{2}), regular season/.exec(studyDoc)?.[1], 'season');
    check(M.study.teams, docCount(/- Teams: all (\d+)\./), 'teams');
    check(M.study.games, docCount(/- Games: ([\d,]+) distinct games/), 'games');
    check(M.study.teamGames, docCount(/distinct games, ([\d,]+) team-games/), 'team-games');
    check(M.study.stints, docCount(/- Stints: ([\d,]+) team stints/), 'stints');
    check(M.study.pairs, docCount(/- Pairs: ([\d,]+) pairs of teammates/), 'pairs');
    check(M.study.runDate, /^Study run: (\d{4}-\d{2}-\d{2})\./m.exec(studyDoc)?.[1], 'run date');
  });

  it('the rule thresholds and the bands', () => {
    check(M.ruleTierAReliability, Number(/\*\*Tier a\.\*\*.*?at least \*\*([0-9.]+)\*\*/.exec(studyDoc)?.[1]), 'tier a');
    check(M.ruleTierBReliability, Number(/\*\*Tier b\.\*\*.*?threshold of \*\*([0-9.]+)\*\*/.exec(studyDoc)?.[1]), 'tier b');
    const tierB = /\*\*Tier b\.\*\*.*?`ROTATION_FLOOR_MINUTES_DEFAULT` \((\d+)\)/.exec(studyDoc);
    check(M.floorDefault, Number(tierB?.[1]), 'tier b minimum = default floor');
    check(M.ruleTierCMinutes, Number(/\*\*Tier c\.\*\*.*?top band \((\d+)\)/.exec(studyDoc)?.[1]), 'tier c');
    const docBands = /^### `net_rating`\n\n(?:.*\n){2}((?:\|.*\n)+)/m
      .exec(studyDoc)![1]
      .trim()
      .split('\n')
      .map((l) => l.split('|')[1].trim());
    check([...ROTATION_STUDY_BANDS], docBands, 'bands');
  });
});

describe('rotation methodology numbers match the model code and tests', () => {
  it('ridge prior minutes and bootstrap percentiles (rotation_models.R)', () => {
    check(M.ridgePriorMinutes, rNum(models, 'ROTATION_RIDGE_PRIOR_MINUTES'), 'ROTATION_RIDGE_PRIOR_MINUTES');
    check(M.playerPriorMinutes, rNum(models, 'ROTATION_RIDGE_PLAYER_PRIOR_MINUTES'), 'ROTATION_RIDGE_PLAYER_PRIOR_MINUTES');
    const pct = /interval: ([0-9.]+)% and ([0-9.]+)% percentiles/.exec(modelsR);
    check(M.bootstrapLowerPercentile, Number(pct?.[1]), 'lower percentile');
    check(M.bootstrapUpperPercentile, Number(pct?.[2]), 'upper percentile');
    check(M.intervalPercent, M.bootstrapUpperPercentile - M.bootstrapLowerPercentile, 'interval width');
  });

  it('no-effect guard (tests/test_rotation_models.R section 4)', () => {
    check(M.noEffectSeeds, rNum(tests, 'NULL_SEEDS'), 'NULL_SEEDS');
    check(M.noEffectMaxShare, rNum(tests, 'NULL_MAX_SHARE'), 'NULL_MAX_SHARE');
    const measured = /Measured at N_BOOT = \d+ \(#\d+\): (\d+) of (\d+) seeds, share ([0-9.]+), for BH on Impact/.exec(
      modelTests,
    );
    check(Number(measured?.[2]), M.noEffectSeeds, 'measured seeds');
    check(Number(measured?.[1]) / Number(measured?.[2]), Number(measured?.[3]), 'measured count / seeds');
    expect(Number(measured?.[3])).toBeLessThanOrEqual(M.noEffectMaxShare);
  });

  it('calibration figures (tools/study_rotation_pvalue_calibration.R header)', () => {
    const c = M.calibration;
    const m =
      /Measured with the shipped model \((\d+) seeds, \d+ refits\): share with p < 0\.01\s*#\s*from ([0-9.]+) to ([0-9.]+) for every stat[\s\S]*?any BH false card ([0-9.]+) \[([0-9.]+), ([0-9.]+)\]/.exec(
        studyR,
      );
    expect(m).not.toBeNull();
    check(c.seeds, Number(m?.[1]), 'study seeds');
    check(c.p01Low, Number(m?.[2]), 'p < 0.01 low');
    check(c.p01High, Number(m?.[3]), 'p < 0.01 high');
    check(c.falseCardShare, Number(m?.[4]), 'false-card share');
    check(c.falseCardLow, Number(m?.[5]), 'false-card low');
    check(c.falseCardHigh, Number(m?.[6]), 'false-card high');
    expect(c.falseCardShare).toBeLessThanOrEqual(M.fdrQ);
    check(oneIn(c.falseCardShare), 13, '"1 in 13"');
    check(oneIn(M.fdrQ), 10, '"1 in 10"');
  });

  it('explorer interval and sample tier match lib/rotationSplits.ts', () => {
    check(M.explorerIntervalZ, ROTATION_INTERVAL_Z, 'ROTATION_INTERVAL_Z');
    check(M.intervalPercent, 95, '1.96 is the two-sided 95% quantile');
    check(M.smallSampleMinutes, ROTATION_SMALL_SAMPLE_MINUTES, 'ROTATION_SMALL_SAMPLE_MINUTES in rotationSplits.ts');
  });

  it('counted every check', () => {
    expect(checked).toBeGreaterThan(100);
    console.log(`rotation methodology: ${checked} numbers checked`);
  });
});
