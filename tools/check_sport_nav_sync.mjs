#!/usr/bin/env node
/**
 * Nav-sync guard for the landing-page sport cards (front-office#110, #281).
 *
 * Since C1 (front-office#270) every sport's sidebar is its home link plus five
 * hubs in a shared order (web/lib/navOrder.ts HUB_ORDER), and each hub link goes
 * to the hub's first tab (web/lib/foSportConfig.ts). index.html shows the same
 * thing as four sport cards:
 *
 *   <div class="card" data-sport="nfl">
 *     <a class="card-header" href="nfl/">...</a>
 *     <ul class="tab-list" id="hubs-nfl">
 *       <li><a href="nfl/matchups/" data-hub="today">...Today</a></li> ... </ul>
 *
 * This script fails (non-zero exit) when a card drifts from its sport:
 *   - the card must link to the sport home ("<sport>/");
 *   - the card must list exactly the five hubs, in HUB_ORDER, with the shared
 *     hub names, and no other links (7 or fewer nav links per card);
 *   - each hub link must go to that hub's first tab in the sport's
 *     foSportConfig.ts;
 *   - web/lib/navOrder.ts must be byte-identical in all four sports.
 *
 * Reads only this repo's read-only subtree mirrors (mlb/, nba/, nfl/, wnba/),
 * never writes to them. A mirror synced before its sport moved to hubs has an
 * empty foSportConfig.ts hub list and no HUB_ORDER. For such a sport the
 * script checks the card against the shared hub list below and checks every
 * card link against the pages that sport's Sidebar.tsx links to (so no card
 * link is dead), and says so in its output. Once the mirror is synced the
 * full check applies with no change here.
 *
 * Usage:
 *   node tools/check_sport_nav_sync.mjs [path/to/index.html]
 */

import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = join(__dirname, '..');
const INDEX_HTML_PATH = process.argv[2]
  ? join(process.cwd(), process.argv[2])
  : join(REPO_ROOT, 'index.html');

const SPORTS = ['mlb', 'nba', 'nfl', 'wnba'];
const MAX_CARD_LINKS = 7;

// The shared hub list (front-office#270 spec decision 1). Must equal HUB_ORDER
// in every synced navOrder.ts; checked below whenever a mirror has HUB_ORDER.
export const HUB_ORDER = [
  { id: 'today', label: 'Today' },
  { id: 'standings-playoffs', label: 'Standings & Playoffs' },
  { id: 'players', label: 'Players' },
  { id: 'roster-payroll', label: 'Roster & Payroll' },
  { id: 'model', label: 'Model' },
];

function readFileSafe(p) {
  try {
    return readFileSync(p, 'utf8');
  } catch {
    return null;
  }
}

function decodeHtmlEntities(s) {
  return s
    .replace(/&amp;/g, '&')
    .replace(/&deg;/g, '°')
    .replace(/&hellip;/g, '…')
    .replace(/&#(\d+);/g, (_, code) => String.fromCharCode(Number(code)));
}

/** "<sport>/" -> "/", "<sport>/<slug>/" -> "/<slug>". */
function normalizeHref(rawHref, sport) {
  const stripped = rawHref.replace(new RegExp(`^${sport}/`), '').replace(/\/$/, '');
  return stripped === '' ? '/' : `/${stripped}`;
}

/** HUB_ORDER [{id,label}] from a navOrder.ts, or null if the file predates hubs. */
export function extractHubOrder(src) {
  const m = /HUB_ORDER[^=]*=\s*\[([\s\S]*?)\n\];/.exec(src);
  if (!m) return null;
  return [...m[1].matchAll(/id:\s*'([^']+)'\s*,\s*label:\s*'([^']+)'/g)].map((x) => ({ id: x[1], label: x[2] }));
}

/**
 * The source with `//` line comments and block comments removed. Quoted
 * strings are kept as they are, so an href like '//x' or 'https://...' survives.
 */
export function stripComments(src) {
  return src.replace(
    /('(?:\\.|[^'\\\n])*'|"(?:\\.|[^"\\\n])*"|`(?:\\.|[^`\\])*`)|\/\/[^\n]*|\/\*[\s\S]*?\*\//g,
    (match, str) => str ?? '',
  );
}

