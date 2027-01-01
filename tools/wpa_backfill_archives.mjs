/**
 * Game-flow archives for a past season from cached play-by-play, into a study scratch folder (issue 676).
 * It calls the same builder as web/scripts/archive-flow.mjs (buildNbaArchive), whose own output folder is fixed to the
 * published one; this script writes only under --dir, refuses the published folder and never replaces an earlier run.
 *
 * Usage: node tools/wpa_backfill_archives.mjs --dir=<scratch>/backfill --rules=docs/research/wpa_change_board_rules.json
 *          --out=<new folder under dir> [--raw=<game id>:<summary json>]... [--only=<id>,<id>] [--no-clock-fix]
 *
 * Checks, all of which end the run with exit code 1:
 *  - plays in the archive must equal plays in the input, for every game. The live adapter skips a play it cannot parse
 *    without an error; clocks under 10 seconds written "0:8.5" were lost that way.
 *  - games whose score falls, or whose last play is not the final score, must be exactly the games the rules exclude.
 * A game listed in the rules' amendment_5.refetched_games and given with --raw is decided by checks A to D of that
 * amendment instead: built if all pass, left out if any fails.
 */
import { register } from 'node:module';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const WEB = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../web');
const u = (p) => pathToFileURL(path.join(WEB, p)).href;
const J = (p) => JSON.parse(fs.readFileSync(p, 'utf8'));
const arg = (k) => process.argv.find((a) => a.startsWith(`--${k}=`))?.slice(k.length + 3);
if (!arg('dir') || !arg('rules') || !arg('out')) throw new Error('--dir, --rules and --out are required');
const dir = path.resolve(arg('dir')), out = path.join(dir, arg('out'));
if (/public[\\/]data/.test(out)) throw new Error('refusing to write into the published data folder');
if (fs.existsSync(out)) throw new Error(`output folder already exists: ${out}`);
const clockFix = !process.argv.includes('--no-clock-fix');
const fixClock = (c) => (clockFix ? c.replace(/^0:0?(\d+\.\d+)$/, '$1') : c);

register(u('scripts/archive-flow-loader.mjs'));
const { buildNbaArchive } = await import(u('lib/flow/nbaArchive.ts'));
const { nbaModelVersion } = await import(u('lib/flow/nbaFlow.ts'));
const lp = J(path.join(WEB, 'public/data/live_params.json')).win_probability;
const possession = { pointsPerPossession: lp.points_per_possession, offensiveReboundRate: lp.offensive_rebound_rate };
const excluded = new Map(J(arg('rules')).amendment_2.excluded_games.map((g) => [g.game_id, g.reason]));
const refetched = new Set(J(arg('rules')).amendment_5?.refetched_games ?? []);
const generatedAt = new Date().toISOString();

const playOf = (x) => ({
  id: String(x.id), sequenceNumber: String(x.sequence_number), type: { text: x.type_text }, awayScore: x.away_score, homeScore: x.home_score,
  period: { number: x.period_number }, clock: { displayValue: fixClock(x.clock_display_value) }, scoringPlay: x.scoring_play, scoreValue: x.score_value,
  team: x.team_id == null ? undefined : { id: String(x.team_id) },
  participants: [x.athlete_id_1, x.athlete_id_2, x.athlete_id_3].filter((z) => z != null).map((z) => ({ athlete: { id: String(z) } })),
  wallclock: x.wallclock ?? undefined, shootingPlay: x.shooting_play, pointsAttempted: x.points_attempted ?? undefined,
});
const KEYS = ['minutes', 'points', 'fieldGoalsMade-fieldGoalsAttempted', 'threePointFieldGoalsMade-threePointFieldGoalsAttempted', 'freeThrowsMade-freeThrowsAttempted', 'rebounds', 'assists', 'turnovers', 'steals', 'blocks', 'offensiveRebounds', 'defensiveRebounds', 'fouls', 'plusMinus'];
const summaryOf = (g, plays) => ({
  header: { id: g.id, season: { year: 2026 }, competitions: [{ date: g.date, status: { type: { state: 'post', completed: true } },
    competitors: ['home', 'away'].map((s) => ({ homeAway: s, score: String(g[s].score), team: { id: g[s].id, abbreviation: g[s].espn } })) }] },
  // Roster only (names and sides): the builder takes nothing else from the box score.
  boxscore: { players: ['home', 'away'].map((s) => ({ team: { id: g[s].id, abbreviation: g[s].espn },
    statistics: [{ keys: KEYS, athletes: g[s].players.map((p) => ({ athlete: { id: p.id, displayName: p.name, position: { abbreviation: p.position } }, starter: p.starter, didNotPlay: true, stats: [] })) }] })) },
  plays,
});
const fault = (g, plays) => {
  let falls = 0;
  for (let i = 1; i < plays.length; i++) if (plays[i].homeScore < plays[i - 1].homeScore || plays[i].awayScore < plays[i - 1].awayScore) falls++;
  const z = plays.at(-1), homeShort = g.home.score - z.homeScore, awayShort = g.away.score - z.awayScore;
  return { falls, homeShort, awayShort, bad: falls > 0 || homeShort !== 0 || awayShort !== 0 };
};

