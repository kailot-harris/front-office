// Builds search-index.json: the site-wide search index read by the landing
// page's search box (front-office#317, SS-1). Generated at deploy time
// (deploy.yml, after the site is assembled), never hand-written, from:
//   - nav/switcher.json                          -> pages (each sport's sidebar
//                                                   pages; every page is a hub
//                                                   tab and keeps its URL)
//   - <sport>/web/lib/foSportConfig.ts           -> which hub each page sits in
//                                                   (the page's secondary label)
//   - <site>/<sport>/data/teams_index.json       -> teams (MT-2..MT-5); a sport
//                                                   without one is indexed
//                                                   without teams, with a warning
//   - <site>/<sport>/data/player_dna_profiles.json -> players: the only player
//                                                   list all four sports publish.
//                                                   WNBA's is a bare list, the
//                                                   others wrap profiles[].
//
// Entries are keyed by sport + kind + id. Player ids are only meaningful inside
// their own sport (GSIS, ESPN, B_/P_ ids) and are never joined across sports.
//
// Output (short keys, no unused fields, no whitespace):
//   { "v": 1, "at": "<ISO time>", "e": [ entry, ... ] }
//   entry = { s: sport, k: "pg"|"tm"|"pl", l: label, x?: secondary, u: url }
//     pages:   x = hub name,             u = "<sport>/<route>/"
//     teams:   x = team code (the code
//              My Teams stores),         u = "<sport>/teams/<team>/"
//     players: x = "TEAM · POS",         u = "<sport>/players/?player=<id>"
//   URLs are relative to the site root (/front-office/), where the index and
//   the landing page live. tools/check_search_index_urls.mjs checks that every
//   one exists in the built site.
//
// Usage: node tools/build_search_index.mjs --write <siteDir>
//        node tools/build_search_index.mjs --print <siteDir>  (stdout, no write)
//        node tools/build_search_index.mjs --repo --print     (data from each
//          sport's web/public/data instead of a built site; for local checks)
// Warnings go to stderr; in GitHub Actions they are ::warning:: annotations.
// Fails (keeping the live site) if switcher.json is unreadable, a sport has no
// player_dna_profiles.json, or the index trips the #250 betting-term matcher.

import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';
import { findBetTermsInJson } from '../scripts/predeploy_gate.mjs';

export const SPORT_ORDER = ['nfl', 'nba', 'wnba', 'mlb'];
export const INDEX_FILE = 'search-index.json';
export const KIND = { page: 'pg', team: 'tm', player: 'pl' };
const REPO_ROOT = path.resolve(fileURLToPath(import.meta.url), '..', '..');
// Same rule as My Teams (shared-ui/myTeams.ts, assets/fo-my-teams.js).
const TEAM_CODE = /^[A-Za-z0-9_-]{1,12}$/;
// Hub names, in the shared order (web/lib/navOrder.ts HUB_ORDER).
const HUB_LABELS = {
  today: 'Today',
  'standings-playoffs': 'Standings & Playoffs',
  players: 'Players',
  'roster-payroll': 'Roster & Payroll',
  model: 'Model',
};

const clean = (v) => (typeof v === 'string' ? v.replace(/\s+/g, ' ').trim() : '');
const normRoute = (r) => String(r).replace(/^\/+|\/+$/g, '');

/**
 * Map page routes to hub names from a sport's web/lib/foSportConfig.ts text.
 * Reads `hub('<id>', ..., [ { ..., href: '/route', matches: [...] }, ... ])`.
 * Returns { "route": "Hub name" } ("" for the home route).
 */
export function parseHubConfig(tsText) {
  const out = {};
  if (typeof tsText !== 'string') return out;
  const starts = [...tsText.matchAll(/\bhub\(\s*'([\w-]+)'/g)];
  starts.forEach((m, i) => {
    const label = HUB_LABELS[m[1]];
    if (!label) return;
    const body = tsText.slice(m.index, i + 1 < starts.length ? starts[i + 1].index : undefined);
    for (const h of body.matchAll(/\bhref:\s*'([^']*)'/g)) {
      const route = normRoute(h[1].split('?')[0]);
      if (!(route in out)) out[route] = label;
    }
  });
  return out;
}

