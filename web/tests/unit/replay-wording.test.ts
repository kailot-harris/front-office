/**
 * After the 2026 season was replayed with an updated Elo model (MLB-Analytics#299), the
 * percentages on past games are a replay, not the numbers shown on the day. This fails if a
 * page or component promises again that those numbers are never recalculated or are locked.
 * The genuine pre-game forecasts live in the forecast ledger; its own wording is not checked here.
 */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';

const ROOT = path.resolve(__dirname, '../..');
const DIRS = ['app', 'components', 'lib'];
// Shared front-office copies (synced from the aggregator) describe the ledger, which is genuine.
const SKIP = [path.join('components', 'fo-shared')];
const BANNED = [
  /never\s+recalculated/i,
  /never\s+a\s+hindsight\s+recomputation/i,
  /recalculated\s+with\s+hindsight/i,
  /run\s+metrics\s+are\s+now\s+locked/i,
  // The 2026 ledger holds only backtest rows (made 2026-12-08), not the numbers shown before each game.
  /forecasts\s+are\s+kept\s+unchanged\s+in\s+the\s+forecast\s+ledger/i,
];

function sources(dir: string): string[] {
  const out: string[] = [];
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    const rel = path.relative(ROOT, p);
    if (SKIP.some((s) => rel.startsWith(s))) continue;
    if (e.isDirectory()) out.push(...sources(p));
    else if (/\.(tsx?|jsx?)$/.test(e.name)) out.push(p);
  }
  return out;
}

describe('replayed matchup probabilities are not described as never recalculated', () => {
  it('no page, component or lib file makes the old promise', () => {
    const hits: string[] = [];
    for (const d of DIRS) {
      for (const f of sources(path.join(ROOT, d))) {
        const text = fs.readFileSync(f, 'utf-8');
        for (const re of BANNED) if (re.test(text)) hits.push(`${path.relative(ROOT, f)}: ${re}`);
      }
    }
    expect(hits).toEqual([]);
  });
});
