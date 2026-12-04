/**
 * Validates real rotation files in a directory against the C0 contract
 * (NBA_analytics#299 stints, #303 cards / map / index; schemas in schemas.ts,
 * invariants in rotationInvariants.ts, contract docs/rotations_contract.md).
 *
 * Which directory: ROTATION_FILES_DIR when set; otherwise public/data/rotations
 * (the published files, NBA_analytics#305) when it exists, so CI and the
 * publish gate's contracts stage (assertion G) validate whatever is published
 * with zod. With neither, the suite is skipped and never depends on real data.
 * Point it at an export directory, e.g.
 *
 *   ROTATION_FILES_DIR=/tmp/r2out npx vitest run tests/contracts/rotation-files.test.ts
 *
 * Every `*_stints_*.json`, `*_cards.json`, `*_estimates.json` and `*_map.json` file there, and
 * `index.json` when present, must parse with its schema and pass its
 * invariants; the directory must hold at least one stint file, and the
 * index's `seasons` must be the seasons that have stint files there (stints
 * are published for the current season only, so normally just that). The publish
 * gate's R-side check of the same files is rotation_file_checks.R (assertion R);
 * zod here stays the authority.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import {
  RotationCardsFileSchema,
  RotationEstimatesFileSchema,
  RotationIndexSchema,
  RotationLeagueEstimatesFileSchema,
  RotationMapFileSchema,
  RotationStintsFileSchema,
} from './schemas';
import {
  cardViolations,
  estimateViolations,
  estimatesVsCardsViolations,
  indexViolations,
  leagueEstimatesViolations,
  mapViolations,
  stintViolations,
} from './rotationInvariants';
import type {
  RotationCardsFile,
  RotationEstimatesFile,
  RotationIndex,
  RotationLeagueEstimatesFile,
  RotationMapFile,
  RotationStintsFile,
} from '@/lib/types';

const PUBLISHED_DIR = path.resolve(__dirname, '../../public/data/rotations');
const FROM_ENV = process.env.ROTATION_FILES_DIR;
const DIR = FROM_ENV || (fs.existsSync(PUBLISHED_DIR) ? PUBLISHED_DIR : undefined);
const LABEL = FROM_ENV ? 'ROTATION_FILES_DIR' : 'public/data/rotations';
const all = DIR && fs.existsSync(DIR) ? fs.readdirSync(DIR).sort() : [];
const files = all.filter((f) => /^[a-z]{3}_stints_\d{4}-\d{2}\.json$/.test(f));
const cardFiles = all.filter((f) => /^[a-z]{3}_cards\.json$/.test(f));
const estimateFiles = all.filter((f) => /^[a-z]{3}_estimates\.json$/.test(f));
const mapFiles = all.filter((f) => /^[a-z]{3}_map\.json$/.test(f));
const read = (name: string): unknown => JSON.parse(fs.readFileSync(path.join(DIR!, name), 'utf-8'));

describe.skipIf(!DIR)(`rotation files in ${LABEL}`, () => {
  it('the directory holds at least one stint file', () => {
    expect(fs.existsSync(DIR!)).toBe(true);
    expect(files.length).toBeGreaterThan(0);
  });

  for (const name of files) {
    it(`${name}: schema and stint invariants`, () => {
      const parsed = RotationStintsFileSchema.safeParse(read(name));
      expect(parsed.success ? [] : parsed.error.issues.slice(0, 10)).toEqual([]);
      if (!parsed.success) return;
      const f = parsed.data as RotationStintsFile;
      // file name agrees with its contents
      expect(name).toBe(`${f.team.toLowerCase()}_stints_${f.season}.json`);
      expect(f.games.length).toBeGreaterThan(0);
      expect(stintViolations(f).slice(0, 20)).toEqual([]);
    });
  }

  for (const name of cardFiles) {
    it(`${name}: schema and card invariants`, () => {
      const parsed = RotationCardsFileSchema.safeParse(read(name));
      expect(parsed.success ? [] : parsed.error.issues.slice(0, 10)).toEqual([]);
      if (!parsed.success) return;
      const f = parsed.data as RotationCardsFile;
      expect(name).toBe(`${f.team.toLowerCase()}_cards.json`);
      expect(cardViolations(f).slice(0, 20)).toEqual([]);
    });
  }

  for (const name of estimateFiles) {
    it(`${name}: schema, estimate invariants and agreement with the cards file`, () => {
      const parsed = RotationEstimatesFileSchema.safeParse(read(name));
      expect(parsed.success ? [] : parsed.error.issues.slice(0, 10)).toEqual([]);
      if (!parsed.success) return;
      const f = parsed.data as RotationEstimatesFile;
      expect(name).toBe(`${f.team.toLowerCase()}_estimates.json`);
      expect(estimateViolations(f).slice(0, 20)).toEqual([]);
      const cardsName = name.replace('_estimates.json', '_cards.json');
      if (all.includes(cardsName)) {
        expect(estimatesVsCardsViolations(f, read(cardsName) as RotationCardsFile).slice(0, 20)).toEqual([]);
      }
    });
  }

  for (const name of mapFiles) {
    it(`${name}: schema and map invariants`, () => {
      const parsed = RotationMapFileSchema.safeParse(read(name));
      expect(parsed.success ? [] : parsed.error.issues.slice(0, 10)).toEqual([]);
      if (!parsed.success) return;
      const f = parsed.data as RotationMapFile;
      expect(name).toBe(`${f.team.toLowerCase()}_map.json`);
      expect(f.games.length).toBeGreaterThan(0);
      expect(mapViolations(f).slice(0, 20)).toEqual([]);
    });
  }

  if (all.includes('index.json')) {
    it('index.json: schema and index invariants', () => {
      const parsed = RotationIndexSchema.safeParse(read('index.json'));
      expect(parsed.success ? [] : parsed.error.issues.slice(0, 10)).toEqual([]);
      if (!parsed.success) return;
      expect(indexViolations(parsed.data as RotationIndex)).toEqual([]);
    });

    it('index.json: seasons lists exactly the seasons with stint files (plus the current season)', () => {
      const ix = read('index.json') as RotationIndex;
      const withFiles = new Set(files.map((f) => f.replace(/^[a-z]{3}_stints_(\d{4}-\d{2})\.json$/, '$1')));
      withFiles.add(ix.current_season);
      expect([...ix.seasons].sort()).toEqual([...withFiles].sort());
    });
  }

  if (all.includes('league_estimates.json')) {
    it('league_estimates.json: schema and league estimates invariants', () => {
      const parsed = RotationLeagueEstimatesFileSchema.safeParse(read('league_estimates.json'));
      expect(parsed.success ? [] : parsed.error.issues.slice(0, 10)).toEqual([]);
      if (!parsed.success) return;
      expect(leagueEstimatesViolations(parsed.data as RotationLeagueEstimatesFile).slice(0, 20)).toEqual([]);
    });
  }
});
