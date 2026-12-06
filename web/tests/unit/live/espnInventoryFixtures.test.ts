/**
 * Fixtures captured for the ESPN live-feed field inventory
 * (docs/espn_live_feed_inventory.md, front-office #249).
 *
 * Two things are checked: every block where ESPN puts provider pricing data was
 * removed before the fixture was committed (checked with an allowlist of the
 * keys kept at those levels, so a new ESPN block fails here until reviewed),
 * and the repo's existing parsers read each fixture without error.
 */
import { describe, expect, it } from 'vitest';
import sbPre from '../../fixtures/live/espn_inventory/scoreboard_20261206_pre.json';
import sbFinal from '../../fixtures/live/espn_inventory/scoreboard_20261203_final.json';
import sumPre from '../../fixtures/live/espn_inventory/summary_401873105_pre.json';
import sumFinal from '../../fixtures/live/espn_inventory/summary_401873080_final.json';
import corePlays from '../../fixtures/live/espn_inventory/core_plays_401873080_final.json';
import coreRoster from '../../fixtures/live/espn_inventory/core_roster_401873096_kc_final.json';
import { adaptScoreboard, adaptSummary } from '@/lib/live/espnAdapter';
import { parseCorePlays } from '@/lib/flow/nflArchive';

const keys = (o: unknown) => Object.keys(o as Record<string, unknown>).sort();
const subset = (actual: string[], allowed: string[]) => actual.filter((k) => !allowed.includes(k));

// Keys kept at the levels where the captured payloads carried provider pricing blocks.
const SCOREBOARD_TOP = ['_source', 'events', 'leagues', 'week'];
const SCOREBOARD_COMPETITION = [
  'attendance', 'broadcast', 'broadcasts', 'competitors', 'conferenceCompetition', 'date', 'format', 'geoBroadcasts',
  'id', 'leaders', 'neutralSite', 'notes', 'playByPlayAvailable', 'recent', 'situation', 'startDate', 'status',
  'timeValid', 'type', 'uid', 'venue',
];
const SUMMARY_TOP = [
  '_source', 'boxscore', 'broadcasts', 'drives', 'format', 'gameInfo', 'header', 'injuries', 'lastFiveGames', 'meta',
  'scoringPlays', 'wallclockAvailable', 'winprobability', 'leaders',
];
const HEADER_COMPETITION = [
  'boxscoreAvailable', 'boxscoreMinutes', 'boxscoreSource', 'broadcasts', 'commentaryAvailable', 'competitors',
  'conferenceCompetition', 'date', 'guid', 'id', 'liveAvailable', 'marquee', 'neutralSite', 'onWatchESPN',
  'playByPlaySource', 'recent', 'status', 'uid', 'wallclockAvailable',
];

describe('ESPN inventory fixtures: provider pricing blocks removed', () => {
  it('scoreboards keep only allowlisted top-level and competition keys', () => {
    for (const sb of [sbPre, sbFinal]) {
      expect(subset(keys(sb), SCOREBOARD_TOP)).toEqual([]);
      for (const e of sb.events) for (const c of e.competitions) expect(subset(keys(c), SCOREBOARD_COMPETITION)).toEqual([]);
    }
  });
  it('summaries keep only allowlisted top-level and header competition keys', () => {
    for (const s of [sumPre, sumFinal]) {
      expect(subset(keys(s), SUMMARY_TOP)).toEqual([]);
      for (const c of s.header.competitions) expect(subset(keys(c), HEADER_COMPETITION)).toEqual([]);
    }
  });
  it('every fixture says where it came from', () => {
    for (const f of [sbPre, sbFinal, sumPre, sumFinal, corePlays, coreRoster]) {
      expect(typeof (f as { _source?: unknown })._source).toBe('string');
    }
  });
});

describe('ESPN inventory fixtures: the repo parsers read them', () => {
  it('parses every scoreboard event, pre-game and final', () => {
    const pre = adaptScoreboard(sbPre);
    const fin = adaptScoreboard(sbFinal);
    if (!pre.ok || !fin.ok) throw new Error('scoreboard failed');
    expect(pre.events.length).toBe(12);
    expect(pre.events.every((e) => e.ok && e.game.state === 'pre' && e.game.situation === null)).toBe(true);
    expect(fin.events.every((e) => e.ok && e.game.state === 'post')).toBe(true);
  });
  it('parses the pre-game summary (no drives yet) and the final summary', () => {
    const pre = adaptSummary(sumPre);
    if (!pre.ok) throw new Error(pre.error);
    expect(pre.plays).toEqual([]);
    const fin = adaptSummary(sumFinal);
    if (!fin.ok) throw new Error(fin.error);
    expect(fin.skipped).toBe(0);
    expect(fin.plays.length).toBe(195);
  });
  it('site summary plays carry no athlete participants; the core plays feed names a passer on every pass play', () => {
    const plays = sumFinal.drives.previous.flatMap((d) => d.plays as Record<string, unknown>[]);
    expect(plays.some((p) => 'participants' in p)).toBe(false);
    const core = parseCorePlays(corePlays);
    if (!core.ok) throw new Error(core.error);
    const passTypes = new Set(['Pass Reception', 'Pass Incompletion', 'Passing Touchdown', 'Pass Interception Return']);
    const passIds = corePlays.items.filter((p) => passTypes.has(p.type.text)).map((p) => p.id);
    expect(passIds.length).toBeGreaterThan(0);
    for (const id of passIds) expect(core.byPlay.get(id)?.some((x) => x.role === 'passer')).toBe(true);
  });
});