/** teams_index.json -> [{ team, name }]; null when the file is absent or not that shape. */
export function readTeams(json) {
  if (!json || typeof json !== 'object' || !Array.isArray(json.teams)) return null;
  const out = [];
  const seen = new Set();
  for (const r of json.teams) {
    if (!r || typeof r !== 'object') continue;
    const team = clean(r.team);
    if (!TEAM_CODE.test(team) || seen.has(team)) continue;
    seen.add(team);
    out.push({ team, name: clean(r.name) || team });
  }
  return out;
}

/** player_dna_profiles.json (bare list for WNBA, { profiles: [...] } elsewhere) -> profile rows, or null. */
export function readProfiles(json) {
  if (Array.isArray(json)) return json;
  if (json && typeof json === 'object' && Array.isArray(json.profiles)) return json.profiles;
  return null;
}

/**
 * Build the index.
 * @param {object} switcher parsed nav/switcher.json
 * @param {object} sports   { sport: { hubs: {route: hub}, teams: [..]|null, profiles: [..]|null } }
 * @param {string} [at]     generation time (ISO)
 * @returns {{ index, warnings: string[], counts: { [sport]: { pg, tm, pl } } }}
 */
export function buildSearchIndex(switcher, sports, at = new Date().toISOString()) {
  const warnings = [];
  const entries = [];
  const counts = {};
  const seen = new Set();
  const add = (sport, kind, id, entry) => {
    const key = `${sport}:${kind}:${id}`;
    if (seen.has(key)) {
      warnings.push(`${sport}: duplicate ${kind} id ${id} (kept the first)`);
      return;
    }
    seen.add(key);
    entries.push({ s: sport, k: kind, ...entry });
    counts[sport][kind] += 1;
  };

  const order = SPORT_ORDER.filter((s) => switcher?.sports?.[s]);
  for (const sport of order) {
    counts[sport] = { pg: 0, tm: 0, pl: 0 };
    const src = sports[sport] || {};
    const hubs = src.hubs || {};

    // Pages: each sidebar page is a hub tab with its own URL.
    for (const [route, label] of Object.entries(switcher.sports[sport].pages || {})) {
      const r = normRoute(route);
      const hub = hubs[r];
      if (!hub) warnings.push(`${sport}: page /${r} is in no hub in web/lib/foSportConfig.ts`);
      add(sport, KIND.page, r, { l: clean(label), ...(hub ? { x: hub } : {}), u: `${sport}/${r ? `${r}/` : ''}` });
    }

    // Teams.
    if (src.teams == null) {
      warnings.push(`${sport}: no teams_index.json; indexed without teams`);
    } else {
      if (!src.teams.length) warnings.push(`${sport}: teams_index.json lists no teams`);
      for (const t of src.teams) {
        add(sport, KIND.team, t.team, { l: t.name, x: t.team, u: `${sport}/teams/${encodeURIComponent(t.team)}/` });
      }
    }

    // Players.
    if (src.profiles == null) {
      warnings.push(`${sport}: no player_dna_profiles.json; indexed without players`);
    } else {
      let skipped = 0;
      for (const p of src.profiles) {
        const id = p && (typeof p.playerId === 'string' || typeof p.playerId === 'number') ? String(p.playerId).trim() : '';
        const name = clean(p?.playerName);
        if (!id || !name) { skipped += 1; continue; }
        const x = [clean(p.team), clean(p.position)].filter(Boolean).join(' · ');
        add(sport, KIND.player, id, { l: name, ...(x ? { x } : {}), u: `${sport}/players/?player=${encodeURIComponent(id)}` });
      }
      if (skipped) warnings.push(`${sport}: ${skipped} player profile(s) without playerId or playerName skipped`);
    }
  }
  return { index: { v: 1, at, e: entries }, warnings, counts };
}

/** Return gate-4 style hits ([{ jsonPath, where, text, terms }]) for an index. */
export function findBetTermsInIndex(index) {
  return findBetTermsInJson(index);
}

// ---------------------------------------------------------------------------
// Reading sources
// ---------------------------------------------------------------------------

function readJson(p) {
  try {
    let raw = fs.readFileSync(p, 'utf8');
    if (raw.charCodeAt(0) === 0xfeff) raw = raw.slice(1);
    return JSON.parse(raw);
  } catch {
    return null;
  }
}

function readText(p) {
  try { return fs.readFileSync(p, 'utf8'); } catch { return null; }
}

/**
 * Read every source.
 * @param {string} rootDir         repo root (nav/switcher.json, <sport>/web/lib/foSportConfig.ts)
 * @param {(sport) => string} dataDirFor  where a sport's data files are
 * @returns {{ switcher, sports }} switcher is null when unreadable
 */
