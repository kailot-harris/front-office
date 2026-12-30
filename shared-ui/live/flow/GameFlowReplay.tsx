'use client';

/**
 * Replay of an archived game (front-office#434, from NBA_analytics#371; epic #419).
 *
 * All replay state is one play index; the chart, score, current play and the sport's stats
 * are all derived from it. Play advances one burst every REPLAY_TICK_MS (half that at 2x);
 * the step buttons and the arrow keys on the chart move one burst; clicking or dragging the
 * chart jumps. The sport supplies the burst ends (replay.js burstEnds over its burstOf), the
 * chart points (flowPoints over its gameSec), the period marks, a label for a play's position
 * and, optionally, its own stats for the current index.
 *
 * SYNCED FILE: source front-office/shared-ui/live/flow/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import React, { useCallback, useEffect, useMemo, useState, type ReactNode } from 'react';
import type { FlowArchive } from './archive.js';
import { REPLAY_SPEEDS, REPLAY_TICK_MS, burstAt, clampIndex, scoreAt, stepBack, stepForward, type FlowPoint, type ReplaySpeed } from './replay.js';
import { computeComebackPace, DEFAULT_MIN_RUN_POINTS, detectUnansweredRuns, formatRunWpSummary, formatSignedPp } from './runLabels.js';
import { DEFAULT_MIN_STOPS, detectStopStreaks, formatStopBreakdown, runAndStopEntries, type RunOrStopEntry } from './stopStreaks.js';
import { FlowChart, type FlowPeriodMark } from './FlowChart';

export interface RunLabelsConfig {
  /** Minimum unanswered points for a run (default 10). */
  minPoints?: number;
  /** Show plain-text comeback pace line from score and clock (default true; hidden in final 60 s). */
  showComebackPace?: boolean;
}

/** Generic so a sport can pass its own narrower archive type (e.g. plays with an `nba` block). */
export interface GameFlowReplayProps<A extends FlowArchive = FlowArchive> {
  archive: A;
  /** Index of the last play of each burst (replay.js burstEnds). */
  ends: readonly number[];
  points: readonly FlowPoint[];
  totalX: number;
  periods: readonly FlowPeriodMark[];
  /** Where a play sits in the game, e.g. "Q3 4:12" or "Top 7th, 2 out". */
  playLabel: (play: A['plays'][number]) => string;
  renderStats?: (index: number) => ReactNode;
  /** Opt-in Variant A run labels, shaded bands, clickable chips, and comeback pace line (front-office#482). */
  runLabels?: boolean | RunLabelsConfig;
}

