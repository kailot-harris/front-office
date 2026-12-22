#!/usr/bin/env node
/**
 * Game-flow archiver (NFL_analytics#288).
 *
 *   node scripts/archive-flow.mjs                       # today's slate (ET; plus last night's before 06:00 ET) and any pending games
 *   node scripts/archive-flow.mjs --date 2026-11-30     # one ET date
 *   node scripts/archive-flow.mjs --from 2026-09-10 --to 2026-12-01   # backfill, sequential, rate-limited
 *   ... --dry-run                                       # fetch and decide, write nothing
 *
 * For each date: fetch ESPN's scoreboard, run the gate (lib/flow/gate.ts) on
 * each game, fetch the summary of each due game, and write
 * public/data/flow/<event id>.json once ESPN marks the game final. A final game
 * that already has a file is skipped, so re-runs are safe. The state file
 * (public/data/flow/_state.json) carries each pending game's back-off, and the
 * game-length medians are recomputed from the archived files on every run.
 * Nothing here assumes how often it is triggered.
 *
 * Each play's home win probability (homeWp) is computed here, once, with the
 * live companion's function and pre-game inputs (live_params.json sigma, the
 * game's logged prediction from matchups_current_week.json via
 * nfl_team_crosswalk.json, else from flow/_predictions.json, the prediction
 * log's export by tools/export_flow_predictions.R; live_wp_model.json). A game without those inputs is
 * archived with null homeWp and null wpInputs (listed as `withoutWp`).
 *
 * Each play's players and roles (athleteIds, nfl.participants) come from
 * ESPN's core API plays feed, fetched once per game written (not in
 * --dry-run) and joined on play id. If that fetch or its join fails, the game
 * is still written with empty participants and listed in `withoutParticipants`
 * (event ids; the reason per game is in `participantErrors`); the run does
 * not fail for it. Later runs re-fetch an archived game whose plays have no
 * players at all and copy the players onto the file (lib/flow/gate.ts
 * playersRetry: at most hourly, up to PLAYERS_RETRY_MAX times), listing it in
 * `playersFilled`, `playersStillMissing` or `playersGaveUp`.
 *
 * Each play also carries the structured fields of NFL_analytics#463
 * (lib/flow/nflPlayFields.ts; roster fallback from player_names.json through
 * nfl_team_crosswalk.json). A game whose play facts fall outside the field
 * tables is not written and is listed in `errors`; it is retried on later
 * passes like any other unwritten final, and other games are unaffected.
 * `playFields` lists, per game written, the counts worth an owner's eye
 * (structured-vs-sentence disagreements, fouls stored as `other`, reviews).
 *
 * Prints one JSON summary line (including `newFiles`) and, under GitHub
 * Actions, writes `new_files=<n>` to $GITHUB_OUTPUT.
 */
import { register } from 'node:module';
import { appendFileSync, existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

register('./ts-hooks.mjs', import.meta.url);

const WEB_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

const { adaptScoreboard, feedBase, scoreboardDates, scoreboardUrl, summaryUrl } = await import('@/lib/live/espnAdapter');
const { REGULATION_PERIODS } = await import('@/lib/live/liveClock');
const { FlowArchiveSchema, FlowStateSchema, emptyFlowState } = await import('@/lib/flow/archiveSchema');
const { afterArchived, afterNotFinal, afterPlayersFilled, afterPlayersMissing, computeMedians, decide, hasNoPlayers, playersRetry, withPlayersFrom } =
  await import('@/lib/flow/gate');
const { etDate, loadCoreParticipants, summaryToArchive, wpInputsForEvent } = await import('@/lib/flow/nflArchive');
const { buildRosterIndex } = await import('@/lib/flow/nflPlayFields');
const { parseLiveWpModel } = await import('@/components/fo-shared/live/wp/nflSituationWp');

// ---------- args ----------
function parseArgs(argv) {
  const out = { dryRun: false, date: null, from: null, to: null, outDir: path.join(WEB_ROOT, 'public', 'data', 'flow'), dataDir: path.join(WEB_ROOT, 'public', 'data'), delayMs: 750 };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const val = () => {
      const v = argv[++i];
      if (v == null) throw new Error(`${a} needs a value`);
      return v;
    };
    if (a === '--dry-run') out.dryRun = true;
    else if (a === '--date') out.date = val();
    else if (a === '--from') out.from = val();
    else if (a === '--to') out.to = val();
    else if (a === '--out-dir') out.outDir = path.resolve(val());
    else if (a === '--delay-ms') out.delayMs = Number(val());
    else if (a === '--data-dir') out.dataDir = path.resolve(val());
    else throw new Error(`unknown argument ${a}`);
  }
  const ymd = /^\d{4}-\d{2}-\d{2}$/;
  for (const k of ['date', 'from', 'to']) if (out[k] != null && out[k] !== '' && !ymd.test(out[k])) throw new Error(`--${k} must be YYYY-MM-DD`);
  for (const k of ['date', 'from', 'to']) if (out[k] === '') out[k] = null;
  if ((out.from == null) !== (out.to == null)) throw new Error('--from and --to go together');
  if (out.date && out.from) throw new Error('use --date or --from/--to, not both');
  if (out.from && out.from > out.to) throw new Error('--from is after --to');
  if (!Number.isFinite(out.delayMs) || out.delayMs < 0) throw new Error('--delay-ms must be a non-negative number');
  return out;
}

