/**
 * Source credits (NFL_analytics#450): every place that shows a figure built from a
 * third-party table names where it came from. Each check fails when its credit is absent.
 */
import React, { createElement } from 'react';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { renderToStaticMarkup } from 'react-dom/server';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { LeagueLeadersPanel, LeaderCardView } from '../../components/LeagueLeadersPanel';
import { LeaderSources } from '../../components/LeaderSources';
import { BoxScoreTab, useBoxScoreState } from '../../components/gameDetail/BoxScoreTab';
import GalleryClient from '../../components/GalleryClient';
import { PlayerPanelBody } from '../../components/playerDetail/PlayerPanel';
import { PLAYER_PAYLOADS, buildPlayerDetail, type PlayerPayloads } from '../../components/playerDetail/playerDetailData';
import TeamPage from '../../app/teams/[team]/page';
import { DATA_SOURCES, leaderCardSource, leaderSourceParts, uniqueSourceParts } from '../../lib/dataStamp';
import { getTeamCodes, getTeamPageData } from '../../lib/teamPageData';
import * as siteData from '../../lib/data';
import type { LeaderCard, PlayerLeadersPayload } from '../../lib/playerLeadersTypes';
import type { NflGameDetailPayload } from '../../lib/gameDetailTypes';
import type { MatchupGame, VisualMediaItem } from '../../lib/types';
import { loadRaw } from '../helpers/datasets';

const PFR = 'Pro Football Reference via nflverse';
const LEADERS = loadRaw('player_leaders.json') as PlayerLeadersPayload;
const WEB = path.resolve(import.meta.dirname, '..', '..');
const src = (...p: string[]) => readFileSync(path.join(WEB, ...p), 'utf8').replace(/\r\n/g, '\n');
const cardOf = (key: string) => LEADERS.cards.find((c) => c.key === key) as LeaderCard;

describe('DATA_SOURCES wording', () => {
  it('names Pro Football Reference via nflverse where its tables are shown', () => {
    expect(DATA_SOURCES.pfr).toBe(PFR);
    for (const k of ['players', 'defense', 'gallery'] as const) expect(DATA_SOURCES[k]).toContain(PFR);
  });
  it('uses the exact credit strings for FTN and Next Gen Stats', () => {
    expect(DATA_SOURCES.nflverseFtn).toBe('nflverse play-by-play; FTN Data via nflverse');
    expect(DATA_SOURCES.nflverseNgs).toBe('nflverse play-by-play; NFL NextGenStats via nflverse');
  });
});

describe('leaderCardSource', () => {
  it('turns each published card source into a reader-facing credit', () => {
    expect(leaderCardSource(cardOf('pass_epa').source)).toBe('nflverse play-by-play');
    expect(leaderCardSource(cardOf('sacks').source)).toBe('nflverse player stats');
    expect(leaderCardSource(cardOf('pressures').source)).toBe(PFR);
    expect(leaderCardSource(cardOf('rush_yac').source)).toBe(`${PFR}; nflverse play-by-play`);
    // Games played come from the snap-count table, which Pro Football Reference compiles.
    expect(leaderCardSource(cardOf('rush_ypg').source)).toBe(`nflverse player stats; ${PFR}`);
  });
  it('every published card resolves to a known credit, never the raw loader call', () => {
    for (const c of LEADERS.cards) {
      const parts = leaderSourceParts(c.source);
      expect(parts.length).toBeGreaterThan(0);
      expect(leaderCardSource(c.source)).not.toContain('nflreadr::');
    }
  });
  it('prints an unrecognised source as published instead of dropping it', () => {
    expect(leaderCardSource('some new table')).toBe('some new table');
  });
  it('keeps every part of a mixed source: known loaders as credits, the rest as published', () => {
    expect(leaderSourceParts('nflreadr::load_pbp() + load_combine()')).toEqual(['nflverse play-by-play', 'load_combine()']);
    expect(leaderSourceParts('team charting sheet + nflreadr::load_player_stats(summary_level = "week")')).toEqual([
      'team charting sheet',
      'nflverse player stats',
    ]);
    expect(leaderCardSource('load_combine() + load_combine()')).toBe('load_combine()');
  });
  it('credits FTN and Next Gen Stats loaders with their licence strings', () => {
    expect(leaderCardSource('nflreadr::load_pbp() + load_ftn_charting()')).toBe('nflverse play-by-play; FTN Data via nflverse');
    expect(leaderCardSource('nflreadr::load_nextgen_stats(stat_type = "rushing")')).toBe('NFL NextGenStats via nflverse');
  });
  it('an empty or blank source has no parts', () => {
    expect(leaderSourceParts('')).toEqual([]);
    expect(leaderSourceParts('   ')).toEqual([]);
    expect(leaderSourceParts(' + ')).toEqual([]);
  });
  it('uniqueSourceParts keeps first-seen order with no repeats', () => {
    expect(uniqueSourceParts([cardOf('rush_ypg').source, cardOf('pressures').source, cardOf('pass_epa').source])).toEqual([
      'nflverse player stats',
      PFR,
      'nflverse play-by-play',
    ]);
  });
});

