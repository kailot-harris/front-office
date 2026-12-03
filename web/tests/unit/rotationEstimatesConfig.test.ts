/**
 * The ranked-estimates minutes options (#294) are defined once in config.R
 * (ROTATION_ESTIMATE_MINUTES_OPTIONS / _DEFAULT) and mirrored in
 * lib/rotationsConfig.ts and tests/contracts/rotationInvariants.ts. This
 * checks both copies against config.R, as the team list is checked.
 */
import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import {
  ROTATION_ESTIMATE_MINUTES_DEFAULT,
  ROTATION_ESTIMATE_MINUTES_OPTIONS,
} from '@/lib/rotationsConfig';
import * as inv from '../contracts/rotationInvariants';

const REPO = path.resolve(import.meta.dirname, '..', '..', '..');
const configR = fs.readFileSync(path.join(REPO, 'config.R'), 'utf8').replace(/\r\n/g, '\n');

/** `NAME <- 250` or `NAME <- OTHER_NAME` (followed, up to 3 steps). */
const rNum = (name: string, depth = 0): number => {
  const m = new RegExp(`^${name}\\s*<-\\s*([0-9.]+|[A-Z][A-Z0-9_]*)L?\\s*(#.*)?$`, 'm').exec(configR);
  if (!m) throw new Error(`${name} is not a number in config.R`);
  if (/^[A-Z]/.test(m[1])) {
    if (depth >= 3) throw new Error(`${name}: alias chain too long`);
    return rNum(m[1], depth + 1);
  }
  return Number(m[1]);
};
/** `NAME <- c(...)` whose elements are numbers or names of numbers; may span lines. */
const rNumVec = (name: string): number[] => {
  const m = new RegExp(`^${name}\\s*<-\\s*c\\(([^)]*)\\)`, 'm').exec(configR);
  if (!m) throw new Error(`${name} is not a c() vector in config.R`);
  return m[1].split(',').map((x) => {
    const t = x.trim().replace(/L$/, '');
    return /^[A-Z]/.test(t) ? rNum(t) : Number(t);
  });
};

describe('rotation estimates minutes options mirror config.R', () => {
  it('options and default match ROTATION_ESTIMATE_MINUTES_* in lib/rotationsConfig.ts and the contract', () => {
    const opts = rNumVec('ROTATION_ESTIMATE_MINUTES_OPTIONS');
    const def = rNum('ROTATION_ESTIMATE_MINUTES_DEFAULT');
    expect([...ROTATION_ESTIMATE_MINUTES_OPTIONS]).toEqual(opts);
    expect(ROTATION_ESTIMATE_MINUTES_DEFAULT).toBe(def);
    expect(inv.ROTATION_ESTIMATE_MINUTES_OPTIONS).toEqual(opts);
    expect(inv.ROTATION_ESTIMATE_MINUTES_DEFAULT).toBe(def);
    expect(opts).toContain(def);
    expect([...opts].sort((a, b) => a - b)).toEqual(opts);
  });
});
