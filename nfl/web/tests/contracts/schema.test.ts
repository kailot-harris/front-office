/**
 * Layer 1 — every dataset in public/data/ parses and matches its schema.
 *
 * `lib/data.ts` casts raw JSON with `as T` and does no validation, so a shape
 * change in `tools/export_web_datasets.R` would otherwise reach the browser as
 * an `undefined.toFixed()` crash at render time. This suite is the gate.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import { DATASET_SCHEMAS, PassingChartSchema, passingCatalogEntrySchema } from './schemas';
import { DATA_DIR, DATA_MANIFEST_FILE, DATASET_FILES, FORECAST_LEDGER_FILE, LANDING_DIGEST_FILE, LIVE_ACCOUNTABILITY_FILE, LIVE_PARAMS_FILE, LIVE_QB_ROSTERS_FILE, LIVE_SEASON_LINES_FILE, LIVE_WP_MODEL_FILE, PASSING_DIR, PLAYER_NAMES_FILE, PLAYER_WPA_FILE, STANDARD_SCORES_SIDECARS, TEAM_CROSSWALK_FILE, TEAMS_INDEX_FILE, loadRaw, passingIndex, readQbPassingFile } from '../helpers/datasets';

describe('dataset files exist and are well-formed JSON', () => {
  it.each(Object.entries(DATASET_FILES))(
    'lib/data.ts %s() has a file to read: %s',
    (_getter, filename) => {
      const p = path.join(DATA_DIR, filename);
      expect(fs.existsSync(p), `missing ${p}`).toBe(true);
      expect(() => JSON.parse(fs.readFileSync(p, 'utf-8'))).not.toThrow();
    },
  );

  it('ships no dataset file that the app never reads', () => {
    const onDisk = fs.readdirSync(DATA_DIR).filter((f) => f.endsWith('.json'));
    // The sidecar manifest is validated in dataManifest.test.ts and the landing
    // digest in landingDigest.test.ts; neither is read by this app. The momentum
    // board and its methodology are read by /momentum (NFL_analytics#226), so they
    // are in DATASET_FILES.
    // live_params.json and nfl_team_crosswalk.json (NFL_analytics#268) are for the
    // in-game live layer and are validated in live_params.contract.test.ts.
    // live_wp_model.json (NFL_analytics#281) is read by getLiveWpModel and checked by situationWpParity.test.ts.
    // live_accountability.json (NFL_analytics#306) is read by getLiveAccountability and checked by
    // live_accountability.contract.test.ts.
    // live_season_lines.json (NFL_analytics#307) is the season norm the Hot & cold tab compares a
    // live box score with, and is checked by live_season_lines.contract.test.ts.
    // forecast_ledger.json (NFL_analytics#338) is read by the front-office scoreboard, not this
    // app, and is checked by forecast_ledger.contract.test.ts.
    // teams_index.json (front-office#314) is fetched in the browser by the shared My Teams
    // picker, and is checked by teamsIndex.contract.test.ts.
    // player_names.json (NFL_analytics#433) is the one table of full player names, fetched in the
    // browser by usePlayerNames and checked by player_names.contract.test.ts.
    // player_wpa.json (front-office#400) is not read by this app yet (a page follows); it is checked
    // by player_wpa.contract.test.ts and the deploy's gate 6.
    const referenced = new Set<string>([
      ...Object.values(DATASET_FILES), DATA_MANIFEST_FILE, FORECAST_LEDGER_FILE, LANDING_DIGEST_FILE, LIVE_ACCOUNTABILITY_FILE, LIVE_PARAMS_FILE, LIVE_QB_ROSTERS_FILE, LIVE_SEASON_LINES_FILE, LIVE_WP_MODEL_FILE, PLAYER_NAMES_FILE, PLAYER_WPA_FILE, TEAM_CROSSWALK_FILE, TEAMS_INDEX_FILE,
      ...STANDARD_SCORES_SIDECARS,
    ]);
    const orphans = onDisk.filter((f) => !referenced.has(f));
    expect(orphans, `orphaned dataset files in public/data/: ${orphans.join(', ')}`).toEqual([]);
  });
});

describe('dataset schema conformance', () => {
  it.each(Object.keys(DATASET_SCHEMAS))('%s matches its declared contract', (filename) => {
    const schema = DATASET_SCHEMAS[filename as keyof typeof DATASET_SCHEMAS];
    const result = schema.safeParse(loadRaw(filename));

    if (!result.success) {
      // Compact, actionable failure text: path + message, deduped, capped.
      const issues = result.error.issues
        .map((i) => `  ${i.path.join('.') || '(root)'}: ${i.message}`)
        .filter((line, idx, arr) => arr.indexOf(line) === idx)
        .slice(0, 25);
      throw new Error(
        `${filename} failed schema validation (${result.error.issues.length} issue(s)):\n${issues.join('\n')}`,
      );
    }
    expect(result.success).toBe(true);
  });
});

describe('declared counts match actual array lengths', () => {
  it('standings_projections.total_teams === teams.length', () => {
    const d = loadRaw('standings_projections.json') as { total_teams: number; teams: unknown[] };
    expect(d.total_teams).toBe(d.teams.length);
  });

  it('matchups_current_week.total_games === matchups.length', () => {
    const d = loadRaw('matchups_current_week.json') as { total_games: number; matchups: unknown[] };
    expect(d.total_games).toBe(d.matchups.length);
  });
});

describe('per-QB passing chart chunk validation', () => {
  it('every public/data/passing/<qb_id>.json matches PassingChartSchema', () => {
    expect(fs.existsSync(PASSING_DIR)).toBe(true);
    const catalog = passingIndex();
    expect(catalog.length).toBeGreaterThanOrEqual(25);
    for (const qb of catalog) {
      const qbData = readQbPassingFile(qb.player_id);
      const res = PassingChartSchema.safeParse(qbData);
      if (!res.success) {
        throw new Error(`passing/${qb.player_id}.json failed: ${JSON.stringify(res.error.issues)}`);
      }
      expect(res.success).toBe(true);
    }
  });
});

describe('a passing catalog row without a jersey number (NFL_analytics#541)', () => {
  const row = { ...passingIndex()[0], jersey_number: null, headshot_url: null };

  it('passes with the key present as null', () => {
    expect(passingCatalogEntrySchema.safeParse(row).success).toBe(true);
  });

  it.each(['jersey_number', 'headshot_url'])('fails with the %s key dropped', (key) => {
    const dropped = Object.fromEntries(Object.entries(row).filter(([k]) => k !== key));
    expect(passingCatalogEntrySchema.safeParse(dropped).success).toBe(false);
  });
});
