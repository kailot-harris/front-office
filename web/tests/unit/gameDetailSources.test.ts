/**
 * The NFL game detail lives in components/gameDetail/ (front-office#283): the old
 * game modal was split there and then retired for the shared detail panel
 * (GamePanel.tsx). The source guards in tests/contracts/game-detail.test.ts,
 * waterfall-additivity.test.ts and tests/drift/content-drift.test.ts read
 * GamePanel.tsx only, so this runs the same checks on every file in
 * components/gameDetail/.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';

const WEB_ROOT = path.resolve(__dirname, '..', '..');
const DIR = path.join(WEB_ROOT, 'components', 'gameDetail');
const files = fs
  .readdirSync(DIR)
  .filter((f) => /\.(ts|tsx)$/.test(f))
  .sort();

const FORBIDDEN_BETTING_RE =
  /\b(spread|projected_spread|point_spread|moneyline|sportsbook|over_under|parlay|wager|sharp_book|key_number_flag)\b/i;

describe('components/gameDetail source guards', () => {
  it('finds the game detail content files', () => {
    expect(files).toEqual(expect.arrayContaining(['GameDetailContent.tsx', 'cards.tsx', 'BoxScoreTab.tsx']));
  });

  it.each(files)('%s has no banned betting terms', (f) => {
    const src = fs.readFileSync(path.join(DIR, f), 'utf8');
    const match = src.match(FORBIDDEN_BETTING_RE);
    expect(match, `${f} contains forbidden term: ${match?.[0]}`).toBeNull();
  });

  it.each(files)('%s hardcodes no margin sigma literal in the 10-18 band', (f) => {
    const src = fs.readFileSync(path.join(DIR, f), 'utf8');
    const found: string[] = [];
    for (const m of src.matchAll(/(?:σ\s*=\s*|margin\s*\/\s*|diff\s*\/\s*)(\d+\.\d+)|(\d+\.\d+)\s*pts/gi)) {
      const value = m[1] ?? m[2];
      if (!value) continue;
      const asNum = Number(value);
      if (asNum >= 10 && asNum <= 18) found.push(value);
    }
    expect(found, `hardcoded margin sigma literals in ${f}`).toEqual([]);
  });

  it('the points waterfall reads sigma from model_diagnostics', () => {
    const src = fs.readFileSync(path.join(DIR, 'cards.tsx'), 'utf8');
    expect(src).toContain('modelDiagnostics.margin_sigma');
  });
});
