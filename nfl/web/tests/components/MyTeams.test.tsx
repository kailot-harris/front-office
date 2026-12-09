/**
 * My Teams in the NFL app (front-office#314, MT-3).
 *
 * 1. Nothing changes for a visitor who follows no teams: with empty storage (and with
 *    storage holding only other sports' teams) the standings, team, Momentum Board, cap,
 *    coaching and playoff tables and every team picker render with no followed class,
 *    attribute, mark, style or option group, and the markup is byte-identical to the
 *    render after following a team and unfollowing it again.
 * 2. A followed NFL team is marked (shared class, data-followed, star with "Followed" for
 *    screen readers) in each of those tables, its EPA scatter badge is enlarged and ringed,
 *    and it is listed first in each team picker.
 * 3. The server render never reads storage, so the static export and the hydration pass
 *    match (followed state applies after hydration).
 *
 * Rendered against the real published datasets, like the other component suites.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { renderToString } from 'react-dom/server';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { act, cleanup, render } from '@testing-library/react';
import { FO_TEAMS_KEY, serializeMyTeams, writeMyTeams, type FollowedTeam } from '@/components/fo-shared/myTeams';
import { StandingsClient } from '@/components/StandingsClient';
import { TeamsClient } from '@/components/TeamsClient';
import { MomentumClient } from '@/components/MomentumClient';
import SalaryCapClient from '@/components/SalaryCapClient';
import CoachingClient from '@/components/CoachingClient';
import { PlayoffsClient } from '@/components/PlayoffsClient';
import PlayersClient from '@/components/PlayersClient';
import ClutchClient from '@/components/ClutchClient';
import { DefenceDeterrenceView } from '@/components/defence/PassingViews';
import { followedFirst, followedRow } from '@/components/myTeams/NflMyTeams';
import type { MomentumPayload } from '@/lib/momentumTypes';
import type { DeterrencePayload } from '@/lib/defenceDeterrence';
import { DATA_DIR, clutch, coachingDataset, matchups, playoffs, qbs, salaryCap, standings, teamEpa } from '../helpers/datasets';
import { deriveActualTeamRecords } from '@/lib/standingsRecords';

const readJson = <T,>(rel: string): T => JSON.parse(fs.readFileSync(path.join(DATA_DIR, rel), 'utf8')) as T;
const momentum = readJson<MomentumPayload>('momentum_board.json');
const deterrence = readJson<DeterrencePayload>(path.join('defence', 'defence_deterrence.json'));
const standingsData = standings();
const actual = deriveActualTeamRecords(matchups());
const playoffData = playoffs();

/** A team that is in every table: the AFC top seed (also in standings, EPA, cap, coaching, momentum). */
const TEAM = playoffData.afc_seeds[0].team;

const VIEWS: Record<string, () => React.ReactElement> = {
  'standings table': () => <StandingsClient dataset={standingsData} actualRecords={actual} initialTab="table" />,
  'standings cards': () => <StandingsClient dataset={standingsData} actualRecords={actual} initialTab="visualizer" />,
  'standings divisions': () => <StandingsClient dataset={standingsData} actualRecords={actual} initialTab="divisions" />,
  'teams (EPA table and scatter)': () => <TeamsClient teams={teamEpa()} />,
  'momentum board': () => <MomentumClient data={momentum} />,
  'payroll and cap': () => <SalaryCapClient data={salaryCap()} />,
  coaching: () => <CoachingClient data={coachingDataset()} />,
  'playoff picture and simulator': () => <PlayoffsClient dataset={playoffData} />,
  'players picker': () => <PlayersClient initialQbs={qbs()} />,
  'clutch picker': () => <ClutchClient initialProfiles={clutch()} />,
  'defence picker': () => <DefenceDeterrenceView data={deterrence} />,
};

const FOLLOWED_SELECTOR = '.fo-followed, [data-followed], [data-testid="followed-mark"], [data-testid="fo-followed-styles"], optgroup';

/**
 * Markup for comparison. React's useId values (":r1:") differ between two mounts, and React
 * leaves an empty style="" behind when a style prop goes back to undefined (only after a
 * follow then unfollow, never for a visitor who never followed); neither is visible.
 */
const html = (el: Element) => el.innerHTML.replace(/:r[0-9a-z]+:/g, ':id:').replace(/ style=""/g, '');

const store = (teams: FollowedTeam[]) => window.localStorage.setItem(FO_TEAMS_KEY, serializeMyTeams(teams));

beforeEach(() => window.localStorage.clear());
afterEach(() => window.localStorage.clear());

describe('My Teams: nothing changes for a visitor who follows no teams', () => {
  it.each(Object.keys(VIEWS))('%s: no followed class, attribute, mark, style or option group', (name) => {
    const { container } = render(VIEWS[name]());
    expect(container.querySelectorAll(FOLLOWED_SELECTOR)).toHaveLength(0);
  });

  it.each(Object.keys(VIEWS))('%s: other sports\' followed teams change nothing', (name) => {
    const empty = html(render(VIEWS[name]()).container);
    cleanup();
    store([{ sport: 'nba', team: TEAM }, { sport: 'mlb', team: 'NYY' }]);
    const other = html(render(VIEWS[name]()).container);
    expect(other).toBe(empty);
  });

  it.each(Object.keys(VIEWS))('%s: follow then unfollow returns the exact same markup', (name) => {
    const { container } = render(VIEWS[name]());
    const before = html(container);
    act(() => {
      writeMyTeams([{ sport: 'nfl', team: TEAM }]);
    });
    expect(html(container)).not.toBe(before);
    act(() => {
      writeMyTeams([]);
    });
    expect(html(container)).toBe(before);
  });
});

