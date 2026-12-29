#!/usr/bin/env node
// Contract test for nav/switcher.json (front-office#212).
// - Every sport's 'pages' must equal the href/label pairs in that sport's
//   Sidebar.tsx subtree mirror (excluding the /front-office/ home link), or,
//   once the mirror has hub navigation (front-office#270), the tab hrefs in
//   its web/lib/foSportConfig.ts.
// - Every 'related' source label must be a page in some sport, and every
//   target label must be a page in that target sport.
// - A related entry is pointless (and an error) when the target sport
//   already has the source label as an exact match.
// - The 'hubs' block (the shared footer's site map, NBA_analytics#645) must list,
//   for every sport, the shared hubs in order, each with the shared hub name and
//   the path of that hub's first tab in web/lib/foSportConfig.ts, and each path
//   must have a page in the sport's web/app mirror.
import { existsSync, readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { HUB_ORDER, extractConfigHubs } from './check_sport_nav_sync.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const table = JSON.parse(readFileSync(join(root, 'nav', 'switcher.json'), 'utf8'));
const SPORTS = ['nfl', 'nba', 'wnba', 'mlb'];
const errors = [];

function sidebarPairs(sport) {
  const src = readFileSync(join(root, sport, 'web', 'components', 'Sidebar.tsx'), 'utf8');
  const re = /href:\s*['"]([^'"]+)['"][\s\S]*?label:\s*['"]([^'"]+)['"]/g;
  const out = {};
  for (const m of src.matchAll(re)) out[m[1]] = m[2];
  return out;
}

// Since hub navigation (front-office#270) the Sidebar links only hubs; every page
// is a tab in web/lib/foSportConfig.ts instead. Returns the tab hrefs, or null
// when the mirror predates hubs (no foSportConfig.ts or an empty hub list).
function hubTabHrefs(sport) {
  let src;
  try { src = readFileSync(join(root, sport, 'web', 'lib', 'foSportConfig.ts'), 'utf8'); } catch { return null; }
  const hrefs = [...src.matchAll(/\{\s*label:\s*'[^']*'\s*,\s*href:\s*'([^']+)'/g)].map((m) => m[1]);
  return hrefs.length ? hrefs : null;
}

for (const s of SPORTS) {
  const entry = table.sports?.[s];
  if (!entry) { errors.push(`${s}: missing from sports`); continue; }
  const tabs = hubTabHrefs(s);
  if (tabs) {
    // Hub mirror: the switcher keeps its own labels; its page set must equal the tabs.
    const want = JSON.stringify([...tabs].sort());
    const got = JSON.stringify(Object.keys(entry.pages).sort());
    if (want !== got) errors.push(`${s}: pages differ from the tabs in ${s}/web/lib/foSportConfig.ts\n  tabs:  ${want}\n  table: ${got}`);
  } else {
    const mirror = sidebarPairs(s);
    const want = JSON.stringify(Object.entries(mirror).sort());
    const got = JSON.stringify(Object.entries(entry.pages).sort());
    if (want !== got) errors.push(`${s}: pages differ from ${s}/web/components/Sidebar.tsx\n  sidebar: ${want}\n  table:   ${got}`);
  }
  if (entry.pages['/'] !== 'Season Standings') errors.push(`${s}: '/' must be Season Standings`);
}

const labelsOf = (s) => new Set(Object.values(table.sports[s]?.pages ?? {}));
const allLabels = new Set(SPORTS.flatMap((s) => [...labelsOf(s)]));
for (const [src, targets] of Object.entries(table.related ?? {})) {
  if (!allLabels.has(src)) errors.push(`related: source '${src}' is not a page in any sport`);
  for (const [t, label] of Object.entries(targets)) {
    if (!SPORTS.includes(t)) { errors.push(`related.${src}: unknown sport '${t}'`); continue; }
    if (!labelsOf(t).has(label)) errors.push(`related.${src}.${t}: '${label}' is not a ${t} page`);
    if (labelsOf(t).has(src)) errors.push(`related.${src}.${t}: ${t} has an exact '${src}' page; entry is unreachable`);
  }
}

for (const s of SPORTS) {
  const got = table.hubs?.[s];
  if (!Array.isArray(got)) { errors.push(`${s}: missing from hubs`); continue; }
  let src = '';
  try { src = readFileSync(join(root, s, 'web', 'lib', 'foSportConfig.ts'), 'utf8'); } catch { /* reported below */ }
  const firstHrefs = Object.fromEntries(extractConfigHubs(src).map((h) => [h.id, h.firstHref]));
  const want = HUB_ORDER.map(({ id, label }) => ({ id, label, path: firstHrefs[id] ?? null }));
  if (JSON.stringify(got) !== JSON.stringify(want)) {
    errors.push(`${s}: hubs differ from the first tabs in ${s}/web/lib/foSportConfig.ts\n  config: ${JSON.stringify(want)}\n  table:  ${JSON.stringify(got)}`);
  }
  for (const h of want) {
    if (h.path && !existsSync(join(root, s, 'web', 'app', ...h.path.split('/').filter(Boolean), 'page.tsx'))) {
      errors.push(`${s}: hub ${h.id} path '${h.path}' has no page.tsx under ${s}/web/app`);
    }
  }
}

if (errors.length) { console.error(errors.join('\n')); process.exit(1); }
console.log(`switcher table OK (${SPORTS.length} sports, ${Object.keys(table.related).length} related entries)`);
