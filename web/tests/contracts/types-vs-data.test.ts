/**
 * Layer 1b — does `lib/types.ts` still tell the truth about the data?
 *
 * `lib/data.ts` reads every dataset with `JSON.parse(...) as T`, which means a
 * declared union in `lib/types.ts` is an unchecked promise, not a constraint.
 * If the R export starts emitting a value outside the union, the compiler stays
 * green and any `switch`/lookup keyed on that union silently falls through.
 *
 * These tests read the union literals straight out of the `lib/types.ts`
 * SOURCE and compare them against the distinct values actually present in
 * `public/data/`, so the declaration and the data cannot drift apart unnoticed.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import { DATASET_FILES, REPO_WEB_ROOT, loadRaw, matchups, media, qbs, standings, teamEpa } from '../helpers/datasets';
import { refreshStateAllowed } from '../helpers/refreshState';

const TYPES_SRC = fs.readFileSync(path.join(REPO_WEB_ROOT, 'lib', 'types.ts'), 'utf-8');

/**
 * Pull the string-literal union declared for `field` out of the types source.
 * e.g. `conference: 'AFC' | 'NFC';` -> both literals.
 */
function declaredUnion(field: string): string[] {
  const re = new RegExp(`^\\s*${field}\\??:\\s*([^;]+);`, 'm');
  const m = TYPES_SRC.match(re);
  if (!m) throw new Error(`could not find a declaration for "${field}" in lib/types.ts`);
  const literals = m[1].match(/'([^']*)'/g);
  if (!literals) throw new Error(`"${field}" in lib/types.ts is not a string-literal union: ${m[1].trim()}`);
  return literals.map((l) => l.slice(1, -1));
}

const distinct = (values: readonly (string | undefined)[]): string[] =>
  Array.from(new Set(values.filter((v): v is string => typeof v === 'string'))).sort();

describe('lib/types.ts string unions cover every value in the data', () => {
  it('VisualMediaItem.category and .type', () => {
    const catDeclared = declaredUnion('category');
    const typeDeclared = declaredUnion('type');
    expect(distinct(media().map((m) => m.category)).filter((v) => !catDeclared.includes(v))).toEqual([]);
    expect(distinct(media().map((m) => m.type)).filter((v) => !typeDeclared.includes(v))).toEqual([]);
  });

  it('conference unions on TeamStanding and TeamEpaProfile', () => {
    const declared = declaredUnion('conference');
    expect(distinct(standings().teams.map((t) => t.conference)).filter((v) => !declared.includes(v))).toEqual([]);
    expect(distinct(teamEpa().map((t) => t.conference)).filter((v) => !declared.includes(v))).toEqual([]);
  });
});

