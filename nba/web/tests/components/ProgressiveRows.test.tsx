/**
 * Progressive row rendering (lib/useProgressiveRows.ts) for the Players hub tables.
 *
 * Why it exists: rendering all ~330 projection rows and ~310 win probability rows at once
 * put /players?player=<id> at ~14,700 DOM nodes, and its player panel missed the e2e
 * tests' 10 s wait in CI. These checks pin the behaviour the fix relies on:
 *   - server render (static export) and first client render: `initial` rows + sentinel
 *   - no IntersectionObserver: every row right after mount
 *   - with an observer: the next step when the sentinel nears the viewport
 *   - "Show all" draws every row; a shorter list (filter) drops the sentinel
 */
import React from 'react';
import { renderToString } from 'react-dom/server';
import { act, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { useProgressiveRows } from '@/lib/useProgressiveRows';
import { ProgressiveSentinelRow } from '@/components/ProgressiveSentinelRow';

function Table({ total, initial = 40, step = 60 }: { total: number; initial?: number; step?: number }) {
  const p = useProgressiveRows(total, { initial, step });
  return (
    <table>
      <tbody>
        {Array.from({ length: p.count }, (_, i) => (
          <tr key={i} data-testid="row"><td>{i + 1}</td></tr>
        ))}
        {p.hasMore && (
          <ProgressiveSentinelRow
            sentinelRef={p.sentinelRef}
            colSpan={1}
            remaining={p.remaining}
            onShowAll={p.showAll}
            noun="players"
            testId="more"
          />
        )}
      </tbody>
    </table>
  );
}

type IOCallback = (entries: Array<{ isIntersecting: boolean }>) => void;
let observers: IOCallback[] = [];
function installIO() {
  observers = [];
  class FakeIO {
    constructor(cb: IOCallback) { observers.push(cb); }
    observe() {}
    disconnect() {}
    unobserve() {}
    takeRecords() { return []; }
  }
  vi.stubGlobal('IntersectionObserver', FakeIO);
}

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('useProgressiveRows', () => {
  it('server render holds back all but the first rows and shows the sentinel', () => {
    const html = renderToString(<Table total={330} />);
    expect(html.match(/data-testid="row"/g)).toHaveLength(40);
    expect(html).toContain('data-testid="more"');
    expect(html.replace(/<!-- -->/g, '')).toContain('Show all (290 more players)');
  });

  it('without IntersectionObserver every row renders after mount', () => {
    vi.stubGlobal('IntersectionObserver', undefined);
    render(<Table total={330} />);
    expect(screen.getAllByTestId('row')).toHaveLength(330);
    expect(screen.queryByTestId('more')).toBeNull();
  });

  it('draws the next step when the sentinel nears the viewport, until all are drawn', () => {
    installIO();
    render(<Table total={130} />);
    expect(screen.getAllByTestId('row')).toHaveLength(40);
    act(() => observers.at(-1)!([{ isIntersecting: true }]));
    expect(screen.getAllByTestId('row')).toHaveLength(100);
    act(() => observers.at(-1)!([{ isIntersecting: true }]));
    expect(screen.getAllByTestId('row')).toHaveLength(130);
    expect(screen.queryByTestId('more')).toBeNull();
  });

  it('a sentinel that is not near the viewport draws nothing more', () => {
    installIO();
    render(<Table total={130} />);
    act(() => observers.at(-1)!([{ isIntersecting: false }]));
    expect(screen.getAllByTestId('row')).toHaveLength(40);
  });

  it('"Show all" draws every row', () => {
    installIO();
    render(<Table total={330} />);
    fireEvent.click(screen.getByRole('button', { name: 'Show all (290 more players)' }));
    expect(screen.getAllByTestId('row')).toHaveLength(330);
    expect(screen.queryByTestId('more')).toBeNull();
  });

  it('a list no longer than the first step has no sentinel', () => {
    installIO();
    render(<Table total={12} />);
    expect(screen.getAllByTestId('row')).toHaveLength(12);
    expect(screen.queryByTestId('more')).toBeNull();
  });
});
