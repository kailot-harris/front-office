/**
 * Shared "Updated DATE · Source: SOURCE" line (front-office#267, humanity audit D4).
 */
import { describe, expect, it } from 'vitest';
import { render, screen } from '@testing-library/react';
import { DataFreshness, formatUpdatedStamp } from '@/components/DataFreshness';
import { DATA_SOURCES, payloadGeneratedAt } from '@/lib/dataSources';

describe('DataFreshness', () => {
  it('renders the payload time and the source on one line', () => {
    render(<DataFreshness generatedAt="2026-12-08T05:38:33Z" source={DATA_SOURCES.matchups} />);
    const line = screen.getByTestId('data-freshness');
    expect(line).toHaveTextContent('Updated 2026-12-08 · Source: ESPN via hoopR (SportsDataverse, CC BY 4.0)');
    expect(line.querySelector('time')).toHaveAttribute('dateTime', '2026-12-08T05:38:33Z');
  });

  it('renders nothing when the payload has no generated_at', () => {
    const { container } = render(<DataFreshness generatedAt={null} source="ESPN via hoopR" />);
    expect(container).toBeEmptyDOMElement();
    const { container: c2 } = render(<DataFreshness source="ESPN via hoopR" />);
    expect(c2).toBeEmptyDOMElement();
  });

  it('renders nothing for an unparseable timestamp rather than a guessed one', () => {
    const { container } = render(<DataFreshness generatedAt="not a date" source="ESPN via hoopR" />);
    expect(container).toBeEmptyDOMElement();
  });

  it('keeps a date-only stamp date-only', () => {
    expect(formatUpdatedStamp('2026-12-08')).toBe('2026-12-08');
  });

  it('matches what the humanity scorer looks for (freshness word, date within 80 chars, "Source:")', () => {
    render(<DataFreshness generatedAt="2026-12-08T05:38:33Z" source={DATA_SOURCES.capSheet} />);
    const text = screen.getByTestId('data-freshness').textContent ?? '';
    const idx = text.toLowerCase().indexOf('updated');
    expect(idx).toBeGreaterThanOrEqual(0);
    expect(/\d{4}-\d{2}-\d{2}/.test(text.slice(idx, idx + 80))).toBe(true);
    expect(text.toLowerCase()).toContain('source:');
  });
});

describe('payloadGeneratedAt', () => {
  it('reads generated_at, then generatedAt, and ignores arrays and empty values', () => {
    expect(payloadGeneratedAt({ generated_at: '2026-12-08T05:38:33Z' })).toBe('2026-12-08T05:38:33Z');
    expect(payloadGeneratedAt({ generatedAt: '2026-12-08T05:39:18Z' })).toBe('2026-12-08T05:39:18Z');
    expect(payloadGeneratedAt([{ generated_at: '2026-12-08T05:38:33Z' }])).toBeNull();
    expect(payloadGeneratedAt({ generated_at: '' })).toBeNull();
    expect(payloadGeneratedAt(null)).toBeNull();
  });
});