describe('leader cards print their source', () => {
  it('every card on the panel shows "Source: <credit>"', () => {
    render(<LeagueLeadersPanel data={LEADERS} />);
    for (const c of LEADERS.cards) {
      const el = within(screen.getByTestId(`leader-card-${c.key}`)).getByTestId('leader-source');
      expect(el.textContent).toBe(`Source: ${leaderCardSource(c.source)}`);
    }
    expect(within(screen.getByTestId('leader-card-pressures')).getByTestId('leader-source')).toHaveTextContent(PFR);
    expect(within(screen.getByTestId('leader-card-rush_yac')).getByTestId('leader-source')).toHaveTextContent(PFR);
  });
  it('a card used on its own (the Defense page) shows it too, also when empty', () => {
    const empty: LeaderCard = { ...cardOf('pressures'), status: 'not_enough_games', leaders: [], qualified_count: 0 };
    render(<LeaderCardView card={empty} />);
    expect(screen.getByTestId('leader-source').textContent).toBe(`Source: ${PFR}`);
  });
});

describe('a card with no source', () => {
  it.each([['empty', ''], ['blank', '  '], ['missing', undefined as unknown as string]])(
    'prints no source line when the source is %s',
    (_name, source) => {
      render(<LeaderCardView card={{ ...cardOf('sacks'), source }} />);
      expect(screen.queryByTestId('leader-source')).toBeNull();
      expect(screen.getByTestId('leader-card-sacks')).not.toHaveTextContent('Source:');
    },
  );
});

describe('LeaderSources (team pages and the player panel)', () => {
  // Published `source` strings, written out so these cases do not depend on the day's data.
  const STATS = 'nflreadr::load_player_stats(summary_level = "week")';
  const PBP = 'nflreadr::load_pbp()';
  /** The line's full text for these credits: "Source:" for one, "Sources:" for several. */
  const creditLine = (parts: string[]) => `${parts.length === 1 ? 'Source' : 'Sources'}: ${parts.join('; ')}`;
  /** The credit line on a rendered team page. */
  const teamPageLine = (team: string) => {
    const page = document.createElement('div');
    page.innerHTML = renderToStaticMarkup(createElement(TeamPage, { params: { team } }));
    return page.querySelector('[data-testid="leader-sources"]')?.textContent;
  };
  const SHAPES: [string, string[], string][] = [
    ['one source', [STATS, STATS], 'Source: nflverse player stats'],
    ['several sources', [STATS, PBP, STATS], 'Sources: nflverse player stats; nflverse play-by-play'],
  ];
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it.each(SHAPES)('lists each credit once under a label that fits: %s', (_name, sources, line) => {
    render(<LeaderSources sources={sources} />);
    expect(screen.getByTestId('leader-sources').textContent).toBe(line);
  });
  it('renders nothing with no sources', () => {
    expect(render(<LeaderSources sources={[]} />).container.innerHTML).toBe('');
  });
  it.each(SHAPES)('a team page credits the sources of its leader rows: %s', (_name, sources, line) => {
    const team = getTeamCodes()[0];
    const published = siteData.getPlayerLeaders()!;
    const row = published.cards.flatMap((c) => c.leaders)[0];
    const cards = sources.map((source, i): LeaderCard => ({
      ...published.cards[0],
      key: `fixed_${i}`,
      label: `Fixed board ${i}`,
      status: 'ok',
      source,
      leaders: [{ ...row, team }],
    }));
    vi.spyOn(siteData, 'getPlayerLeaders').mockReturnValue({ ...published, cards });
    expect(teamPageLine(team)).toBe(line);
  });
  it('a team page with published league-leader rows credits their sources', () => {
    const team = getTeamCodes().find((t) => (getTeamPageData(t).data.roster?.leaders.length ?? 0) > 0)!;
    expect(team).toBeTruthy();
    const leaders = getTeamPageData(team).data.roster!.leaders;
    for (const l of leaders) expect(l.source.length).toBeGreaterThan(0);
    expect(teamPageLine(team)).toBe(creditLine(uniqueSourceParts(leaders.map((l) => l.source))));
  });
  it('the player panel credits the sources of the leader boards a player is on', () => {
    const read = (file: string) => JSON.parse(readFileSync(path.join(WEB, 'public', 'data', file), 'utf8'));
    const payloads = { leaders: read(PLAYER_PAYLOADS.leaders), seasonLines: read(PLAYER_PAYLOADS.seasonLines) } as PlayerPayloads;
    const row = cardOf('pressures').leaders[0];
    const detail = buildPlayerDetail(row.player_id, payloads)!;
    expect(detail.leaders!.find((l) => l.key === 'pressures')!.source).toBe(cardOf('pressures').source);
    render(<PlayerPanelBody detail={detail} />);
    const line = within(screen.getByTestId('player-section-leaders')).getByTestId('leader-sources');
    expect(line).toHaveTextContent(PFR);
  });
});

