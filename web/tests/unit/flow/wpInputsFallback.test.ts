/**
 * Logged-prediction fallback for the flow archive's win-probability inputs (NBA_analytics#386):
 * the current slate wins; a game the slate has no usable row for takes the pre-game prediction
 * logged for it (flow/_predictions.json); a game with neither gets null.
 */
import { describe, expect, it } from 'vitest';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { loadWpContext, parseWpContext, wpInputsFor } from '@/lib/flow/wpInputs';
import { pregameMargin } from '@/components/fo-shared/live/wp/nbaLiveWp';

const DATA_DIR = path.resolve(import.meta.dirname, '../../../public/data');
const lp = { win_probability: { margin_sigma: 12, points_per_possession: 1.1, offensive_rebound_rate: 0.3 } };
const ID = '401909088';
const logged = (margin: number | null, prob: number | null, id = ID) => ({
  predictions: [{ game_id: id, predicted_margin: margin, predicted_home_win_prob: prob, logged_at: '2026-10-18T02:38:27Z' }],
});

describe('wpInputsFor: logged-prediction fallback', () => {
  it('uses the logged prediction when the slate has no entry for the game', () => {
    const wp = wpInputsFor(parseWpContext(lp, { matchups: [] }, logged(-2.5, null)), ID);
    expect(wp).toMatchObject({ margin: -2.5, sigma: 12, source: 'prediction_log' });
    expect(wp!.possession).toEqual({ pointsPerPossession: 1.1, offensiveReboundRate: 0.3 });
  });

  it('derives the margin from a logged probability alone, as for a slate row', () => {
    const wp = wpInputsFor(parseWpContext(lp, { matchups: [] }, logged(null, 0.416)), ID);
    expect(wp!.margin).toBe(pregameMargin({ predicted_margin: null, predicted_home_win_prob: 0.416 }, 12)!.margin);
    expect(wp!.margin).toBeLessThan(0);
  });

  it('falls back when the slate row has no projection', () => {
    const slate = { matchups: [{ game_id: ID, has_projection: false, predicted_margin: null, predicted_home_win_prob: null }] };
    expect(wpInputsFor(parseWpContext(lp, slate, logged(4, null)), ID)).toMatchObject({ margin: 4, source: 'prediction_log' });
  });

  it('the current slate wins over the logged prediction', () => {
    const slate = { matchups: [{ game_id: ID, has_projection: true, predicted_margin: 3, predicted_home_win_prob: null }] };
    expect(wpInputsFor(parseWpContext(lp, slate, logged(-7, null)), ID)).toMatchObject({ margin: 3, source: 'slate' });
  });

  it('returns null when neither the slate nor the log has the game (never a substitute)', () => {
    expect(wpInputsFor(parseWpContext(lp, { matchups: [] }, logged(-2.5, null, '401909999')), ID)).toBeNull();
    expect(wpInputsFor(parseWpContext(lp, { matchups: [] }, logged(null, null)), ID)).toBeNull();
    expect(wpInputsFor(parseWpContext(lp, { matchups: [] }), ID)).toBeNull();
  });

  it('loads the published flow/_predictions.json when present', () => {
    const file = path.join(DATA_DIR, 'flow', '_predictions.json');
    const ctx = loadWpContext(DATA_DIR);
    expect(ctx).not.toBeNull();
    if (!existsSync(file)) return;
    const raw = JSON.parse(readFileSync(file, 'utf8')) as { count: number; predictions: unknown[] };
    expect(ctx!.logged.size).toBe(raw.count);
    expect(raw.predictions).toHaveLength(raw.count);
  });
});
