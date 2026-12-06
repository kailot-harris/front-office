/**
 * Game-flow archive producer (NBA_analytics#371). Run by web/scripts/archive-flow.mjs.
 *
 * Trigger-agnostic: every scheduling decision is made here from `now`, the committed
 * state (flow/_state.json) and the archived files, never from when or how often the
 * job was started. A late or repeated run does the same thing a punctual one would.
 *
 * Default run (no dates):
 *   1. Recompute the length medians from every archived file.
 *   2. Candidate dates: yesterday and today (America/New_York) plus the date of every
 *      game still pending in state.
 *   3. A date's scoreboard is fetched only if the state has no game on it yet
 *      (discovery) or one of its pending games is due per lib/flow/gate.ts.
 *   4. A final game without a file: fetch the summary, build, validate and write the
 *      archive. A due game that is not final: advance its back-off.
 * Backfill (--date / --from --to): every listed date is fetched, sequentially with a
 * delay, and every final game without a file is archived. Idempotent throughout: a
 * game that already has a file is never fetched again.
 */
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { adaptScoreboard, scoreboardUrl, summaryUrl, type LiveGame } from '@/lib/live/espnAdapter';
import { REGULATION_PERIODS } from '@/lib/gameClock';
import { EMPTY_FLOW_STATE, FlowArchiveSchema, FlowStateSchema, type FlowArchive, type FlowState } from '@/lib/flow/archiveSchema';
import { afterArchived, afterNotFinal, computeMedians, gateGame, initialGameState, refreshExpectedEnd } from '@/lib/flow/gate';
import { buildNbaArchive, etDate } from '@/lib/flow/nbaArchive';
import { wpInputsFor, type ArchiveWpContext } from '@/lib/flow/wpInputs';

export const STATE_FILE = '_state.json';
/** Archived entries older than this are dropped from state (their files keep them idempotent). */
const STATE_KEEP_DAYS = 3;
const DAY_MS = 24 * 3600 * 1000;

export interface ProducerOptions {
  flowDir: string;
  /** YYYY-MM-DD dates to sweep (backfill); null = the gated default run. */
  dates: string[] | null;
  dryRun: boolean;
  now: Date;
  feedBase: string;
  fetchJson: (url: string) => Promise<unknown>;
  /** Pause between ESPN requests in a backfill. */
  delayMs: number;
  /** Win-probability inputs (lib/flow/wpInputs.ts loadWpContext); null stores null homeWp for every game. */
  wpContext: ArchiveWpContext | null;
  sleep?: (ms: number) => Promise<void>;
}

export interface ProducerSummary {
  mode: 'gated' | 'backfill';
  dryRun: boolean;
  now: string;
  dates: string[];
  scoreboardsFetched: number;
  summariesFetched: number;
  newFiles: number;
  written: string[];
  skippedExisting: number;
  pending: number;
  due: string[];
  errors: string[];
  /** Archived games written without win-probability inputs (homeWp null). */
  noWpInputs: string[];
  /** Archived games whose inputs came from the logged-prediction fallback (flow/_predictions.json), not the slate. */
  wpFromPredictionLog: string[];
  medians: FlowState['medians'];
}

const ymd = (d: string) => d.replace(/-/g, '');
const isFinal = (g: LiveGame) => g.state === 'post' && g.statusName.includes('FINAL');
const isCalledOff = (g: LiveGame) => /POSTPONED|CANCELED|CANCELLED|SUSPENDED/.test(g.statusName);
const otPeriods = (g: LiveGame) => Math.max(0, g.period - REGULATION_PERIODS);

export function datesBetween(from: string, to: string): string[] {
  const out: string[] = [];
  const end = Date.parse(`${to}T00:00:00Z`);
  for (let t = Date.parse(`${from}T00:00:00Z`); t <= end; t += DAY_MS) out.push(new Date(t).toISOString().slice(0, 10));
  return out;
}

export function loadState(flowDir: string): FlowState {
  const file = path.join(flowDir, STATE_FILE);
  if (!existsSync(file)) return structuredClone(EMPTY_FLOW_STATE);
  return FlowStateSchema.parse(JSON.parse(readFileSync(file, 'utf8')));
}

export function loadArchives(flowDir: string): FlowArchive[] {
  if (!existsSync(flowDir)) return [];
  const out: FlowArchive[] = [];
  for (const f of readdirSync(flowDir)) {
    if (!f.endsWith('.json') || f.startsWith('_')) continue;
    const parsed = FlowArchiveSchema.safeParse(JSON.parse(readFileSync(path.join(flowDir, f), 'utf8')));
    if (parsed.success) out.push(parsed.data);
  }
  return out;
}

export const archivePath = (flowDir: string, gameId: string) => path.join(flowDir, `${gameId}.json`);

