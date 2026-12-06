/**
 * data_manifest.json contract (front-office#102 / #191).
 *
 * The sidecar written by tools/write_data_manifest.R must stamp every
 * top-level public/data/*.json payload, plus the subdirectory files it covers
 * (rotations/*.json, NBA_analytics#305), and list nothing that is not on disk.
 * Subdirectory entries are not lag-checked, so their max_lag_days is null;
 * top-level entries must carry a numeric max_lag_days (#326).
 * The publish gate (tools/publish_web.R assertion H) enforces schedule lag;
 * this suite enforces shape and completeness on the committed tree.
 */
import fs from 'fs';
import os from 'os';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import {
  MANIFEST_SUBDIR_SPEC,
  isSubdirManifestKey,
  listManifestDataFiles,
  readDataManifest,
} from '../helpers/datasets';

const UTC_ISO = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/;

const utcIso = z
  .string()
  .regex(UTC_ISO, 'must be UTC ISO-8601 (YYYY-MM-DDTHH:MM:SSZ)')
  .refine((s) => !Number.isNaN(Date.parse(s)), 'must be a real timestamp');
const isoDate = z
  .string()
  .regex(ISO_DATE, 'must be YYYY-MM-DD')
  .refine((s) => !Number.isNaN(Date.parse(s)), 'must be a real date');

export const DataManifestEntrySchema = z
  .object({
    generated_at: utcIso,
    through_date: isoDate.nullable(),
    through_date_source: z
      .string()
      .regex(/^(payload:.+|not_game_dated|static)$/, 'payload:<field>, not_game_dated or static'),
    stamp_source: z.string().regex(/^(payload:.+|manifest:content_hash)$/),
    content_sha256: z.string().regex(/^[0-9a-f]{64}$/).nullable(),
    coverage_note: z.string().min(1).nullable(),
    source_season: z.string().regex(/^\d{4}-\d{2}$/),
    builder: z.string().regex(/^[A-Za-z0-9_]+\.R$/),
    // One plain sentence per dataset (NBA_analytics#382, tools/write_data_manifest.R
    // DM_DESCRIPTIONS); null when a file has none. Optional until every committed
    // manifest carries it.
    description: z.string().min(1).nullable().optional(),
    // null only for non-lag-checked subdirectory keys; enforced per key in
    // DataManifestSchema because the entry alone does not know its key.
    max_lag_days: z.number().int().nonnegative().nullable(),
    static: z.boolean(),
    static_reason: z.string().min(1).nullable(),
    lifecycle: z.enum(['live', 'season_final', 'archived']).optional(),
    season: z.union([z.number().int(), z.string().min(1)]).optional(),
    final_through_date: isoDate.optional(),
    frozen_sha256: z.string().regex(/^[0-9a-f]{64}$/).optional(),
    frozen_at: utcIso.optional(),
  })
  .strict()
  .superRefine((e, ctx) => {
    if (e.static && !e.static_reason) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, message: 'static dataset needs a static_reason' });
    }
    if (!e.static && e.through_date === null && e.through_date_source !== 'not_game_dated') {
      ctx.addIssue({ code: z.ZodIssueCode.custom, message: 'game-dated dataset needs a through_date' });
    }
    if (e.through_date !== null && !e.through_date_source.startsWith('payload:')) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, message: 'through_date must be extracted from the payload' });
    }
    if (e.through_date_source === 'not_game_dated' && !e.coverage_note) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, message: 'not_game_dated dataset needs a coverage_note' });
    }
    if (e.stamp_source === 'manifest:content_hash' && e.content_sha256 === null) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, message: 'content-hash stamp needs content_sha256' });
    }
    if (e.lifecycle === 'season_final') {
      if (e.season === undefined || e.season === null || e.season === '') {
        ctx.addIssue({ code: z.ZodIssueCode.custom, message: 'season_final dataset needs season' });
      }
      if (!e.final_through_date) {
        ctx.addIssue({ code: z.ZodIssueCode.custom, message: 'season_final dataset needs final_through_date' });
      }
      if (!e.frozen_sha256) {
        ctx.addIssue({ code: z.ZodIssueCode.custom, message: 'season_final dataset needs frozen_sha256' });
      }
      if (!e.frozen_at) {
        ctx.addIssue({ code: z.ZodIssueCode.custom, message: 'season_final dataset needs frozen_at' });
      }
    }
  });