export const REPLAY_CSS = `
.fo-flow-replay{display:flex;flex-direction:column;gap:var(--fo-space-3);color:var(--fo-text);font-family:var(--fo-font-sans)}
.fo-flow-head{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:var(--fo-space-2)}
.fo-flow-score{margin:0;font-size:var(--fo-text-lg);font-weight:var(--fo-weight-bold);font-variant-numeric:tabular-nums}
.fo-flow-wp{margin:0;font-size:var(--fo-text-xs);font-weight:var(--fo-weight-semibold,600)}
.fo-flow-pos,.fo-flow-text{margin:0;font-size:var(--fo-text-xs);color:var(--fo-text-muted)}
.fo-flow-controls{display:flex;flex-wrap:wrap;align-items:center;gap:var(--fo-space-2)}
.fo-flow-speeds{margin-left:auto;display:flex;gap:var(--fo-space-1)}
.fo-flow-btn{display:inline-flex;align-items:center;gap:6px;min-height:32px;padding:4px 10px;border-radius:var(--fo-radius);
  border:1px solid var(--fo-border);background:transparent;color:var(--fo-text);font-size:var(--fo-text-xs);
  font-weight:var(--fo-weight-semibold,600);cursor:pointer}
.fo-flow-btn[aria-pressed="true"]{border-color:var(--fo-accent)}
.fo-flow-btn:disabled{opacity:.4;cursor:default}
.fo-flow-btn:focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-accent);outline-offset:2px}
.fo-flow-btn svg{width:14px;height:14px}
.fo-flow-run-slot{display:flex;flex-wrap:wrap;align-items:center;gap:var(--fo-space-2)}
.fo-flow-run-pill{display:inline-flex;flex-wrap:wrap;align-items:center;gap:var(--fo-space-2);padding:var(--fo-space-1) var(--fo-space-3);
  border-radius:999px;border:1px solid var(--fo-border);font-size:var(--fo-text-xs);font-weight:var(--fo-weight-bold);
  color:var(--fo-text);background:var(--fo-surface)}
.fo-flow-run-pill-home{border-color:var(--fo-accent)}
.fo-flow-run-pill-away{border-color:var(--fo-warning);background:var(--fo-warning-bg)}
.fo-flow-run-pill-muted{color:var(--fo-text-muted);font-weight:var(--fo-weight-medium)}
.fo-flow-wp-delta{font-variant-numeric:tabular-nums;padding:1px var(--fo-space-2);border-radius:var(--fo-radius-sm);
  font-size:var(--fo-text-xs);background:var(--fo-surface-raised);color:var(--fo-text-muted)}
.fo-flow-wp-delta-big{background:var(--fo-success-bg);color:var(--fo-success)}
.fo-flow-comeback{margin:0;padding:var(--fo-space-2) var(--fo-space-3);border-radius:var(--fo-radius);
  border-left:3px solid var(--fo-accent);background:var(--fo-surface);font-size:var(--fo-text-xs);color:var(--fo-text)}
.fo-flow-runs{display:flex;flex-direction:column;gap:var(--fo-space-2);padding-top:var(--fo-space-2);border-top:1px solid var(--fo-border)}
.fo-flow-runs-head{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:var(--fo-space-2);
  font-size:var(--fo-text-xs);color:var(--fo-text-muted)}
.fo-flow-runs-title{font-weight:var(--fo-weight-bold);text-transform:uppercase;letter-spacing:.04em}
.fo-flow-runs-list{display:flex;flex-wrap:wrap;gap:var(--fo-space-2)}
.fo-flow-run-chip{display:inline-flex;align-items:center;gap:var(--fo-space-2);min-height:30px;padding:var(--fo-space-1) var(--fo-space-2);
  border-radius:var(--fo-radius);border:1px solid var(--fo-border);background:var(--fo-surface);color:var(--fo-text);
  font-size:var(--fo-text-xs);cursor:pointer}
.fo-flow-run-chip[aria-pressed="true"]{border-color:var(--fo-accent);background:var(--fo-surface-raised)}
.fo-flow-run-chip:focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-accent);outline-offset:2px}
.fo-flow-dot{display:inline-block;width:8px;height:8px;border-radius:50%;flex:none}
.fo-flow-dot-home{background:var(--fo-accent)}
.fo-flow-dot-away{background:var(--fo-warning)}
.fo-flow-chip-pos{color:var(--fo-text-muted)}
`;

/** Added for basketball only, where the list also holds stop streaks. */
const STOPS_CSS = `
.fo-flow-run-chip-stops{flex-wrap:wrap;max-width:100%;text-align:left}
.fo-flow-dot-stops{border-radius:0;transform:rotate(45deg)}
.fo-flow-chip-kind{color:var(--fo-text-muted);font-weight:var(--fo-weight-semibold,600)}
.fo-flow-chip-stops{flex:none;width:0;min-width:100%;color:var(--fo-text-muted)}
`;

const Icon = ({ d }: { d: string }) => (
  <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
    <path d={d} />
  </svg>
);
const ICON_BACK = 'M6 5h2v14H6zM20 5v14L9 12z';
const ICON_FWD = 'M16 5h2v14h-2zM4 5v14l11-7z';
const ICON_PLAY = 'M7 4v16l13-8z';
const ICON_PAUSE = 'M6 4h4v16H6zM14 4h4v16h-4z';

