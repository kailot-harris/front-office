import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import { DataFreshness, freshnessDate, payloadGeneratedAt } from '@/components/DataFreshness';
import HomePage from '@/app/page';
import MatchupsPage from '@/app/matchups/page';
import PlayersPage from '@/app/players/page';
import DiagnosticsPage from '@/app/diagnostics/page';
import { getMetadata } from '@/lib/data';

// front-office#267 (D4): one "Updated DATE · Source: SOURCE" line from the payload's own generated_at.
describe('DataFreshness', () => {
  it('renders the payload date and source', () => {
    const html = renderToStaticMarkup(
      createElement(DataFreshness, { generatedAt: '2026-12-04T21:24:58Z', source: 'MLB Stats API' }),
    );
    expect(html).toContain('Updated <time dateTime="2026-12-04T21:24:58Z">2026-12-04</time> · Source: MLB Stats API');
  });

  it('renders nothing when the payload has no generated_at', () => {
    expect(renderToStaticMarkup(createElement(DataFreshness, { generatedAt: undefined, source: 'X' }))).toBe('');
    expect(renderToStaticMarkup(createElement(DataFreshness, { generatedAt: 'not a date', source: 'X' }))).toBe('');
  });

  it('shows the date alone when the source is unknown', () => {
    const html = renderToStaticMarkup(createElement(DataFreshness, { generatedAt: '2026-11-07T14:55:15Z' }));
    expect(html).toContain('2026-11-07');
    expect(html).not.toContain('Source:');
  });

  it('reads generated_at only from object payloads', () => {
    expect(payloadGeneratedAt({ generated_at: '2026-01-02T00:00:00Z' })).toBe('2026-01-02T00:00:00Z');
    expect(payloadGeneratedAt([{ generated_at: '2026-01-02T00:00:00Z' }])).toBeUndefined();
    expect(payloadGeneratedAt(null)).toBeUndefined();
    expect(freshnessDate('2026-01-02T00:00:00Z')).toBe('2026-01-02');
  });

  it.each([
    ['home', HomePage],
    ['matchups', MatchupsPage],
    ['players', PlayersPage],
    ['diagnostics', DiagnosticsPage],
  ])('core page %s shows the line in the scorer-readable form', (_name, Page) => {
    const html = renderToStaticMarkup(createElement(Page as () => JSX.Element));
    const text = html.replace(/<[^>]+>/g, '');
    expect(text).toMatch(/Updated \d{4}-\d{2}-\d{2} · Source: \S/);
  });

  it('home uses the projections payload date, not the build time', () => {
    const html = renderToStaticMarkup(createElement(HomePage));
    expect(html).toContain(`>${getMetadata().generated_at.slice(0, 10)}</time>`);
  });
});
