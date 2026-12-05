// Builds llms.txt: a plain Markdown guide for AI agents that a person points
// at the site (llmstxt.org convention). It lists what the site is, every page
// per sport, and every published data file with its freshness, so an agent can
// read the JSON directly instead of scraping chart-heavy pages.
//
// Nothing in the output is hand-written per page or per file. It is generated
// at deploy time (deploy.yml, after the site is assembled) from:
//   - nav/switcher.json                         -> sidebar pages, order, labels
//   - site/<sport>/**/index.html                -> every page and sub-page, with
//                                                  its own <title> and
//                                                  <meta name="description">
//                                                  (Next `metadata` in each
//                                                  sport's app/**/page.tsx)
//   - <sport>/web/app/**/[param]/ directories   -> which routes are dynamic
//                                                  (one page per team, etc.);
//                                                  those are listed as a count
//   - site/<sport>/data/data_manifest.json      -> data files, dates, and each
//                                                  file's `description` (written
//                                                  by the sport's manifest
//                                                  writer, next to where the
//                                                  dataset is registered)
//
// Pages are skipped when they are redirect stubs (robots noindex). A sub-page
// whose description equals its sport's home-page description has none of its
// own (Next inherits the layout's), so it is listed without one.
//
// Gaps (pages without a description, data files without `description`, sidebar
// pages missing from the build) are reported as warnings and never block the
// deploy. It does fail (keeping the live site) if a data manifest is missing or
// the text trips the #250 betting-term matcher.
//
// This is a GitHub Pages project site, so llms.txt lives at
// /front-office/llms.txt, not the domain root (same limit as robots.txt, #135).
//
// Usage: node tools/build_llms_txt.mjs --write <siteDir>
//        node tools/build_llms_txt.mjs --print <siteDir>   (stdout, no write)
// Warnings go to stderr; in GitHub Actions they are ::warning:: annotations.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { findBetTermsInText } from '../scripts/predeploy_gate.mjs';

export const BASE_URL = 'https://kailot-harris.github.io/front-office';
export const SPORT_ORDER = ['nfl', 'nba', 'wnba', 'mlb'];
const REPO_ROOT = path.resolve(fileURLToPath(import.meta.url), '..', '..');

// ---------------------------------------------------------------------------
// HTML metadata
// ---------------------------------------------------------------------------

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ', middot: '·' };

export function decodeEntities(s) {
  return String(s).replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (m, e) => {
    if (e[0] === '#') {
      const n = e[1].toLowerCase() === 'x' ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
      return Number.isFinite(n) ? String.fromCodePoint(n) : m;
    }
    return ENTITIES[e.toLowerCase()] ?? m;
  });
}

function metaContent(html, name) {
  const re = new RegExp(`<meta\\b[^>]*\\bname=["']${name}["'][^>]*>`, 'i');
  const tag = html.match(re);
  if (!tag) return null;
  const c = tag[0].match(/\bcontent=(?:"([^"]*)"|'([^']*)')/i);
  return c ? decodeEntities(c[1] ?? c[2]).trim() : null;
}

/**
 * Read a built page's metadata.
 * title: the page's own part of <title> (before the first " | ", which is
 * where the sport's "%s | NBA Front Office" template starts).
 */
export function parsePageMeta(html) {
  const t = html.match(/<title[^>]*>([\s\S]*?)<\/title>/i);
  const fullTitle = t ? decodeEntities(t[1]).replace(/\s+/g, ' ').trim() : '';
  const title = fullTitle.split(' | ')[0].trim();
  const robots = (metaContent(html, 'robots') || '').toLowerCase();
  return {
    title,
    description: metaContent(html, 'description') || '',
    noindex: /\bnoindex\b/.test(robots),
  };
}

// ---------------------------------------------------------------------------
// Pages
// ---------------------------------------------------------------------------

