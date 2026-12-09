// Checks that every URL in the built site's search-index.json exists in the
// assembled site (front-office#317, SS-1). Run by deploy.yml right after
// tools/build_search_index.mjs, before the Pages upload, so a failure keeps
// the live site.
//
// A URL is relative to the site root. Its path (query and hash dropped) must be
// a folder with an index.html (trailing slash, as every sport builds with
// trailingSlash: true) or a file. For player URLs the path is the Players hub
// (<sport>/players/); the ?player=<id> part opens that player's detail panel
// from the same player_dna_profiles.json the index was built from.
//
// Usage: node tools/check_search_index_urls.mjs <siteDir>
// Exit 0 = every URL exists; 1 = missing URLs or no index; 2 = usage.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { INDEX_FILE } from './build_search_index.mjs';

/** The file a site-relative URL serves, or null when the URL is not a safe relative path. */
export function urlToFile(siteDir, url) {
  if (typeof url !== 'string' || !url || /^[a-z][a-z0-9+.-]*:|^\/\//i.test(url) || url.startsWith('/')) return null;
  const p = decodeURIComponent(url.split(/[?#]/)[0]);
  const parts = p.split('/');
  if (parts.includes('..') || parts.includes('.')) return null;
  return p === '' || p.endsWith('/')
    ? path.join(siteDir, ...parts.filter(Boolean), 'index.html')
    : path.join(siteDir, ...parts);
}

/**
 * @returns {{ checked: number, missing: [{ url, label, sport, reason }] }}
 */
export function checkSearchIndexUrls(siteDir, index) {
  const missing = [];
  const entries = Array.isArray(index?.e) ? index.e : [];
  const known = new Map();
  for (const e of entries) {
    const url = e?.u;
    let ok = known.get(url);
    let reason = 'not in the built site';
    if (ok === undefined) {
      const file = urlToFile(siteDir, url);
      if (!file) reason = 'not a site-relative URL';
      ok = !!file && fs.existsSync(file) && fs.statSync(file).isFile();
      known.set(url, ok);
    }
    if (!ok) missing.push({ url, label: e?.l, sport: e?.s, reason });
  }
  return { checked: entries.length, missing };
}

function main(argv) {
  const siteDir = argv[0];
  if (!siteDir) {
    console.error('Usage: node tools/check_search_index_urls.mjs <siteDir>');
    process.exit(2);
  }
  const indexPath = path.join(siteDir, INDEX_FILE);
  let index;
  try {
    index = JSON.parse(fs.readFileSync(indexPath, 'utf8'));
  } catch (err) {
    console.error(`ERROR: could not read ${indexPath}: ${err.message}`);
    process.exit(1);
  }
  const { checked, missing } = checkSearchIndexUrls(siteDir, index);
  if (!checked) {
    console.error(`ERROR: ${indexPath} has no entries`);
    process.exit(1);
  }
  if (missing.length) {
    console.error(`BLOCKED: ${missing.length} of ${checked} search index URL(s) do not exist in ${siteDir}:`);
    for (const m of missing.slice(0, 40)) console.error(`  ${m.sport} "${m.label}" -> ${m.url} (${m.reason})`);
    if (missing.length > 40) console.error(`  ... and ${missing.length - 40} more`);
    process.exit(1);
  }
  console.log(`OK: all ${checked} search index URLs exist in ${siteDir}.`);
}

const invokedPath = process.argv[1] ? path.resolve(process.argv[1]) : '';
if (invokedPath && invokedPath.toLowerCase() === fileURLToPath(import.meta.url).toLowerCase()) {
  main(process.argv.slice(2));
}
