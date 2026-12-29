import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import { regularSeasonById } from '@/lib/regularSeasonById';
import { readForecastLedger } from '@/lib/teamModelVsReality';

/**
 * The id rule behind the team page's regular-season filter (NFL_analytics#525). The R
 * rule, regular_season_by_id(), reads the same fixture in tests/test_regular_season_only.R.
 */
const { cases } = JSON.parse(
  fs.readFileSync(path.join(process.cwd(), '..', 'tests', 'fixtures', 'regular_season_ids.json'), 'utf-8'),
) as { cases: { id: string; regular: boolean | null }[] };

describe('regularSeasonById', () => {
  it('agrees with the shared R and TypeScript fixture', () => {
    expect(cases.length).toBeGreaterThan(0);
    for (const c of cases) expect(regularSeasonById(c.id), JSON.stringify(c.id)).toBe(c.regular);
  });

  it('does not classify a missing id', () => {
    expect(regularSeasonById(undefined)).toBeNull();
    expect(regularSeasonById(null)).toBeNull();
  });

  it('classifies every published ledger id, so no game is dropped from a team page unnoticed', () => {
    const unclassified = readForecastLedger()!
      .rows.map((r) => r.game_id)
      .filter((id) => regularSeasonById(id) === null);
    expect(unclassified).toEqual([]);
  });
});
