#!/usr/bin/env node
/**
 * Live-site freshness check: is any in-season sport's published model output
 * more than ~26 hours old?
 *
 * NBA's daily run was blocked by its publish gate from 2026-12-08 09:00 and
 * the live site kept serving the 2026-12-08 model for two days with nothing
 * reporting it. Score refreshes (slots B/C) kept landing, so the site looked
 * alive. This reads the stamp that only the daily model run moves.
 *
 * Probe stamp. Each sport's `generated_at` in the same probe file
 * fo_deploy.ps1 -Action verify compares (front-office-deploy skill):
 *   mlb, nba, wnba: <sport>/data/projections_diagnostics.json
 *   nfl:            <sport>/data/model_diagnostics.json
 * landing_digest.json's own generated_at is NOT used: slot B/C refreshes
 * rewrite the digest, so it stays fresh while the model is stuck.
 *
 * Season. Read from the live <sport>/data/landing_digest.json `season_state`,
 * the field the landing page board already uses to show a sport as off-season
 * (assets/landing/board.js). "offseason" is off-season; any other value
 * (regular, preseason, postseason) is in season. A digest that cannot be read
 * counts as in season, so a broken sport is never quietly skipped.
 * Off-season sports are reported, never alerted (WNBA and MLB publish a weekly
 * report then), unless --offseason-max-age-hours is given.
 *
 * Usage:
 *   node tools/check_live_freshness.mjs [options]
 *     --base <url|dir>          site root (default https://kailot-harris.github.io/front-office/);
 *                               a local folder laid out <sport>/data/<file> also works
 *     --max-age-hours <n>       in-season limit (default 26)
 *     --offseason-max-age-hours <n>  also alert off-season sports past n hours (default: never)
 *     --now <iso>               evaluate as of this time (tests, forced-failure runs)
 *     --sports nba,nfl          limit to these sports
 *     --json                    print one JSON summary instead of text lines
 *     --dry-run                 report only: always exit 0
 *
 * Exit: 1 when an in-season sport is stale or its probe cannot be read (unless
 * --dry-run), 2 on a usage error, 0 otherwise. It never writes anything; the
 * alert is posted by tools/run_freshness_check.ps1, which calls this with
 * --json and uses the slot alert (Send-SlotFailureAlert).
 */

import { readFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export const DEFAULT_BASE = 'https://kailot-harris.github.io/front-office/';
export const DEFAULT_MAX_AGE_HOURS = 26;

// Same probe files as fo_deploy.ps1's $SPORT_MAP.
export const PROBES = {
  mlb: 'projections_diagnostics.json',
  nba: 'projections_diagnostics.json',
  nfl: 'model_diagnostics.json',
  wnba: 'projections_diagnostics.json',
};

export function parseArgs(argv) {
  const opts = {
    base: DEFAULT_BASE,
    maxAgeHours: DEFAULT_MAX_AGE_HOURS,
    offseasonMaxAgeHours: null,
    now: null,
    sports: Object.keys(PROBES),
    json: false,
    dryRun: false,
  };
  const need = (i, flag) => {
    if (i + 1 >= argv.length) throw new Error(`${flag} needs a value`);
    return argv[i + 1];
  };
  const num = (v, flag) => {
    const n = Number(v);
    if (!Number.isFinite(n) || n <= 0) throw new Error(`${flag} must be a positive number, got "${v}"`);
    return n;
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    switch (a) {
      case '--base': opts.base = need(i, a); i++; break;
      case '--max-age-hours': opts.maxAgeHours = num(need(i, a), a); i++; break;
      case '--offseason-max-age-hours': opts.offseasonMaxAgeHours = num(need(i, a), a); i++; break;
      case '--now': {
        const t = Date.parse(need(i, a));
        if (Number.isNaN(t)) throw new Error(`--now is not a date: "${argv[i + 1]}"`);
        opts.now = new Date(t); i++; break;
      }
      case '--sports': {
        const list = need(i, a).split(',').map((s) => s.trim().toLowerCase()).filter(Boolean);
        for (const s of list) if (!PROBES[s]) throw new Error(`unknown sport "${s}"`);
        opts.sports = list; i++; break;
      }
      case '--json': opts.json = true; break;
      case '--dry-run': opts.dryRun = true; break;
      case '-h': case '--help': opts.help = true; break;
      default: throw new Error(`unknown argument "${a}"`);
    }
  }
  return opts;
}

function isUrl(base) {
  return /^https?:\/\//i.test(base);
}

/** Read <base>/<sport>/data/<file> as JSON. Throws with a short reason. */
export async function readSiteJson(base, sport, file, fetchImpl = globalThis.fetch) {
  if (isUrl(base)) {
    const url = new URL(`${sport}/data/${file}`, base.endsWith('/') ? base : `${base}/`);
    // Pages caches for ~10 minutes; a query string asks the CDN for a fresh copy.
    url.searchParams.set('fresh', String(Date.now()));
    const res = await fetchImpl(url, { headers: { 'cache-control': 'no-cache' } });
    if (!res.ok) throw new Error(`HTTP ${res.status} for ${sport}/data/${file}`);
    return JSON.parse(await res.text());
  }
  const p = join(resolve(base), sport, 'data', file);
  return JSON.parse(await readFile(p, 'utf8'));
}

/**
 * Pure verdict for one sport.
 *   probe:  parsed probe JSON, or an Error
 *   digest: parsed landing_digest JSON, or an Error
 */
export function evaluateSport({ sport, probe, digest, now, maxAgeHours, offseasonMaxAgeHours = null }) {
  const out = { sport, probe_file: PROBES[sport] };

  if (digest instanceof Error || !digest || typeof digest !== 'object') {
    out.season_state = null;
    out.in_season = true;
    out.season_note = `season unknown (${digest instanceof Error ? digest.message : 'no digest'}); treated as in season`;
  } else {
    out.season_state = typeof digest.season_state === 'string' ? digest.season_state : null;
    out.in_season = out.season_state !== 'offseason';
  }

  const limit = out.in_season ? maxAgeHours : offseasonMaxAgeHours;
  out.limit_hours = limit;

  if (probe instanceof Error || !probe || typeof probe !== 'object') {
    out.generated_at = null;
    out.age_hours = null;
    out.reason = `probe unreadable: ${probe instanceof Error ? probe.message : 'empty'}`;
    out.status = limit == null ? 'skip' : 'error';
    return out;
  }

  const stamp = typeof probe.generated_at === 'string' ? probe.generated_at : null;
  const t = stamp ? Date.parse(stamp) : NaN;
  if (Number.isNaN(t)) {
    out.generated_at = stamp;
    out.age_hours = null;
    out.reason = `probe has no parseable generated_at (${JSON.stringify(stamp)})`;
    out.status = limit == null ? 'skip' : 'error';
    return out;
  }
  out.generated_at = stamp;
  out.age_hours = Math.round(((now.getTime() - t) / 3_600_000) * 10) / 10;

  if (limit == null) {
    out.status = 'offseason';
    out.reason = `off-season (${out.season_state}), ${out.age_hours}h old; not alerted`;
  } else if (out.age_hours > limit) {
    out.status = 'stale';
    out.reason = `${sport} model output generated_at ${stamp} is ${out.age_hours}h old (limit ${limit}h)`;
  } else {
    out.status = 'ok';
    out.reason = `${out.age_hours}h old (limit ${limit}h)`;
  }
  return out;
}

export async function checkFreshness(opts, fetchImpl = globalThis.fetch) {
  const now = opts.now ?? new Date();
  const results = [];
  for (const sport of opts.sports) {
    const probe = await readSiteJson(opts.base, sport, PROBES[sport], fetchImpl).catch((e) => e);
    const digest = await readSiteJson(opts.base, sport, 'landing_digest.json', fetchImpl).catch((e) => e);
    results.push(evaluateSport({
      sport, probe, digest, now,
      maxAgeHours: opts.maxAgeHours,
      offseasonMaxAgeHours: opts.offseasonMaxAgeHours,
    }));
  }
  const failing = results.filter((r) => r.status === 'stale' || r.status === 'error');
  return { checked_at: now.toISOString(), base: opts.base, dry_run: !!opts.dryRun, ok: failing.length === 0, failing: failing.map((r) => r.sport), results };
}

const TAG = { ok: 'OK', stale: 'STALE', error: 'ERROR', offseason: 'OFFSEASON', skip: 'SKIP' };

export function formatText(summary) {
  const lines = [`live freshness as of ${summary.checked_at} (${summary.base})`];
  for (const r of summary.results) {
    const season = r.season_note ?? `season_state=${r.season_state}`;
    lines.push(`>>> [${TAG[r.status]}] ${r.sport}: ${r.reason} [${season}; ${r.probe_file}]`);
  }
  if (!summary.ok) {
    lines.push(`>>> ${summary.dry_run ? '[DRY RUN] would alert' : 'ALERT'}: ${summary.failing.join(', ')} behind on the live site`);
  }
  return lines.join('\n');
}

async function main() {
  let opts;
  try {
    opts = parseArgs(process.argv.slice(2));
  } catch (e) {
    console.error(`check_live_freshness: ${e.message}`);
    return 2;
  }
  if (opts.help) {
    console.log('usage: node tools/check_live_freshness.mjs [--base url|dir] [--max-age-hours 26] [--offseason-max-age-hours n] [--now iso] [--sports nba,nfl] [--json] [--dry-run]');
    return 0;
  }
  const summary = await checkFreshness(opts);
  console.log(opts.json ? JSON.stringify(summary) : formatText(summary));
  if (opts.dryRun) return 0;
  return summary.ok ? 0 : 1;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().then((code) => { process.exitCode = code; }, (e) => {
    console.error(`check_live_freshness: ${e.stack ?? e}`);
    process.exitCode = 1;
  });
}
