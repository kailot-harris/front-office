import { readFileSync } from 'node:fs';
import path from 'node:path';
import { buildNbaArchive } from '@/lib/flow/nbaArchive';
import type { FlowArchive } from '@/lib/flow/archiveSchema';

const DIR = path.resolve(import.meta.dirname, '../../fixtures/flow');
export const GENERATED_AT = '2026-12-05T12:00:00.000Z';

/** Trimmed ESPN summary payloads: a regulation game and a one-OT game. */
export const loadSummary = (name: 'summary_401909088.json' | 'summary_401909299_ot.json'): Record<string, unknown> =>
  JSON.parse(readFileSync(path.join(DIR, name), 'utf8'));

export function archiveOf(name: 'summary_401909088.json' | 'summary_401909299_ot.json'): FlowArchive {
  const r = buildNbaArchive(loadSummary(name), GENERATED_AT);
  if (!r.ok) throw new Error(r.error);
  return r.archive;
}
