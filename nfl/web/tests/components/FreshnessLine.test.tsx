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
  it('shows "Updated <UTC date> · Source: <source>" from the payload stamp', () => {
    render(<DataFreshness generatedAt={AT} source="nflverse" nowMs={T + H} />);
    const line = screen.getByTestId('data-freshness');
    expect(line.textContent).toBe('Updated 2026-12-08 · Source: nflverse');
    expect(line.querySelector('time')?.getAttribute('dateTime')).toBe(AT);
    expect(screen.queryByTestId('data-freshness-stale')).toBeNull();
  });

  it('renders nothing without a usable generated_at', () => {
    for (const g of [null, undefined, '', 'yesterday']) {
      const { container } = render(<DataFreshness generatedAt={g} source="nflverse" />);
      expect(container.innerHTML).toBe('');
      cleanup();
    }
  });

  it('shows the date only with no age note or tint even when older than the limit (#449)', () => {
    render(<DataFreshness generatedAt={AT} source="ESPN via hoopR" seasonState="regular" nowMs={T + 56 * H} />);
    const line = screen.getByTestId('data-freshness');
    expect(screen.queryByTestId('data-freshness-stale')).toBeNull();
    expect(line.textContent).toBe('Updated 2026-12-08 · Source: ESPN via hoopR');
    expect(document.querySelector('.fo-freshness-stale')).toBeNull();
  });

  it('shows the date only inside the limit and off-season as well', () => {
    render(<DataFreshness generatedAt={AT} source="x" seasonState="regular" nowMs={T + STALE_AFTER_HOURS * H} />);
    expect(screen.queryByTestId('data-freshness-stale')).toBeNull();
    expect(screen.getByTestId('data-freshness').textContent).toBe('Updated 2026-12-08 · Source: x');
    cleanup();
    render(<DataFreshness generatedAt={AT} source="x" seasonState="offseason" nowMs={T + 900 * H} />);
    expect(screen.queryByTestId('data-freshness-stale')).toBeNull();
    expect(screen.getByTestId('data-freshness').textContent).toBe('Updated 2026-12-08 · Source: x');
  });

  it('server HTML never carries a stale note', () => {
    const html = renderToString(<DataFreshness generatedAt={AT} source="x" nowMs={T + 900 * H} />);
    expect(html).toContain('Updated <time dateTime="2026-12-08T14:09:31Z">2026-12-08</time> · Source: x');
    expect(html).not.toContain('daily update was missed');
  });

  it('shows the date alone when the source is unknown', () => {
    render(<DataFreshness generatedAt={AT} source={null} nowMs={T + H} />);
    expect(screen.getByTestId('data-freshness').textContent).toBe('Updated 2026-12-08');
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
