#!/usr/bin/env node
/**
 * Game-flow archive producer (NBA_analytics#371; on the shared flow layer since
 * front-office#430). Writes web/public/data/flow/<id>.json for finished games and keeps
 * web/public/data/flow/_state.json. The producer is the shared one
 * (components/fo-shared/live/flow/producer.js), run with NBA's adapter and model by
 * lib/flow/nbaProducer.ts; this file parses flags and prints a JSON summary.
 *
 * Usage (from web/ or the repo root; Node 22.18+ for built-in TypeScript type stripping):
 *   node web/scripts/archive-flow.mjs                     # gated run: yesterday/today + pending games
 *   node web/scripts/archive-flow.mjs --date 2026-12-04   # one date
 *   node web/scripts/archive-flow.mjs --from 2026-10-20 --to 2026-12-04   # backfill
 *   ... --dry-run            fetch and build, write nothing
 *   ... --delay-ms 750       pause between ESPN requests in a backfill
 *
 * The last line of stdout is the JSON summary (it includes `newFiles`).
 */
import { register } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

register('./archive-flow-loader.mjs', import.meta.url);

const WEB_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

function parseArgs(argv) {
  const o = { date: null, from: null, to: null, dryRun: false, delayMs: 750 };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const val = () => {
      const v = argv[++i];
      if (v == null) throw new Error(`${a} needs a value`);
      return v;
    };
    if (a === '--date') o.date = val();
    else if (a === '--from') o.from = val();
    else if (a === '--to') o.to = val();
    else if (a === '--dry-run') o.dryRun = true;
    else if (a === '--delay-ms') o.delayMs = Number(val());
    else throw new Error(`unknown flag ${a}`);
  }
  for (const k of ['date', 'from', 'to']) if (o[k] != null && o[k] !== '' && !DATE_RE.test(o[k])) throw new Error(`--${k} must be YYYY-MM-DD`);
  for (const k of ['date', 'from', 'to']) if (o[k] === '') o[k] = null;
  if ((o.from == null) !== (o.to == null)) throw new Error('--from and --to go together');
  if (!Number.isFinite(o.delayMs) || o.delayMs < 0) throw new Error('--delay-ms must be a non-negative number');
  return o;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const { runNbaProducer: runProducer, datesBetween } = await import('../lib/flow/nbaProducer.ts');
  const { feedBase } = await import('../lib/live/espnAdapter.ts');
  const { loadWpContext } = await import('../lib/flow/wpInputs.ts');
  let dates = null;
  if (args.date) dates = [args.date];
  if (args.from) dates = [...(dates ?? []), ...datesBetween(args.from, args.to)];
  const summary = await runProducer({
    flowDir: path.join(WEB_DIR, 'public', 'data', 'flow'),
    dates,
    dryRun: args.dryRun,
    now: new Date(),
    feedBase: feedBase(),
    delayMs: args.delayMs,
    // Win-probability inputs as the live companion reads them (live_params.json + matchups_slates.json).
    wpContext: loadWpContext(path.join(WEB_DIR, 'public', 'data')),
    fetchJson: async (url) => {
      const res = await fetch(url, { headers: { accept: 'application/json' } });
      if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
      return res.json();
    },
  });
  console.log(JSON.stringify(summary));
}

main().catch((e) => {
  console.error(`archive-flow failed: ${e?.stack ?? e}`);
  process.exit(1);
});
