'use client';

/**
 * Replay state for an archived game: one play index (-1 = before the first
 * play). Playing advances one burst per tick (REPLAY_BURST_MS at 1x).
 */
import { useCallback, useEffect, useState } from 'react';
import { REPLAY_BURST_MS, stepBack, stepForward, type Burst, type ReplaySpeed } from '@/lib/flow/replay';

export interface Replay {
  index: number;
  playing: boolean;
  speed: ReplaySpeed;
  /** Jump to a play index (clamped); pauses the replay. */
  seek: (i: number) => void;
  back: () => void;
  forward: () => void;
  togglePlay: () => void;
  setSpeed: (s: ReplaySpeed) => void;
}

export function useReplay(bursts: readonly Burst[], playCount: number): Replay {
  const last = playCount - 1;
  // Opens on the whole game; Play from the end starts again from kickoff.
  const [index, setIndex] = useState(last);
  const [playing, setPlaying] = useState(false);
  const [speed, setSpeed] = useState<ReplaySpeed>(1);

  // A different game opens on its last play. This is adjusted during render, not
  // in an effect: a mount effect could run after the reader's first click (on a
  // slow machine, between the commit and the passive-effect flush) and undo it.
  const [shown, setShown] = useState({ last, bursts });
  if (shown.last !== last || shown.bursts !== bursts) {
    setShown({ last, bursts });
    setIndex(last);
    setPlaying(false);
  }

  useEffect(() => {
    if (!playing) return;
    const id = setInterval(() => {
      setIndex((i) => stepForward(bursts, i));
    }, REPLAY_BURST_MS / speed);
    return () => clearInterval(id);
  }, [playing, speed, bursts, last]);

  // Stop at the last play.
  useEffect(() => {
    if (playing && index >= last) setPlaying(false);
  }, [playing, index, last]);

  const seek = useCallback(
    (i: number) => {
      setPlaying(false);
      setIndex(Math.max(-1, Math.min(last, i)));
    },
    [last],
  );
  const back = useCallback(() => {
    setPlaying(false);
    setIndex((i) => stepBack(bursts, i));
  }, [bursts]);
  const forward = useCallback(() => {
    setPlaying(false);
    setIndex((i) => stepForward(bursts, i));
  }, [bursts]);
  const togglePlay = useCallback(() => {
    if (playing) {
      setPlaying(false);
      return;
    }
    if (last < 0) return;
    setIndex((i) => (i >= last ? -1 : i));
    setPlaying(true);
  }, [playing, last]);

  return { index, playing, speed, seek, back, forward, togglePlay, setSpeed };
}
