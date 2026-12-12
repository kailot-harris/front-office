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
import React, { useCallback, useEffect, useState, type ReactNode } from 'react';
import type { FlowArchive } from './archive.js';
import { REPLAY_SPEEDS, REPLAY_TICK_MS, burstAt, clampIndex, scoreAt, stepBack, stepForward, type FlowPoint, type ReplaySpeed } from './replay.js';
import { FlowChart, type FlowPeriodMark } from './FlowChart';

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

export function GameFlowReplay<A extends FlowArchive = FlowArchive>({ archive, ends, points, totalX, periods, playLabel, renderStats }: GameFlowReplayProps<A>) {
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

  return (
    <div className="fo-flow-replay" data-testid="game-flow-replay">
      <style dangerouslySetInnerHTML={{ __html: REPLAY_CSS }} />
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
      <FlowChart
        points={points}
        totalX={totalX}
        periods={periods}
        index={index}
        homeAbbr={archive.home.abbr}
        awayAbbr={archive.away.abbr}
        onSeek={seek}
        onStep={step}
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
      {renderStats?.(index)}
    </div>
  );
}
