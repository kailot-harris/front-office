#!/usr/bin/env node
/**
 * Read-only report for NFL_analytics#463: runs the structured-field extraction
 * (lib/flow/nflPlayFields.ts) over archived flow files and prints counts only,
 * never a play's sentence.
 *
 *   node scripts/nfl-play-fields-report.mjs [flowDir] [dataDir]
 *
 * Archived files have no structured provider objects, so this exercises the
 * sentence path exactly as the old-game converter (NFL_analytics#465) will.
 * It also compares the Win Probability Added penalty rule of R/wpa.R
 * (wpa_play_class, sentence-based) with the fields-only rule of the design:
 * type Penalty, or (nfl.penalty and (noPlay or any penalty with enforcement spot)),
 * after the same admin exclusion.
 *
 *   node scripts/nfl-play-fields-report.mjs --summaries <summary.json> [<core.json>] [...]
 *
 * Runs the archiver (summaryToArchive) over captured provider summaries, each
 * optionally followed by its core plays feed, and prints the per-game field
 * stats: structured-vs-sentence disagreements and review objects.
 */
import { register } from 'node:module';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

register('./ts-hooks.mjs', import.meta.url);
const WEB_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const { buildPlayFields, buildRosterIndex, emptyPlayFieldStats, gameClauseSides, gameNameIndex, PlayFieldError } = await import('@/lib/flow/nflPlayFields');

const readJson = (f) => JSON.parse(readFileSync(f, 'utf-8'));
if (process.argv[2] === '--summaries') {
  const { summaryToArchive, parseCorePlays } = await import('@/lib/flow/nflArchive');
  const dataDir0 = path.join(WEB_ROOT, 'public', 'data');
  const roster0 = buildRosterIndex(readJson(path.join(dataDir0, 'player_names.json')), readJson(path.join(dataDir0, 'nfl_team_crosswalk.json')));
  const args = process.argv.slice(3);
  for (let i = 0; i < args.length; i++) {
    const raw = readJson(args[i]);
    let byPlay = null;
    if (args[i + 1] && /core/.test(path.basename(args[i + 1]))) {
      const c = parseCorePlays(readJson(args[i + 1]));
      byPlay = c.ok ? c.byPlay : null;
      i += 1;
    }
    const r = summaryToArchive(raw, new Date(), null, byPlay, roster0);
    console.log(JSON.stringify({ file: path.basename(args[byPlay ? i - 1 : i]), withCore: byPlay != null, ok: r.ok, error: r.ok ? null : r.error, stats: r.ok ? r.fieldStats : null }));
  }
  process.exit(0);
}
const POS = process.argv.slice(2).filter((a) => a !== '--lenient');
const flowDir = POS[0] ?? path.join(WEB_ROOT, 'public', 'data', 'flow');
const dataDir = POS[1] ?? path.join(WEB_ROOT, 'public', 'data');
const roster = buildRosterIndex(readJson(path.join(dataDir, 'player_names.json')), readJson(path.join(dataDir, 'nfl_team_crosswalk.json')));

// R/wpa.R wpa_play_class, penalty outcome only (ported line for line).
const ADMIN = /Timeout|Two-minute warning|^End /;
function oldPenalty(type, text, penalty) {
  if (ADMIN.test(type)) return false;
  if (type === 'Penalty') return true;
  if (penalty === true) {
    if (/No Play|NULLIFIED/.test(text)) return true;
    const parts = text.match(/enforced[^.]*/g) ?? [];
    if (parts.some((p) => !/between downs/.test(p))) return true;
  }
  return false;
}
function newPenalty(type, nfl) {
  if (ADMIN.test(type)) return false;
  // NFL_analytics#470: a play whose penalty entry was left out is a penalty play when flagged, never silently clean.
  return type === 'Penalty' || (nfl.penalty === true && (nfl.penaltyOmitted === true || nfl.noPlay === true || (nfl.penalties ?? []).some((e) => e.enforcement === 'spot')));
}