/** Inclusive list of YYYY-MM-DD dates (calendar arithmetic in UTC; the dates themselves are ET dates). */
function dateRange(from, to) {
  const out = [];
  for (let t = Date.parse(`${from}T12:00:00Z`); t <= Date.parse(`${to}T12:00:00Z`); t += 86_400_000) out.push(new Date(t).toISOString().slice(0, 10));
  return out;
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function getJson(url) {
  const res = await fetch(url, { headers: { accept: 'application/json' } });
  if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
  return res.json();
}

function readArchives(dir) {
  if (!existsSync(dir)) return [];
  const out = [];
  for (const f of readdirSync(dir)) {
    if (!f.endsWith('.json') || f.startsWith('_')) continue;
    try {
      const parsed = FlowArchiveSchema.safeParse(JSON.parse(readFileSync(path.join(dir, f), 'utf-8')));
      if (parsed.success) out.push(parsed.data);
    } catch {
      // An unreadable file is not a sample; it is also not overwritten (the game counts as archived).
    }
  }
  return out;
}

function readState(file) {
  if (!existsSync(file)) return emptyFlowState();
  const parsed = FlowStateSchema.safeParse(JSON.parse(readFileSync(file, 'utf-8')));
  if (!parsed.success) throw new Error(`${file} failed the state schema: ${parsed.error.issues[0]?.message}`);
  return parsed.data;
}

function readJsonOrNull(file) {
  try {
    return existsSync(file) ? JSON.parse(readFileSync(file, 'utf-8')) : null;
  } catch {
    return null;
  }
}

/**
 * The published files the live companion reads its pre-game inputs from. A
 * missing or unreadable file means no inputs (homeWp stays null); nothing is
 * substituted.
 */
function readWpSources(dataDir) {
  const params = readJsonOrNull(path.join(dataDir, 'live_params.json'));
  const sigma = params?.win_probability?.margin_sigma;
  const rawModel = readJsonOrNull(path.join(dataDir, 'live_wp_model.json'));
  const parsed = rawModel == null ? null : parseLiveWpModel(rawModel);
  const crosswalk = readJsonOrNull(path.join(dataDir, 'nfl_team_crosswalk.json'))?.games;
  const matchups = readJsonOrNull(path.join(dataDir, 'matchups_current_week.json'))?.matchups;
  // Fallback for a game the current slate has no margin for: the prediction log's export (#297).
  const logged = readJsonOrNull(path.join(dataDir, 'flow', '_predictions.json'))?.predictions;
  return {
    sigma: typeof sigma === 'number' && Number.isFinite(sigma) && sigma > 0 ? sigma : null,
    model: parsed?.ok ? parsed.model : null,
    crosswalk: Array.isArray(crosswalk) ? crosswalk : [],
    matchups: Array.isArray(matchups) ? matchups : [],
    loggedPredictions: Array.isArray(logged) ? logged : [],
  };
}

const json = (x) => `${JSON.stringify(x, null, 2)}\n`;

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const now = new Date();
  const base = feedBase();
  const stateFile = path.join(args.outDir, '_state.json');
  const state = readState(stateFile);
  const before = json(state);
  let medians = computeMedians(readArchives(args.outDir), REGULATION_PERIODS);
  const wpSources = readWpSources(args.dataDir);
  // Roster fallback (#463). Missing or unreadable files give an empty index: ids and names stay null.
  const roster = buildRosterIndex(
    readJsonOrNull(path.join(args.dataDir, 'player_names.json')),
    readJsonOrNull(path.join(args.dataDir, 'nfl_team_crosswalk.json')),
  );

  const backfill = Boolean(args.from);
  let dates;
  if (args.date) dates = [args.date];
  else if (backfill) dates = dateRange(args.from, args.to);
  else {
    // Today's slate plus the ET date of every game still pending in the state file.
    const set = new Set(scoreboardDates(now).map((d) => `${d.slice(0, 4)}-${d.slice(4, 6)}-${d.slice(6, 8)}`));
    for (const g of Object.values(state.games)) if (g.status === 'pending') set.add(etDate(g.start));
    dates = [...set].sort();
  }

  const summary = {
    sport: 'nfl',
    mode: args.date ? 'date' : backfill ? 'backfill' : 'auto',
    dryRun: args.dryRun,
    dates,
    games: 0,
    due: 0,
    newFiles: 0,
    written: [],
    wouldWrite: [],
    notFinal: [],
    skippedArchived: 0,
    errors: [],
    withoutWp: [],
    withoutParticipants: [],
    participantErrors: [],
    playersFilled: [],
    playersStillMissing: [],
    playersGaveUp: [],
    wouldRetryPlayers: [],
    playFields: [],
    wpModel: wpSources.model ? wpSources.model.status : null,
    medians,
  };

  let scoreboardsOk = 0;
  let firstFetch = true;
  const pace = async () => {
    if (!firstFetch && (backfill || args.delayMs > 0)) await sleep(args.delayMs);
    firstFetch = false;
  };

  for (const date of dates) {
    await pace();
    let sb;
    try {
      sb = adaptScoreboard(await getJson(scoreboardUrl(base, date.replace(/-/g, ''))));
    } catch (e) {
      summary.errors.push({ date, error: String(e?.message ?? e) });
      continue;
    }
    if (!sb.ok) {
      summary.errors.push({ date, error: sb.error });
      continue;
    }
    scoreboardsOk += 1;
    for (const ev of sb.events) {
      if (!ev.ok) {
        summary.errors.push({ date, gameId: ev.eventId, error: ev.error });
        continue;
      }
      const g = ev.game;
      summary.games += 1;
      const file = path.join(args.outDir, `${g.eventId}.json`);
      const d = decide({ start: g.startTime, state: g.state, period: g.period, hasFile: existsSync(file) }, state.games[g.eventId], medians, now, REGULATION_PERIODS);
      if (d.reason === 'archived') summary.skippedArchived += 1;
      if (!d.due) {
        if (d.entry) state.games[g.eventId] = d.entry;
        continue;
      }
      summary.due += 1;
      await pace();
      const wp = wpInputsForEvent(g.eventId, wpSources);
      let res;
      let rawSummary = null;
      try {
        rawSummary = await getJson(summaryUrl(base, g.eventId));
        res = summaryToArchive(rawSummary, now, wp, null, roster);
      } catch (e) {
        res = { ok: false, final: g.state === 'post', error: String(e?.message ?? e) };
      }
      if (res.ok && !args.dryRun) {
        // Players and roles per play come from ESPN's core API plays feed (one request per game written).
        // A failed fetch never fails the run: the game is written with empty participants and listed.
        await pace();
        const core = await loadCoreParticipants(g.eventId, getJson);
        if (core.byPlay) {
          const withPlayers = summaryToArchive(rawSummary, now, wp, core.byPlay, roster);
          if (withPlayers.ok) res = withPlayers;
          else {
            summary.withoutParticipants.push(g.eventId);
            summary.participantErrors.push({ gameId: g.eventId, error: withPlayers.error });
          }
        } else {
          summary.withoutParticipants.push(g.eventId);
          summary.participantErrors.push({ gameId: g.eventId, error: core.error });
        }
      }
      if (res.ok) {
        if (!wp) summary.withoutWp.push(g.eventId);
        if (args.dryRun) summary.wouldWrite.push({ gameId: g.eventId, plays: res.archive.plays.length, periods: res.archive.periods });
        else {
          mkdirSync(args.outDir, { recursive: true });
          writeFileSync(file, json(res.archive));
          summary.written.push(g.eventId);
          const fs_ = res.fieldStats;
          summary.playFields.push({
            gameId: g.eventId,
            penaltyClauses: fs_.penaltyClauses,
            disagreeFoul: fs_.disagreeFoul,
            disagreeYards: fs_.disagreeYards,
            disagreeStatus: fs_.disagreeStatus,
            structuredUnattributed: fs_.structuredUnattributed,
            structuredOnly: fs_.structuredOnly,
            foulOther: fs_.foulOther,
            reviewObjects: fs_.reviewObjects,
            upheld: fs_.upheld,
            namesFilled: fs_.namesFilled,
            omitted: fs_.omitted,
          });
          summary.newFiles += 1;
        }
        const archivedEntry = afterArchived(d.entry, now);
        // Written without players: the retry pass below picks it up from the next run on.
        state.games[g.eventId] = summary.withoutParticipants.includes(g.eventId) && !args.dryRun
          ? afterPlayersMissing(archivedEntry, now, false)
          : archivedEntry;
      } else {
        if (res.final) summary.errors.push({ date, gameId: g.eventId, error: res.error });
        else summary.notFinal.push(g.eventId);
        state.games[g.eventId] = afterNotFinal(d.entry, now);
      }
    }
  }

  // Archived games with no players on any play (the core plays feed failed when
  // they were written): re-fetch and copy the players onto the file.
  const writtenNow = new Set(summary.written);
  for (const a of readArchives(args.outDir)) {
    if (writtenNow.has(a.gameId) || !hasNoPlayers(a)) continue;
    const entry = state.games[a.gameId] ?? {
      start: a.plays[0]?.wallclock ?? `${a.date}T00:00:00Z`,
      expectedEnd: null,
      nextCheck: now.toISOString(),
      step: 0,
      status: 'archived',
    };
    const r = playersRetry(state.games[a.gameId], now);
    if (r.reason === 'gave-up') summary.playersGaveUp.push(a.gameId);
    if (!r.due) continue;
    if (args.dryRun) {
      summary.wouldRetryPlayers.push(a.gameId);
      continue;
    }
    await pace();
    let error = null;
    try {
      const raw = await getJson(summaryUrl(base, a.gameId));
      await pace();
      const core = await loadCoreParticipants(a.gameId, getJson);
      if (!core.byPlay) error = core.error;
      else {
        const fresh = summaryToArchive(raw, now, wpInputsForEvent(a.gameId, wpSources), core.byPlay, roster);
        if (!fresh.ok) error = fresh.error;
        else if (hasNoPlayers(fresh.archive)) error = 'the plays feed still lists no players';
        else {
          const merged = withPlayersFrom(a, fresh.archive);
          if (!merged.ok) error = merged.error;
          else {
            const file = path.join(args.outDir, `${a.gameId}.json`);
            writeFileSync(file, json(FlowArchiveSchema.parse(merged.archive)));
            summary.playersFilled.push(a.gameId);
            state.games[a.gameId] = afterPlayersFilled(entry, now);
          }
        }
      }
    } catch (e) {
      error = String(e?.message ?? e);
    }
    if (error != null) {
      summary.playersStillMissing.push({ gameId: a.gameId, error });
      state.games[a.gameId] = afterPlayersMissing(entry, now);
    }
  }

  // Medians again, now including anything written this run.
  medians = computeMedians(readArchives(args.outDir), REGULATION_PERIODS);
  state.medians = medians;
  summary.medians = medians;
  const after = json(FlowStateSchema.parse(state));
  summary.stateChanged = after !== before;
  if (!args.dryRun && summary.stateChanged) {
    mkdirSync(args.outDir, { recursive: true });
    writeFileSync(stateFile, after);
  }

  console.log(JSON.stringify(summary));
  if (process.env.GITHUB_OUTPUT) appendFileSync(process.env.GITHUB_OUTPUT, `new_files=${summary.newFiles}\n`);
  if (dates.length > 0 && scoreboardsOk === 0) {
    console.error('No scoreboard could be read; nothing was checked.');
    process.exitCode = 1;
  }
}

main().catch((e) => {
  console.error(e?.stack ?? String(e));
  process.exitCode = 1;
});