/** Every index.html under site/<sport>, as routes like "" or "clutch/methodology". */
export function listBuiltRoutes(sportDir) {
  const routes = [];
  const walk = (dir, rel) => {
    let entries;
    try { entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
    for (const e of entries) {
      if (e.isFile() && e.name === 'index.html') routes.push(rel);
      // _next (bundles), _not-found, data, media: never pages.
      if (e.isDirectory() && !e.name.startsWith('_') && !['data', 'media', 'animations'].includes(e.name)) {
        walk(path.join(dir, e.name), rel ? `${rel}/${e.name}` : e.name);
      }
    }
  };
  walk(sportDir, '');
  return routes.sort();
}

/**
 * Dynamic route patterns from a sport's Next app directory, e.g.
 * app/rotations/[team]/page.tsx -> { prefix: "rotations", param: "team" }.
 * Only the last dynamic segment of a route is grouped.
 */
export function findDynamicRoutes(appDir) {
  const found = [];
  const walk = (dir, rel) => {
    let entries;
    try { entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
    for (const e of entries) {
      if (!e.isDirectory()) continue;
      const seg = e.name;
      if (seg.startsWith('(') || seg.startsWith('_')) { walk(path.join(dir, seg), rel); continue; }
      const m = seg.match(/^\[(?:\.\.\.)?([^\]]+)\]$/);
      const next = rel ? `${rel}/${seg}` : seg;
      if (m && fs.existsSync(path.join(dir, seg, 'page.tsx'))) found.push({ prefix: rel, param: m[1] });
      walk(path.join(dir, seg), next);
    }
  };
  walk(appDir, '');
  return found;
}

function pageUrl(sport, route) {
  return `${BASE_URL}/${sport}/${route ? `${route}/` : ''}`;
}

function normRoute(r) {
  return r.replace(/^\/+|\/+$/g, '');
}

function humanParam(p) {
  return p.replace(/[-_]/g, ' ').replace(/Id$|_id$/i, '').trim().toLowerCase();
}

/**
 * Collect one sport's pages.
 * @param pages   [{ route, title, description, noindex }]
 * @param sidebar { "/route": "Label" } from switcher.json
 * @param dynamic [{ prefix, param }]
 * Returns { sections: [{ route, label, description, children, groups }],
 *           other: [...pages], warnings: [string] }
 */
export function organizePages(sport, pages, sidebar, dynamic) {
  const warnings = [];
  const live = pages.filter((p) => !p.noindex);
  const byRoute = new Map(live.map((p) => [p.route, p]));
  const homeDesc = (byRoute.get('') || {}).description || '';
  const ownDesc = (p) => (p.route !== '' && p.description === homeDesc ? '' : p.description);

  const sidebarRoutes = Object.keys(sidebar || {}).map(normRoute);
  const claimed = new Set();

  // Dynamic groups: pages directly under <prefix>/ that the app builds from
  // one [param] route.
  const groupOf = (route) => {
    for (const d of dynamic) {
      const pre = d.prefix ? `${d.prefix}/` : '';
      if (route.startsWith(pre) && route.length > pre.length && !route.slice(pre.length).includes('/')) return d;
    }
    return null;
  };

  const sections = sidebarRoutes.map((route) => {
    const p = byRoute.get(route);
    if (!p) warnings.push(`${sport}: sidebar page /${route} is not in the built site`);
    if (p) claimed.add(route);
    return { route, label: sidebar[`/${route}`] ?? sidebar[route] ?? sidebar['/'], page: p, description: p ? ownDesc(p) : '', children: [], groups: new Map() };
  });
  // Longest prefix first, so "players/leaders/methodology" goes under "players".
  const parents = sections.filter((s) => s.route !== '').sort((a, b) => b.route.length - a.route.length);

  const other = [];
  for (const p of live) {
    if (claimed.has(p.route)) continue;
    const parent = parents.find((s) => p.route.startsWith(`${s.route}/`));
    // A static sibling of a dynamic segment (rotations/methodology next to
    // rotations/[team]) is its own page, not one of the group.
    const g = p.staticRoute ? null : groupOf(p.route);
    const entry = { ...p, description: ownDesc(p) };
    if (parent) {
      if (g) {
        const key = `${g.prefix}|${g.param}`;
        if (!parent.groups.has(key)) parent.groups.set(key, { ...g, pages: [] });
        parent.groups.get(key).pages.push(entry);
      } else {
        parent.children.push(entry);
      }
    } else {
      other.push(entry);
    }
  }

  for (const s of sections) {
    if (s.page && !s.description) warnings.push(`${sport}: /${s.route} has no page description of its own`);
    for (const c of s.children) if (!c.description) warnings.push(`${sport}: /${c.route} has no page description of its own`);
  }
  for (const o of other) if (!o.description) warnings.push(`${sport}: /${o.route} has no page description of its own`);

  return { sections, other, warnings };
}

// ---------------------------------------------------------------------------
// Data
// ---------------------------------------------------------------------------

/**
 * Normalize a data_manifest.json into [{ file, ...fields }].
 * Sports write two shapes: an array of objects with a `file` key (mlb, wnba)
 * or an object keyed by file name (nba, nfl).
 */
export function normalizeManifest(manifest) {
  const ds = manifest && manifest.datasets;
  if (Array.isArray(ds)) return ds.filter((d) => d && d.file).map((d) => ({ ...d }));
  if (ds && typeof ds === 'object') {
    return Object.entries(ds).map(([file, d]) => ({ ...(d || {}), file }));
  }
  return [];
}

function day(iso) {
  return typeof iso === 'string' && /^\d{4}-\d{2}-\d{2}/.test(iso) ? iso.slice(0, 10) : null;
}

function sentence(s) {
  const t = typeof s === 'string' ? s.trim() : '';
  return t && !/[.!?]$/.test(t) ? `${t}.` : t;
}

function maxDay(values) {
  return values.map(day).filter(Boolean).sort().pop() || null;
}

function factsOf({ generated, through, lifecycle }) {
  const facts = [];
  if (generated) facts.push(`updated ${generated}`);
  if (through) facts.push(`data through ${through}`);
  if (lifecycle) facts.push(lifecycle.replace(/_/g, ' '));
  return facts.length ? `(${facts.join('; ')})` : '';
}

function datasetLine(sport, d) {
  // coverage_note is not used: it explains the manifest's own date checks
  // ("extractor ... found no game date"), not what the file is.
  const desc = sentence(d.description);
  const facts = factsOf({ generated: day(d.generated_at), through: day(d.through_date), lifecycle: d.lifecycle });
  const tail = [desc, facts].filter(Boolean).join(' ');
  return `- [${d.file}](${BASE_URL}/${sport}/data/${d.file})${tail ? `: ${tail}` : ''}`;
}

/** Collapse "<subdir>/<file>" entries into one line per subdirectory. */
function subdirLine(sport, subdir, entries) {
  const index = entries.find((d) => /(^|\/)index\.json$/.test(d.file));
  const desc = sentence(entries.map((d) => d.description).find(Boolean));
  const lifecycles = [...new Set(entries.map((d) => d.lifecycle).filter(Boolean))];
  const facts = factsOf({
    generated: maxDay(entries.map((d) => d.generated_at)),
    through: maxDay(entries.map((d) => d.through_date)),
    lifecycle: lifecycles.length === 1 ? lifecycles[0] : null,
  });
  const head = index
    ? `- [${subdir}/](${BASE_URL}/${sport}/data/${index.file}): ${entries.length} files; start from ${index.file}.`
    : `- ${subdir}/: ${entries.length} files under ${BASE_URL}/${sport}/data/${subdir}/ (listed in data_manifest.json).`;
  return [head, desc, facts].filter(Boolean).join(' ');
}

// ---------------------------------------------------------------------------
// Output
// ---------------------------------------------------------------------------

function pageLine(sport, label, route, description, indent = '') {
  return `${indent}- [${label}](${pageUrl(sport, route)})${description ? `: ${sentence(description)}` : ''}`;
}

/**
 * Build llms.txt text.
 * @param {object} switcher  parsed nav/switcher.json
 * @param {object} sports    { sport: { manifest, pages: [...], dynamic: [...] } }
 * @returns {{ text: string, warnings: string[] }}
 */
export function buildLlmsTxt(switcher, sports) {
  const order = SPORT_ORDER.filter((s) => switcher.sports && switcher.sports[s]);
  const warnings = [];
  const organized = {};
  let pageCount = 0;
  for (const s of order) {
    organized[s] = organizePages(s, sports[s]?.pages || [], switcher.sports[s].pages, sports[s]?.dynamic || []);
    warnings.push(...organized[s].warnings);
    pageCount += Object.keys(switcher.sports[s].pages || {}).length;
  }

  const out = [];
  out.push('# Front Office');
  out.push('');
  out.push(`> Data and forecasts for the NFL, NBA, WNBA and MLB: ${pageCount} interactive pages of team ratings, season and playoff simulations, player projections, payroll and cap sheets, and player comparisons. Built only from free, public sports data and updated automatically.`);
  out.push('');
  out.push('Notes for AI agents:');
  out.push('');
  out.push("- Every number on this site is model output or public statistics. Forecasts are probabilities from the site's own models, not guarantees.");
  out.push('- Prefer the JSON data files below over scraping pages. Pages are client-rendered charts built from these same files.');
  out.push('- Check each file\'s dates before quoting it. In-season leagues update daily; offseason leagues update weekly. "season final" means the season is over and the file is frozen; "archived" means no pipeline rebuilds it.');
  out.push("- Each league's ratings are on their own scale. Do not compare numbers across leagues.");
  out.push(`- Methodology and data limits: [How the models work](${BASE_URL}/how-it-works/). Visitor guide: [Start here](${BASE_URL}/guide/).`);
  out.push(`- Source code: [github.com/kailot-harris/front-office](https://github.com/kailot-harris/front-office). Every page: [sitemap.xml](${BASE_URL}/sitemap.xml).`);
  out.push('- Page and file descriptions below come from the pages\' own metadata and the data manifests, so they are generated, not curated.');
  out.push('');

  for (const sport of order) {
    const label = switcher.sports[sport].label || sport.toUpperCase();
    const { sections, other } = organized[sport];
    out.push(`## ${label}`);
    out.push('');
    for (const s of sections) {
      out.push(pageLine(sport, s.label, s.route, s.description));
      for (const c of s.children.sort((a, b) => a.route.localeCompare(b.route))) {
        out.push(pageLine(sport, c.title || c.route, c.route, c.description, '  '));
      }
      for (const g of s.groups.values()) {
        const sample = g.pages.sort((a, b) => a.route.localeCompare(b.route))[0];
        const where = `${BASE_URL}/${sport}/${g.prefix ? `${g.prefix}/` : ''}<${g.param}>/`;
        out.push(`  - ${g.pages.length} pages at ${where}, one per ${humanParam(g.param)}; for example [${sample.title || sample.route}](${pageUrl(sport, sample.route)})${sample.description ? `: ${sentence(sample.description)}` : ''}`);
      }
    }
    if (other.length) {
      out.push('');
      out.push(`Other ${label} pages:`);
      out.push('');
      for (const o of other.sort((a, b) => a.route.localeCompare(b.route))) {
        out.push(pageLine(sport, o.title || o.route, o.route, o.description));
      }
    }
    out.push('');

    const manifest = sports[sport]?.manifest;
    const datasets = normalizeManifest(manifest).sort((a, b) => a.file.localeCompare(b.file));
    out.push(`### ${label} data`);
    out.push('');
    if (!datasets.length) {
      out.push('- No data manifest was published for this league in this build.');
    } else {
      const stamp = [day(manifest.generated_at) && `manifest updated ${day(manifest.generated_at)}`,
        day(manifest.schedule_through_date) && `games through ${day(manifest.schedule_through_date)}`]
        .filter(Boolean).join('; ');
      out.push(`- [data_manifest.json](${BASE_URL}/${sport}/data/data_manifest.json): Index of every data file below, with timestamps and content hashes${stamp ? ` (${stamp})` : ''}.`);
      const subdirs = new Map();
      for (const d of datasets) {
        if (d.file === 'data_manifest.json') continue;
        const slash = d.file.indexOf('/');
        if (slash > 0) {
          const k = d.file.slice(0, slash);
          if (!subdirs.has(k)) subdirs.set(k, []);
          subdirs.get(k).push(d);
          continue;
        }
        if (!d.description) warnings.push(`${sport}: data file ${d.file} has no description in data_manifest.json`);
        out.push(datasetLine(sport, d));
      }
      for (const [k, entries] of subdirs) {
        if (!entries.some((d) => d.description)) warnings.push(`${sport}: data folder ${k}/ has no description in data_manifest.json`);
        out.push(subdirLine(sport, k, entries));
      }
    }
    out.push('');
  }
  return { text: out.join('\n'), warnings };
}

/** Return [{ line, terms }] for lines with banned betting terms. */
export function findBetTermsInLlmsTxt(text) {
  const hits = [];
  text.split('\n').forEach((line, i) => {
    // Strip URLs first: file paths are checked by gate 4 already, and a URL
    // can never be reworded here.
    const prose = line.replace(/\]\([^)]*\)/g, ']').replace(/https?:\/\/\S+/g, '');
    const terms = findBetTermsInText(prose);
    if (terms.length) hits.push({ line: i + 1, text: line, terms });
  });
  return hits;
}

