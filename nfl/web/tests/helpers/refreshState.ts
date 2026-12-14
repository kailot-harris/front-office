/**
 * One place that says when a contract test may excuse a game that the nightly results
 * refresh has filled in and the full pipeline has not reached yet.
 *
 * tools/refresh_live_results.R commits final scores and a preliminary game file
 * (top-level `source: "espn_preliminary"`, `explainability: null`) between publishes.
 * Attribution, standings and the forecast ledger catch up at the next pipeline run.
 *
 * Strict is the default: the publish gate runs these suites with the variable unset.
 * Only CI and `npm run prepush` set it, and tests/unit/refreshState.test.ts fails if
 * the publish gate or a scheduled wrapper ever names it.
 */
import * as fs from 'node:fs';
import * as path from 'node:path';

export const REFRESH_STATE_ENV = 'FO_REFRESH_STATE_OK';

type Env = Record<string, string | undefined>;

export function refreshStateAllowed(env: Env = process.env): boolean {
  return env[REFRESH_STATE_ENV] === '1';
}

/**
 * True only when the allowance is on, the file carries the refresh's marker AND it has
 * no attribution. A preliminary file the pipeline has rebuilt carries attribution, and
 * is checked (and counted) like any other game.
 */
export function isExcusedGame(envelope: unknown, env: Env = process.env): boolean {
  if (!refreshStateAllowed(env)) return false;
  const e = envelope as { source?: unknown; data?: { explainability?: unknown } } | null;
  return e?.source === 'espn_preliminary' && e.data != null && e.data.explainability === null;
}

const GAMES_DIR = path.resolve(__dirname, '../../public/data/games');

export function excusedGameIds(env: Env = process.env, gamesDir: string = GAMES_DIR): Set<string> {
  const ids = new Set<string>();
  if (!refreshStateAllowed(env) || !fs.existsSync(gamesDir)) return ids;
  for (const file of fs.readdirSync(gamesDir)) {
    if (!file.endsWith('.json')) continue;
    const envelope = JSON.parse(fs.readFileSync(path.join(gamesDir, file), 'utf8'));
    if (isExcusedGame(envelope, env)) ids.add(file.slice(0, -'.json'.length));
  }
  return ids;
}