// --lenient: run as the archiver does (NFL_analytics#470), leaving out-of-table facts out instead of failing.
const LENIENT = process.argv.includes('--lenient');
const bump = (o, k, n = 1) => (o[k] = (o[k] ?? 0) + n);
const fields = ['penalties', 'noPlay', 'passDepth', 'passSide', 'runGap', 'kickYards', 'kickResult', 'reviewed', 'reversed', 'kneel', 'spike', 'scramble', 'outOfBounds', 'penaltyOmitted', 'kickOmitted'];
const R = {
  files: 0, plays: 0, failedGames: 0, failReasons: {},
  playsWithValue: Object.fromEntries(fields.map((f) => [f, 0])),
  values: { passDepth: {}, passSide: {}, runGap: {}, kickResult: {}, enforcement: {}, foul: {} },
  kickYards: { min: null, max: null }, penaltyYards: { min: null, max: null, over15: 0 },
  clausesPerPlay: {}, penaltyEntries: 0, foulOther: 0, foulOtherKeys: {}, teamSideNull: 0, athleteNull: 0,
  athlete: {}, kickoffOther: 0, rushNoGap: 0, rushPlays: 0,
  wpa: { plays: 0, agree: 0, disagree: 0, oldTrueNewFalse: 0, oldFalseNewTrue: 0 },
};
const files = readdirSync(flowDir).filter((f) => /^\d+\.json$/.test(f)).sort();
for (const f of files) {
  const j = readJson(path.join(flowDir, f));
  R.files += 1;
  const gameNames = gameNameIndex(j.plays.map((p) => ({ participants: p.nfl?.participants ?? [] })));
  const clauseSides = gameClauseSides(j.plays.map((p) => ({ text: p.text ?? '', participants: p.nfl?.participants ?? [] })), j.home.abbr, j.away.abbr);
  const stats = emptyPlayFieldStats();
  const out = [];
  try {
    for (const p of j.plays) {
      out.push(buildPlayFields({
        type: p.type ?? '', text: p.text ?? '', penaltyFlag: p.nfl?.penalty === true, structured: null,
        participants: p.nfl?.participants ?? [], gameNames, homeAbbr: j.home.abbr, awayAbbr: j.away.abbr, clauseSides, roster,
        omitOutOfTable: LENIENT,
      }, stats));
    }
  } catch (e) {
    if (!(e instanceof PlayFieldError)) throw e;
    R.failedGames += 1;
    bump(R.failReasons, e.message.replace(/\d+/g, '#'));
    continue;
  }
  for (const [k, v] of Object.entries(stats.athlete)) bump(R.athlete, k, v);
  for (const [k, v] of Object.entries(stats.foulOther)) { R.foulOther += v; bump(R.foulOtherKeys, k, v); }
  R.teamSideNull += stats.teamSideNull;
  R.reversalUnseparated = (R.reversalUnseparated ?? 0) + stats.reversalUnseparated;
  R.omitted ??= { clauseShape: 0, clauseYards: 0, structured: 0, kick: 0 };
  for (const k of Object.keys(R.omitted)) R.omitted[k] += stats.omitted[k];
  j.plays.forEach((p, i) => {
    const x = out[i];
    R.plays += 1;
    for (const k of fields) if (x[k] !== undefined) R.playsWithValue[k] += 1;
    for (const k of ['passDepth', 'passSide', 'runGap', 'kickResult']) if (x[k]) bump(R.values[k], x[k]);
    if (/Kickoff/.test(p.type) && x.kickResult === 'other') R.kickoffOther += 1;
    if (/Rush/.test(p.type) && !/kneels|scrambles/.test(p.text)) { R.rushPlays += 1; if (!x.runGap) R.rushNoGap += 1; }
    if (x.kickYards != null) {
      R.kickYards.min = Math.min(R.kickYards.min ?? 1e9, x.kickYards);
      R.kickYards.max = Math.max(R.kickYards.max ?? -1, x.kickYards);
    }
    if (x.penalties) {
      bump(R.clausesPerPlay, x.penalties.length);
      for (const e of x.penalties) {
        R.penaltyEntries += 1;
        bump(R.values.enforcement, (e.declined ? 'declined' : e.enforcement) + (e.offsetting ? '+offsetting' : ''));
        bump(R.values.foul, e.foul ?? '(absent)');
        if (e.athleteId == null) R.athleteNull += 1;
        if (e.yards != null) {
          R.penaltyYards.min = Math.min(R.penaltyYards.min ?? 1e9, e.yards);
          R.penaltyYards.max = Math.max(R.penaltyYards.max ?? -1, e.yards);
          if (e.yards > 15) R.penaltyYards.over15 += 1;
        }
      }
    }
    const o = oldPenalty(p.type ?? '', p.text ?? '', p.nfl?.penalty);
    const n = newPenalty(p.type ?? '', { ...p.nfl, ...x });
    R.wpa.plays += 1;
    if (o === n) R.wpa.agree += 1;
    else { R.wpa.disagree += 1; if (o) R.wpa.oldTrueNewFalse += 1; else R.wpa.oldFalseNewTrue += 1; }
  });
}
R.distinctFouls = Object.keys(R.values.foul).filter((k) => k !== 'other' && k !== '(absent)').length;
console.log(JSON.stringify(R, null, 1));