// ---------------------------------------------------------------------------
// CLI
// ---------------------------------------------------------------------------

function readJson(p) {
  try {
    return JSON.parse(fs.readFileSync(p, 'utf8'));
  } catch {
    return null;
  }
}

/** Read one sport's pages from the assembled site. */
export function readSportPages(siteDir, sport, appDir) {
  const sportDir = path.join(siteDir, sport);
  const dynamic = findDynamicRoutes(appDir);
  const staticTop = new Set();
  // Static siblings of a dynamic segment (rotations/methodology next to
  // rotations/[team]) have their own folder with page.tsx in the app dir.
  for (const d of dynamic) {
    const base = path.join(appDir, ...(d.prefix ? d.prefix.split('/') : []));
    try {
      for (const e of fs.readdirSync(base, { withFileTypes: true })) {
        if (e.isDirectory() && !e.name.startsWith('[') && fs.existsSync(path.join(base, e.name, 'page.tsx'))) {
          staticTop.add(d.prefix ? `${d.prefix}/${e.name}` : e.name);
        }
      }
    } catch { /* no app dir: nothing is static */ }
  }
  const pages = listBuiltRoutes(sportDir).map((route) => {
    const html = fs.readFileSync(path.join(sportDir, ...(route ? route.split('/') : []), 'index.html'), 'utf8');
    return { route, ...parsePageMeta(html), staticRoute: staticTop.has(route) };
  });
  return { pages, dynamic };
}

