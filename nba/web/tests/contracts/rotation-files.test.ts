/**
 * Validates real rotation files in a directory against the C0 contract
 * (NBA_analytics#299 stints, #303 cards / map / index; schemas in schemas.ts,
 * invariants in rotationInvariants.ts, contract docs/rotations_contract.md).
 *
 * Skipped unless ROTATION_FILES_DIR is set, so the normal suite never depends on
 * real data. Point it at an export directory, e.g.
 *
 *   ROTATION_FILES_DIR=/tmp/r2out npx vitest run tests/contracts/rotation-files.test.ts
 *
 * Every `*_stints_*.json`, `*_cards.json` and `*_map.json` file there, and
 * `index.json` when present, must parse with its schema and pass its
 * invariants; the directory must hold at least one stint file. The publish gate
 * (R6, #305) can point this at public/data/rotations.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import {
  RotationCardsFileSchema,
  RotationIndexSchema,
  RotationMapFileSchema,
  RotationStintsFileSchema,
} from './schemas';
import { cardViolations, indexViolations, mapViolations, stintViolations } from './rotationInvariants';
import type { RotationCardsFile, RotationIndex, RotationMapFile, RotationStintsFile } from '@/lib/types';

const DIR = process.env.ROTATION_FILES_DIR;
const all = DIR && fs.existsSync(DIR) ? fs.readdirSync(DIR).sort() : [];
const files = all.filter((f) => /^[a-z]{3}_stints_\d{4}-\d{2}\.json$/.test(f));
const cardFiles = all.filter((f) => /^[a-z]{3}_cards\.json$/.test(f));
const mapFiles = all.filter((f) => /^[a-z]{3}_map\.json$/.test(f));
const read = (name: string): unknown => JSON.parse(fs.readFileSync(path.join(DIR!, name), 'utf-8'));

describe.skipIf(!DIR)('rotation files in ROTATION_FILES_DIR', () => {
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
  }
});