export async function runProducer(o: ProducerOptions): Promise<ProducerSummary> {
  const sleep = o.sleep ?? ((ms: number) => new Promise<void>((r) => setTimeout(r, ms)));
  const nowMs = o.now.getTime();
  const state = loadState(o.flowDir);
  state.medians = computeMedians(loadArchives(o.flowDir), REGULATION_PERIODS);
  const s: ProducerSummary = {
    mode: o.dates ? 'backfill' : 'gated', dryRun: o.dryRun, now: o.now.toISOString(), dates: [],
    scoreboardsFetched: 0, summariesFetched: 0, newFiles: 0, written: [], skippedExisting: 0, pending: 0, due: [], errors: [], noWpInputs: [], wpFromPredictionLog: [], medians: state.medians,
  };

  let dates: string[];
  if (o.dates) dates = o.dates;
  else {
    const set = new Set([etDate(new Date(nowMs - DAY_MS).toISOString()), etDate(o.now.toISOString())]);
    for (const g of Object.values(state.games)) if (g.status === 'pending') set.add(etDate(g.start));
    dates = [...set].sort();
  }

  let requests = 0;
  const get = async (url: string) => {
    if (o.dates && requests > 0) await sleep(o.delayMs);
    requests += 1;
    return o.fetchJson(url);
  };

  for (const date of dates) {
    const onDate = Object.entries(state.games).filter(([, g]) => etDate(g.start) === date);
    if (!o.dates) {
      const due = onDate.filter(([, g]) => gateGame(g, nowMs).due).map(([id]) => id);
      s.due.push(...due);
      if (onDate.length > 0 && due.length === 0) continue;
    }
    s.dates.push(date);
    let board;
    try {
      board = adaptScoreboard(await get(scoreboardUrl(o.feedBase, ymd(date))));
      s.scoreboardsFetched += 1;
    } catch (e) {
      s.errors.push(`scoreboard ${date}: ${(e as Error).message}`);
      continue;
    }
    if (!board.ok) {
      s.errors.push(`scoreboard ${date}: ${board.error}`);
      continue;
    }
    for (const ev of board.events) {
      if (!ev.ok) {
        s.errors.push(`event ${ev.eventId ?? '?'}: ${ev.error}`);
        continue;
      }
      const g = ev.game;
      const id = g.eventId;
      if (isCalledOff(g)) {
        delete state.games[id];
        continue;
      }
      let entry = state.games[id] ?? initialGameState(g.startTime, otPeriods(g), state.medians);
      entry = refreshExpectedEnd(entry, otPeriods(g), state.medians);
      if (existsSync(archivePath(o.flowDir, id))) {
        s.skippedExisting += 1;
        state.games[id] = afterArchived(entry);
        continue;
      }
      if (!isFinal(g)) {
        if (!o.dates && gateGame(entry, nowMs).due) entry = afterNotFinal(entry, nowMs);
        state.games[id] = entry;
        continue;
      }
      try {
        const raw = await get(summaryUrl(o.feedBase, id));
        s.summariesFetched += 1;
        const wp = wpInputsFor(o.wpContext, id);
        const built = buildNbaArchive(raw, o.now.toISOString(), wp);
        if (!built.ok) {
          s.errors.push(`game ${id}: ${built.error}`);
          state.games[id] = afterNotFinal(entry, nowMs);
          continue;
        }
        if (!o.dryRun) {
          mkdirSync(o.flowDir, { recursive: true });
          writeFileSync(archivePath(o.flowDir, id), `${JSON.stringify(built.archive)}\n`);
        }
        s.newFiles += 1;
        s.written.push(id);
        if (!wp) s.noWpInputs.push(id);
        else if (wp.source === 'prediction_log') s.wpFromPredictionLog.push(id);
        state.games[id] = afterArchived(entry);
      } catch (e) {
        s.errors.push(`summary ${id}: ${(e as Error).message}`);
      }
    }
  }

  for (const [id, g] of Object.entries(state.games)) {
    if (g.status === 'archived' && nowMs - Date.parse(g.start) > STATE_KEEP_DAYS * DAY_MS) delete state.games[id];
  }
  s.pending = Object.values(state.games).filter((g) => g.status === 'pending').length;
  if (s.newFiles > 0 && !o.dryRun) state.medians = computeMedians(loadArchives(o.flowDir), REGULATION_PERIODS);
  s.medians = state.medians;
  if (!o.dryRun) {
    mkdirSync(o.flowDir, { recursive: true });
    const next = `${JSON.stringify(FlowStateSchema.parse(state), null, 2)}\n`;
    const file = path.join(o.flowDir, STATE_FILE);
    if (!existsSync(file) || readFileSync(file, 'utf8') !== next) writeFileSync(file, next);
  }
  return s;
}
