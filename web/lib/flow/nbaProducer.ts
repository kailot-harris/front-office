/**
 * NBA's run of the shared flow producer (front-office#430). Run by web/scripts/archive-flow.mjs.
 *
 * The scheduling, gating, idempotency and archive assembly are the shared layer's
 * (components/fo-shared/live/flow/producer.js, gate.js; front-office#429). This file only
 * plugs NBA in: the ESPN scoreboard and summary (lib/live/espnAdapter.ts,
 * lib/flow/nbaArchive.ts), the pre-game inputs (lib/flow/wpInputs.ts), the NBA model
 * (lib/flow/nbaFlow.ts) and the flow folder on disk (state file and one file per game).
 */
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { isArchiveFileName, parseArchive } from '@/components/fo-shared/live/flow/archive';
import type { FlowArchive as SharedArchive } from '@/components/fo-shared/live/flow/archive';
import { datesBetween, runProducer, type FlowState, type FlowStore, type ProducerSummary } from '@/components/fo-shared/live/flow/producer';
import { adaptScoreboard, scoreboardUrl, summaryUrl, type LiveGame } from '@/lib/live/espnAdapter';
import { REGULATION_PERIODS } from '@/lib/gameClock';
import { buildNbaArchiveRows, etDate } from '@/lib/flow/nbaArchive';
import { nbaFlowAdapter, nbaModelVersion, nbaWpModel } from '@/lib/flow/nbaFlow';
import { nbaBurstOf, nbaGameSec } from '@/lib/flow/nbaReplay';
import { wpInputsFor, type ArchiveWpContext } from '@/lib/flow/wpInputs';

export { datesBetween };
export const STATE_FILE = '_state.json';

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

export interface NbaProducerSummary extends ProducerSummary {
  scoreboardsFetched: number;
  summariesFetched: number;
  /** Archived games whose inputs came from the logged-prediction fallback (flow/_predictions.json), not the slate. */
  wpFromPredictionLog: string[];
}

const isFinal = (g: LiveGame) => g.state === 'post' && g.statusName.includes('FINAL');
const isCalledOff = (g: LiveGame) => /POSTPONED|CANCELED|CANCELLED|SUSPENDED/.test(g.statusName);

/** The flow folder as the shared producer's store. */
export function flowDirStore(flowDir: string): FlowStore {
  const file = path.join(flowDir, STATE_FILE);
  return {
    readState: () => (existsSync(file) ? (JSON.parse(readFileSync(file, 'utf8')) as FlowState) : null),
    writeState: (state) => {
      mkdirSync(flowDir, { recursive: true });
      const next = `${JSON.stringify(state, null, 2)}\n`;
      if (!existsSync(file) || readFileSync(file, 'utf8') !== next) writeFileSync(file, next);
    },
    listArchives: () => {
      if (!existsSync(flowDir)) return [];
      const out: SharedArchive[] = [];
      for (const f of readdirSync(flowDir)) {
        if (!isArchiveFileName(f)) continue;
        const r = parseArchive(JSON.parse(readFileSync(path.join(flowDir, f), 'utf8')));
        if (r.ok) out.push(r.archive);
      }
      return out;
    },
    hasArchive: (gameId) => existsSync(path.join(flowDir, `${gameId}.json`)),
    writeArchive: (gameId, archive) => {
      mkdirSync(flowDir, { recursive: true });
      writeFileSync(path.join(flowDir, `${gameId}.json`), `${JSON.stringify(archive)}\n`);
    },
  };
}

const ymd = (d: string) => d.replace(/-/g, '');

export async function runNbaProducer(o: ProducerOptions): Promise<NbaProducerSummary> {
  let scoreboardsFetched = 0;
  let summariesFetched = 0;
  const fromLog: string[] = [];
  const eventErrors: string[] = [];
  const adapter = nbaFlowAdapter({
    scheduleDate: etDate,
    listGames: async (date, fetchJson) => {
      const board = adaptScoreboard(await fetchJson(scoreboardUrl(o.feedBase, ymd(date))));
      scoreboardsFetched += 1;
      if (!board.ok) return { ok: false, error: board.error };
      const games = [];
      const bad: string[] = [];
      for (const ev of board.events) {
        if (!ev.ok) {
          bad.push(`event ${ev.eventId ?? '?'}: ${ev.error}`);
          continue;
        }
        const g = ev.game;
        games.push({ gameId: g.eventId, startTime: g.startTime, final: isFinal(g), calledOff: isCalledOff(g), otPeriods: Math.max(0, g.period - REGULATION_PERIODS) });
      }
      // A malformed event is reported in the summary's errors; the rest of the slate is still archived.
      eventErrors.push(...bad);
      return { ok: true, games };
    },
    buildArchive: async (gameId, b) => {
      const raw = await b.fetchJson(summaryUrl(o.feedBase, gameId));
      summariesFetched += 1;
      return buildNbaArchiveRows(raw, b.generatedAt);
    },
    wpInputsFor: (gameId) => {
      const wp = wpInputsFor(o.wpContext, gameId);
      if (wp?.source === 'prediction_log') fromLog.push(gameId);
      return wp ? { margin: wp.margin, sigma: wp.sigma } : null;
    },
    possession: o.wpContext?.possession ?? null,
    gameSec: nbaGameSec,
    burstOf: nbaBurstOf,
  });
  const s = await runProducer({
    adapter,
    model: nbaWpModel(nbaModelVersion(o.wpContext?.modelVersion)),
    store: flowDirStore(o.flowDir),
    now: o.now,
    dates: o.dates,
    dryRun: o.dryRun,
    fetchJson: o.fetchJson,
    delayMs: o.delayMs,
    sleep: o.sleep,
  });
  return { ...s, errors: [...eventErrors, ...s.errors], scoreboardsFetched, summariesFetched, wpFromPredictionLog: fromLog.filter((id) => s.written.includes(id)) };
}
