// Builds llms.txt: a plain Markdown guide for AI agents that a person points
// at the site (llmstxt.org convention). It lists what the site is, every page
// per sport, and every published data file with its freshness, so an agent can
// read the JSON directly instead of scraping chart-heavy pages.
//
// Generated at deploy time (deploy.yml, after the site is assembled) from the
// same sources the site itself uses, so it cannot go stale by hand:
//   - nav/switcher.json                       -> page list per sport
//   - site/<sport>/data/data_manifest.json    -> data files + freshness
//
// The output is checked with the predeploy gate's betting-term matcher (#250);
// a hit fails the step, which keeps the previously deployed site live.
//
// This is a GitHub Pages project site, so llms.txt lives at
// /front-office/llms.txt, not the domain root (same limit as robots.txt, #135).
// Pages point to it with <link rel="alternate" type="text/markdown"> and a
// footer link.
//
// Usage: node tools/build_llms_txt.mjs --write <siteDir>
//        node tools/build_llms_txt.mjs --print <siteDir>   (stdout, no write)

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { findBetTermsInText } from '../scripts/predeploy_gate.mjs';

export const BASE_URL = 'https://kailot-harris.github.io/front-office';
export const SPORT_ORDER = ['nfl', 'nba', 'wnba', 'mlb'];

// One-line descriptions for data files whose purpose is clear from the page
// that reads them. Files not listed fall back to the manifest's coverage_note,
// or are listed without a description. Never invent detail here: describe what
// the file is for, not what it contains this week.
export const DATASET_DESCRIPTIONS = {
  'landing_digest.json': 'Summary feed behind the landing page for this league.',
  'player_leaders.json': 'Player leaderboards.',
  'leader_methodology.json': 'How the player leaderboards are calculated.',
  'projections_season_teams.json': 'Team season projections from the season simulation.',
  'projections_season_players.json': 'Player season projections.',
  'projections_diagnostics.json': 'Forecast accuracy grading (Diagnostics page).',
  'model_diagnostics.json': 'Forecast accuracy grading (Diagnostics page).',
  'projections_models_metadata.json': 'Descriptions and settings of the forecast models.',
  'variant_comparison.json': 'Side-by-side results of alternative model variants (Model Variants page).',
  'player_dna_profiles.json': 'Player skill percentiles and most similar players (Player DNA & Peer Comps page).',
  'clutch_leverage_metrics.json': 'High-pressure performance metrics (True Clutch Index page).',
  'cba_cap_sheet.json': 'Team payroll and salary cap sheet (Payroll & Cap page).',
  'cbt_payroll_sheet.json': 'Team payroll and luxury-tax sheet (Payroll & Cap page).',
  'salary_cap_profiles.json': 'Team salary cap profiles (Payroll & Cap page).',
  'coaching_metrics.json': 'Coaching staff records and profiles (Coaching Staffs page).',
  'coaching_profiles.json': 'Coaching staff records and profiles (Coaching Staffs page).',
  'defensive_metrics.json': 'Defensive ratings and versatility (Defense page).',
  'momentum_board.json': 'Momentum Board data.',
  'momentum_methodology.json': 'How the Momentum Board is calculated.',
  'playoff_series_matchups.json': 'Playoff series matchups (Playoff Simulator page).',
  'matchups_slates.json': 'Game matchups with win probabilities (Matchups page).',
  'matchups_current_week.json': "This week's game matchups with win probabilities (Matchups page).",
  'matchups_index.json': 'Index of game matchup files (Matchups page).',
  'offseason_transactions.json': 'Offseason transactions (Offseason Moves page).',
  'offseason_teams.json': 'Offseason roster state by team (Offseason Moves page).',
  'offseason_draft.json': 'Draft data (Offseason Moves page).',
  'offseason_monitor.json': 'Weekly offseason report (Offseason Moves page).',
  'team_epa_profiles.json': 'Team expected points added (EPA) profiles (Team Ratings & EPA page).',
  'standings_projections.json': 'Projected standings from the season simulation.',
  'playoff_picture.json': 'Current playoff picture.',
  'visual_media_index.json': 'Index of charts and animations (Visual Gallery page).',
};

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

function pageUrl(sport, route) {
  const r = route === '/' ? '' : route.replace(/^\/+|\/+$/g, '');
  return `${BASE_URL}/${sport}/${r ? `${r}/` : ''}`;
}

function datasetLine(sport, d) {
  let desc = DATASET_DESCRIPTIONS[d.file] || (typeof d.coverage_note === 'string' && d.coverage_note.trim()) || '';
  if (desc && !/[.!?]$/.test(desc)) desc += '.';
  const facts = [];
  if (day(d.generated_at)) facts.push(`updated ${day(d.generated_at)}`);
  if (day(d.through_date)) facts.push(`data through ${day(d.through_date)}`);
  if (typeof d.lifecycle === 'string' && d.lifecycle) facts.push(d.lifecycle.replace(/_/g, ' '));
  const tail = [desc, facts.length ? `(${facts.join('; ')})` : ''].filter(Boolean).join(' ');
  return `- [${d.file}](${BASE_URL}/${sport}/data/${d.file})${tail ? `: ${tail}` : ''}`;
}