describe('My Teams: a followed NFL team is marked', () => {
  beforeEach(() => store([{ sport: 'nfl', team: TEAM }]));

  const tables: [string, string][] = [
    ['standings table', 'table tbody tr'],
    ['standings cards', '[data-followed]'],
    ['standings divisions', '[data-followed]'],
    ['teams (EPA table and scatter)', 'table tbody tr'],
    ['momentum board', 'tbody tr[data-team]'],
    ['payroll and cap', 'table tbody tr'],
    ['coaching', 'table tbody tr'],
    ['playoff picture and simulator', '[data-followed]'],
  ];

  it.each(tables)('%s: the row has the shared class, data-followed and a "Followed" star', (name) => {
    const { container } = render(VIEWS[name]());
    const marked = Array.from(container.querySelectorAll('[data-followed="true"]'));
    expect(marked.length).toBeGreaterThan(0);
    for (const el of marked) {
      if (el.hasAttribute('style')) continue; // the scatter badge, checked below
      expect(el.classList.contains('fo-followed')).toBe(true);
      const mark = el.querySelector('[data-testid="followed-mark"]');
      expect(mark).not.toBeNull();
      expect(mark!.textContent).toContain('Followed');
    }
    // Exactly one followed team: every star belongs to a followed row.
    const stars = container.querySelectorAll('[data-testid="followed-mark"]');
    for (const s of Array.from(stars)) expect(s.closest('[data-followed="true"]')).not.toBeNull();
    // The highlight CSS is on the page once a team is followed.
    expect(container.querySelector('[data-testid="fo-followed-styles"]')).not.toBeNull();
  });

  it('standings table: only the followed team row is marked', () => {
    const { container } = render(VIEWS['standings table']());
    const rows = Array.from(container.querySelectorAll('table tbody tr[data-followed="true"]'));
    expect(rows).toHaveLength(1);
    expect(rows[0].textContent).toContain(TEAM);
  });

  it('EPA scatter: the followed badge is larger and ringed, others unchanged', () => {
    const { container } = render(VIEWS['teams (EPA table and scatter)']());
    const fig = container.querySelector('[role="figure"]')!;
    const points = Array.from(fig.querySelectorAll('[data-followed="true"]'));
    expect(points).toHaveLength(1);
    const badge = points[0].firstElementChild as HTMLElement;
    expect(badge.style.transform).toBe('scale(1.6)');
    expect(badge.style.boxShadow).toContain('var(--fo-text)');
    expect(fig.querySelectorAll('[style*="scale(1.6)"]')).toHaveLength(1);
  });

  it.each([
    ['players picker', 'select[aria-label="Filter by team"]'],
    ['clutch picker', 'select[aria-label="Filter leaderboard by team"]'],
    ['defence picker', 'select[data-testid="deterrence-team-select"]'],
  ])('%s: followed team listed first, in a "Your teams" group', (name, sel) => {
    const { container } = render(VIEWS[name]());
    const select = container.querySelector(sel) as HTMLSelectElement;
    expect(select).not.toBeNull();
    const group = select.querySelector('optgroup[label="Your teams"]');
    if (!Array.from(select.options).some((o) => o.value === TEAM)) return; // team not in this list
    expect(group).not.toBeNull();
    const teamOptions = Array.from(select.options).filter((o) => !['ALL', 'All'].includes(o.value));
    expect(teamOptions[0].value).toBe(TEAM);
    expect(Array.from(select.options).filter((o) => o.value === TEAM)).toHaveLength(1);
  });
});

describe('My Teams: the static export never reads storage', () => {
  it.each(Object.keys(VIEWS))('%s: server render with a followed team equals the empty-storage render', (name) => {
    const empty = renderToString(VIEWS[name]());
    store([{ sport: 'nfl', team: TEAM }]);
    const followed = renderToString(VIEWS[name]());
    expect(followed).toBe(empty);
    expect(followed).not.toMatch(/fo-followed|data-followed|followed-mark|<optgroup/);
  });
});

describe('My Teams helpers', () => {
  it('followedRow leaves the className untouched when not followed', () => {
    expect(followedRow(false, 'a b')).toEqual({ className: 'a b' });
    expect(followedRow(false)).toEqual({});
    expect(followedRow(true, 'a b')).toEqual({ className: 'a b fo-followed', 'data-followed': 'true' });
  });

  it('followedFirst keeps the visitor order for followed items and the original order for the rest', () => {
    expect(followedFirst(['A', 'B', 'C', 'D'], (x) => x, ['D', 'B'])).toEqual(['D', 'B', 'A', 'C']);
    expect(followedFirst(['A', 'B'], (x) => x, [])).toEqual(['A', 'B']);
  });
});