function warn(msg) {
  if (process.env.GITHUB_ACTIONS) console.log(`::warning title=llms.txt::${msg}`);
  else console.error(`WARN: ${msg}`);
}

function main(argv) {
  const mode = argv[0];
  const siteDir = argv[1];
  if (!['--write', '--print'].includes(mode) || !siteDir) {
    console.error('Usage: node tools/build_llms_txt.mjs --write|--print <siteDir>');
    process.exit(2);
  }
  const switcher = readJson(path.join(REPO_ROOT, 'nav', 'switcher.json'));
  if (!switcher) {
    console.error('ERROR: could not read nav/switcher.json');
    process.exit(1);
  }
  const sports = {};
  const missing = [];
  for (const s of SPORT_ORDER) {
    const manifest = readJson(path.join(siteDir, s, 'data', 'data_manifest.json'));
    if (!manifest) missing.push(s);
    sports[s] = { manifest, ...readSportPages(siteDir, s, path.join(REPO_ROOT, s, 'web', 'app')) };
  }
  if (missing.length) {
    // Fail rather than publish a guide that silently omits a league's data.
    console.error(`ERROR: no data_manifest.json for: ${missing.join(', ')} (looked under ${siteDir}/<sport>/data/)`);
    process.exit(1);
  }
  const { text, warnings } = buildLlmsTxt(switcher, sports);
  const hits = findBetTermsInLlmsTxt(text);
  if (hits.length) {
    console.error('BLOCKED: betting term(s) in generated llms.txt (#250):');
    for (const h of hits) console.error(`  line ${h.line}: [${h.terms.join(', ')}] ${h.text}`);
    process.exit(1);
  }
  for (const w of warnings) warn(w);
  if (mode === '--print') {
    process.stdout.write(`${text}\n`);
    return;
  }
  const outPath = path.join(siteDir, 'llms.txt');
  fs.writeFileSync(outPath, `${text}\n`);
  console.log(`Wrote ${outPath} (${text.split('\n').length} lines, ${warnings.length} warning(s)).`);
}

const invokedPath = process.argv[1] ? path.resolve(process.argv[1]) : '';
if (invokedPath && invokedPath.toLowerCase() === fileURLToPath(import.meta.url).toLowerCase()) {
  main(process.argv.slice(2));
}
