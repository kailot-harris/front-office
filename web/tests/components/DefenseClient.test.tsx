/**
 * front-office#292: the NFL Defense page on the real published files. Each section shows the
 * figures of its source file (nothing computed here), a missing file leaves an honest empty
 * state, and the copy carries no term banned by the CLAUDE.md term policy.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { DefenseClient } from '@/components/defense/DefenseClient';
import { buildDefensePageData, formatTeamValue, sortTeams } from '@/lib/defense/view';
import type { PlayerLeadersPayload } from '@/lib/playerLeadersTypes';
import type { CoverageIndex } from '@/lib/coverageDefenders';
import type { DeterrencePayload } from '@/lib/defenceDeterrence';
import type { TeamEpaProfile } from '@/lib/types';
import DefensePage from '@/app/defense/page';
import DefenseMethodologyPage from '@/app/defense/methodology/page';

const read = <T,>(file: string): T => JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', file), 'utf8')) as T;

const leaders = read<PlayerLeadersPayload>('player_leaders.json');
const coverage = read<CoverageIndex>('coverage/coverage_index.json');
const deterrence = read<DeterrencePayload>('defence/defence_deterrence.json');
const epa = read<TeamEpaProfile[]>('team_epa_profiles.json');
const data = buildDefensePageData(leaders, coverage, deterrence, epa);

const BANNED = /\b(bet|bets|betting|wager|moneyline|parlay|sportsbook|bookmaker|vig|spreads?|gambling)\b|over\/under/i;

beforeEach(() => {
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string) => {
      const file = String(url).split('/data/')[1];
      const p = path.join(process.cwd(), 'public', 'data', file ?? '');
      if (!file || !fs.existsSync(p)) return { ok: false, json: async () => null };
      return { ok: true, json: async () => JSON.parse(fs.readFileSync(p, 'utf8')) };
    }),
  );
});
afterEach(() => vi.unstubAllGlobals());

describe('DefenseClient', () => {
  it('opens on Defenders with every defense leader card from player_leaders.json', () => {
    render(<DefenseClient data={data} />);
    expect(screen.getByTestId('defense-tab-defenders')).toHaveAttribute('aria-selected', 'true');
    const section = screen.getByTestId('defense-leaders');
    const labels = leaders.cards.filter((c) => c.group === 'defense').map((c) => c.label);
    expect(labels.length).toBeGreaterThan(0);
    for (const l of labels) expect(within(section).getByText(l)).toBeInTheDocument();
  });

  it("lists corners and safeties and shows the first one's coverage file", async () => {
    render(<DefenseClient data={data} />);
    const rows = screen.getAllByTestId('coverage-row');
    expect(rows.length).toBe(Math.min(40, coverage.players.length));
    await waitFor(() => expect(screen.getAllByTestId('coverage-figure')).toHaveLength(3));
    const top = [...coverage.players].sort((a, b) => b.targets - a.targets || a.player_name.localeCompare(b.player_name))[0];
    expect(screen.getByTestId('coverage-panel')).toHaveAttribute('data-player', top.player_id);
  });

  it('filters by position and by search, and picking a row loads that defender', async () => {
    render(<DefenseClient data={data} />);
    fireEvent.click(screen.getByTestId('coverage-filter-S'));
    const safeties = coverage.players.filter((p) => p.position === 'S');
    expect(screen.getAllByTestId('coverage-row')).toHaveLength(Math.min(40, safeties.length));
    for (const r of screen.getAllByTestId('coverage-row')) expect(r.textContent).toMatch(/ · S/);

    fireEvent.change(screen.getByTestId('coverage-search'), { target: { value: 'zzzznotarealthing' } });
    expect(screen.queryAllByTestId('coverage-row')).toHaveLength(0);

    fireEvent.change(screen.getByTestId('coverage-search'), { target: { value: '' } });
    const second = screen.getAllByTestId('coverage-row')[1];
    fireEvent.click(second);
    expect(second).toHaveAttribute('aria-pressed', 'true');
    await waitFor(() => expect(screen.getByTestId('coverage-selected-name').textContent).toContain(second.textContent!.split(' ')[0]));
  });

  it('Teams shows all 32 defenses with figures copied from team_epa_profiles.json, best first', () => {
    render(<DefenseClient data={data} />);
    fireEvent.click(screen.getByTestId('defense-tab-teams'));
    const rows = screen.getAllByTestId('defense-team-row');
    expect(rows).toHaveLength(32);
    const best = sortTeams(data.teams, 'def_epa_per_play')[0];
    expect(rows[0].textContent).toContain(best.team_name);
    expect(rows[0].textContent).toContain(formatTeamValue(best.def_epa_per_play, 'epa'));
    fireEvent.click(screen.getByTestId('team-sort-def_success_rate'));
    const bestSr = sortTeams(data.teams, 'def_success_rate')[0];
    expect(screen.getAllByTestId('defense-team-row')[0].textContent).toContain(bestSr.team_name);
    expect(screen.getByTestId('deterrence-view')).toBeInTheDocument();
  });

  it('shows an honest empty state for every section when no file is published', () => {
    render(<DefenseClient data={null} />);
    expect(screen.getByTestId('defense-leaders-unavailable')).toBeInTheDocument();
    expect(screen.getByTestId('defense-coverage-unavailable')).toBeInTheDocument();
    fireEvent.click(screen.getByTestId('defense-tab-teams'));
    expect(screen.getByTestId('defense-teams-unavailable')).toBeInTheDocument();
    expect(screen.getByTestId('deterrence-unavailable')).toBeInTheDocument();
  });

  it('never renders NaN or undefined and uses no banned terms', async () => {
    const { container } = render(<DefenseClient data={data} />);
    await waitFor(() => expect(screen.getAllByTestId('coverage-figure')).toHaveLength(3));
    let text = container.textContent ?? '';
    fireEvent.click(screen.getByTestId('defense-tab-teams'));
    text += container.textContent ?? '';
    expect(text).not.toMatch(/NaN|undefined/);
    expect(text).not.toMatch(BANNED);
  });
});

describe('Defense pages', () => {
  it('the page has its h1, data stamp and methodology link, with no banned terms', () => {
    const { container } = render(<DefensePage />);
    expect(screen.getByRole('heading', { level: 1 }).textContent).toBe('NFL Defense');
    expect(screen.getByTestId('data-stamp')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: 'Methodology →' }).getAttribute('href')).toMatch(/\/defense\/methodology\/?$/);
    expect(container.textContent).not.toMatch(BANNED);
  });

  it('the methodology page explains each section, links back, and uses no banned terms', () => {
    const { container } = render(<DefenseMethodologyPage />);
    expect(screen.getByRole('heading', { level: 1 }).textContent).toBe('Defense: methodology');
    expect(screen.getByRole('link', { name: '← Back to Defense' }).getAttribute('href')).toMatch(/\/defense\/?$/);
    for (const t of ['Defensive leaders', 'Coverage: corners and safeties', 'Team defense', 'Against each defense', 'Not on this page yet']) {
      expect(screen.getByRole('heading', { name: t })).toBeInTheDocument();
    }
    expect(container.textContent).not.toMatch(BANNED);
  });
});