export const DataManifestSchema = z
  .object({
    schema_version: z.literal(1),
    sport: z.literal('nba'),
    generated_at: utcIso,
    schedule_through_date: isoDate.nullable(),
    datasets: z.record(DataManifestEntrySchema),
  })
  .strict()
  .superRefine((m, ctx) => {
    // Mirrors write_data_manifest.R: DM_SUBDIR_SPEC entries are written with
    // lag_checked = FALSE (max_lag_days null); every top-level entry is
    // lag-checked by publish gate assertion H and needs a number.
    for (const [key, e] of Object.entries(m.datasets)) {
      const subdir = isSubdirManifestKey(key);
      if (!subdir && e.max_lag_days === null) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          path: ['datasets', key, 'max_lag_days'],
          message: 'top-level dataset needs a numeric max_lag_days (null is only for non-lag-checked subdirectory files)',
        });
      }
      if (subdir && e.max_lag_days !== null) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          path: ['datasets', key, 'max_lag_days'],
          message: 'subdirectory dataset is not lag-checked; max_lag_days must be null',
        });
      }
    }
  });

/** Files on disk missing from the manifest, and manifest keys not on disk. */
function manifestCoverageGaps(datasetKeys: string[], onDisk: string[]) {
  const keys = new Set(datasetKeys);
  const disk = new Set(onDisk);
  return {
    missing: onDisk.filter((f) => !keys.has(f)),
    phantom: datasetKeys.filter((f) => !disk.has(f)),
  };
}

describe('data_manifest.json', () => {
  const raw = readDataManifest();

  it('matches DataManifestSchema', () => {
    const r = DataManifestSchema.safeParse(raw);
    const msg = r.success
      ? ''
      : r.error.issues.slice(0, 8).map((i) => `[${i.path.join('.')}] ${i.message}`).join('\n');
    expect(r.success, msg).toBe(true);
  });

  it('every top-level public/data/*.json and rotations/*.json is listed with a valid UTC ISO-8601 generated_at', () => {
    const m = DataManifestSchema.parse(raw);
    const missing = listManifestDataFiles().filter(
      (f) => !m.datasets[f] || !UTC_ISO.test(m.datasets[f].generated_at),
    );
    expect(missing, `Unlisted or unstamped: ${missing.join(', ')}`).toEqual([]);
  });

  it('lists no phantom datasets', () => {
    const m = DataManifestSchema.parse(raw);
    const { phantom } = manifestCoverageGaps(Object.keys(m.datasets), listManifestDataFiles());
    expect(phantom, `Phantom entries: ${phantom.join(', ')}`).toEqual([]);
  });
});

describe('DataManifestEntrySchema lifecycle contract', () => {
  const baseEntry = {
    generated_at: '2026-11-24T05:13:45Z',
    through_date: '2026-11-22',
    through_date_source: 'payload:throughDate',
    stamp_source: 'payload:generatedAt',
    content_sha256: 'a'.repeat(64),
    coverage_note: null,
    source_season: '2026-27',
    builder: 'build_clutch_dataset.R',
    max_lag_days: 2,
    static: false,
    static_reason: null,
  };

  it('accepts live and archived lifecycle values', () => {
    expect(DataManifestEntrySchema.safeParse({ ...baseEntry, lifecycle: 'live' }).success).toBe(true);
    expect(DataManifestEntrySchema.safeParse({ ...baseEntry, lifecycle: 'archived' }).success).toBe(true);
  });

  it('accepts a description sentence or null on an entry, and rejects an empty one', () => {
    expect(DataManifestEntrySchema.safeParse({ ...baseEntry, description: 'Clutch leverage per player.' }).success).toBe(true);
    expect(DataManifestEntrySchema.safeParse({ ...baseEntry, description: null }).success).toBe(true);
    expect(DataManifestEntrySchema.safeParse(baseEntry).success).toBe(true);
    expect(DataManifestEntrySchema.safeParse({ ...baseEntry, description: '' }).success).toBe(false);
  });

  it('rejects unknown lifecycle values', () => {
    expect(DataManifestEntrySchema.safeParse({ ...baseEntry, lifecycle: 'stale' }).success).toBe(false);
  });

  it('accepts season_final when all four freeze metadata fields are present', () => {
    const frozen = {
      ...baseEntry,
      lifecycle: 'season_final' as const,
      season: '2026-27',
      final_through_date: '2027-06-20',
      frozen_sha256: 'b'.repeat(64),
      frozen_at: '2027-06-21T03:00:00Z',
    };
    expect(DataManifestEntrySchema.safeParse(frozen).success).toBe(true);
  });

  it('rejects season_final missing any required freeze metadata field', () => {
    const fullFrozen = {
      ...baseEntry,
      lifecycle: 'season_final' as const,
      season: 2027,
      final_through_date: '2027-06-20',
      frozen_sha256: 'b'.repeat(64),
      frozen_at: '2027-06-21T03:00:00Z',
    };
    for (const field of ['season', 'final_through_date', 'frozen_sha256', 'frozen_at'] as const) {
      const partial = { ...fullFrozen };
      delete partial[field];
      expect(DataManifestEntrySchema.safeParse(partial).success).toBe(false);
    }
  });
});