export function GameFlowReplay<A extends FlowArchive = FlowArchive>({ archive, ends, points, totalX, periods, playLabel, renderStats, runLabels }: GameFlowReplayProps<A>) {
  const n = archive.plays.length;
  const last = n - 1;
  const [index, setIndex] = useState(last);
  const [playing, setPlaying] = useState(false);
  const [speed, setSpeed] = useState<ReplaySpeed>(1);

  useEffect(() => {
    if (!playing) return;
    const id = setInterval(() => setIndex((i) => stepForward(i, ends)), REPLAY_TICK_MS / speed);
    return () => clearInterval(id);
  }, [playing, speed, ends]);

  useEffect(() => {
    if (playing && index >= last) setPlaying(false);
  }, [playing, index, last]);

  const togglePlay = useCallback(() => {
    if (playing) {
      setPlaying(false);
      return;
    }
    if (index >= last) setIndex(stepForward(-1, ends));
    setPlaying(true);
  }, [playing, index, last, ends]);

  const step = useCallback(
    (dir: 1 | -1) => {
      setPlaying(false);
      setIndex((i) => (dir === 1 ? stepForward(i, ends) : stepBack(i, ends)));
    },
    [ends],
  );

  const seek = useCallback(
    (i: number) => {
      setPlaying(false);
      setIndex(clampIndex(i, n));
    },
    [n],
  );

  const play: A['plays'][number] | undefined = archive.plays[clampIndex(index, n)];
  const score = scoreAt(archive.plays, index);
  const burst = burstAt(index, ends);

  const runLabelsEnabled = Boolean(runLabels);
  const minRunPoints =
    typeof runLabels === 'object' && runLabels.minPoints != null ? runLabels.minPoints : DEFAULT_MIN_RUN_POINTS;
  const showComebackPace =
    typeof runLabels === 'object' && runLabels.showComebackPace != null ? runLabels.showComebackPace : true;

  const causalRuns = useMemo(
    () => (runLabelsEnabled ? detectUnansweredRuns(archive.plays, { minPoints: minRunPoints, upToIndex: index, points }) : undefined),
    [runLabelsEnabled, archive.plays, minRunPoints, index, points],
  );

  // Stop streaks need the basketball blocks; every other sport keeps the plain list of runs.
  const withStops = runLabelsEnabled && (archive.sport === 'nba' || archive.sport === 'wnba');
  const entries = useMemo<RunOrStopEntry[]>(
    () => runAndStopEntries(causalRuns ?? [], withStops ? detectStopStreaks(archive.plays, { upToIndex: index }) : []),
    [causalRuns, withStops, archive.plays, index],
  );

  const comebackPace = useMemo(
    () =>
      runLabelsEnabled && showComebackPace
        ? computeComebackPace(archive.plays, points, {
            index,
            totalX,
            homeAbbr: archive.home.abbr,
            awayAbbr: archive.away.abbr,
          })
        : null,
    [runLabelsEnabled, showComebackPace, archive.plays, points, index, totalX, archive.home.abbr, archive.away.abbr],
  );

  const latestRun = causalRuns && causalRuns.length > 0 ? causalRuns[causalRuns.length - 1] : null;
  const isActiveNow = latestRun != null && latestRun.active && index < last;
  const isAtLatestRun = latestRun != null && index >= latestRun.startIdx && index <= latestRun.endIdx;

  return (
    <div className="fo-flow-replay" data-testid="game-flow-replay">
      <style dangerouslySetInnerHTML={{ __html: withStops ? REPLAY_CSS + STOPS_CSS : REPLAY_CSS }} />
      <div className="fo-flow-head">
        <p className="fo-flow-score" data-testid="flow-score" aria-live="polite">
          {`${archive.away.abbr} ${score.away} - ${score.home} ${archive.home.abbr}`}
        </p>
        {play?.homeWp != null && (
          <p className="fo-flow-wp" data-testid="flow-wp">
            {`${archive.home.abbr} win probability ${Math.round(play.homeWp * 100)}%`}
          </p>
        )}
        <p className="fo-flow-pos" data-testid="flow-position">
          {play ? `${playLabel(play)} · step ${burst + 1} of ${ends.length}` : ''}
        </p>
      </div>
      {runLabelsEnabled && (
        <div className="fo-flow-run-slot" data-testid="flow-run-pill">
          {latestRun && (isActiveNow || isAtLatestRun) ? (
            <span className={`fo-flow-run-pill ${latestRun.team === 'home' ? 'fo-flow-run-pill-home' : 'fo-flow-run-pill-away'}`}>
              <span>
                {`${latestRun.team === 'home' ? archive.home.abbr : archive.away.abbr} ${latestRun.points}-0 run${isActiveNow ? ' (active)' : ''}`}
                {latestRun.startTeamWp != null && latestRun.endTeamWp != null
                  ? ` · win probability ${Math.round(latestRun.startTeamWp)}% → ${Math.round(latestRun.endTeamWp)}%`
                  : ''}
              </span>
              {latestRun.deltaWp != null && (
                <span className={`fo-flow-wp-delta${latestRun.isBigSwing ? ' fo-flow-wp-delta-big' : ''}`}>
                  {formatSignedPp(latestRun.deltaWp)}
                </span>
              )}
            </span>
          ) : latestRun ? (
            <span className="fo-flow-run-pill fo-flow-run-pill-muted">
              {`Last ${minRunPoints}-0+ run: ${latestRun.team === 'home' ? archive.home.abbr : archive.away.abbr} ${latestRun.points}-0 (${playLabel(archive.plays[latestRun.startIdx])})`}
              {formatRunWpSummary(latestRun) ? ` · WP ${formatRunWpSummary(latestRun)}` : ''}
            </span>
          ) : (
            <span className="fo-flow-run-pill fo-flow-run-pill-muted">
              {`No ${minRunPoints}-0+ unanswered run yet at this point in the game.`}
            </span>
          )}
        </div>
      )}
      <FlowChart
        points={points}
        totalX={totalX}
        periods={periods}
        index={index}
        homeAbbr={archive.home.abbr}
        awayAbbr={archive.away.abbr}
        onSeek={seek}
        onStep={step}
        runs={causalRuns}
      />
      <div className="fo-flow-controls" role="group" aria-label="Replay controls">
        <button type="button" className="fo-flow-btn" onClick={() => step(-1)} disabled={index <= 0} aria-label="Step back">
          <Icon d={ICON_BACK} />
        </button>
        <button type="button" className="fo-flow-btn" onClick={togglePlay} aria-label={playing ? 'Pause' : 'Play'} aria-pressed={playing}>
          <Icon d={playing ? ICON_PAUSE : ICON_PLAY} />
          <span>{playing ? 'Pause' : 'Play'}</span>
        </button>
        <button type="button" className="fo-flow-btn" onClick={() => step(1)} disabled={index >= last} aria-label="Step forward">
          <Icon d={ICON_FWD} />
        </button>
        <div className="fo-flow-speeds" role="group" aria-label="Replay speed">
          {REPLAY_SPEEDS.map((s) => (
            <button key={s} type="button" className="fo-flow-btn" aria-pressed={speed === s} onClick={() => setSpeed(s)}>
              {`${s}x`}
            </button>
          ))}
        </div>
      </div>
      {play && (
        <p className="fo-flow-text" data-testid="flow-play-text">
          {play.text ?? ''}
        </p>
      )}
      {comebackPace && (
        <p className="fo-flow-comeback" data-testid="flow-comeback-pace">
          {comebackPace.text}
        </p>
      )}
      {runLabelsEnabled && causalRuns && (
        <div className="fo-flow-runs" data-testid="flow-run-chips">
          <div className="fo-flow-runs-head">
            <span className="fo-flow-runs-title">
              {withStops
                ? `Runs (${minRunPoints}-0+) and stop streaks (${DEFAULT_MIN_STOPS}+) · ${entries.length}`
                : `Unanswered Runs (${minRunPoints}-0+ · ${causalRuns.length})`}
            </span>
            {entries.length > 0 && <span>{withStops ? 'Click any entry to jump to its last play' : 'Click any run to jump to its peak'}</span>}
          </div>
          {entries.length > 0 && (
            <div className="fo-flow-runs-list">
              {entries.map((entry, i) => {
                const isRun = entry.kind === 'run';
                const span = isRun ? entry.run : entry.streak;
                const stops = isRun ? entry.stops : entry.streak;
                const abbr = span.team === 'home' ? archive.home.abbr : archive.away.abbr;
                const breakdown = stops && formatStopBreakdown(stops);
                return (
                  <button
                    key={`${entry.kind}-${span.team}-${span.startIdx}-${i}`}
                    type="button"
                    className={`fo-flow-run-chip${withStops ? ' fo-flow-run-chip-stops' : ''}`}
                    data-testid={isRun ? 'flow-run-chip' : 'flow-stop-chip'}
                    aria-pressed={index >= span.startIdx && index <= span.endIdx}
                    onClick={() => seek(span.endIdx)}
                  >
                    <span
                      className={`fo-flow-dot${isRun ? '' : ' fo-flow-dot-stops'} ${span.team === 'home' ? 'fo-flow-dot-home' : 'fo-flow-dot-away'}`}
                      aria-hidden="true"
                    />
                    {withStops && <span className="fo-flow-chip-kind">{isRun ? 'Run' : 'Stops'}</span>}
                    <strong>{isRun ? `${abbr} ${entry.run.points}-0` : `${abbr} ${entry.streak.stops} straight stops`}</strong>
                    <span className="fo-flow-chip-pos">{playLabel(archive.plays[span.startIdx])}</span>
                    {span.startTeamWp != null && span.endTeamWp != null && (
                      <span>{`WP ${Math.round(span.startTeamWp)}%→${Math.round(span.endTeamWp)}%`}</span>
                    )}
                    {span.deltaWp != null && (
                      <span className={`fo-flow-wp-delta${isRun && entry.run.isBigSwing ? ' fo-flow-wp-delta-big' : ''}`}>
                        {formatSignedPp(span.deltaWp)}
                      </span>
                    )}
                    {stops && (
                      <span className="fo-flow-chip-stops">{isRun ? `${stops.stops} straight stops: ${breakdown}` : breakdown}</span>
                    )}
                  </button>
                );
              })}
            </div>
          )}
        </div>
      )}
      {renderStats?.(index)}
    </div>
  );
}
