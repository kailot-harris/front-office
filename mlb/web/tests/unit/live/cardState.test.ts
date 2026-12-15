import { describe, expect, it } from 'vitest';
import {
  cardState,
  committedPick,
  FINAL_UNPUBLISHED_LABEL,
  gradeText,
  isVoidStatus,
  matchLiveGames,
} from '@/lib/live/cardState';
import {
  adaptScoreboard,
  basesLabel,
  canonicalAbbr,
  inningLabel,
  outsLabel,
  parseHalf,
  scoreboardDates,
  scoreboardUrl,
  tyingRunOnBaseOrAtBat,
  type LiveGame,
} from '@/lib/live/espnAdapter';
import fixture from '../../fixtures/mlb-scoreboard-20261030.json';

const live = (state: LiveGame['state'], home: number, away: number, completed = state === 'post'): LiveGame => ({
  eventId: '1',
  startTime: '2026-10-31T00:08Z',
  state,
  completed,
  statusName: '',
  statusDescription: '',
  detail: '',
  inning: 9,
  half: null,
  outs: null,
  bases: null,
  lastPlay: null,
  home: { espnId: '8', abbr: 'MIL', score: home },
  away: { espnId: '30', abbr: 'TB', score: away },
});
const committed = { home_team: 'MIL', away_team: 'TB', predicted_winner: 'MIL', is_completed: false };

describe('MLB live card state (front-office#351)', () => {
  it('walks scheduled, live, final-unpublished, published', () => {
    expect(cardState(committed, null).phase).toBe('scheduled');
    expect(cardState(committed, live('pre', 0, 0)).phase).toBe('scheduled');
    expect(cardState(committed, live('in', 2, 3)).phase).toBe('live');
    expect(cardState(committed, live('post', 4, 3))).toEqual({ phase: 'final-unpublished', grade: 'correct' });
    // Once the committed data has the result it takes over completely, whatever ESPN says.
    expect(cardState({ ...committed, is_completed: true }, live('post', 3, 4))).toEqual({ phase: 'published', grade: null });
  });

  it('grades only the committed pick, and never a tie, a missing pick or an uncompleted game', () => {
    expect(cardState(committed, live('post', 3, 4)).grade).toBe('incorrect');
    expect(cardState({ ...committed, predicted_winner: null }, live('post', 4, 3))).toEqual({ phase: 'final-unpublished', grade: null });
    expect(cardState(committed, live('post', 3, 3)).grade).toBeNull();
    // ESPN marks a postponed game 'post' but not completed: no final, published data only.
    expect(cardState(committed, live('post', 0, 0, false))).toEqual({ phase: 'scheduled', grade: null });
    expect(gradeText('correct')).toBe('Pick correct');
    expect(gradeText('incorrect')).toBe('Pick incorrect');
    expect(gradeText(null)).toBeNull();
    expect(FINAL_UNPUBLISHED_LABEL).toBe('Final, not yet in season totals');
  });
});

describe('committedPick follows refresh_live_results.R (ld_predicted_winner on the committed home_win_prob)', () => {
  it('picks the side the committed probability favours', () => {
    expect(committedPick({ home_team: 'MIL', away_team: 'TB', home_win_prob: 0.5737 })).toBe('MIL');
    expect(committedPick({ home_team: 'MIL', away_team: 'TB', home_win_prob: 0.4687 })).toBe('TB');
  });
  it('has no pick at exactly 0.5 or without a committed probability', () => {
    expect(committedPick({ home_team: 'MIL', away_team: 'TB', home_win_prob: 0.5 })).toBeNull();
    expect(committedPick({ home_team: 'MIL', away_team: 'TB', home_win_prob: null })).toBeNull();
    expect(committedPick({ home_team: 'MIL', away_team: 'TB' })).toBeNull();
  });
  it('treats postponed, cancelled and suspended games as void', () => {
    expect(isVoidStatus('Postponed')).toBe(true);
    expect(isVoidStatus('Cancelled')).toBe(true);
    expect(isVoidStatus('Suspended: Rain')).toBe(true);
    expect(isVoidStatus('Scheduled')).toBe(false);
  });
});

describe('matching ESPN games to committed game_pk rows', () => {
  const tracked = [{ game_id: '849801', game_date: '2026-10-30', home_team: 'MIL', away_team: 'TB' }];
  it('matches by scoreboard date and teams', () => {
    expect(matchLiveGames(tracked, [{ date: '2026-10-30', game: live('in', 2, 3) }])['849801']?.home.score).toBe(2);
    expect(matchLiveGames(tracked, [{ date: '2026-10-31', game: live('in', 2, 3) }])).toEqual({});
  });
  it('leaves a doubleheader unmatched rather than guess which game is which', () => {
    const a = { ...live('in', 1, 0), eventId: 'a' };
    const b = { ...live('pre', 0, 0), eventId: 'b' };
    expect(matchLiveGames(tracked, [{ date: '2026-10-30', game: a }, { date: '2026-10-30', game: b }])).toEqual({});
    const two = [...tracked, { ...tracked[0], game_id: '849802' }];
    expect(matchLiveGames(two, [{ date: '2026-10-30', game: a }])).toEqual({});
  });
});