export function readSources(rootDir, dataDirFor) {
  const switcher = readJson(path.join(rootDir, 'nav', 'switcher.json'));
  const sports = {};
  for (const s of SPORT_ORDER) {
    const dataDir = dataDirFor(s);
    sports[s] = {
      hubs: parseHubConfig(readText(path.join(rootDir, s, 'web', 'lib', 'foSportConfig.ts'))),
      teams: readTeams(readJson(path.join(dataDir, 'teams_index.json'))),
      profiles: readProfiles(readJson(path.join(dataDir, 'player_dna_profiles.json'))),
    };
  }
  return { switcher, sports };
}

/**
 * Build the index from a repo checkout's published data (<sport>/web/public/data),
 * without a built site. Used by predeploy gate 4. Returns null when the repo has
 * no nav/switcher.json.
 */
export function buildSearchIndexFromRepo(rootDir) {
  const { switcher, sports } = readSources(rootDir, (s) => path.join(rootDir, s, 'web', 'public', 'data'));
  if (!switcher) return null;
  return buildSearchIndex(switcher, sports);
}

export function sizeReport(json) {
  const bytes = Buffer.byteLength(json);
  const gzip = zlib.gzipSync(json).length;
  return { bytes, gzip };
}

// ---------------------------------------------------------------------------
// CLI
// ---------------------------------------------------------------------------

function warn(msg) {
  if (process.env.GITHUB_ACTIONS) console.log(`::warning title=search index::${msg}`);
  else console.error(`WARN: ${msg}`);
}

const kb = (n) => `${(n / 1024).toFixed(1)} KB`;

function main(argv) {
  const repoMode = argv.includes('--repo');
  const args = argv.filter((a) => a !== '--repo');
  const mode = args[0];
  const siteDir = args[1];
  if (!['--write', '--print'].includes(mode) || (!siteDir && !repoMode) || (repoMode && mode === '--write')) {
    console.error('Usage: node tools/build_search_index.mjs --write|--print <siteDir>\n       node tools/build_search_index.mjs --repo --print');
    process.exit(2);
  }
  const dataDirFor = repoMode
    ? (s) => path.join(REPO_ROOT, s, 'web', 'public', 'data')
    : (s) => path.join(siteDir, s, 'data');
  const { switcher, sports } = readSources(REPO_ROOT, dataDirFor);
  if (!switcher) {
    console.error('ERROR: could not read nav/switcher.json');
    process.exit(1);
  }
  const noPlayers = SPORT_ORDER.filter((s) => switcher.sports?.[s] && sports[s].profiles == null);
  if (noPlayers.length) {
    // Fail rather than publish a search that silently drops a league's players.
    console.error(`ERROR: no player_dna_profiles.json for: ${noPlayers.join(', ')}`);
    process.exit(1);
  }
  const { index, warnings, counts } = buildSearchIndex(switcher, sports);
  const hits = findBetTermsInIndex(index);
  if (hits.length) {
    console.error('BLOCKED: betting term(s) in the generated search index (#250):');
    for (const h of hits.slice(0, 40)) console.error(`  ${h.jsonPath} [${h.where}] terms=${h.terms.join(',')} "${h.text}"`);
    process.exit(1);
  }
  for (const w of warnings) warn(w);
  const json = JSON.stringify(index);
  if (mode === '--print') {
    process.stdout.write(`${json}\n`);
    return;
  }
  const outPath = path.join(siteDir, INDEX_FILE);
  fs.writeFileSync(outPath, json);
  const { bytes, gzip } = sizeReport(json);
  const total = { pg: 0, tm: 0, pl: 0 };
  for (const c of Object.values(counts)) for (const k of Object.keys(total)) total[k] += c[k];
  console.log(`Wrote ${outPath}: ${index.e.length} entries (pages ${total.pg}, teams ${total.tm}, players ${total.pl}), ${bytes} bytes (${kb(bytes)}; ${kb(gzip)} gzipped), ${warnings.length} warning(s).`);
  for (const [s, c] of Object.entries(counts)) console.log(`  ${s}: pages ${c.pg}, teams ${c.tm}, players ${c.pl}`);
}

const invokedPath = process.argv[1] ? path.resolve(process.argv[1]) : '';
if (invokedPath && invokedPath.toLowerCase() === fileURLToPath(import.meta.url).toLowerCase()) {
  main(process.argv.slice(2));
}
