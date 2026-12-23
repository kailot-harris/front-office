#!/usr/bin/env node
/**
 * Comparison harness, step 1 of 2 (NFL_analytics#464). Read-only on its input.
 *
 *   node scripts/nfl-wpa-penalty-augment.mjs <flowDir> <outDir>
 *
 * Archived flow files written before NFL_analytics#463 carry no structured
 * penalty fields. This writes a copy of each archive into <outDir> with the
 * fields added exactly as the archiver adds them (buildPlayFields, lenient as
 * in NFL_analytics#470, no structured provider objects: the old-game converter
 * path of NFL_analytics#465). Step 2, tools/compare_wpa_penalty_rule.R, then
 * credits every game with the old and the new penalty rule of R/wpa.R.
 * Prints counts only, never a play's sentence.
 */
import { register } from 'node:module';
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

register('./ts-hooks.mjs', import.meta.url);
const WEB_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const { buildPlayFields, buildRosterIndex, emptyPlayFieldStats, gameClauseSides, gameNameIndex } = await import('@/lib/flow/nflPlayFields');

const [flowDir, outDir] = process.argv.slice(2);
if (!flowDir || !outDir) {
  console.error('usage: node scripts/nfl-wpa-penalty-augment.mjs <flowDir> <outDir>');
  process.exit(2);
}
if (path.resolve(flowDir) === path.resolve(outDir)) {
  console.error('outDir must differ from flowDir');
  process.exit(2);
}
const readJson = (f) => JSON.parse(readFileSync(f, 'utf-8'));
const dataDir = path.join(WEB_ROOT, 'public', 'data');
const roster = buildRosterIndex(readJson(path.join(dataDir, 'player_names.json')), readJson(path.join(dataDir, 'nfl_team_crosswalk.json')));
mkdirSync(outDir, { recursive: true });
const R = { files: 0, written: 0, failed: 0, plays: 0, withPenalties: 0, withNoPlay: 0, withOmitted: 0 };
for (const f of readdirSync(flowDir).filter((x) => /^\d+\.json$/.test(x)).sort()) {
  const j = readJson(path.join(flowDir, f));
  R.files += 1;
  const gameNames = gameNameIndex(j.plays.map((p) => ({ participants: p.nfl?.participants ?? [] })));
  const clauseSides = gameClauseSides(j.plays.map((p) => ({ text: p.text ?? '', participants: p.nfl?.participants ?? [] })), j.home.abbr, j.away.abbr);
  const stats = emptyPlayFieldStats();
  try {
    for (const p of j.plays) {
      if (!p.nfl) continue;
      const x = buildPlayFields({
        type: p.type ?? '', text: p.text ?? '', penaltyFlag: p.nfl.penalty === true, structured: null,
        participants: p.nfl.participants ?? [], gameNames, homeAbbr: j.home.abbr, awayAbbr: j.away.abbr, clauseSides, roster,
        omitOutOfTable: true,
      }, stats);
      p.nfl = { ...p.nfl, ...x };
      R.plays += 1;
      if (x.penalties) R.withPenalties += 1;
      if (x.noPlay) R.withNoPlay += 1;
      if (x.penaltyOmitted) R.withOmitted += 1;
    }
  } catch (e) {
    R.failed += 1;
    console.error(`${f}: ${e.constructor.name}`);
    continue;
  }
  writeFileSync(path.join(outDir, f), JSON.stringify(j));
  R.written += 1;
}
console.log(JSON.stringify(R));
