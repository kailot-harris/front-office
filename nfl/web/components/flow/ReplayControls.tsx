'use client';

import React from 'react';
import { REPLAY_SPEEDS, type ReplaySpeed } from '@/lib/flow/replay';

export interface ReplayControlsProps {
  playing: boolean;
  speed: ReplaySpeed;
  atStart: boolean;
  atEnd: boolean;
  onBack: () => void;
  onTogglePlay: () => void;
  onForward: () => void;
  onSpeed: (s: ReplaySpeed) => void;
  /** What one step covers, e.g. "drive". */
  burstLabel: string;
}

const btn =
  'px-2.5 py-1 rounded-lg text-xs font-mono border border-slate-700 text-slate-200 hover:bg-slate-800 disabled:opacity-40 disabled:cursor-not-allowed focus:outline-none focus:ring-2 focus:ring-emerald-500/50';

export function ReplayControls({ playing, speed, atStart, atEnd, onBack, onTogglePlay, onForward, onSpeed, burstLabel }: ReplayControlsProps) {
  return (
    <div className="flex flex-wrap items-center gap-2" role="group" aria-label="Replay controls" data-testid="replay-controls">
      <button type="button" className={btn} onClick={onBack} disabled={atStart} aria-label={`Back one ${burstLabel}`}>
        ◀ {burstLabel}
      </button>
      <button type="button" className={btn} onClick={onTogglePlay} aria-label={playing ? 'Pause replay' : 'Play replay'} aria-pressed={playing}>
        {playing ? 'Pause' : 'Play'}
      </button>
      <button type="button" className={btn} onClick={onForward} disabled={atEnd} aria-label={`Forward one ${burstLabel}`}>
        {burstLabel} ▶
      </button>
      <span className="flex items-center gap-1 ml-2" role="group" aria-label="Replay speed">
        {REPLAY_SPEEDS.map((s) => (
          <button
            key={s}
            type="button"
            className={`${btn} ${speed === s ? 'bg-slate-800 text-white' : ''}`}
            onClick={() => onSpeed(s)}
            aria-pressed={speed === s}
          >
            {s}x
          </button>
        ))}
      </span>
    </div>
  );
}
