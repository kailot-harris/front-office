/**
 * My Teams in the NBA app (front-office#313, MT-2).
 *
 * 1. Nothing changes for a visitor who follows no teams: every highlighted table and
 *    chart renders with no followed class, attribute, mark or style block, and renders
 *    the same markup when only another sport's teams are followed.
 * 2. Following an NBA team (the shared `fo-teams` value) marks that team, and only
 *    that team, in each table and chart.
 * 3. Team pickers list followed teams first and are unchanged when none are followed.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { render, screen, fireEvent } from '@testing-library/react';
import { StandingsClient } from '@/components/StandingsClient';
import { MomentumClient } from '@/components/MomentumClient';
import { TeamClutchView } from '@/components/TeamClutch';
import { TeamShotQualityView } from '@/components/TeamShotQuality';
import { CapSheetClient } from '@/components/CapSheetClient';
import { CoachesClient } from '@/components/CoachesClient';
import { AtoEfficiencyScatter } from '@/components/AtoEfficiencyScatter';
import { OffseasonClient } from '@/components/OffseasonClient';
import { PlayersClient } from '@/components/PlayersClient';
import { PlayoffSeriesClient } from '@/components/PlayoffSeriesClient';
import { WpaSeasonSection } from '@/components/wpa/WpaSeasonSection';
import { TeamShotDefencePanel } from '@/components/teamShotDefence/TeamShotDefencePanel';
import { FollowButton } from '@/components/fo-shared/FollowButton';
import { FO_TEAMS_KEY, readMyTeams } from '@/components/fo-shared/myTeams';
import { NbaFollowButton, followedFirst } from '@/lib/myTeams';
import { renderToString } from 'react-dom/server';
import { deriveActualTeamRecords } from '@/lib/data';
import { NBA_TEAMS_METADATA } from '@/lib/teams';
import type { MomentumPayload, TeamClutchBlock, TeamShotQualityBlock } from '@/lib/momentumTypes';
import type { TeamShotDefenceFile, TeamShotDefenceIndex } from '@/lib/teamShotDefenceTypes';
import type { PlayerWpaFile, WpaMethodology } from '@/lib/wpaTypes';
import { loadAllDatasets } from '../helpers/datasets';

const DATA_DIR = path.join(process.cwd(), 'public', 'data');
const read = <T,>(f: string): T => JSON.parse(fs.readFileSync(path.join(DATA_DIR, f), 'utf8')) as T;

const ds = loadAllDatasets();
const actualRecords = deriveActualTeamRecords(ds.matchups.matchups);
const MOMENTUM = read<MomentumPayload>('momentum_board.json');
const TSD_INDEX = read<TeamShotDefenceIndex>('team_shot_defence/index.json');
const TSD_TEAMS: Record<string, TeamShotDefenceFile> = Object.fromEntries(
  TSD_INDEX.teams.map((t) => [t.team, read<TeamShotDefenceFile>(`team_shot_defence/${t.file}`)]),
);
const WPA = read<PlayerWpaFile>('player_wpa.json');
const WPA_METH = read<WpaMethodology>('wpa_methodology.json');

const follow = (sport: string, teams: string[]) =>
  window.localStorage.setItem(FO_TEAMS_KEY, JSON.stringify({ v: 1, teams: teams.map((team) => ({ sport, team })) }));

beforeEach(() => window.localStorage.clear());
afterEach(() => window.localStorage.clear());

/** React's client useId values count up across mounts; drop them before comparing markup. */
const normalize = (html: string) => html.replace(/:r[0-9a-z]+:/g, ':id:').replace(/(["\s#])r[0-9a-z]+-/g, '$1id-');

const FOLLOWED_SELECTORS = ['.fo-followed', '[data-followed]', '[data-testid="followed-mark"]', '[data-testid="nba-followed-styles"]'];
function followedBits(root: ParentNode): number {
  return FOLLOWED_SELECTORS.reduce((n, sel) => n + root.querySelectorAll(sel).length, 0);
}

const topContender = [...ds.teams].sort((a, b) => b.ensemble_playoff_prob - a.ensemble_playoff_prob)[0];
const momentumTeam = MOMENTUM.boards[String(MOMENTUM.default_window)].rows[0].team;
const TC = MOMENTUM.team_clutch as TeamClutchBlock;
const SQ = MOMENTUM.team_shot_quality as TeamShotQualityBlock;
// The scatter is replaced by a note while rim share is held (NBA_analytics#626);
// mid-range shifts stand in for the rim ones so its highlight stays tested.
const TSD_SCATTER_INDEX: TeamShotDefenceIndex = {
  ...TSD_INDEX,
  holds: [],
  scatter: TSD_INDEX.scatter.map((r) => ({ ...r, rim: r.mid_range })),
};
const tsdScatterTeam = TSD_SCATTER_INDEX.scatter.find((r) => r.rim.value !== null && r.three.value !== null)!.team;
const plottedCoach = ds.coaches.find(
  (c) => c.metrics.atoDefensivePppAllowed !== null && c.metrics.atoOffensivePpp !== null,
)!;

interface Case {
  place: string;
  team: string;
  mount: () => HTMLElement;
  /** A highlight carries a FollowedMark (tables) or only data-followed (chart points). */
  mark: boolean;
}

const CASES: Case[] = [
  {
    place: 'Standings table',
    team: ds.teams[0].team,
    mark: true,
    mount: () => render(<StandingsClient teams={ds.teams} actualRecords={actualRecords} initialTab="table" />).container,
  },
  {
    place: 'Standings divisions',
    team: ds.teams[0].team,
    mark: true,
    mount: () => render(<StandingsClient teams={ds.teams} actualRecords={actualRecords} initialTab="divisions" />).container,
  },
  {
    place: 'Standings playoff contenders chart',
    team: topContender.team,
    mark: true,
    mount: () => render(<StandingsClient teams={ds.teams} actualRecords={actualRecords} initialTab="visualizer" />).container,
  },
  {
    place: 'Momentum Board table',
    team: momentumTeam,
    mark: true,
    mount: () => render(<MomentumClient data={MOMENTUM} />).container,
  },
  {
    place: 'Momentum team clutch table',
    team: TC.by_window[TC.default_window].rows[0].team,
    mark: true,
    mount: () => render(<TeamClutchView block={TC} methods={MOMENTUM.methods.team_clutch} />).container,
  },
  {
    place: 'Momentum shot quality table',
    team: SQ.by_window[SQ.default_window].rows[0].team,
    mark: true,
    mount: () => render(<TeamShotQualityView block={SQ} methods={MOMENTUM.methods.team_shot_quality} />).container,
  },
  {
    place: 'Payroll & Cap franchise list',
    team: ds.cbaCapSheet.teams[0].teamAbbr,
    mark: true,
    mount: () => render(<CapSheetClient initialData={ds.cbaCapSheet} />).container,
  },
  {
    place: 'Coaching staff list',
    team: ds.coaches[0].teamAbbr,
    mark: true,
    mount: () => render(<CoachesClient initialData={ds.coaches} />).container,
  },
  {
    place: 'Coaching after-timeout scatter',
    team: plottedCoach.teamAbbr,
    mark: false,
    mount: () =>
      render(<AtoEfficiencyScatter coaches={ds.coaches} selectedCoach={null} onSelectCoach={() => {}} />).container,
  },
  {
    place: 'Team shot defence scatter',
    team: tsdScatterTeam,
    mark: false,
    mount: () => render(<TeamShotDefencePanel index={TSD_SCATTER_INDEX} teams={TSD_TEAMS} />).container,
  },
];

describe('My Teams: nothing changes for a visitor who follows no teams', () => {
  for (const c of CASES) {
    it(`${c.place}: no followed class, attribute, mark or styles with empty storage`, () => {
      const root = c.mount();
      expect(root.querySelectorAll('*').length).toBeGreaterThan(10);
      expect(followedBits(root)).toBe(0);
    });

    it(`${c.place}: same markup when only another sport's teams are followed`, () => {
      const empty = normalize(c.mount().innerHTML);
      document.body.innerHTML = '';
      follow('nfl', [c.team]);
      const otherSport = normalize(c.mount().innerHTML);
      expect(otherSport).toBe(empty);
    });
  }
});

describe('My Teams: a followed NBA team is highlighted', () => {
  for (const c of CASES) {
    it(`${c.place}: marks ${c.team} and nothing else`, () => {
      follow('nba', [c.team]);
      const root = c.mount();
      const rows = Array.from(root.querySelectorAll<HTMLElement>('[data-followed="true"]'));
      expect(rows.length).toBeGreaterThan(0);
      for (const el of rows) {
        const own = el.getAttribute('data-team');
        if (own) expect(own).toBe(c.team);
        else {
          const text = el.textContent ?? '';
          const meta = NBA_TEAMS_METADATA[c.team];
          const names = [c.team, meta?.fullName, meta?.name].filter(Boolean) as string[];
          expect(names.some((n) => text.includes(n)), `${c.place}: ${text.slice(0, 80)}`).toBe(true);
        }
      }
      if (c.mark) {
        expect(root.querySelectorAll('[data-testid="followed-mark"]').length).toBe(rows.length);
        for (const el of rows) expect(el.className).toContain('fo-followed');
      }
    });
  }

  it('the standings page adds the shared highlight styles only once a team is followed', () => {
    follow('nba', ['BOS']);
    const root = render(<StandingsClient teams={ds.teams} actualRecords={actualRecords} initialTab="table" />).container;
    const styles = root.querySelector('[data-testid="nba-followed-styles"]');
    expect(styles).not.toBeNull();
    expect(styles!.hasAttribute('hidden')).toBe(true);
    expect(styles!.querySelector('style')?.textContent).toContain('.fo-followed');
    const row = root.querySelector('tbody tr[data-followed="true"]')!;
    expect(row.textContent).toContain('BOS');
  });

  it('chart points of followed teams are larger and ringed', () => {
    follow('nba', [tsdScatterTeam]);
    const root = render(<TeamShotDefencePanel index={TSD_SCATTER_INDEX} teams={TSD_TEAMS} />).container;
    const dot = root.querySelector(`[data-testid="tsd-scatter-dot"][data-team="${tsdScatterTeam}"] circle`)!;
    expect(dot.getAttribute('stroke')).toBe('var(--fo-text)');
    expect(Number(dot.getAttribute('r'))).toBeGreaterThan(5);
  });
});

describe('My Teams: follow button', () => {
  it('the team page button is not in the server HTML (its shared <style> would not hydrate) and mounts on the client', () => {
    const html = renderToString(<NbaFollowButton team="BOS" teamName="Boston Celtics" />);
    expect(html).toContain('follow-button-slot');
    expect(html).not.toContain('<button');
    render(<NbaFollowButton team="BOS" teamName="Boston Celtics" />);
    expect(screen.getByRole('button', { name: 'Follow Boston Celtics' })).toHaveAttribute('aria-pressed', 'false');
  });

  it('toggles the shared value with the full team name as its accessible name', () => {
    render(<FollowButton sport="nba" team="BOS" teamName="Boston Celtics" />);
    const btn = screen.getByRole('button', { name: 'Follow Boston Celtics' });
    expect(btn).toHaveAttribute('aria-pressed', 'false');
    fireEvent.click(btn);
    expect(screen.getByRole('button', { name: 'Following' })).toHaveAttribute('aria-pressed', 'true');
    expect(readMyTeams()).toEqual([{ sport: 'nba', team: 'BOS' }]);
  });
});

const optionValues = (label: string) =>
  Array.from((screen.getByLabelText(label) as HTMLSelectElement).options).map((o) => o.value);

describe('My Teams: followed teams first in team pickers', () => {
  it('followedFirst is a stable partition and returns the same array when nothing is followed', () => {
    const list = ['ATL', 'BOS', 'CHI', 'DAL'];
    expect(followedFirst(list, (t) => t, () => false)).toBe(list);
    expect(followedFirst(list, (t) => t, (t) => t === 'CHI' || t === 'BOS')).toEqual(['BOS', 'CHI', 'ATL', 'DAL']);
  });

  const PICKERS: { name: string; label: string; mount: () => void; fixedHead: number }[] = [
    { name: 'Players team filter', label: 'Select team', mount: () => render(<PlayersClient players={ds.players} />), fixedHead: 1 },
    {
      name: 'Playoff Simulator team A',
      label: 'Select team a code',
      mount: () => render(<PlayoffSeriesClient catalog={ds.playoffSeries} />),
      fixedHead: 0,
    },
    {
      name: 'Playoff Simulator team B',
      label: 'Select team b code',
      mount: () => render(<PlayoffSeriesClient catalog={ds.playoffSeries} />),
      fixedHead: 0,
    },
    {
      name: 'Offseason franchise filter',
      label: 'Filter by franchise',
      mount: () =>
        render(
          <OffseasonClient transactions={ds.offseasonTransactions} teams={ds.offseasonTeams} draftProspects={ds.offseasonDraft} />,
        ),
      fixedHead: 1,
    },
    {
      name: 'Season WPA team filter',
      label: 'Filter win probability added by team',
      mount: () => render(<WpaSeasonSection data={WPA} methodology={WPA_METH} />),
      fixedHead: 1,
    },
  ];

  for (const p of PICKERS) {
    it(`${p.name}: unchanged with no follows, followed teams first otherwise`, () => {
      p.mount();
      const before = optionValues(p.label);
      document.body.innerHTML = '';
      const teams = before.slice(p.fixedHead);
      const picked = [teams[teams.length - 1], teams[Math.floor(teams.length / 2)]];
      follow('nba', picked);
      p.mount();
      const after = optionValues(p.label);
      const head = before.slice(0, p.fixedHead);
      const rest = teams.filter((t) => !picked.includes(t));
      // Followed teams keep the picker's own order among themselves.
      const followedInOrder = teams.filter((t) => picked.includes(t));
      expect(after).toEqual([...head, ...followedInOrder, ...rest]);
    });
  }

  it('Team shot defence picker lists followed teams first and keeps its default selection', () => {
    render(<TeamShotDefencePanel index={TSD_INDEX} teams={TSD_TEAMS} />);
    const select = screen.getByTestId('tsd-team-select') as HTMLSelectElement;
    const before = Array.from(select.options).map((o) => o.value);
    const defaultValue = select.value;
    document.body.innerHTML = '';
    const last = before[before.length - 1];
    follow('nba', [last]);
    render(<TeamShotDefencePanel index={TSD_INDEX} teams={TSD_TEAMS} />);
    const after = screen.getByTestId('tsd-team-select') as HTMLSelectElement;
    expect(Array.from(after.options).map((o) => o.value)).toEqual([last, ...before.filter((c) => c !== last)]);
    expect(after.value).toBe(defaultValue);
  });
});
