/**
 * Every browser request to ESPN must go through the shared request budget (front-office#350):
 * components/fo-shared/liveBudget.js, with lib/live/liveConfig.ts for the site-wide switch.
 * The live cards (front-office#351) poll ESPN's scoreboard through components/live/useLiveScoreboard.ts;
 * any new live view must also route through liveBudget.js and be listed below.
 */
import { readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';

const WEB = path.resolve(__dirname, '../../..');
const ROOTS = ['app', 'components', 'lib'];
const ESPN_URL = /\b(scoreboardUrl|summaryUrl|feedBase)\b|site\.api\.espn\.com/;

/** Files allowed to build ESPN URLs, and why. */
const ALLOWED = new Map<string, string>([
  ['lib/live/espnAdapter.ts', 'defines the WNBA scoreboard URL; only the budgeted hook calls it'],
  ['components/live/useLiveScoreboard.ts', 'polls the scoreboard through liveFetcher (liveBudget.js) and getLiveConfig'],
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
  it('no app file builds an ESPN feed URL outside the budgeted hooks', () => {
    const offenders = ROOTS.flatMap((r) => walk(path.join(WEB, r)))
      .map((f) => path.relative(WEB, f).split(path.sep).join('/'))
      .filter((rel) => !ALLOWED.has(rel))
      .filter((rel) => ESPN_URL.test(readFileSync(path.join(WEB, rel), 'utf8')));
    expect(offenders).toEqual([]);
  });
});
