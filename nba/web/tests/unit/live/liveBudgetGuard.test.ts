/**
 * Every browser request to ESPN must go through the shared request budget (front-office#350):
 * components/live/useLiveFeed.ts -> lib/live/scoreboardFetch.ts (liveFetcher) ->
 * components/fo-shared/liveBudget.js. This fails when any other app file builds an ESPN feed
 * URL, so a new view cannot poll ESPN on its own schedule.
 */
import { readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';

const WEB = path.resolve(__dirname, '../../..');
const ROOTS = ['app', 'components', 'lib'];
const ESPN_URL = /\b(scoreboardUrl|summaryUrl|feedBase)\b|site\.api\.espn\.com/;

/** Files allowed to build ESPN URLs, and why. */
const ALLOWED = new Map<string, string>([
  ['lib/live/espnAdapter.ts', 'defines the URL builders'],
  ['components/live/useLiveFeed.ts', 'the budgeted hooks every live view uses'],
  ['lib/flow/nbaProducer.ts', 'server-side archive script (scripts/archive-flow.mjs), not a browser view'],
]);

function walk(dir: string, out: string[] = []): string[] {
  for (const name of readdirSync(dir)) {
    const full = path.join(dir, name);
    if (statSync(full).isDirectory()) walk(full, out);
    else if (/\.(tsx?|jsx?|mjs)$/.test(name)) out.push(full);
  }
  return out;
}

describe('ESPN request budget guard', () => {
  // Under 1.1 s alone; passed 15 s on a loaded machine and blocked the publish gate on 2026-12-13.
  it('only the budgeted hooks (and the server-side archive) build ESPN feed URLs', () => {
    const offenders = ROOTS.flatMap((r) => walk(path.join(WEB, r)))
      .map((f) => path.relative(WEB, f).split(path.sep).join('/'))
      .filter((rel) => !ALLOWED.has(rel))
      .filter((rel) => ESPN_URL.test(readFileSync(path.join(WEB, rel), 'utf8')));
    expect(offenders).toEqual([]);
  }, 90_000);
});
