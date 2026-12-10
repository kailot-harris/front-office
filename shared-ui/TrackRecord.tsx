/**
 * Model hub "Track record" tab (SB-6, front-office#299; part of the Four-Model
 * Scoreboard, front-office#297).
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 *
 * Shows how the sport's model did on forecasts published before the game (the
 * "genuine" rows of web/public/data/forecast_ledger.json), with the backtest rows
 * beside them labelled as hindsight. Every figure comes from ./ledgerStats; this file
 * only formats them.
 *
 * - Fewer than TRACK_RECORD_MIN_GENUINE genuine results: "early days", the count and a
 *   sentence, no skill figure.
 * - Season over (ledgerSeasonStatus): says so and dates the finished season.
 * - Freshness stamp is the ledger's own generated_at, never the build time.
 *
 * Usage (a server page reads the JSON at build time):
 *   <TrackRecordTab ledger={ledger} sportLabel="NBA" methodologyHref="/diagnostics/methodology" />
 */
import React from 'react';
import Link from 'next/link';
import {
  TRACK_RECORD_MIN_GENUINE,
  ledgerSeasonStatus,
  trackRecord,
  type CalibrationBin,
  type ForecastLedger,
  type KindSummary,
} from './ledgerStats';

export interface TrackRecordProps {
  /** The parsed forecast_ledger.json, or null when the sport has not published one. */
  ledger: ForecastLedger | null;
  /** Shown in the heading, e.g. "NBA". */
  sportLabel: string;
  /** The sport's model methodology page, relative to its basePath. */
  methodologyHref: string;
  /**
   * The sport's Diagnostics page, relative to its basePath. When given, the tab links to it
   * for the breakdowns it leaves out. Pass it only where Diagnostics grades the same forecasts.
   */
  detailHref?: string;
}

const pad = (n: number): string => String(n).padStart(2, '0');

