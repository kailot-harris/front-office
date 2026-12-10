/**
 * TypeScript-R parity, injury adjustment, excitement index, and model
 * accountability unit tests (NBA_analytics#352 & #353).
 */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import {
  computeInjuryAdjustment,
  isEoqHeave,
  isIntentionalFoul,
  liveHomeWp,
  type GamePhase,
  type LivePlayerValues,
} from '@/components/fo-shared/live/wp/nbaLiveWp';
import { adaptInjuries } from '@/lib/live/espnAdapter';
import { computeExcitementIndex } from '@/lib/live/excitement';
import { computeAccountability, type AccountabilityGameInput } from '@/lib/live/accountability';

interface ParityCase {
  id: string;
  state: GamePhase;
  lead: number;
  period: number;
  clock_sec: number;
  margin: number;
  possession_points: number;
  injury_adj: number;
  play_text?: string;
  play_type?: string;
  expected_wp: number;
  expected_eoq_heave: boolean;
  expected_intentional_foul: boolean;
}

const PARITY_FIXTURE = JSON.parse(
  fs.readFileSync(path.join(process.cwd(), '..', 'tests', 'fixtures', 'live', 'wp_parity_cases.json'), 'utf8'),
) as { sigma: number; cases: ParityCase[] };

describe('TS-R live win probability parity (#352)', () => {
  it.each(PARITY_FIXTURE.cases)(
    'matches R/live_wp.R within 0.005 for $id',
    (c) => {
      const wp = liveHomeWp({
        state: c.state,
        lead: c.lead,
        period: c.period,
        clockSec: c.clock_sec,
        margin: c.margin,
        sigma: PARITY_FIXTURE.sigma,
        possessionPoints: c.possession_points,
        injuryAdj: c.injury_adj,
      });
      expect(wp).not.toBeNull();
      expect(Math.abs(wp! - c.expected_wp)).toBeLessThan(0.005);
      expect(Math.abs(wp! - c.expected_wp)).toBeLessThan(1e-4);
      expect(isEoqHeave(c.period, c.clock_sec, c.play_text ?? '')).toBe(c.expected_eoq_heave);
      expect(isIntentionalFoul(c.period, c.clock_sec, c.lead, c.play_text ?? '', c.play_type ?? '')).toBe(
        c.expected_intentional_foul,
      );
    },
  );

  it('computes net home injury adjustment from whitelisted ESPN injury statuses', () => {
    const rawInjuries = [
      {
        team: { id: '25' },
        injuries: [
          { status: 'Out', athlete: { id: '4278073', displayName: 'Shai Gilgeous-Alexander' }, extraMarketField: 'dropped' },
          { status: 'Day-To-Day', athlete: { id: '4433255', displayName: 'Chet Holmgren' } },
        ],
      },
      {
        team: { id: '2' },
        injuries: [
          { status: 'Ruled Out', athlete: { id: '4065648', displayName: 'Jayson Tatum' } },
        ],
      },
    ];
    const adapted = adaptInjuries(rawInjuries);
    expect(adapted).toHaveLength(3);
    expect('extraMarketField' in adapted[0]).toBe(false);

    const pv: LivePlayerValues = {
      replacement_rapm: -1.1,
      attenuation: 0.75,
      n_players: 2,
      by_athlete_id: {
        '4278073': { name: 'Shai Gilgeous-Alexander', team: 'OKC', mpg: 34.5, impact_pts: 4.1 },
        '4065648': { name: 'Jayson Tatum', team: 'BOS', mpg: 36.0, impact_pts: 3.3 },
      },
    };
    const adj = computeInjuryAdjustment(adapted, pv, '25', '2');
    // Home (25) lost 4.1, Away (2) lost 3.3 -> net home shift -0.8; Day-To-Day ignored
    expect(adj.homeDeltaPts).toBe(4.1);
    expect(adj.awayDeltaPts).toBe(3.3);
    expect(adj.netHomeAdj).toBe(-0.8);
    expect(adj.playersOut).toHaveLength(2);
  });
});

describe('Excitement index (#353)', () => {
  it('scores routine wire-to-wire games low and seesaw thrillers high', () => {
    expect(computeExcitementIndex([{ y: 0.5 }])).toBeNull();
    const routine = computeExcitementIndex([{ y: 0.65 }, { y: 0.75 }, { y: 0.88 }, { y: 0.96 }, { y: 1.0 }]);
    expect(routine).not.toBeNull();
    expect(routine!.tier).toBe('Routine');
    expect(routine!.leadChanges).toBe(0);

    const thriller = computeExcitementIndex([
      { y: 0.52 },
      { y: 0.25 },
      { y: 0.68 },
      { y: 0.30 },
      { y: 0.82 },
      { y: 0.40 },
      { y: 0.91 },
      { y: 0.35 },
      { y: 1.0 },
    ]);
    expect(thriller).not.toBeNull();
    expect(thriller!.score).toBeGreaterThanOrEqual(8.5);
    expect(thriller!.tier).toBe('Instant classic');
    expect(thriller!.leadChanges).toBe(8);
  });
});

describe('Model accountability (#353)', () => {
  it('counts only logged completed games since start date and computes Brier & biggest upset', () => {
    const games: AccountabilityGameInput[] = [
      // Before start date -> excluded
      {
        game_id: '1', game_date: '2026-12-03', home_team: 'NYK', away_team: 'BOS',
        is_completed: true, projection_basis: 'logged_model_margin',
        predicted_winner: 'NYK', predicted_home_win_prob: 0.65, actual_winner: 'NYK', prediction_correct: true,
      },
      // Unlogged ensemble -> excluded
      {
        game_id: '2', game_date: '2026-12-04', home_team: 'LAL', away_team: 'GSW',
        is_completed: true, projection_basis: 'primary_ensemble',
        predicted_winner: 'LAL', predicted_home_win_prob: 0.60, actual_winner: 'LAL', prediction_correct: true,
      },
      // Logged correct
      {
        game_id: '3', game_date: '2026-12-04', home_team: 'OKC', away_team: 'DEN',
        is_completed: true, projection_basis: 'logged_model_margin',
        predicted_winner: 'OKC', predicted_home_win_prob: 0.70, actual_winner: 'OKC', prediction_correct: true,
      },
      // Logged upset (away won at 25% pre-game)
      {
        game_id: '4', game_date: '2026-12-05', home_team: 'CLE', away_team: 'MIA',
        is_completed: true, projection_basis: 'margin_from_logged_win_prob',
        predicted_winner: 'CLE', predicted_home_win_prob: 0.75, actual_winner: 'MIA', prediction_correct: false,
      },
    ];
    const summary = computeAccountability(games, '2026-12-04');
    expect(summary.graded).toBe(2);
    expect(summary.correct).toBe(1);
    expect(summary.accuracyPct).toBe(50.0);
    // Brier = ((0.7 - 1)^2 + (0.75 - 0)^2) / 2 = (0.09 + 0.5625) / 2 = 0.32625 -> 0.3263
    expect(summary.brierScore).toBeCloseTo(0.3263, 4);
    expect(summary.upsetCount).toBe(1);
    expect(summary.biggestUpset?.winner).toBe('MIA');
    expect(summary.biggestUpset?.magnitude).toBeCloseTo(0.25, 3);
  });
});