describe('box-score snap share', () => {
  const matchup = { game_id: '2026_10_BUF_NYJ', home_team: 'NYJ', away_team: 'BUF' } as MatchupGame;
  const player = (snap_pct: number | null) => ({
    playerId: '00-0034857', playerName: 'Test Passer', teamAbbr: 'BUF', position: 'QB', categories: ['passing'],
    snap_pct, completions: 1, attempts: 2, passing_yards: 3,
  });
  const detail = (snap: number | null) =>
    ({ box_score: { away_players: [player(snap)], home_players: [] }, injury_designations: [] }) as unknown as NflGameDetailPayload;
  function Host({ snap }: { snap: number | null }) {
    return <BoxScoreTab matchup={matchup} detail={detail(snap)} state={useBoxScoreState()} />;
  }
  it('credits the snap counts when a snap share is shown', () => {
    render(<Host snap={88} />);
    expect(screen.getByTestId('box-snap-source').textContent).toBe(`Snap%: ${PFR} (snap counts).`);
  });
  it('shows no snap credit when no player has a snap share', () => {
    render(<Host snap={null} />);
    expect(screen.queryByTestId('box-snap-source')).toBeNull();
  });
});

describe('page-level stamps', () => {
  it('the gallery stamp names the snap-count source of the rookie animation', () => {
    const items = loadRaw('visual_media_index.json') as VisualMediaItem[];
    expect(items.some((i) => i.filename === 'gif_rookie_snap_race.gif')).toBe(true);
    render(<GalleryClient mediaItems={items} />);
    expect(screen.getByTestId('data-stamp')).toHaveTextContent(`Source: ${DATA_SOURCES.gallery}`);
  });
  it('/players and /defense use the entries that name Pro Football Reference', () => {
    expect(src('components', 'PlayersClient.tsx')).toMatch(/<DataStamp[^>]*source=\{DATA_SOURCES\.players\}/);
    expect(src('app', 'defense', 'page.tsx')).toMatch(/<DataStamp[^>]*source=\{DATA_SOURCES\.defense\}/);
  });
});

describe('rookie snap-share animation', () => {
  it('the chart script draws a source caption on every frame', () => {
    const r = readFileSync(path.join(WEB, '..', 'tools', 'gif_rookie_snap_race.R'), 'utf8');
    expect(r).toMatch(/caption\s*=\s*"Source: Pro Football Reference via nflverse \(snap counts\)"/);
  });
});

describe('defense methodology', () => {
  it('says each card shows its source, and the card does', () => {
    const text = src('app', 'defense', 'methodology', 'page.tsx');
    expect(text).toContain('its source');
    expect(src('components', 'LeagueLeadersPanel.tsx')).toContain('data-testid="leader-source"');
  });
});