/**
 * Hubs [{id, firstHref}] from a foSportConfig.ts written with the
 * `hub('<id>', '<icon>', [ { label, href }, ... ])` helper. Empty for a
 * pre-hub config (`hubs: []`). Comments are removed first, so a comment inside
 * a hub's tab list (NBA's standings-playoffs hub has one) does not hide it.
 */
export function extractConfigHubs(src) {
  src = stripComments(src);
  const hubs = [];
  const re = /hub\(\s*'([^']+)'\s*,\s*'[^']*'\s*,\s*\[\s*\{[^}]*?href:\s*'([^']+)'/g;
  let m;
  while ((m = re.exec(src)) !== null) hubs.push({ id: m[1], firstHref: m[2] });
  return hubs;
}

/** {href,label} pairs a pre-hub Sidebar.tsx links to (href: then label:). */
export function extractSidebarNavItems(content) {
  const items = [];
  const pairRegex = /href:\s*(['"`])((?:(?!\1).)*)\1\s*,\s*\n\s*label:\s*(['"`])((?:(?!\3).)*)\3/g;
  let m;
  while ((m = pairRegex.exec(content)) !== null) items.push({ href: m[2], label: m[4] });
  return items;
}

/** The card for one sport: { homeHrefs, hubs: [{hub, href, label}], links } or null. */
export function extractCard(html, sport) {
  const cardRe = new RegExp(`<div class="card" data-sport="${sport}">([\\s\\S]*?)<\\/ul>\\s*<\\/div>`, 'i');
  const cm = cardRe.exec(html);
  if (!cm) return null;
  const block = cm[1];
  const listRe = new RegExp(`<ul[^>]*id="hubs-${sport}"[^>]*>([\\s\\S]*)$`, 'i');
  const lm = listRe.exec(block);
  if (!lm) return null;
  const header = block.slice(0, lm.index);
  const homeHrefs = [...header.matchAll(/<a\s[^>]*href="([^"]*)"/g)].map((x) => normalizeHref(x[1], sport));
  const hubs = [...lm[1].matchAll(/<a\s+href="([^"]*)"([^>]*)>([\s\S]*?)<\/a>/g)].map((x) => ({
    href: normalizeHref(x[1], sport),
    hub: /data-hub="([^"]*)"/.exec(x[2])?.[1] ?? null,
    label: decodeHtmlEntities(x[3].replace(/<[^>]*>/g, '')).trim(),
  }));
  return { homeHrefs, hubs, links: homeHrefs.length + hubs.length };
}

