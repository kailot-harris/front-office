/* eslint-disable @typescript-eslint/no-explicit-any -- the script under test is untyped ESM */
// Tests for scripts/check-flow-text.mjs (WNBA_analytics#431). Fixtures are invented.
import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import * as mod from '../../scripts/check-flow-text.mjs';
const cf: any = mod;

const dirWith = (files: Record<string, unknown>) => {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'cft-'));
  for (const [n, o] of Object.entries(files)) fs.writeFileSync(path.join(d, n), JSON.stringify(o));
  return d;
};

describe('checkFlowText', () => {
  it('passes when every archive carries a textVersion up to the current one', () => {
    const r = cf.checkFlowText(dirWith({ '1.json': { textVersion: 2 }, '2.json': { textVersion: 1 } }), 2);
    expect(r.ok).toBe(true);
    expect(r.notCurrent).toEqual(['2.json']);
  });
  it('fails on an archive without textVersion', () => {
    const r = cf.checkFlowText(dirWith({ '1.json': { textVersion: 2 }, '2.json': { gameId: '2' } }), 2);
    expect(r.ok).toBe(false);
    expect(r.missing).toEqual(['2.json']);
  });
  it('fails on a version that is not an integer, below 1 or above the current one, and on unreadable files', () => {
    const d = dirWith({ '1.json': { textVersion: 0 }, '2.json': { textVersion: 3 }, '3.json': { textVersion: '1' }, '4.json': { textVersion: 1.5 } });
    fs.writeFileSync(path.join(d, '5.json'), '{not json');
    const r = cf.checkFlowText(d, 2);
    expect(r.ok).toBe(false);
    expect(r.invalid).toEqual(['1.json', '2.json', '3.json', '4.json', '5.json']);
  });
  it('fails on an empty folder', () => {
    expect(cf.checkFlowText(dirWith({}), 2).ok).toBe(false);
  });
  it('holds for the committed archives', () => {
    const r = cf.checkFlowText(path.join(__dirname, '..', '..', 'public', 'data', 'flow'));
    expect(r.missing).toEqual([]);
    expect(r.invalid).toEqual([]);
    expect(r.files).toBeGreaterThan(0);
  });
});