/** 'YYYY-MM-DD HH:MM UTC', or null when unparseable (same format as DataFreshness). */
export function formatLedgerStamp(iso: string | null | undefined): string | null {
  if (typeof iso !== 'string' || !iso.trim()) return null;
  const t = Date.parse(iso);
  if (Number.isNaN(t)) return null;
  const d = new Date(t);
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())} ${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())} UTC`;
}

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
/** 'Oct 10, 2026' from 'YYYY-MM-DD'. */
export function formatGameDate(ymd: string | null): string {
  if (!ymd) return '';
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(ymd);
  if (!m) return ymd;
  return `${MONTHS[Number(m[2]) - 1]} ${Number(m[3])}, ${m[1]}`;
}

const pct = (x: number | null, digits = 1): string => (x === null ? '–' : `${(x * 100).toFixed(digits)}%`);

/**
 * Skill against a baseline in words. Skill is 1 - Brier(model) / Brier(baseline), so
 * 0.0866 reads "8.7% better than", -0.0043 "0.4% worse than".
 */
export function skillPhrase(skill: number | null, baseline: string): string {
  if (skill === null) return `no comparison with ${baseline} yet`;
  const size = Math.abs(skill * 100).toFixed(1);
  if (size === '0.0') return `level with ${baseline}`;
  return skill > 0 ? `${size}% better than ${baseline}` : `${size}% worse than ${baseline}`;
}

const signedPct = (skill: number | null): string => {
  if (skill === null) return '–';
  const s = (skill * 100).toFixed(1);
  if (s === '0.0' || s === '-0.0') return '0.0%';
  return skill > 0 ? `+${s}%` : `−${s.slice(1)}%`;
};

function Stat({ label, value, note, testId }: { label: string; value: string; note?: string; testId?: string }) {
  return (
    <div className="rounded-lg border border-slate-800 bg-slate-900/40 px-3 py-2" data-testid={testId}>
      <dt className="text-xs text-slate-400">{label}</dt>
      <dd className="mt-0.5 text-lg font-bold tabular-nums text-slate-100">{value}</dd>
      {note ? <dd className="text-xs text-slate-400">{note}</dd> : null}
    </div>
  );
}

function StatGrid({ s, testId }: { s: KindSummary; testId: string }) {
  return (
    <dl className="grid grid-cols-2 gap-2 sm:grid-cols-3" data-testid={testId}>
      <Stat label="Picked the winner" value={pct(s.accuracy)} note={`home team plus record: ${pct(s.baselineHomeRecordAccuracy)}`} testId={`${testId}-accuracy`} />
      <Stat label="Brier score" value={s.brier === null ? '–' : s.brier.toFixed(4)} note="lower is better; 0.25 is a coin flip" testId={`${testId}-brier`} />
      <Stat label="Skill vs coin flip" value={signedPct(s.skillVsCoinFlip)} testId={`${testId}-skill-coin`} />
      <Stat label="Skill vs home team plus record" value={signedPct(s.skillVsHomeRecord)} testId={`${testId}-skill-home`} />
      <Stat label="Calibration error" value={pct(s.calibrationError)} note="average gap, said vs happened" testId={`${testId}-calibration-error`} />
      <Stat label="Log loss" value={s.logLoss === null ? '–' : s.logLoss.toFixed(4)} testId={`${testId}-log-loss`} />
    </dl>
  );
}

/** Reliability diagram: each dot is a 10-point probability bin, sized by its games. */
export function CalibrationChart({ bins, title, compact = false }: { bins: CalibrationBin[]; title: string; compact?: boolean }) {
  const size = 300;
  const m = { l: 40, r: 12, t: 12, b: 36 };
  const w = size - m.l - m.r;
  const h = size - m.t - m.b;
  const x = (p: number) => m.l + p * w;
  const y = (p: number) => m.t + (1 - p) * h;
  const used = bins.filter((b) => b.count > 0 && b.meanPredicted !== null && b.observedRate !== null);
  const maxCount = Math.max(1, ...used.map((b) => b.count));
  const r = (n: number) => 3 + 7 * Math.sqrt(n / maxCount);
  const ticks = [0, 0.25, 0.5, 0.75, 1];
  const path = used.map((b, i) => `${i ? 'L' : 'M'}${x(b.meanPredicted as number).toFixed(1)},${y(b.observedRate as number).toFixed(1)}`).join(' ');
  return (
    <figure className={compact ? 'max-w-[240px]' : 'max-w-[340px]'} data-testid="calibration-chart">
      <svg viewBox={`0 0 ${size} ${size}`} role="img" aria-label={title} className="h-auto w-full text-slate-400">
        <title>{title}</title>
        {ticks.map((t) => (
          <g key={t}>
            <line x1={x(0)} x2={x(1)} y1={y(t)} y2={y(t)} stroke="currentColor" strokeOpacity={0.2} />
            <line x1={x(t)} x2={x(t)} y1={y(0)} y2={y(1)} stroke="currentColor" strokeOpacity={0.2} />
            <text x={x(0) - 6} y={y(t) + 4} textAnchor="end" fontSize="11" fill="currentColor">{`${t * 100}%`}</text>
            <text x={x(t)} y={y(0) + 16} textAnchor="middle" fontSize="11" fill="currentColor">{`${t * 100}%`}</text>
          </g>
        ))}
        <line x1={x(0)} y1={y(0)} x2={x(1)} y2={y(1)} stroke="currentColor" strokeDasharray="4 4" strokeOpacity={0.7} />
        <text x={x(0.5)} y={size - 4} textAnchor="middle" fontSize="11" fill="currentColor">Model said (home win chance)</text>
        <text transform={`translate(11 ${y(0.5)}) rotate(-90)`} textAnchor="middle" fontSize="11" fill="currentColor">Home team won</text>
        {path ? <path d={path} fill="none" stroke="var(--fo-accent)" strokeWidth={2} /> : null}
        {used.map((b) => (
          <circle
            key={b.bin}
            cx={x(b.meanPredicted as number)}
            cy={y(b.observedRate as number)}
            r={r(b.count)}
            fill="var(--fo-accent)"
            fillOpacity={0.75}
            stroke="var(--fo-accent-text, var(--fo-accent))"
            data-bin={b.bin}
          >
            <title>{`${b.bin}: said ${pct(b.meanPredicted, 0)}, home team won ${pct(b.observedRate, 0)} of ${b.count} games`}</title>
          </circle>
        ))}
      </svg>
      <figcaption className="mt-1 text-xs text-slate-400">
        Dots on the dashed line mean the chances came true as often as stated. Bigger dots have more games.
      </figcaption>
      <details className="mt-2 text-xs text-slate-400">
        <summary className="cursor-pointer">Calibration numbers</summary>
        <table className="mt-1 w-full tabular-nums" data-testid="calibration-table">
          <thead>
            <tr className="text-left">
              <th className="pr-2 font-semibold">Model said</th>
              <th className="pr-2 font-semibold">Games</th>
              <th className="pr-2 font-semibold">Average said</th>
              <th className="font-semibold">Home team won</th>
            </tr>
          </thead>
          <tbody>
            {bins.map((b) => (
              <tr key={b.bin}>
                <td className="pr-2">{b.bin}</td>
                <td className="pr-2">{b.count}</td>
                <td className="pr-2">{pct(b.meanPredicted)}</td>
                <td>{pct(b.observedRate)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </details>
    </figure>
  );
}

/** One plain sentence about the busiest calibration bin, e.g. "When the model said about 75%...". */
export function calibrationSentence(bins: CalibrationBin[]): string | null {
  const top = [...bins].filter((b) => b.count > 0).sort((a, b) => b.count - a.count || b.midpoint - a.midpoint)[0];
  if (!top || top.meanPredicted === null || top.observedRate === null) return null;
  return `When the model gave the home team about ${pct(top.meanPredicted, 0)}, the home team won ${pct(top.observedRate, 0)} of the time (${top.count} games).`;
}

const card = 'rounded-xl border border-slate-800 bg-slate-900/30 p-4 sm:p-5';

const linkStyle = { color: 'var(--fo-link, var(--fo-accent-text))' };

export function TrackRecordTab({ ledger, sportLabel, methodologyHref, detailHref }: TrackRecordProps): JSX.Element {
  const methodology = (
    <div className="space-y-1 text-sm text-slate-400">
      <p data-testid="track-record-methodology">
        <Link href={methodologyHref} className="font-semibold underline underline-offset-2" style={linkStyle}>
          How the model and these figures are measured
        </Link>
        . A forecast counts as made before the game only if its timestamp is earlier than the scheduled start.
      </p>
      {detailHref ? (
        <p data-testid="track-record-detail-link">
          The same forecasts are broken down in more detail on{' '}
          <Link href={detailHref} className="font-semibold underline underline-offset-2" style={linkStyle}>
            Diagnostics
          </Link>
          .
        </p>
      ) : null}
    </div>
  );

  if (!ledger) {
    return (
      <section className="space-y-4" data-testid="track-record" data-state="missing">
        <h1 className="text-3xl font-black tracking-tight text-slate-100">{sportLabel} Track record</h1>
        <p className="text-slate-300">No forecast record has been published for {sportLabel} yet.</p>
        {methodology}
      </section>
    );
  }

  const tr = trackRecord(ledger);
  const season = ledgerSeasonStatus(ledger);
  const g = tr.genuine;
  const b = tr.backtest;
  const stamp = formatLedgerStamp(tr.generatedAt);
  const state = g.earlyDays ? 'early-days' : 'headline';
  const pendingGenuine = g.forecasts - g.games;

  return (
    <section className="space-y-6" data-testid="track-record" data-state={state} data-season={season.inSeason ? 'in' : 'over'}>
      <header className="space-y-1">
        <h1 className="flex flex-wrap items-center gap-3 text-3xl font-black tracking-tight text-slate-100">
          <span>{sportLabel} Track record</span>
          <span className="rounded-full border border-slate-700 px-2.5 py-0.5 text-sm font-semibold text-slate-300" data-testid="track-record-season">
            {tr.season} season
          </span>
        </h1>
        {stamp ? (
          <p className="text-xs text-slate-400" data-testid="track-record-freshness">
            Forecast record updated <time dateTime={tr.generatedAt}>{stamp}</time>
          </p>
        ) : null}
        <p className="text-sm text-slate-400">
          How the model did on forecasts it published before each game, graded once the game finished.
        </p>
      </header>

      {!season.inSeason ? (
        <p className="rounded-lg border border-slate-700 px-3 py-2 text-sm text-slate-300" data-testid="track-record-off-season">
          The {tr.season} season is over. These are its final figures, for games from {formatGameDate(season.firstGameDate)} to{' '}
          {formatGameDate(season.lastGameDate)}.
        </p>
      ) : null}

      <div className="grid gap-4 lg:grid-cols-[3fr_2fr]">
        <article className={card} style={{ borderTop: '3px solid var(--fo-accent)' }} data-testid="track-record-genuine">
          <h2 className="text-lg font-bold text-slate-100">Forecast before the game</h2>
          {g.earlyDays ? (
            <div data-testid="track-record-early-days" className="mt-2 space-y-2">
              <p className="text-3xl font-black tabular-nums text-slate-100">
                {g.games} <span className="text-base font-semibold text-slate-400">{g.games === 1 ? 'game' : 'games'} graded</span>
              </p>
              <p className="text-slate-300">
                Early days: the model has {g.games} pre-game {g.games === 1 ? 'forecast' : 'forecasts'} with a result so far. Its
                record shows here once {TRACK_RECORD_MIN_GENUINE} games are graded, because a smaller sample says more about
                luck than about the model.
                {pendingGenuine > 0 ? ` ${pendingGenuine} more ${pendingGenuine === 1 ? 'game is' : 'games are'} still to be played.` : ''}
              </p>
            </div>
          ) : (
            <div className="mt-2 space-y-4">
              <div>
                <p className="text-3xl font-black tabular-nums text-slate-100" data-testid="track-record-count">
                  {g.games} <span className="text-base font-semibold text-slate-400">games graded</span>
                </p>
                <p className="mt-1 text-slate-300" data-testid="track-record-headline">
                  Picked the winner in {pct(g.accuracy)} of them. Its probabilities scored{' '}
                  {skillPhrase(g.skillVsCoinFlip, 'a coin flip')} and {skillPhrase(g.skillVsHomeRecord, 'home team plus record')}
                  {' '}(Brier score{g.firstGameDate ? `, ${formatGameDate(g.firstGameDate)} to ${formatGameDate(g.lastGameDate)}` : ''}).
                </p>
                {g.skillVsHomeRecord !== null && g.skillVsHomeRecord <= 0 ? (
                  <p className="mt-1 text-sm text-slate-400" data-testid="track-record-baseline-note">
                    Home team plus record is a simple rule: the home side&apos;s chances from each team&apos;s record so far plus
                    last season&apos;s home edge. So far the model has not beaten it.
                  </p>
                ) : null}
                {pendingGenuine > 0 ? (
                  <p className="mt-1 text-xs text-slate-400">{pendingGenuine} more forecasts are waiting for their games.</p>
                ) : null}
              </div>
              <StatGrid s={g} testId="genuine-stats" />
              <div>
                <h3 className="mb-1 text-sm font-semibold text-slate-200">Did its chances come true?</h3>
                {calibrationSentence(g.calibration) ? (
                  <p className="mb-2 text-sm text-slate-400">{calibrationSentence(g.calibration)}</p>
                ) : null}
                <CalibrationChart bins={g.calibration} title={`${sportLabel} calibration, forecasts made before the game (${g.games} games)`} />
              </div>
            </div>
          )}
        </article>

        <aside className={card} data-testid="track-record-backtest">
          <h2 className="text-lg font-bold text-slate-100">Hindsight: backtest</h2>
          <p className="mt-1 text-sm text-slate-400">
            Forecasts for this season&apos;s games that were rebuilt after the games had started, so they are hindsight,
            not part of the forecast record.
          </p>
          {b.games === 0 ? (
            <p className="mt-3 text-sm text-slate-300" data-testid="track-record-backtest-empty">
              No backtest games in this season&apos;s record.
            </p>
          ) : (
            <div className="mt-3 space-y-4">
              <p className="text-2xl font-black tabular-nums text-slate-100" data-testid="track-record-backtest-count">
                {b.games} <span className="text-base font-semibold text-slate-400">{b.games === 1 ? 'game' : 'games'}</span>
              </p>
              {b.games < TRACK_RECORD_MIN_GENUINE ? (
                <p className="text-xs text-slate-400" data-testid="track-record-backtest-small">
                  A small sample: a few games either way would move these figures a lot.
                </p>
              ) : null}
              <StatGrid s={b} testId="backtest-stats" />
              <CalibrationChart bins={b.calibration} title={`${sportLabel} calibration, backtest (${b.games} games)`} compact />
            </div>
          )}
        </aside>
      </div>

      {methodology}
    </section>
  );
}

export default TrackRecordTab;
