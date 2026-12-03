/**
 * Shared game clock (seconds from tip-off, OT included) and the rotation game
 * panel's ?game=&tab= URL state (NBA_analytics#294, Part 2).
 */
import { describe, expect, it } from 'vitest';
import {
  clockLabel,
  gameLengthSec,
  minuteToSec,
  periodAt,
  periodStartSec,
  scoreAt,
  secToMinute,
  teamMargin,
} from '@/lib/gameClock';
import { gamePanelQuery, parseGamePanelState } from '@/lib/rotationGameUrl';
import type { GameFlowPayload } from '@/lib/gameDetailTypes';
import flowFixture from '../fixtures/game_flow_401909299.json';

const flow = flowFixture as GameFlowPayload;

describe('game clock', () => {
  it('uses 720 s regulation periods and 300 s overtime periods', () => {
    expect(periodStartSec(1)).toBe(0);
    expect(periodStartSec(4)).toBe(2160);
    expect(periodStartSec(5)).toBe(2880);
    expect(periodStartSec(6)).toBe(3180);
    expect(gameLengthSec(4)).toBe(2880);
    expect(gameLengthSec(5)).toBe(3180);
    expect(periodAt(2880)).toBe(4);
    expect(periodAt(2881)).toBe(5);
    expect(clockLabel(2880)).toBe('end of Q4');
    expect(clockLabel(2910)).toBe('OT1 4:30 left');
  });

  it('maps map columns to the end of their minute and back', () => {
    expect(minuteToSec(1)).toBe(60);
    expect(secToMinute(60, 53)).toBe(1);
    expect(secToMinute(61, 53)).toBe(2);
    expect(secToMinute(0, 53)).toBe(1);
    expect(secToMinute(9999, 53)).toBe(53);
    for (let m = 1; m <= 53; m += 1) expect(secToMinute(minuteToSec(m), 53)).toBe(m);
  });

  it('takes the score from the last timeline point at or before the moment', () => {
    expect(scoreAt(flow.timeline, 62)).toMatchObject({ elapsed_sec: 62, home_score: 0, away_score: 2 });
    expect(scoreAt(flow.timeline, 74)).toMatchObject({ elapsed_sec: 62 });
    expect(scoreAt(flow.timeline, 3180)).toMatchObject({ home_score: 125, away_score: 117 });
    expect(teamMargin(-2, true)).toBe(-2);
    expect(teamMargin(-2, false)).toBe(2);
  });
});

describe('game panel URL state', () => {
  const ids = ['401909299', '401909300'];
  it('parses known games and tabs, falling back for bad values', () => {
    expect(parseGamePanelState(new URLSearchParams('game=401909299&tab=box'), ids)).toEqual({ game: '401909299', tab: 'box' });
    expect(parseGamePanelState(new URLSearchParams('game=401909299&tab=nope'), ids)).toEqual({ game: '401909299', tab: 'flow' });
    expect(parseGamePanelState(new URLSearchParams('game=123&tab=model'), ids)).toEqual({ game: null, tab: 'model' });
    expect(parseGamePanelState(null, ids)).toEqual({ game: null, tab: 'flow' });
  });

  it('keeps other params when writing and drops game/tab for the season view', () => {
    expect(gamePanelQuery('?stat=net_rating&min=250', { game: '401909299', tab: 'flow' })).toBe('stat=net_rating&min=250&game=401909299&tab=flow');
    expect(gamePanelQuery('?stat=net_rating&game=401909299&tab=box', { game: null, tab: 'box' })).toBe('stat=net_rating');
  });
});