describe('MLB scoreboard adapter (front-office#351)', () => {
  it('builds the baseball/mlb scoreboard URL', () => {
    expect(scoreboardUrl('https://site.api.espn.com', '20261030')).toBe(
      'https://site.api.espn.com/apis/site/v2/sports/baseball/mlb/scoreboard?dates=20261030',
    );
  });

  it('reads inning, half, outs, runners and last play from the recorded live fixture, and drops everything else', () => {
    const sb = adaptScoreboard(fixture.in);
    expect(sb.ok).toBe(true);
    if (!sb.ok) return;
    const ev = sb.events[0];
    expect(ev.ok).toBe(true);
    if (!ev.ok) return;
    expect(ev.game).toEqual({
      eventId: '401999001',
      startTime: '2026-10-31T00:08Z',
      state: 'in',
      completed: false,
      statusName: 'STATUS_IN_PROGRESS',
      statusDescription: 'In Progress',
      detail: 'Bot 7th',
      inning: 7,
      half: 'bottom',
      outs: 1,
      bases: { first: true, second: false, third: true },
      lastPlay: 'Single to right field, runner to third.',
      home: { espnId: '8', abbr: 'MIL', score: 2 },
      away: { espnId: '30', abbr: 'TB', score: 3 },
    });
    expect(JSON.stringify(ev.game)).not.toMatch(/balls|strikes|displayName/);
    expect(inningLabel(ev.game)).toBe('Bottom 7th');
    expect(outsLabel(ev.game.outs)).toBe('1 out');
    expect(basesLabel(ev.game.bases)).toBe('Runners on 1st and 3rd');
    expect(tyingRunOnBaseOrAtBat(ev.game)).toBe(true);
  });

  it('reads the final and the scheduled game from the fixture', () => {
    const post = adaptScoreboard(fixture.post);
    const pre = adaptScoreboard(fixture.pre);
    if (!post.ok || !pre.ok || !post.events[0].ok || !pre.events[0].ok) throw new Error('fixture failed to parse');
    expect(post.events[0].game).toMatchObject({ state: 'post', completed: true, detail: 'Final', outs: null, lastPlay: null });
    expect(pre.events[0].game).toMatchObject({ state: 'pre', inning: 0, half: null, home: { score: 0 }, away: { score: 0 } });
  });

  it('drops extra fields such as odds and rejects a bad event or payload', () => {
    const raw = JSON.parse(JSON.stringify(fixture.in));
    raw.events[0].competitions[0].odds = [{ details: 'x' }];
    raw.events.push({ id: 'bad', date: 'x', status: {}, competitions: [] });
    const sb = adaptScoreboard(raw);
    if (!sb.ok) throw new Error('should parse');
    expect(JSON.stringify(sb.events[0])).not.toMatch(/odds/);
    expect(sb.events[1].ok).toBe(false);
    expect(adaptScoreboard({}).ok).toBe(false);
  });

  it('parses halves and maps ESPN abbreviations to the site codes', () => {
    expect(parseHalf('Top 1st')).toBe('top');
    expect(parseHalf('Bot 9th')).toBe('bottom');
    expect(parseHalf('Mid 5th')).toBe('middle');
    expect(parseHalf('End 8th')).toBe('end');
    expect(parseHalf('Rain Delay')).toBeNull();
    expect(inningLabel({ inning: 11, half: 'top' })).toBe('Top 11th');
    expect(inningLabel({ inning: 2, half: 'end' })).toBe('End 2nd');
    expect(outsLabel(0)).toBe('0 outs');
    expect(basesLabel({ first: false, second: false, third: false })).toBe('Bases empty');
    expect(basesLabel({ first: true, second: true, third: true })).toBe('Bases loaded');
    expect(canonicalAbbr('OAK')).toBe('ATH');
    expect(canonicalAbbr('chw')).toBe('CHW');
  });

  it('asks only for last night before 06:00 ET, and for today from 06:00 ET', () => {
    expect(scoreboardDates(new Date('2026-12-05T06:30:00Z'))).toEqual(['20261204']); // 01:30 ET
    expect(scoreboardDates(new Date('2026-12-15T10:59:00Z'))).toEqual(['20261214']); // 05:59 ET
    expect(scoreboardDates(new Date('2026-12-15T11:00:00Z'))).toEqual(['20261215']); // 06:00 ET
    expect(scoreboardDates(new Date('2026-12-05T01:30:00Z'))).toEqual(['20261204']); // 20:30 ET
    expect(scoreboardDates(new Date('2026-10-31T07:00:00Z'))).toEqual(['20261030']); // 03:00 ET (EDT)
    expect(scoreboardDates(new Date('2026-10-31T00:08:00Z'))).toEqual(['20261030']);
  });
});
