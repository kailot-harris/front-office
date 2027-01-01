/**
 * trade_catalog.json contract (NBA_analytics#690): the in-season move catalog.
 *
 * Shape, team codes and confirmation fields are checked here. The rules that
 * compare records with each other or with the site's player ids live in the R
 * validator (R/trade_catalog.R, tests/test_trade_catalog.R). Both read the same
 * hand-written fixtures.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { TradeCatalogSchema } from './schemas';
import { EXPECTED_DATA_FILES, readDataManifest, readJsonFile } from '../helpers/datasets';

const FILE = 'trade_catalog.json';
const FIXTURES = path.join(process.cwd(), '..', 'tests', 'fixtures', 'trade_catalog');

type Case = { name: string; expect: string; deals: unknown[] };
const fixture = <T>(name: string): T =>
  JSON.parse(fs.readFileSync(path.join(FIXTURES, name), 'utf-8')) as T;

// Rules one record can break on its own; the others need more than the schema.
const SCHEMA_CODES = ['shape', 'unknown_team', 'confirmed_without_confirmer', 'pending_with_confirmer'];

describe('trade_catalog.json', () => {
  it('matches TradeCatalogSchema', () => {
    const r = TradeCatalogSchema.safeParse(readJsonFile<unknown>(FILE));
    expect(r.success, r.success ? '' : JSON.stringify(r.error.issues.slice(0, 8))).toBe(true);
  });

  it('is a registered, static data file', () => {
    expect(EXPECTED_DATA_FILES).toContain(FILE);
    const entry = (readDataManifest() as { datasets: Record<string, { static: boolean }> }).datasets[FILE];
    expect(entry?.static).toBe(true);
  });

  it('accepts the hand-written fixture', () => {
    const r = TradeCatalogSchema.safeParse(fixture('valid.json'));
    expect(r.success, r.success ? '' : JSON.stringify(r.error.issues.slice(0, 8))).toBe(true);
  });

  const cases = fixture<{ cases: Case[] }>('invalid.json').cases.filter((c) => SCHEMA_CODES.includes(c.expect));

  it.each(cases)('rejects: $name', ({ deals }) => {
    expect(TradeCatalogSchema.safeParse({ schema_version: 1, deals }).success).toBe(false);
  });
});
