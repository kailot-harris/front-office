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
    const { getByTestId } = render(<DataStamp generatedAt="2026-12-08T05:12:51Z" source="nflverse" />);
    const line = getByTestId('data-stamp');
    // The shared line may add a stale note after the source (in season, more than 26 h old).
    expect(line.textContent?.startsWith('Updated 2026-12-08 · Source: nflverse')).toBe(true);
    expect(line.querySelector('time')?.getAttribute('dateTime')).toBe('2026-12-08T05:12:51Z');
  });
  it('renders nothing without generated_at', () => {
    expect(render(<DataStamp generatedAt={null} source="nflverse" />).container.innerHTML).toBe('');
    expect(render(<DataStamp generatedAt={undefined} source="nflverse" />).container.innerHTML).toBe('');
    expect(formatUpdated('garbage')).toBeNull();
  });
  it('flags in-season data more than 26 hours old (front-office#267, the #411 limit)', async () => {
    // NFL is in season in the published landing_digest.json; the stamp is long past 26 h.
    const { findByTestId } = render(<DataStamp generatedAt="2026-12-08T05:12:51Z" source="nflverse" />);
    expect((await findByTestId('data-stamp-stale')).textContent).toMatch(/^\d+ days old, a daily update was missed$/);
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
