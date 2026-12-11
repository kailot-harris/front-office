#!/usr/bin/env node
// Freshness and source line helpers (shared-ui/freshness.js, front-office#267 D4).
// The React line (shared-ui/DataFreshness.tsx) is tested in each sport by the synced
// _test/FreshnessLine.test.tsx. Usage: node --test tools/test_freshness.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { join, dirname } from 'node:path';
import { readFileSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const f = await import(pathToFileURL(join(root, 'shared-ui', 'freshness.js')).href);
const H = 3_600_000;
const T = Date.parse('2026-12-08T14:09:31Z');

test('the stale limit is the live-site freshness alert limit (front-office#411)', () => {
  assert.equal(f.STALE_AFTER_HOURS, 26);
  // When #411's checker is on this branch, keep the two in step.
  let src = null;
  try { src = readFileSync(join(root, 'tools', 'check_live_freshness.mjs'), 'utf8'); } catch { /* not merged yet */ }
  if (src) assert.match(src, /DEFAULT_MAX_AGE_HOURS = 26\b/);
});

test('formatUpdatedStamp: the UTC date only, date-only kept as is, junk is null', () => {
  assert.equal(f.formatUpdatedStamp('2026-12-08T14:09:31Z'), '2026-12-08');
  assert.equal(f.formatUpdatedStamp('2026-12-08T09:09:31-05:00'), '2026-12-08');
  // 21:30 in New York is already the next day in UTC: the UTC date is shown.
  assert.equal(f.formatUpdatedStamp('2026-12-10T21:30:00-05:00'), '2026-12-11');
  assert.equal(f.formatUpdatedStamp('2026-10-31'), '2026-10-31');
  for (const bad of [null, undefined, '', '  ', 'not a date', 42]) assert.equal(f.formatUpdatedStamp(bad), null);
});

test('payloadGeneratedAt: snake or camel case, array rows, latest of several, null when none', () => {
  assert.equal(f.payloadGeneratedAt({ generated_at: '2026-12-08T01:00:00Z' }), '2026-12-08T01:00:00Z');
  assert.equal(f.payloadGeneratedAt({ generatedAt: '2026-12-08T01:00:00Z' }), '2026-12-08T01:00:00Z');
  assert.equal(
    f.payloadGeneratedAt([{ generated_at: '2026-12-07T00:00:00Z' }, { generated_at: '2026-12-09T00:00:00Z' }, {}]),
    '2026-12-09T00:00:00Z',
  );
  assert.equal(f.payloadGeneratedAt({ generated_at: '2026-12-01' }, { generated_at: '2026-12-05T00:00:00Z' }), '2026-12-05T00:00:00Z');
  assert.equal(f.payloadGeneratedAt({}, null, [], { generated_at: 'nope' }), null);
});

test('freshnessState: stale only past 26 h and only in season', () => {
  assert.deepEqual(f.freshnessState({ generatedAt: '2026-12-08T14:09:31Z', nowMs: T + 26 * H }), { ageHours: 26, stale: false });
  assert.equal(f.freshnessState({ generatedAt: '2026-12-08T14:09:31Z', nowMs: T + 26 * H + 1000 }).stale, true);
  assert.equal(f.freshnessState({ generatedAt: '2026-12-08T14:09:31Z', nowMs: T + 50 * H, seasonState: 'regular' }).stale, true);
  assert.equal(f.freshnessState({ generatedAt: '2026-12-08T14:09:31Z', nowMs: T + 500 * H, seasonState: 'offseason' }).stale, false);
  assert.equal(f.freshnessState({ generatedAt: '2026-12-08T14:09:31Z', nowMs: T + 30 * H, maxAgeHours: 48 }).stale, false);
  assert.deepEqual(f.freshnessState({ generatedAt: null, nowMs: T }), { ageHours: null, stale: false });
  // A future stamp (clock skew) is age 0, not negative.
  assert.equal(f.freshnessState({ generatedAt: '2026-12-08T14:09:31Z', nowMs: T - H }).ageHours, 0);
});

test('a date-only stamp is measured from the end of that day', () => {
  const day = Date.parse('2026-12-04T00:00:00Z');
  assert.equal(f.freshnessState({ generatedAt: '2026-12-04', nowMs: day + 23 * H }).stale, false);
  assert.equal(f.freshnessState({ generatedAt: '2026-12-04', nowMs: day + 50 * H }).stale, false);
  assert.equal(f.freshnessState({ generatedAt: '2026-12-04', nowMs: day + 51 * H }).stale, true);
});

test('describeAge and staleNote', () => {
  assert.equal(f.describeAge(27.9), '27 hours old');
  assert.equal(f.describeAge(1), '1 hour old');
  assert.equal(f.describeAge(56.4), '2 days old');
  assert.equal(f.describeAge(null), null);
  assert.equal(f.staleNote(56.4), '2 days old, a daily update was missed');
  assert.equal(f.staleNote(undefined), null);
});