/** Checks A to D of amendment 5 on a provider copy. Empty list = passes. Codes and numbers only. */
const refetchFaults = (g, r) => {
  const c = r.header?.competitions?.[0], bad = [], final = {}, points = { home: 0, away: 0 }, id = {};
  for (const s of ['home', 'away']) {
    const t = c?.competitors?.find((x) => x.homeAway === s);
    final[s] = Number(t?.score); id[s] = String(t?.team?.id);
    if (id[s] !== String(g[s].id)) bad.push(`A: ${s} team differs`);
    if (final[s] !== g[s].score) bad.push(`A: ${s} final ${final[s]}, cached box ${g[s].score}`);
  }
  if (String(r.header?.id) !== g.id) bad.push('A: another game id');
  if (c?.status?.type?.completed !== true) bad.push('A: not completed');
  if (!r.plays?.length) return [...bad, 'A: no plays'];
  const f = fault(g, r.plays);
  if (f.falls) bad.push(`B: score falls at ${f.falls} plays`);
  if (f.homeShort || f.awayShort) bad.push(`C: last play short by home ${f.homeShort}, away ${f.awayShort}`);
  for (const p of r.plays) if (p.scoringPlay) for (const s of ['home', 'away']) if (String(p.team?.id) === id[s]) points[s] += p.scoreValue;
  for (const s of ['home', 'away']) if (points[s] !== g[s].score) bad.push(`D: ${s} scoring plays add to ${points[s]}, final ${g[s].score}`);
  return bad;
};

for (const d of ['flow', 'games']) fs.mkdirSync(path.join(out, d), { recursive: true });
const raw = new Map(process.argv.filter((a) => a.startsWith('--raw=')).map((a) => [a.slice(6, a.indexOf(':')), a.slice(a.indexOf(':') + 1)]));
const only = arg('only')?.split(',');
const ids = fs.readdirSync(path.join(dir, 'input')).map((f) => f.replace('.json', '')).filter((id) => !only || only.includes(id)).sort();
const rows = [], problems = [];
for (const id of ids) {
  const g = J(path.join(dir, 'input', `${id}.json`));
  const fresh = raw.has(id) ? J(raw.get(id)) : null;
  const plays = fresh ? fresh.plays?.map((p) => ({ ...p, text: undefined })) : g.plays?.map(playOf);
  if (fresh && refetched.has(id)) {
    const faults = refetchFaults(g, fresh);
    if (faults.length) { rows.push({ id, status: 'excluded', plays: plays?.length ?? 0, faults }); continue; }
  }
  if (!plays?.length) { rows.push({ id, status: 'no plays' }); problems.push(`${id}: no plays`); continue; }
  const f = fault(g, plays), leaveOut = excluded.has(id) && !(fresh && refetched.has(id));
  if (f.bad !== leaveOut) problems.push(`${id}: score check ${f.bad ? 'fails' : 'passes'} but the rules say ${leaveOut ? 'exclude' : 'keep'}`);
  if (f.bad || leaveOut) { rows.push({ id, status: 'excluded', plays: plays.length, ...f }); continue; }
  const r = buildNbaArchive(summaryOf(g, plays), generatedAt, { margin: g.margin, sigma: lp.margin_sigma, possession }, nbaModelVersion(lp.model_version));
  if (!r.ok) { rows.push({ id, status: 'failed', plays: plays.length }); problems.push(`${id}: archive builder refused the game`); continue; }
  const dropped = plays.length - r.archive.plays.length, noWp = r.archive.plays.filter((p) => p.homeWp == null).length;
  if (dropped) problems.push(`${id}: ${dropped} of ${plays.length} plays dropped`);
  if (noWp) problems.push(`${id}: ${noWp} plays without a win probability`);
  rows.push({ id, status: 'built', plays: plays.length, archived: r.archive.plays.length, dropped, noWp });
  fs.writeFileSync(path.join(out, 'flow', `${id}.json`), JSON.stringify(r.archive));
  const pl = (s) => g[s].players.map((p) => ({ playerId: p.id, playerName: p.name, position: p.position, starter: p.starter }));
  fs.writeFileSync(path.join(out, 'games', `${id}.json`), JSON.stringify({ data: { home_team: { teamAbbr: g.home.abbr }, away_team: { teamAbbr: g.away.abbr }, box_score: { home_players: pl('home'), away_players: pl('away') } } }));
}
const n = (s) => rows.filter((r) => r.status === s).length, sum = (k) => rows.reduce((a, r) => a + (r[k] ?? 0), 0);
fs.writeFileSync(path.join(out, 'archive_report.json'), JSON.stringify({ generatedAt, clockFix, games: ids.length, rows, problems }, null, 1));
console.log(`games ${ids.length}: built ${n('built')}, excluded ${n('excluded')}, no plays ${n('no plays')}, failed ${n('failed')}; plays in built games ${sum('archived')}, dropped ${sum('dropped')}, games with a drop ${rows.filter((r) => r.dropped).length}`);
for (const r of rows.filter((x) => x.status !== 'built')) console.log(' ', JSON.stringify(r), excluded.get(r.id) ?? '');
if (problems.length) {
  console.error(`${problems.length} problems, first: ${problems.slice(0, 5).join(' | ')}`);
  process.exit(1);
}
