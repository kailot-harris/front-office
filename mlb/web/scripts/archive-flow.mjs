#!/usr/bin/env node
/**
 * MLB game-flow archive producer (front-office#434). Writes public/data/flow/<game_pk>.json for
 * finished games and keeps public/data/flow/_state.json, through the shared producer
 * (components/fo-shared/live/flow/producer.js) with MLB's adapter and model
 * (lib/flow/mlbFlow.js). This file only parses flags, wires up storage and prints a summary.
 *
 *   node web/scripts/archive-flow.mjs                                  gated run: yesterday, today, pending games
 *   node web/scripts/archive-flow.mjs --date 2026-07-04                one date
 *   node web/scripts/archive-flow.mjs --from 2026-03-25 --to 2026-11-01   backfill
 *   ... --dry-run          fetch and build, write nothing
 *   ... --delay-ms 250     pause between MLB Stats API requests in a backfill
 *   ... --flow-dir <dir>   write somewhere else (size and timing checks)
 *
 * Model: public/data/live/live_wp_model.json (its model_version goes into every archive).
 * Pre-game input: public/data/forecast_ledger.json home_win_probability per game_pk.
 * The last line of stdout is the JSON summary.
 */
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { runProducer, datesBetween } from '../components/fo-shared/live/flow/producer.js';
import { isArchiveFileName } from '../components/fo-shared/live/flow/archive.js';
import { createMlbAdapter, createMlbWpModel, pregameLookup } from '../lib/flow/mlbFlow.js';

const WEB_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DATA_DIR = path.join(WEB_DIR, 'public', 'data');
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export function parseArgs(argv) {
  const o = { date: null, from: null, to: null, dryRun: false, delayMs: 250, flowDir: path.join(DATA_DIR, 'flow') };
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
    else if (a === '--flow-dir') o.flowDir = path.resolve(val());
    else throw new Error(`unknown flag ${a}`);
  }
  for (const k of ['date', 'from', 'to']) if (o[k] != null && !DATE_RE.test(o[k])) throw new Error(`--${k} must be YYYY-MM-DD`);
  if ((o.from == null) !== (o.to == null)) throw new Error('--from and --to go together');
  if (!Number.isFinite(o.delayMs) || o.delayMs < 0) throw new Error('--delay-ms must be a non-negative number');
  return o;
}

/** Files in one folder: archives (<id>.json) and _state.json. Archives are written compact. */
export function fsStore(flowDir) {
  const statePath = path.join(flowDir, '_state.json');
  const readJson = (f) => JSON.parse(readFileSync(f, 'utf8'));
  return {
    readState: () => (existsSync(statePath) ? readJson(statePath) : null),
    writeState: (s) => {
      mkdirSync(flowDir, { recursive: true });
      writeFileSync(statePath, `${JSON.stringify(s, null, 2)}\n`);
    },
    listArchives: () => (existsSync(flowDir) ? readdirSync(flowDir).filter(isArchiveFileName).map((f) => readJson(path.join(flowDir, f))) : []),
    hasArchive: (id) => existsSync(path.join(flowDir, `${id}.json`)),
    writeArchive: (id, a) => {
      mkdirSync(flowDir, { recursive: true });
      writeFileSync(path.join(flowDir, `${id}.json`), `${JSON.stringify(a)}\n`);
    },
  };
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const model = createMlbWpModel(JSON.parse(readFileSync(path.join(DATA_DIR, 'live', 'live_wp_model.json'), 'utf8')));
  const ledger = JSON.parse(readFileSync(path.join(DATA_DIR, 'forecast_ledger.json'), 'utf8'));
  const adapter = createMlbAdapter({ pregame: pregameLookup(ledger.rows) });
  let dates = null;
  if (args.date) dates = [args.date];
  if (args.from) dates = [...(dates ?? []), ...datesBetween(args.from, args.to)];
  const started = Date.now();
  const summary = await runProducer({
    adapter,
    model,
    store: fsStore(args.flowDir),
    now: new Date(),
    dates,
    dryRun: args.dryRun,
    delayMs: args.delayMs,
    fetchJson: async (url) => {
      for (let attempt = 1; ; attempt++) {
        try {
          const res = await fetch(url, { headers: { accept: 'application/json' } });
          if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
          return await res.json();
        } catch (e) {
          if (attempt >= 3) throw e;
          await new Promise((r) => setTimeout(r, 1000 * attempt));
        }
      }
    },
  });
  summary.seconds = Math.round((Date.now() - started) / 100) / 10;
  console.log(JSON.stringify(summary));
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((e) => {
    console.error(`archive-flow failed: ${e?.stack ?? e}`);
    process.exit(1);
  });
}
