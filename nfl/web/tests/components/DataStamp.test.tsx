/**
 * front-office#267 (rubric D4): one shared "Updated DATE · Source: SOURCE" line,
 * dated from the payload's own generated_at, and absent when there is none.
 */
import { describe, expect, it } from 'vitest';
import { render } from '@testing-library/react';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { DataStamp } from '../../components/DataStamp';
import { formatUpdated, generatedAtOf } from '../../lib/dataStamp';

describe('generatedAtOf', () => {
  it('reads generated_at, or generatedAt, from an object payload', () => {
    expect(generatedAtOf({ generated_at: '2026-12-08T05:12:51Z' })).toBe('2026-12-08T05:12:51Z');
    expect(generatedAtOf({ generatedAt: '2026-12-08T05:15:34Z' })).toBe('2026-12-08T05:15:34Z');
  });
  it('takes the latest row stamp of an array payload, and the latest across payloads', () => {
    expect(generatedAtOf([{ generated_at: '2026-10-01T00:00:00Z' }, { generated_at: '2026-10-19T04:18:20Z' }])).toBe(
      '2026-10-19T04:18:20Z',
    );
    expect(generatedAtOf({ generated_at: '2026-12-08T05:12:51Z' }, { generated_at: '2026-12-08T05:16:39Z' })).toBe(
      '2026-12-08T05:16:39Z',
    );
  });
  it('is null when no payload has a usable stamp', () => {
    expect(generatedAtOf(null, [], { updated_at: '2026-12-08T05:15:15Z' }, { generated_at: 'not a date' })).toBeNull();
  });
});

describe('DataStamp', () => {
  it('renders the date from generated_at and the source', () => {
    const { getByTestId, queryByTestId } = render(<DataStamp generatedAt="2026-12-08T05:12:51Z" source="nflverse" />);
    const line = getByTestId('data-stamp');
    expect(line.textContent).toBe('Updated 2026-12-08 · Source: nflverse');
    expect(line.querySelector('time')?.getAttribute('dateTime')).toBe('2026-12-08T05:12:51Z');
    expect(queryByTestId('data-stamp-stale')).toBeNull();
  });
  it('renders nothing without generated_at', () => {
    expect(render(<DataStamp generatedAt={null} source="nflverse" />).container.innerHTML).toBe('');
    expect(render(<DataStamp generatedAt={undefined} source="nflverse" />).container.innerHTML).toBe('');
    expect(formatUpdated('garbage')).toBeNull();
  });
  it('shows the date only with no stale note even when older than 26 hours (front-office#449)', () => {
    const { getByTestId, queryByTestId } = render(<DataStamp generatedAt="2026-12-08T05:12:51Z" source="nflverse" />);
    expect(queryByTestId('data-stamp-stale')).toBeNull();
    expect(getByTestId('data-stamp').textContent).toBe('Updated 2026-12-08 · Source: nflverse');
  });
  it('meets the audit regexes (freshness phrase + date within 80 chars, "Source:")', () => {
    const { getByTestId } = render(<DataStamp generatedAt="2026-12-08T05:12:51Z" source="nflverse" />);
    const text = getByTestId('data-stamp').textContent ?? '';
    expect(text.toLowerCase().indexOf('updated')).toBe(0);
    expect(text.slice(0, 80)).toMatch(/\d{4}-\d{2}-\d{2}/);
    expect(text).toContain('Source:');
  });
});

describe('DataStamp sits directly under the h1', () => {
  const WEB = path.resolve(import.meta.dirname, '..', '..');
  const files = (dir: string): string[] =>
    readdirSync(dir).flatMap((n) => {
      const p = path.join(dir, n);
      return statSync(p).isDirectory() ? files(p) : n.endsWith('.tsx') ? [p] : [];
    });
  const users = [...files(path.join(WEB, 'app')), ...files(path.join(WEB, 'components'))].filter((f) =>
    /<DataStamp\b/.test(readFileSync(f, 'utf8')) && !f.endsWith('DataStamp.tsx'),
  );

  it('is used by the data pages', () => {
    expect(users.length).toBeGreaterThanOrEqual(14);
  });
  it.each(users.map((f) => [path.relative(WEB, f), f]))('%s: the stamp follows a closing </h1>', (_rel, f) => {
    const src = readFileSync(f, 'utf8').replace(/\r\n/g, '\n');
    for (const m of src.matchAll(/<DataStamp\b/g)) {
      const before = src.slice(0, m.index).trimEnd();
      expect(before.endsWith('</h1>') || /<\/h1>\s*\{source &&\s*\(?$/.test(before)).toBe(true);
    }
  });
});