/**
 * Build llms.txt text.
 * @param {object} switcher  parsed nav/switcher.json
 * @param {object} manifests { sport: parsed data_manifest.json | null }
 */
export function buildLlmsTxt(switcher, manifests) {
  const sports = SPORT_ORDER.filter((s) => switcher.sports && switcher.sports[s]);
  const pageCount = sports.reduce((n, s) => n + Object.keys(switcher.sports[s].pages || {}).length, 0);
  const out = [];
  out.push('# Front Office');
  out.push('');
  out.push(`> Data and forecasts for the NFL, NBA, WNBA and MLB: ${pageCount} interactive pages of team ratings, season and playoff simulations, player projections, payroll and cap sheets, and player comparisons. Built only from free, public sports data and updated automatically.`);
  out.push('');
  out.push('Notes for AI agents:');
  out.push('');
  out.push('- Every number on this site is model output or public statistics. Forecasts are probabilities from the site\'s own models, not guarantees.');
  out.push('- Prefer the JSON data files below over scraping pages. Pages are client-rendered charts built from these same files.');
  out.push('- Check each file\'s dates before quoting it. In-season leagues update daily; offseason leagues update weekly. "season final" means the season is over and the file is frozen; "archived" means no pipeline rebuilds it.');
  out.push('- Each league\'s ratings are on their own scale. Do not compare numbers across leagues.');
  out.push(`- Methodology and data limits: [How the models work](${BASE_URL}/how-it-works/). Visitor guide: [Start here](${BASE_URL}/guide/).`);
  out.push(`- Source code: [github.com/kailot-harris/front-office](https://github.com/kailot-harris/front-office). Every page: [sitemap.xml](${BASE_URL}/sitemap.xml).`);
  out.push('');

  for (const sport of sports) {
    const meta = switcher.sports[sport];
    const label = meta.label || sport.toUpperCase();
    out.push(`## ${label}`);
    out.push('');
    for (const [route, name] of Object.entries(meta.pages || {})) {
      out.push(`- [${name}](${pageUrl(sport, route)})`);
    }
    out.push('');

    const manifest = manifests[sport];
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
      for (const d of datasets) {
        if (d.file === 'data_manifest.json') continue;
        out.push(datasetLine(sport, d));
      }
    }
    out.push('');
  }
  return out.join('\n');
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

function readJson(p) {
  try {
    return JSON.parse(fs.readFileSync(p, 'utf8'));
  } catch {
    return null;
  }
}

function main(argv) {
  const mode = argv[0];
  const siteDir = argv[1];
  if (!['--write', '--print'].includes(mode) || !siteDir) {
    console.error('Usage: node tools/build_llms_txt.mjs --write|--print <siteDir>');
    process.exit(2);
  }
  const root = path.resolve(fileURLToPath(import.meta.url), '..', '..');
  const switcher = readJson(path.join(root, 'nav', 'switcher.json'));
  if (!switcher) {
    console.error('ERROR: could not read nav/switcher.json');
    process.exit(1);
  }
  const manifests = {};
  const missing = [];
  for (const s of SPORT_ORDER) {
    manifests[s] = readJson(path.join(siteDir, s, 'data', 'data_manifest.json'));
    if (!manifests[s]) missing.push(s);
  }
  if (missing.length) {
    // Fail rather than publish a guide that silently omits a league's data.
    console.error(`ERROR: no data_manifest.json for: ${missing.join(', ')} (looked under ${siteDir}/<sport>/data/)`);
    process.exit(1);
  }
  const text = buildLlmsTxt(switcher, manifests);
  const hits = findBetTermsInLlmsTxt(text);
  if (hits.length) {
    console.error('BLOCKED: betting term(s) in generated llms.txt (#250):');
    for (const h of hits) console.error(`  line ${h.line}: [${h.terms.join(', ')}] ${h.text}`);
    process.exit(1);
  }
  if (mode === '--print') {
    process.stdout.write(`${text}\n`);
    return;
  }
  const outPath = path.join(siteDir, 'llms.txt');
  fs.writeFileSync(outPath, `${text}\n`);
  console.log(`Wrote ${outPath} (${text.split('\n').length} lines).`);
}

const invokedPath = process.argv[1] ? path.resolve(process.argv[1]) : '';
if (invokedPath && invokedPath.toLowerCase() === fileURLToPath(import.meta.url).toLowerCase()) {
  main(process.argv.slice(2));
}