describe('lib/types.ts optional fields reflect real optionality', () => {
  it('QbProfile.is_starter / attempts_2026 are declared optional and are in fact always present', () => {
    // Both are declared `?:` in lib/types.ts. If the export always supplies
    // them, the optional marker forces needless `?? 0` guards at every call
    // site; if it ever stops supplying them, those guards are load-bearing.
    // Either way the suite records which world we are in.
    const rows = qbs();
    const missingStarter = rows.filter((q) => q.is_starter === undefined).length;
    const missingAttempts = rows.filter((q) => q.attempts_2026 === undefined).length;
    expect({ missingStarter, missingAttempts }).toEqual({ missingStarter: 0, missingAttempts: 0 });
  });

  it('MatchupGame completion fields travel together', () => {
    // A game is either fully graded (both scores + winner + correctness) or
    // carries none of them. A half-populated row would make MatchupCard render
    // a score box with a blank in it. A tie carries both scores and nothing else;
    // the next test pins that.
    const broken = matchups().matchups.filter((m) => {
      if (m.is_completed && m.home_score != null && m.home_score === m.away_score) return false;
      const graded = [m.home_score, m.away_score, m.actual_winner, m.prediction_correct];
      const present = graded.filter((k) => k !== undefined && k !== null).length;
      return present !== 0 && present !== graded.length;
    });
    expect(
      broken.map((m) => m.game_id),
      'these games are partially graded — MatchupCard would render blank scores',
    ).toEqual([]);
  });

  it('a tied game is ungraded: no winner and no correctness (NFL_analytics#460)', () => {
    // The committed payload still grades the week 5 tie until the first full publish after
    // that fix, so CI excuses that one row. The publish gate never sets the allowance.
    // Delete the exception once a rebuilt payload is on main.
    const excused = (id: string) => refreshStateAllowed() && id === '2026_05_NYG_WAS';
    const graded = matchups().matchups
      .filter((m) => m.is_completed && m.home_score != null && m.home_score === m.away_score)
      .filter((m) => (m.actual_winner ?? null) !== null || (m.prediction_correct ?? null) !== null)
      .map((m) => m.game_id)
      .filter((id) => !excused(id));
    expect(graded, 'ties published with a winner or a grade').toEqual([]);
  });

  it('is_completed agrees with whether the score fields are populated', () => {
    const offenders = matchups().matchups
      .filter((m) => Boolean(m.is_completed) !== (m.home_score !== null && m.home_score !== undefined))
      .map((m) => `${m.game_id}: is_completed=${m.is_completed} but home_score=${m.home_score}`);
    expect(offenders.slice(0, 10)).toEqual([]);
  });

  it('ungraded games use null, which lib/types.ts does not admit', () => {
    // This records the single most load-bearing type inaccuracy in the app:
    // `home_score?: number` says the field is `number | undefined`, but the
    // export ships `null`. Every consumer in components/ currently guards with
    // `is_completed` or `=== true`, so nothing renders wrong today — but a
    // future `if (m.home_score !== undefined)` check would be silently true
    // for all 180 unplayed games.
    //
    // Fix: widen lib/types.ts to `home_score?: number | null` (and the same
    // for away_score / actual_winner / prediction_correct), then delete this
    // test's expectation that nulls are present.
    const ungraded = matchups().matchups.filter((m) => !m.is_completed);
    expect(ungraded.length, 'no ungraded games in the dataset to inspect').toBeGreaterThan(0);

    const declaresNull = /home_score\?:[^;]*\bnull\b/.test(TYPES_SRC);
    const shipsNull = ungraded.every((m) => m.home_score === null);

    expect(
      !shipsNull || declaresNull,
      shipsNull
        ? 'matchups_current_week.json ships null scores for ungraded games, but lib/types.ts ' +
          'declares `home_score?: number` (no null). Widen the type.'
        : 'lib/types.ts now admits null but the data no longer ships it — tighten the type back.',
    ).toBe(true);
  });
});

function extractInterfaceFields(name: string): { all: Set<string>; optional: Set<string> } {
  const m = new RegExp(`export interface ${name}\\s*\\{`).exec(TYPES_SRC);
  if (!m) throw new Error(`Interface ${name} not found in lib/types.ts`);
  let depth = 1;
  let i = m.index + m[0].length;
  let top = '';
  while (i < TYPES_SRC.length && depth > 0) {
    const ch = TYPES_SRC[i];
    if (ch === '{') depth++;
    else if (ch === '}') depth--;
    else if (depth === 1) top += ch;
    i++;
  }
  const all = new Set<string>();
  const optional = new Set<string>();
  for (const line of top.split('\n')) {
    const t = line.trim();
    if (!t || t.startsWith('//') || t.startsWith('/*') || t.startsWith('*')) continue;
    const f = t.match(/^([A-Za-z0-9_]+)(\?)?\s*:/);
    if (f) {
      all.add(f[1]);
      if (f[2]) optional.add(f[1]);
    }
  }
  return { all, optional };
}

const keysOf = (rows: Record<string, unknown>[]) => {
  const s = new Set<string>();
  for (const r of rows) for (const k of Object.keys(r)) s.add(k);
  return s;
};

