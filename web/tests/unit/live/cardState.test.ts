import { describe, expect, it } from 'vitest';
import { cardState, committedPick, FINAL_UNPUBLISHED_LABEL, gradeText } from '@/lib/live/cardState';
import { adaptScoreboard, scoreboardDates, scoreboardUrl } from '@/lib/live/espnAdapter';
import type { LiveGame } from '@/lib/live/espnAdapter';

const live = (state: LiveGame['state'], home: number, away: number): LiveGame => ({
  eventId: '1', startTime: '2026-07-16T23:00Z', state, statusName: '', detail: '', period: 4, clockSec: 0,
  displayClock: '0:00', inBreak: false, home: { espnId: '1', abbr: 'DAL', score: home }, away: { espnId: '2', abbr: 'NY', score: away },
});
const committed = { home_team: 'DAL', away_team: 'NY', predicted_winner: 'DAL', is_completed: false };

describe('live card state (front-office#351)', () => {
  it('walks scheduled, live, final-unpublished, published', () => {
    expect(cardState(committed, null).phase).toBe('scheduled');
    expect(cardState(committed, live('pre', 0, 0)).phase).toBe('scheduled');
    expect(cardState(committed, live('in', 50, 48)).phase).toBe('live');
    expect(cardState(committed, live('post', 81, 79))).toEqual({ phase: 'final-unpublished', grade: 'correct' });
    // Once the committed data has the result it takes over completely, whatever ESPN says.
    expect(cardState({ ...committed, is_completed: true }, live('post', 70, 79))).toEqual({ phase: 'published', grade: null });
  });

  it('grades only the committed pick, by home/away position, and never a tie or a missing pick', () => {
    expect(cardState(committed, live('post', 70, 79)).grade).toBe('incorrect');
    expect(cardState({ ...committed, predicted_winner: null }, live('post', 81, 79)).grade).toBeNull();
    expect(cardState(committed, live('post', 79, 79)).grade).toBeNull();
    expect(gradeText('correct')).toBe('Pick correct');
    expect(gradeText('incorrect')).toBe('Pick incorrect');
    expect(gradeText(null)).toBeNull();
    expect(FINAL_UNPUBLISHED_LABEL).toBe('Final, not yet in season totals');
  });
});

describe('committedPick follows refresh_live_results.R can_grade', () => {
  it('grades a logged prediction', () => {
    expect(committedPick({ predicted_winner: 'NY', has_logged_prediction: true, projection_basis: 'logged_model' })).toBe('NY');
    expect(committedPick({ predicted_winner: 'NY', has_logged_prediction: false, projection_basis: 'logged_model_prob_only' })).toBe('NY');
  });
  it('never grades a team_rating_differential projection or a missing pick', () => {
    expect(committedPick({ predicted_winner: 'NY', has_logged_prediction: false, projection_basis: 'team_rating_differential' })).toBeNull();
    expect(committedPick({ predicted_winner: 'NY', has_logged_prediction: true, projection_basis: 'team_rating_differential' })).toBeNull();
    expect(committedPick({ predicted_winner: null, has_logged_prediction: true, projection_basis: 'logged_model' })).toBeNull();
    expect(committedPick({ predicted_winner: '', has_logged_prediction: true, projection_basis: null })).toBeNull();
  });
});

describe('WNBA scoreboard adapter (front-office#351)', () => {
  it('builds the basketball/wnba scoreboard URL', () => {
    expect(scoreboardUrl('https://site.api.espn.com', '20260716')).toBe(
      'https://site.api.espn.com/apis/site/v2/sports/basketball/wnba/scoreboard?dates=20260716',
    );
  });

  it('reads only state, period, clock, score and status detail, and drops everything else', () => {
    const sb = adaptScoreboard({
      events: [
        {
          id: '401857072',
          date: '2026-07-16T23:30Z',
          status: { clock: 300, displayClock: '5:00', period: 2, type: { name: 'STATUS_IN_PROGRESS', state: 'in', completed: false, shortDetail: '5:00 - 2nd' } },
          competitions: [{ odds: [{ details: 'x' }], competitors: [
            { homeAway: 'home', score: '40', team: { id: '3', abbreviation: 'DAL' } },
            { homeAway: 'away', score: '38', team: { id: '9', abbreviation: 'NY' } },
          ] }],
        },
        { id: 'bad', date: 'x', status: {}, competitions: [] },
      ],
    });
    expect(sb.ok).toBe(true);
    if (!sb.ok) return;
    expect(sb.events[1].ok).toBe(false);
    const ev = sb.events[0];
    expect(ev.ok).toBe(true);
    if (!ev.ok) return;
    expect(ev.game).toEqual({
      eventId: '401857072', startTime: '2026-07-16T23:30Z', state: 'in', statusName: 'STATUS_IN_PROGRESS', detail: '5:00 - 2nd',
      period: 2, clockSec: 300, displayClock: '5:00', inBreak: false,
      home: { espnId: '3', abbr: 'DAL', score: 40 }, away: { espnId: '9', abbr: 'NY', score: 38 },
    });
    expect(JSON.stringify(ev.game)).not.toMatch(/odds/);
  });

  it('rejects a payload without an events list', () => {
    expect(adaptScoreboard({}).ok).toBe(false);
  });

  it('asks only for last night before 06:00 ET', () => {
    expect(scoreboardDates(new Date('2026-07-17T07:00:00Z'))).toEqual(['20260716']); // 03:00 ET
    expect(scoreboardDates(new Date('2026-07-16T23:00:00Z'))).toEqual(['20260716']);
    expect(scoreboardDates(new Date('2026-12-05T06:30:00Z'))).toEqual(['20261204']); // 01:30 ET
    expect(scoreboardDates(new Date('2026-12-15T10:59:00Z'))).toEqual(['20261214']); // 05:59 ET
    expect(scoreboardDates(new Date('2026-12-15T11:00:00Z'))).toEqual(['20261215']); // 06:00 ET
    expect(scoreboardDates(new Date('2026-12-05T01:30:00Z'))).toEqual(['20261204']); // 20:30 ET Dec 4
  });
});