describe('MANIFEST_SUBDIR_SPEC mirrors DM_SUBDIR_SPEC in tools/write_data_manifest.R', () => {
  it('uses the same rotations file pattern as the R manifest writer', () => {
    const r = fs.readFileSync(path.join(process.cwd(), '..', 'tools', 'write_data_manifest.R'), 'utf-8');
    const m = r.match(/"rotations"\s*=\s*list\(\s*pattern\s*=\s*"([^"]+)"/);
    expect(m, 'rotations pattern not found in write_data_manifest.R').not.toBeNull();
    // R writes a literal dot as [.]; the web regex writes it as \.
    const fromR = m![1].replace(/\[\.\]/g, '\\.');
    expect(MANIFEST_SUBDIR_SPEC.rotations.source).toBe(fromR);
  });

  it('accepts every rotation file kind the stage writes', () => {
    for (const f of [
      'nyk_stints_2026-27.json',
      'nyk_cards.json',
      'nyk_estimates.json',
      'nyk_map.json',
      'index.json',
      'league_estimates.json',
    ]) {
      expect(isSubdirManifestKey(`rotations/${f}`), f).toBe(true);
    }
  });
});

describe('data manifest subdirectory (rotation) entries', () => {
  const topLevelEntry = {
    generated_at: '2026-12-02T15:46:10Z',
    through_date: '2026-12-01',
    through_date_source: 'payload:through_date',
    stamp_source: 'payload:generated_at',
    content_sha256: 'c'.repeat(64),
    coverage_note: null,
    source_season: '2026-27',
    builder: 'build_player_leaders.R',
    max_lag_days: 2,
    static: false,
    static_reason: null,
    lifecycle: 'live' as const,
  };
  const rotationEntry = {
    generated_at: '2026-12-02T15:46:10Z',
    through_date: null,
    through_date_source: 'not_game_dated',
    stamp_source: 'payload:generated_at',
    content_sha256: 'd'.repeat(64),
    coverage_note: 'Rotation file (NBA#305): not lag-checked; a failed rotation stage keeps the last good files.',
    source_season: '2026-27',
    builder: 'build_rotation_dataset.R',
    max_lag_days: null,
    static: false,
    static_reason: null,
    lifecycle: 'live' as const,
  };
  const manifest = (datasets: Record<string, unknown>) => ({
    schema_version: 1,
    sport: 'nba',
    generated_at: '2026-12-02T15:46:11Z',
    schedule_through_date: '2026-12-01',
    datasets,
  });

  it('accepts a rotation entry with null max_lag_days', () => {
    const r = DataManifestSchema.safeParse(
      manifest({ 'player_leaders.json': topLevelEntry, 'rotations/index.json': rotationEntry }),
    );
    expect(r.success).toBe(true);
  });

  it('rejects a top-level entry with null max_lag_days', () => {
    const r = DataManifestSchema.safeParse(
      manifest({ 'player_leaders.json': { ...topLevelEntry, max_lag_days: null } }),
    );
    expect(r.success).toBe(false);
  });

  it('rejects a null max_lag_days under a key that does not match the rotation pattern', () => {
    const r = DataManifestSchema.safeParse(
      manifest({ 'rotations/notes.json': rotationEntry, 'shots/1.json': rotationEntry }),
    );
    expect(r.success).toBe(false);
  });

  it('rejects a numeric max_lag_days on a rotation entry', () => {
    const r = DataManifestSchema.safeParse(
      manifest({ 'rotations/nyk_cards.json': { ...rotationEntry, max_lag_days: 2 } }),
    );
    expect(r.success).toBe(false);
  });

  it('flags a rotation file on disk that the manifest does not list', () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'nba-manifest-'));
    try {
      fs.mkdirSync(path.join(dir, 'rotations'));
      fs.writeFileSync(path.join(dir, 'player_leaders.json'), '{}');
      fs.writeFileSync(path.join(dir, 'data_manifest.json'), '{}');
      fs.writeFileSync(path.join(dir, 'rotations', 'index.json'), '{}');
      fs.writeFileSync(path.join(dir, 'rotations', 'nyk_cards.json'), '{}');
      fs.writeFileSync(path.join(dir, 'rotations', 'README.json'), '{}');
      const onDisk = listManifestDataFiles(dir);
      expect(onDisk).toEqual(['player_leaders.json', 'rotations/index.json', 'rotations/nyk_cards.json']);
      const gaps = manifestCoverageGaps(['player_leaders.json', 'rotations/index.json'], onDisk);
      expect(gaps.missing).toEqual(['rotations/nyk_cards.json']);
      expect(gaps.phantom).toEqual([]);
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });
});
