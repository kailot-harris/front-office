// @vitest-environment jsdom
import React from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { cleanup, render, screen } from '@testing-library/react';
import { renderToString } from 'react-dom/server';
import { DataFreshness } from '../../components/fo-shared/DataFreshness';
import { payloadGeneratedAt, STALE_AFTER_HOURS } from '../../components/fo-shared/freshness';

/**
 * Freshness and source line (front-office#267, D4). SYNCED FILE: source
 * front-office/shared-ui/_test/, copied by front-office/tools/sync-fo-shared-ui.mjs.
 * Never edit a sport repo copy.
 */
afterEach(() => cleanup());

const AT = '2026-12-08T14:09:31Z';
const T = Date.parse(AT);
const H = 3_600_000;

describe('DataFreshness', () => {
  it('shows "Updated <UTC time> · Source: <source>" from the payload stamp', () => {
    render(<DataFreshness generatedAt={AT} source="nflverse" nowMs={T + H} />);
    const line = screen.getByTestId('data-freshness');
    expect(line.textContent).toBe('Updated 2026-12-08 14:09 UTC · Source: nflverse');
    expect(line.querySelector('time')?.getAttribute('dateTime')).toBe(AT);
    expect(line.getAttribute('data-stale')).toBe('false');
  });

  it('renders nothing without a usable generated_at', () => {
    for (const g of [null, undefined, '', 'yesterday']) {
      const { container } = render(<DataFreshness generatedAt={g} source="nflverse" />);
      expect(container.innerHTML).toBe('');
      cleanup();
    }
  });

  it('flags in-season data older than the limit, with words, not colour alone', () => {
    render(<DataFreshness generatedAt={AT} source="ESPN via hoopR" seasonState="regular" nowMs={T + 56 * H} />);
    const line = screen.getByTestId('data-freshness');
    expect(line.getAttribute('data-stale')).toBe('true');
    expect(screen.getByTestId('data-freshness-stale').textContent).toBe('2 days old, a daily update was missed');
    expect(line.textContent).toBe(
      'Updated 2026-12-08 14:09 UTC · Source: ESPN via hoopR · 2 days old, a daily update was missed',
    );
  });

  it('does not flag data inside the limit, or any data off-season', () => {
    render(<DataFreshness generatedAt={AT} source="x" seasonState="regular" nowMs={T + STALE_AFTER_HOURS * H} />);
    expect(screen.queryByTestId('data-freshness-stale')).toBeNull();
    cleanup();
    render(<DataFreshness generatedAt={AT} source="x" seasonState="offseason" nowMs={T + 900 * H} />);
    expect(screen.queryByTestId('data-freshness-stale')).toBeNull();
  });

  it('server HTML never carries the stale note (no hydration mismatch)', () => {
    const html = renderToString(<DataFreshness generatedAt={AT} source="x" nowMs={T + 900 * H} />);
    expect(html).toContain('data-stale="false"');
    expect(html).not.toContain('daily update was missed');
  });

  it('shows the time alone when the source is unknown', () => {
    render(<DataFreshness generatedAt={AT} source={null} nowMs={T + H} />);
    expect(screen.getByTestId('data-freshness').textContent).toBe('Updated 2026-12-08 14:09 UTC');
  });

  it('uses the caller\'s classes and test id', () => {
    render(<DataFreshness generatedAt={AT} source="x" className="mt-1 text-xs" testId="data-stamp" />);
    expect(screen.getByTestId('data-stamp').className).toBe('mt-1 text-xs');
  });

  it('payloadGeneratedAt takes the latest stamp across payloads and rows', () => {
    expect(payloadGeneratedAt([{ generated_at: '2026-12-07T00:00:00Z' }, { generatedAt: AT }])).toBe(AT);
    expect(payloadGeneratedAt({})).toBeNull();
  });
});
