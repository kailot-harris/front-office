#!/usr/bin/env node
/**
 * 2026 live win-probability accuracy, read from the published flow archives (front-office#434).
 *
 * The 2026 archives were written with the model fit that holds 2026 out (ADR 0003), so every
 * curve in them is an out-of-sample forecast. This scores the curves exactly as the site shows
 * them: each stored homeWp after a plate appearance against whether the home team won. The
 * last play of a game is left out (it is the result, 0 or 1). Games without pre-game inputs
 * have no curve and are counted, not scored.
 *
 * Baselines: a coin flip (0.5 throughout) and the pre-game probability alone, held for the
 * whole game. Written for the "Model vs reality" section (front-office#300): overall, by
 * inning, by calibration bin, and by team (each team's own games, from that team's side).
 *
 * Usage: node scripts/flow-holdout.mjs [--flow-dir public/data/flow] [--season 2026]
 *          [--out public/data/live/live_wp_holdout_2026.json]
 */
import { readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';

const EPS = 1e-6;
const r4 = (x) => (x == null || !Number.isFinite(x) ? null : Math.round(x * 1e4) / 1e4);

function acc() {
  return { n: 0, brier: 0, logLoss: 0, pre: 0, coin: 0 };
}
function add(a, p, pre, y) {
  const q = Math.min(1 - EPS, Math.max(EPS, p));
  a.n += 1;
  a.brier += (p - y) ** 2;
  a.logLoss += -(y * Math.log(q) + (1 - y) * Math.log(1 - q));
  a.pre += (pre - y) ** 2;
  a.coin += 0.25;
}
const done = (a) => ({
  plate_appearances: a.n,
  brier: r4(a.brier / a.n),
  log_loss: r4(a.logLoss / a.n),
  pregame_only_brier: r4(a.pre / a.n),
  coin_flip_brier: a.n ? 0.25 : null,
});

export function holdout(archives, season) {
  const all = acc();
  const byInning = new Map();
  const byTeam = new Map();
  const bins = Array.from({ length: 10 }, () => ({ n: 0, p: 0, y: 0 }));
  let games = 0;
  let unscored = 0;
  let modelVersion = null;
  const versions = new Set();
  for (const a of archives) {
    if (a.season !== season) continue;
    const pre = a.wpInputs?.pregameHomeWp;
    if (typeof pre !== 'number' || a.plays.some((p) => typeof p.homeWp !== 'number')) { unscored += 1; continue; }
    const last = a.plays.at(-1);
    if (last.homeScore === last.awayScore) { unscored += 1; continue; }
    const y = last.homeScore > last.awayScore ? 1 : 0;
    games += 1;
    versions.add(a.modelVersion ?? null);
    modelVersion = a.modelVersion ?? modelVersion;
    for (const team of [a.home.abbr, a.away.abbr]) {
      if (!byTeam.has(team)) byTeam.set(team, { games: 0, acc: acc() });
      byTeam.get(team).games += 1;
    }
    for (const p of a.plays.slice(0, -1)) {
      add(all, p.homeWp, pre, y);
      const inn = p.period >= 10 ? '10+' : String(p.period);
      if (!byInning.has(inn)) byInning.set(inn, acc());
      add(byInning.get(inn), p.homeWp, pre, y);
      // From each team's own side: its win probability against its result.
      add(byTeam.get(a.home.abbr).acc, p.homeWp, pre, y);
      add(byTeam.get(a.away.abbr).acc, 1 - p.homeWp, 1 - pre, 1 - y);
      const b = bins[Math.min(9, Math.floor(p.homeWp * 10))];
      b.n += 1; b.p += p.homeWp; b.y += y;
    }
  }
  const calibration = bins.map((b, i) => ({
    bin: `${(i / 10).toFixed(1)}-${((i + 1) / 10).toFixed(1)}`,
    n: b.n,
    mean_predicted: b.n ? r4(b.p / b.n) : null,
    observed: b.n ? r4(b.y / b.n) : null,
  }));
  const ece = all.n ? r4(bins.reduce((s, b) => s + (b.n ? Math.abs(b.p / b.n - b.y / b.n) * b.n : 0), 0) / all.n) : null;
  const overall = done(all);
  return {
    schema_version: 1,
    sport: 'mlb',
    season,
    source: 'public/data/flow archives (each stored homeWp after a plate appearance; the final play left out)',
    model_version: versions.size === 1 ? modelVersion : [...versions],
    held_out: true,
    pregame_source: 'forecast_ledger.json home_win_probability, stored in each archive as wpInputs.pregameHomeWp',
    games_scored: games,
    games_unscored: unscored,
    overall: {
      ...overall,
      brier_skill_vs_coin_flip: overall.brier == null ? null : r4(1 - overall.brier / 0.25),
      brier_skill_vs_pregame_only: overall.brier == null ? null : r4(1 - all.brier / all.pre),
      calibration_error: ece,
    },
    calibration,
    by_inning: [...byInning.entries()]
      .sort(([x], [y]) => (x === '10+' ? 99 : Number(x)) - (y === '10+' ? 99 : Number(y)))
      .map(([inning, a]) => ({ inning, ...done(a) })),
    by_team: [...byTeam.entries()].sort(([x], [y]) => x.localeCompare(y)).map(([team, t]) => ({ team, games: t.games, ...done(t.acc) })),
  };
}

function main(argv) {
  const web = resolve(import.meta.dirname, '..');
  const opt = { flowDir: join(web, 'public/data/flow'), season: 2026, out: join(web, 'public/data/live/live_wp_holdout_2026.json') };
  for (let i = 0; i < argv.length; i += 2) {
    const [k, v] = [argv[i], argv[i + 1]];
    if (k === '--flow-dir') opt.flowDir = resolve(v);
    else if (k === '--season') opt.season = Number(v);
    else if (k === '--out') opt.out = resolve(v);
    else { console.error(`unknown argument ${k}`); return 2; }
  }
  const archives = readdirSync(opt.flowDir)
    .filter((f) => f.endsWith('.json') && !f.startsWith('_'))
    .map((f) => JSON.parse(readFileSync(join(opt.flowDir, f), 'utf8')));
  const h = holdout(archives, opt.season);
  writeFileSync(opt.out, `${JSON.stringify(h, null, 1)}\n`);
  console.log(JSON.stringify({ out: opt.out, games_scored: h.games_scored, games_unscored: h.games_unscored, overall: h.overall }, null, 1));
  return 0;
}

if (import.meta.url === `file:///${process.argv[1].replace(/\\/g, '/')}` || process.argv[1]?.endsWith('flow-holdout.mjs')) process.exitCode = main(process.argv.slice(2));