interface ParityCase {
  file: (typeof DATASET_FILES)[keyof typeof DATASET_FILES];
  iface: string;
  pick?: (json: unknown) => Record<string, unknown>[];
}

const parityCases: ParityCase[] = [
  { file: 'standings_projections.json', iface: 'StandingsDataset', pick: (j) => [j as Record<string, unknown>] },
  { file: 'standings_projections.json', iface: 'TeamStanding', pick: (j) => (j as { teams: Record<string, unknown>[] }).teams },
  { file: 'matchups_current_week.json', iface: 'MatchupsDataset', pick: (j) => [j as Record<string, unknown>] },
  { file: 'matchups_current_week.json', iface: 'MatchupGame', pick: (j) => (j as { matchups: Record<string, unknown>[] }).matchups },
  { file: 'team_epa_profiles.json', iface: 'TeamEpaProfile' },
  { file: 'playoff_picture.json', iface: 'PlayoffDataset', pick: (j) => [j as Record<string, unknown>] },
  { file: 'playoff_picture.json', iface: 'PlayoffSeed', pick: (j) => (j as { afc_seeds: Record<string, unknown>[] }).afc_seeds },
  { file: 'playoff_picture.json', iface: 'PlayoffBubbleTeam', pick: (j) => (j as { afc_bubble: Record<string, unknown>[] }).afc_bubble },
  { file: 'player_qb_profiles.json', iface: 'QbProfile' },
  { file: 'model_diagnostics.json', iface: 'DiagnosticsDataset', pick: (j) => [j as Record<string, unknown>] },
  { file: 'model_diagnostics.json', iface: 'CalibrationBin', pick: (j) => (j as { calibration_curve: Record<string, unknown>[] }).calibration_curve },
  { file: 'visual_media_index.json', iface: 'VisualMediaItem' },
  { file: 'coaching_profiles.json', iface: 'CoachingDataset', pick: (j) => [j as Record<string, unknown>] },
  { file: 'coaching_profiles.json', iface: 'CoachProfile', pick: (j) => (j as { teams: Record<string, unknown>[] }).teams },
  { file: 'coaching_profiles.json', iface: 'CoachingMinSampleRule', pick: (j) => (j as { min_sample_rules: Record<string, unknown>[] }).min_sample_rules },
  { file: 'coaching_profiles.json', iface: 'CoachingFigure', pick: (j) => (j as { teams: Record<string, unknown>[] }).teams.map((t) => t.fourth_down_go_rate as Record<string, unknown>) },
  { file: 'salary_cap_profiles.json', iface: 'SalaryCapDataset', pick: (j) => [j as Record<string, unknown>] },
  { file: 'salary_cap_profiles.json', iface: 'TeamCapProfile', pick: (j) => (j as { teams: Record<string, unknown>[] }).teams },
  { file: 'salary_cap_profiles.json', iface: 'LeagueTopContract', pick: (j) => (j as { top_league_contracts: Record<string, unknown>[] }).top_league_contracts },
  { file: 'passing_index.json', iface: 'PassingCatalogEntry' },
];

describe('TypeScript interface vs JSON payload key parity', () => {
  it.each(parityCases)('$iface (lib/types.ts) matches keys in $file', ({ file, iface, pick }) => {
    const { all, optional } = extractInterfaceFields(iface);
    const json = loadRaw(file);
    const rows = pick ? pick(json) : (json as Record<string, unknown>[]);
    if (rows.length === 0) return;
    const jsonKeys = keysOf(rows);

    const missingInJson = [...all].filter((f) => !optional.has(f) && !jsonKeys.has(f));
    const undocumented = [...jsonKeys].filter((k) => !all.has(k));

    expect(missingInJson, `${iface} declares required fields absent from ${file}: ${missingInJson.join(', ')}`).toEqual([]);
    expect(undocumented, `${file} ships keys not declared on ${iface} in lib/types.ts: ${undocumented.join(', ')}`).toEqual([]);
  });
});