export function checkSport(sport, html, read) {
  const failures = [];
  const notes = [];
  const navOrderSrc = read(join(sport, 'web', 'lib', 'navOrder.ts'));
  const card = extractCard(html, sport);
  if (!card) return { failures: [`[${sport}] index.html has no sport card with <ul id="hubs-${sport}">`], notes, navOrderSrc };

  if (card.homeHrefs.length !== 1 || card.homeHrefs[0] !== '/') {
    failures.push(`[${sport}] the card header must be one link to the sport home "${sport}/" (found: ${card.homeHrefs.join(', ') || 'none'})`);
  }
  if (card.links > MAX_CARD_LINKS) failures.push(`[${sport}] card has ${card.links} links; at most ${MAX_CARD_LINKS}`);

  const mirrorOrder = navOrderSrc ? extractHubOrder(navOrderSrc) : null;
  if (mirrorOrder && JSON.stringify(mirrorOrder) !== JSON.stringify(HUB_ORDER)) {
    failures.push(`[${sport}] navOrder.ts HUB_ORDER differs from the shared hub list in this script: ${JSON.stringify(mirrorOrder)}`);
  }

  const gotIds = card.hubs.map((h) => h.hub).join(', ');
  const wantIds = HUB_ORDER.map((h) => h.id).join(', ');
  if (gotIds !== wantIds) failures.push(`[${sport}] card hubs must be ${wantIds} in that order (found: ${gotIds})`);
  for (const h of card.hubs) {
    const want = HUB_ORDER.find((o) => o.id === h.hub);
    if (want && want.label !== h.label) failures.push(`[${sport}] hub ${h.hub} is labelled '${h.label}', expected '${want.label}'`);
  }

  const configSrc = read(join(sport, 'web', 'lib', 'foSportConfig.ts'));
  const configHubs = configSrc ? extractConfigHubs(configSrc) : [];
  if (configHubs.length > 0) {
    const cfgIds = configHubs.map((h) => h.id).join(', ');
    if (cfgIds !== wantIds) failures.push(`[${sport}] foSportConfig.ts hubs are ${cfgIds}, expected ${wantIds}`);
    for (const h of card.hubs) {
      const cfg = configHubs.find((c) => c.id === h.hub);
      if (cfg && cfg.firstHref !== h.href) {
        failures.push(`[${sport}] hub ${h.hub} links to '${h.href}' but its first tab in foSportConfig.ts is '${cfg.firstHref}'`);
      }
    }
  } else {
    // Mirror synced before this sport moved to hubs: the card's links must at
    // least be pages that sport's current sidebar links to.
    const sidebar = read(join(sport, 'web', 'components', 'Sidebar.tsx'));
    const pages = new Set(sidebar ? extractSidebarNavItems(sidebar).map((i) => i.href) : []);
    if (pages.size === 0) {
      failures.push(`[${sport}] mirror has neither foSportConfig.ts hubs nor Sidebar.tsx links to check the card against`);
    } else {
      for (const h of card.hubs) {
        if (!pages.has(h.href)) failures.push(`[${sport}] hub ${h.hub} links to '${h.href}', which is not a page in ${sport}/web/components/Sidebar.tsx`);
      }
      notes.push(`${sport}: mirror predates hubs; card checked against the shared hub list and the sidebar's pages`);
    }
  }
  return { failures, notes, navOrderSrc };
}

function main() {
  const html = readFileSafe(INDEX_HTML_PATH);
  if (html === null) {
    console.error(`check_sport_nav_sync: could not read ${INDEX_HTML_PATH}`);
    process.exit(1);
  }
  const read = (rel) => readFileSafe(join(REPO_ROOT, rel));
  const allFailures = [];
  const allNotes = [];
  const navOrderSources = new Map();

  for (const sport of SPORTS) {
    const { failures, notes, navOrderSrc } = checkSport(sport, html, read);
    allFailures.push(...failures);
    allNotes.push(...notes);
    if (navOrderSrc == null) allFailures.push(`[${sport}] web/lib/navOrder.ts not found -- run the subtree sync`);
    else navOrderSources.set(sport, navOrderSrc.replace(/\r\n/g, '\n'));
  }

  if (new Set(navOrderSources.values()).size > 1) {
    allFailures.push(`web/lib/navOrder.ts differs between sports (${[...navOrderSources.keys()].join(', ')}); it must be byte-identical in all four repos (front-office#221)`);
  }

  for (const n of allNotes) console.log(`check_sport_nav_sync: note -- ${n}`);
  if (allFailures.length > 0) {
    console.error('check_sport_nav_sync: FAILED -- a landing-page sport card is out of sync with its sport (front-office#110, #281):');
    for (const f of allFailures) console.error(`  - ${f}`);
    console.error('');
    console.error('Fix: make the card in index.html list the sport home plus its five hubs, in HUB_ORDER,');
    console.error("each linking to the hub's first tab in that sport's web/lib/foSportConfig.ts.");
    process.exit(1);
  }
  console.log(`check_sport_nav_sync: OK -- all ${SPORTS.length} sport cards match their hubs`);
}

// Run only as a script, so tools/test_check_sport_nav_sync.mjs can import the helpers.
if (process.argv[1]?.replace(/\\/g, '/').endsWith('tools/check_sport_nav_sync.mjs')) main();
