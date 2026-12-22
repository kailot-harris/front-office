#!/usr/bin/env node
/**
 * Own-words check and coverage for the play-wording library (kailot-harris/NBA_analytics#589,
 * front-office#505). Library: shared-ui/live/flow/playText.js. Rule: OWN_WORDS in that file and
 * shared-ui/live/flow/PLAY-TEXT-FIELDS.md section 6.
 *
 *   node tools/check_own_words.mjs --store <dir> [--sport nba,wnba,nfl,mlb] [--site <dir>] [--json <file>]
 *       Compares site sentences with the provider's originals in the private store.
 *       The store is passed at run time (--store, or the PLAY_TEXT_STORE environment variable);
 *       no path is kept in this repo. Layout: <store>/<sport>/flow-raw/<gameId>.json.
 *       Site sentences are written by describePlay from each raw row's fields (the row's `text` is
 *       removed first), or, with --site, read from converted archives at <site>/<sport>/<gameId>.json.
 *       Fails (exit 1) when any play fails the rule, when a sport has no store folder, when a
 *       --site archive is missing or has a different number of plays, or when plays compared plus
 *       plays with no provider sentence do not equal plays present (fails closed).
 *
 *   node tools/check_own_words.mjs --coverage <flow dir> --sport <sport> [--json <file>]
 *       Runs describePlay over every archive in a flow folder (read only) and counts plays by tier:
 *       template or outline (a sentence), generic, or failed (PlayTextError). Exit 1 on any failure.
 *
 * Output names games and play orders and prints site sentences only: never a provider sentence.
 * CI has no store; tools/test_play_text.mjs tests this script on invented archives.
 */
import { existsSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { PLAY_TEXT_SPORTS, describePlayResult, ownWordsCheck, rowNames, PlayTextError, OWN_WORDS } from '../shared-ui/live/flow/playText.js';

const isArchive = (f) => f.endsWith('.json') && !f.startsWith('_') && f !== 'MANIFEST.json';
const readJson = (p) => JSON.parse(readFileSync(p, 'utf8'));

/** Coverage of one flow folder. */
export function coverage(dir, sport) {
  const out = { sport, files: 0, plays: 0, sentence: 0, template: 0, outline: 0, generic: 0, failed: 0, genericByType: {}, failedByReason: {}, keys: {} };
  for (const f of readdirSync(dir).filter(isArchive).sort()) {
    const a = readJson(join(dir, f));
    out.files++;
    for (const p of a.plays || []) {
      out.plays++;
      try {
        const r = describePlayResult(sport, p, a);
        out[r.tier]++;
        if (r.tier !== 'generic') out.sentence++;
        else out.genericByType[p.type] = (out.genericByType[p.type] || 0) + 1;
        out.keys[r.key] = (out.keys[r.key] || 0) + 1;
      } catch (e) {
        if (!(e instanceof PlayTextError)) throw e;
        out.failed++;
        out.failedByReason[e.message] = (out.failedByReason[e.message] || 0) + 1;
      }
    }
  }
  return out;
}

/** Own-words results for one sport. */
export function checkSport(store, sport, siteRoot = null) {
  const res = { sport, games: 0, plays: 0, compared: 0, noReference: 0, equal: 0, overlapFail: 0, wordingFailed: 0, missingSite: [], playCountMismatch: [], sumOverlap: 0, atOrAbove: { '0.25': 0, '0.5': 0 }, maxOverlap: 0, histogram: {}, failByKey: {}, failures: [], ok: true };
  const dir = join(store, sport, 'flow-raw');
  if (!existsSync(dir)) {
    res.ok = false;
    res.meanOverlap = 0;
    res.failures.push({ at: `${sport}/flow-raw`, why: 'no store folder for this sport' });
    return res;
  }
  for (const f of readdirSync(dir).filter(isArchive).sort()) {
    const raw = readJson(join(dir, f));
    res.games++;
    // Count plays before any skip, so a skipped game leaves the sum open.
    const n = (raw.plays || []).length;
    res.plays += n;
    let site = null;
    if (siteRoot) {
      const sp = join(siteRoot, sport, f);
      if (!existsSync(sp)) { res.missingSite.push(f); continue; }
      site = readJson(sp);
      if ((site.plays || []).length !== (raw.plays || []).length) { res.playCountMismatch.push(f); continue; }
    }
    (raw.plays || []).forEach((p, i) => {
      let mine;
      let key = 'site';
      try {
        if (site) mine = site.plays[i].text;
        else ({ text: mine, key } = describePlayResult(sport, p, raw));
      } catch (e) {
        if (!(e instanceof PlayTextError)) throw e;
        res.wordingFailed++;
        res.failures.push({ at: `${f}:${i}`, why: `wording failed: ${e.message}` });
        return;
      }
      if (typeof p.text !== 'string' || p.text.trim() === '') { res.noReference++; return; }
      const r = ownWordsCheck(mine, p.text, rowNames(sport, p, raw));
      res.compared++;
      res.sumOverlap += r.overlap;
      res.maxOverlap = Math.max(res.maxOverlap, r.overlap);
      const bucket = (Math.floor(r.overlap * 10) / 10).toFixed(1);
      res.histogram[bucket] = (res.histogram[bucket] || 0) + 1;
      if (r.overlap >= 0.25) res.atOrAbove['0.25']++;
      if (r.overlap >= 0.5) res.atOrAbove['0.5']++;
      if (!r.pass) {
        if (r.rule === 'equal') res.equal++; else res.overlapFail++;
        res.failByKey[`${key} ${r.rule}`] = (res.failByKey[`${key} ${r.rule}`] || 0) + 1;
        if (res.failures.length < 50) res.failures.push({ at: `${f}:${i}`, why: r.rule, overlap: +r.overlap.toFixed(3), site: mine });
      }
    });
  }
  res.meanOverlap = res.compared ? +(res.sumOverlap / res.compared).toFixed(4) : 0;
  delete res.sumOverlap;
  const closed = res.compared + res.noReference + res.wordingFailed === res.plays;
  if (!closed) res.failures.push({ at: sport, why: `plays compared (${res.compared}) + no reference (${res.noReference}) + failed (${res.wordingFailed}) != plays (${res.plays})` });
  res.ok = closed && res.games > 0 && res.equal === 0 && res.overlapFail === 0 && res.wordingFailed === 0 && res.missingSite.length === 0 && res.playCountMismatch.length === 0;
  if (res.games === 0) res.failures.push({ at: sport, why: 'no games in the store folder' });
  return res;
}

export function main(argv) {
  const arg = (k) => { const i = argv.indexOf(k); return i >= 0 ? argv[i + 1] : null; };
  const sports = (arg('--sport') || PLAY_TEXT_SPORTS.join(',')).split(',').map((s) => s.trim()).filter(Boolean);
  for (const s of sports) if (!PLAY_TEXT_SPORTS.includes(s)) { console.error(`unknown sport ${s}`); return 2; }
  const json = arg('--json');
  const cov = arg('--coverage');
  if (cov) {
    if (sports.length !== 1) { console.error('--coverage needs exactly one --sport'); return 2; }
    const r = coverage(resolve(cov), sports[0]);
    console.log(`${r.sport}: files ${r.files}, plays ${r.plays}, sentence ${r.sentence} (template ${r.template}, outline ${r.outline}), generic ${r.generic}, failed ${r.failed}`);
    if (r.generic) console.log(`  generic by type: ${JSON.stringify(r.genericByType)}`);
    if (r.failed) console.log(`  failed: ${JSON.stringify(r.failedByReason)}`);
    if (json) writeFileSync(json, JSON.stringify(r, null, 1));
    if (r.files === 0) console.error(`no archives in ${cov}`);
    return r.failed || r.files === 0 ? 1 : 0;
  }
  const store = arg('--store') || process.env.PLAY_TEXT_STORE;
  if (!store) { console.error('no store: pass --store <dir> or set PLAY_TEXT_STORE'); return 2; }
  const site = arg('--site');
  const all = sports.map((s) => checkSport(resolve(store), s, site ? resolve(site) : null));
  console.log(`own-words rule: fail on equality; fail at ${OWN_WORDS.maxOverlap} or more of the site sentence's word three-grams in the provider's (terms of art excused under ${OWN_WORDS.shortWords} words)`);
  for (const r of all) {
    console.log(`${r.sport}: ${r.ok ? 'PASS' : 'FAIL'} games ${r.games}, plays ${r.plays}, compared ${r.compared}, no provider sentence ${r.noReference}, wording failed ${r.wordingFailed}, equal ${r.equal}, overlap fail ${r.overlapFail}, mean overlap ${r.meanOverlap}, max ${r.maxOverlap.toFixed(3)}, >=0.25 ${r.atOrAbove['0.25']}`);
    if (Object.keys(r.failByKey).length) console.log(`  failures by template: ${JSON.stringify(r.failByKey)}`);
    if (r.missingSite.length) console.log(`  missing site archives: ${r.missingSite.length}`);
    if (r.playCountMismatch.length) console.log(`  play count differs: ${r.playCountMismatch.length}`);
    for (const f of r.failures.slice(0, 20)) console.log(`  ${f.at}: ${f.why}${f.overlap !== undefined ? ` ${f.overlap}` : ''}${f.site ? ` | site: ${f.site}` : ''}`);
  }
  if (json) writeFileSync(json, JSON.stringify(all, null, 1));
  return all.every((r) => r.ok) ? 0 : 1;
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) process.exit(main(process.argv.slice(2)));
