'use client';

/**
 * Shared replay for an archived game flow (NBA_analytics#371). All replay state is one
 * play index; the chart, score, current play and stat lines are all derived from it.
 * Play advances one burst every REPLAY_TICK_MS (half that at 2x); the step buttons and
 * the arrow keys on the chart move one burst; clicking or dragging the chart jumps.
 * The sport supplies the burst ends, chart points, period marks, play label and stats.
 */
import React, { useCallback, useEffect, useState } from 'react';
import { Pause, Play, SkipBack, SkipForward } from 'lucide-react';
import type { FlowArchive, FlowPlay } from '@/lib/flow/archiveSchema';
import { REPLAY_SPEEDS, REPLAY_TICK_MS, burstAt, clampIndex, scoreAt, stepBack, stepForward, type FlowPoint, type ReplaySpeed } from '@/lib/flow/replay';
import { FlowChart } from '@/components/flow/FlowChart';

export interface GameFlowReplayProps {
  archive: FlowArchive;
  ends: readonly number[];
  points: readonly FlowPoint[];
  totalX: number;
  periods: readonly { start: number; label: string }[];
  playLabel: (play: FlowPlay) => string;
  renderStats?: (index: number) => React.ReactNode;
}

const btn =
  'inline-flex items-center gap-1.5 rounded-md border border-slate-700 px-2.5 py-1.5 text-xs font-semibold text-slate-200 hover:bg-slate-800 disabled:opacity-40 focus:outline-none focus:ring-2 focus:ring-accent-400';

export function GameFlowReplay({ archive, ends, points, totalX, periods, playLabel, renderStats }: GameFlowReplayProps) {
  const n = archive.plays.length;
  const last = n - 1;
  const [index, setIndex] = useState(last);
  const [playing, setPlaying] = useState(false);
  const [speed, setSpeed] = useState<ReplaySpeed>(1);

  useEffect(() => {
    if (!playing) return;
    const id = setInterval(() => {
      setIndex((i) => stepForward(i, ends));
    }, REPLAY_TICK_MS / speed);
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

  const play = archive.plays[clampIndex(index, n)];
  const score = scoreAt(archive.plays, index);
  const burst = burstAt(index, ends);

  return (
    <div className="space-y-3" data-testid="game-flow-replay">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <p className="text-lg font-bold tabular-nums text-white" data-testid="flow-score" aria-live="polite">
          {`${archive.away.abbr} ${score.away} - ${score.home} ${archive.home.abbr}`}
        </p>
        {play?.homeWp != null && (
          <p className="text-xs font-semibold text-slate-200" data-testid="flow-wp">
            {`${archive.home.abbr} win probability ${Math.round(play.homeWp * 100)}%`}
          </p>
        )}
        <p className="text-xs text-slate-400" data-testid="flow-position">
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
      <div className="flex flex-wrap items-center gap-2" role="group" aria-label="Replay controls">
        <button type="button" className={btn} onClick={() => step(-1)} disabled={index <= 0} aria-label="Step back">
          <SkipBack className="h-3.5 w-3.5" aria-hidden="true" />
        </button>
        <button type="button" className={btn} onClick={togglePlay} aria-label={playing ? 'Pause' : 'Play'} aria-pressed={playing}>
          {playing ? <Pause className="h-3.5 w-3.5" aria-hidden="true" /> : <Play className="h-3.5 w-3.5" aria-hidden="true" />}
          <span>{playing ? 'Pause' : 'Play'}</span>
        </button>
        <button type="button" className={btn} onClick={() => step(1)} disabled={index >= last} aria-label="Step forward">
          <SkipForward className="h-3.5 w-3.5" aria-hidden="true" />
        </button>
        <div className="ml-auto flex items-center gap-1" role="group" aria-label="Replay speed">
          {REPLAY_SPEEDS.map((s) => (
            <button key={s} type="button" className={btn} aria-pressed={speed === s} onClick={() => setSpeed(s)}>
              {`${s}x`}
            </button>
          ))}
        </div>
      </div>
      {play && (
        <p className="text-xs text-slate-300" data-testid="flow-play-text">
          {play.text}
        </p>
      )}
      {renderStats?.(index)}
    </div>
  );
}
