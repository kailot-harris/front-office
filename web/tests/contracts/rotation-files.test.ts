/**
 * Validates real rotation stint files in a directory against the C0 contract
 * (NBA_analytics#299; schema RotationStintsFileSchema, invariants in
 * rotationInvariants.ts, contract docs/rotations_contract.md).
 *
 * Skipped unless ROTATION_FILES_DIR is set, so the normal suite never depends on
 * real data. Point it at an export directory, e.g.
 *
 *   ROTATION_FILES_DIR=/tmp/r2out npx vitest run tests/contracts/rotation-files.test.ts
 *
 * Every `*_stints_*.json` file there must parse with the schema and pass every
 * stint invariant; the directory must hold at least one such file. The publish
 * gate (R6, #305) can point this at public/data/rotations.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { RotationStintsFileSchema } from './schemas';
import { stintViolations } from './rotationInvariants';
import type { RotationStintsFile } from '@/lib/types';

const DIR = process.env.ROTATION_FILES_DIR;
const files = DIR && fs.existsSync(DIR)
  ? fs.readdirSync(DIR).filter((f) => /^[a-z]{3}_stints_\d{4}-\d{2}\.json$/.test(f)).sort()
  : [];

describe.skipIf(!DIR)('rotation stint files in ROTATION_FILES_DIR', () => {
  it('the directory holds at least one stint file', () => {
    expect(fs.existsSync(DIR!)).toBe(true);
    expect(files.length).toBeGreaterThan(0);
  });

  for (const name of files) {
    it(`${name}: schema and stint invariants`, () => {
      const raw: unknown = JSON.parse(fs.readFileSync(path.join(DIR!, name), 'utf-8'));
      const parsed = RotationStintsFileSchema.safeParse(raw);
      expect(parsed.success ? [] : parsed.error.issues.slice(0, 10)).toEqual([]);
      if (!parsed.success) return;
      const f = parsed.data as RotationStintsFile;
      // file name agrees with its contents
      expect(name).toBe(`${f.team.toLowerCase()}_stints_${f.season}.json`);
      expect(f.games.length).toBeGreaterThan(0);
      expect(stintViolations(f).slice(0, 20)).toEqual([]);
    });
  }
});
