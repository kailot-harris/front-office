// @vitest-environment jsdom
/**
 * useReplay (components/flow/useReplay.ts): the first action after a replay
 * loads must not be undone by the hook's own "open on the whole game" reset.
 *
 * The 2026-12-06 18:55 NFL publish gate failed gameFlowTab.test.ts ("steps one
 * drive at a time") on a loaded machine: Back one drive left the index at the
 * last play. The reset used to live in a mount effect; when the click landed
 * between the commit and the passive-effect flush, the late effect set the
 * index back to the last play. This test reproduces that ordering on purpose:
 * it mounts outside act() (so effects are scheduled, not flushed) and clicks
 * from a MutationObserver, i.e. right after the commit.
 */
import React from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { act } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { useReplay } from '@/components/flow/useReplay';
import type { Burst } from '@/lib/flow/replay';

const BURSTS: Burst[] = [
  { key: 0, start: 0, end: 4 },
  { key: 1, start: 5, end: 9 },
];

function Probe({ bursts, count }: { bursts: readonly Burst[]; count: number }) {
  const r = useReplay(bursts, count);
  return React.createElement('button', { type: 'button', 'data-index': String(r.index), onClick: r.back }, 'back');
}

const flushTasks = () => new Promise<void>((resolve) => setTimeout(resolve, 50));

let root: Root | null = null;
let host: HTMLElement | null = null;
const g = globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean };
const actEnv = g.IS_REACT_ACT_ENVIRONMENT;

afterEach(async () => {
  g.IS_REACT_ACT_ENVIRONMENT = false;
  root?.unmount();
  host?.remove();
  root = null;
  host = null;
  g.IS_REACT_ACT_ENVIRONMENT = actEnv;
});

describe('useReplay', () => {
  it('keeps a click made right after the first paint', async () => {
    g.IS_REACT_ACT_ENVIRONMENT = false;
    host = document.createElement('div');
    document.body.appendChild(host);
    const clicked = new Promise<void>((resolve) => {
      const mo = new MutationObserver(() => {
        const btn = host!.querySelector('button');
        if (!btn) return;
        mo.disconnect();
        btn.click();
        resolve();
      });
      mo.observe(host!, { childList: true, subtree: true });
    });
    root = createRoot(host);
    root.render(React.createElement(Probe, { bursts: BURSTS, count: 10 }));
    await clicked;
    await flushTasks();
    expect(host.querySelector('button')!.getAttribute('data-index')).toBe('4');
  });

  it('still opens a new game on its last play', async () => {
    host = document.createElement('div');
    document.body.appendChild(host);
    root = createRoot(host);
    await act(async () => root!.render(React.createElement(Probe, { bursts: BURSTS, count: 10 })));
    await act(async () => host!.querySelector('button')!.click());
    expect(host.querySelector('button')!.getAttribute('data-index')).toBe('4');
    // Same game re-rendered: the position is kept.
    await act(async () => root!.render(React.createElement(Probe, { bursts: BURSTS, count: 10 })));
    expect(host.querySelector('button')!.getAttribute('data-index')).toBe('4');
    // A different game: back to its last play.
    const next: Burst[] = [{ key: 0, start: 0, end: 6 }];
    await act(async () => root!.render(React.createElement(Probe, { bursts: next, count: 7 })));
    expect(host.querySelector('button')!.getAttribute('data-index')).toBe('6');
  });
});
