import { describe, expect, it } from 'vitest';
import { cardState, FINAL_UNPUBLISHED_LABEL, gradeText, pickFromMargin } from '@/lib/live/cardState';
import type { LiveGame } from '@/lib/live/espnAdapter';

const live = (state: LiveGame['state'], home: number, away: number): LiveGame => ({
  eventId: '1', startTime: '2026-12-05T00:00Z', state, statusName: '', detail: '', period: 4, clockSec: 0,
  displayClock: '0:00', inBreak: false, home: { espnId: '1', abbr: 'ATL', score: home }, away: { espnId: '2', abbr: 'PHI', score: away },
  situation: null, lastPlay: null,
} as LiveGame);
const committed = { home_team: 'ATL', away_team: 'PHI', predicted_winner: 'ATL', is_completed: false };

describe('live card state (front-office#351)', () => {
  it('walks scheduled, live, final-unpublished, published', () => {
    expect(cardState(committed, null).phase).toBe('scheduled');
    expect(cardState(committed, live('pre', 0, 0)).phase).toBe('scheduled');
    expect(cardState(committed, live('in', 50, 48)).phase).toBe('live');
    expect(cardState(committed, live('post', 101, 99))).toEqual({ phase: 'final-unpublished', grade: 'correct' });
    // Once the committed data has the result it takes over completely, whatever ESPN says.
    expect(cardState({ ...committed, is_completed: true }, live('post', 90, 99))).toEqual({ phase: 'published', grade: null });
  });
  it('grades only the committed pick, by home/away position, and never a tie or a missing pick', () => {
    expect(cardState(committed, live('post', 90, 99)).grade).toBe('incorrect');
    expect(cardState({ ...committed, predicted_winner: null }, live('post', 101, 99)).grade).toBeNull();
    expect(cardState(committed, live('post', 99, 99)).grade).toBeNull();
    expect(gradeText('correct')).toBe('Pick correct');
    expect(gradeText(null)).toBeNull();
    expect(FINAL_UNPUBLISHED_LABEL).toBe('Final, not yet in season totals');
  });
  it('reads the committed pick from projected_margin the way refresh_live_results.R does', () => {
    expect(pickFromMargin(3.5, 'ATL', 'PHI')).toBe('ATL');
    expect(pickFromMargin(-0.3, 'ATL', 'PHI')).toBe('PHI');
    expect(pickFromMargin(0, 'ATL', 'PHI')).toBeNull();
    expect(pickFromMargin(null, 'ATL', 'PHI')).toBeNull();
  });
});
