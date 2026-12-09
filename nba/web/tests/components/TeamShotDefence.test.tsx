/**
 * Team defensive shot chart (front-office#337 DS-1, team level) against the
 * committed team_shot_defence files: the plain sentence is built from the
 * numbers, the contest toggle switches the map, tiers are labelled (early read
 * greyed, hidden zones say "not enough shots"), signs and patterns carry the
 * direction (never colour alone), the scatter is presented as a test, and no
 * causal wording appears.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { fireEvent, render, screen, within } from '@testing-library/react';
import { TeamShotDefencePanel } from '@/components/teamShotDefence/TeamShotDefencePanel';
import { TeamShotDefenceCourt } from '@/components/teamShotDefence/TeamShotDefenceCourt';
import {
  correlationVerdict,
  signedPoints,
  tsdSentence,
  type TeamShotDefenceFile,
  type TeamShotDefenceIndex,
  type TsdZone,
} from '@/lib/teamShotDefenceTypes';

const DIR = path.join(process.cwd(), 'public', 'data', 'team_shot_defence');
const read = <T,>(f: string): T => JSON.parse(fs.readFileSync(path.join(DIR, f), 'utf8')) as T;
const INDEX = read<TeamShotDefenceIndex>('index.json');
const TEAMS: Record<string, TeamShotDefenceFile> = Object.fromEntries(
  INDEX.teams.map((t) => [t.team, read<TeamShotDefenceFile>(t.file)]),
);
const CAUSAL = /\b(caused|causes|forced|forces|because of (the|this) defence)\b/i;

const zone = (over: Partial<TsdZone['share']>, z: Partial<TsdZone> = {}): TsdZone => {
  const m = {
    key: 'det_team_rim', tier: 'ranked' as const, value: -0.041, raw: -0.04, team_rate: 0.25, league_rate: 0.291,
    interval_lo: -0.06, interval_hi: -0.02, se: 0.01, percentile: 10, z_league: -1.2, attempts: 2600,
    minimums: { early_read: 1100, ranked: 2500 }, agreement: { n: 2500, r: 0.71 }, ...over,
  };
  return { zone: 'rim', label: 'Rim', opponent_attempts: 650, opponent_made: 400, share: m, contest: { ...m, key: 'con_team_rim' }, ...z };
};

describe('sentence and helpers', () => {
  it('builds the issue’s example sentence from the numbers', () => {
    expect(tsdSentence(zone({}), 'share')).toBe(
      'Against this defence, opponents took 4.1 points fewer of their shots at the rim than the league.',
    );
    expect(tsdSentence(zone({ value: 0.023 }), 'contest')).toBe(
      'Against this defence, opponents shot 2.3 points better at the rim than the league.',
    );
  });
  it('says "not enough" with the count when hidden', () => {
    expect(tsdSentence(zone({ tier: 'hidden', value: null }), 'share')).toMatch(/^Not enough opponent shots yet .* \(2,600 shots faced\)\.$/);
  });
  it('signs labels with a real minus', () => {
    expect(signedPoints(-0.041)).toBe('−4.1');
    expect(signedPoints(0.051)).toBe('+5.1');
  });
  it('reads a correlation interval as a test', () => {
    const base = { x: 'a', y: 'b', predicted_sign: 'negative' as const, n: 30 };
    expect(correlationVerdict({ ...base, r: -0.4, interval_lo: -0.7, interval_hi: -0.1 })).toBe('consistent');
    expect(correlationVerdict({ ...base, r: -0.2, interval_lo: -0.5, interval_hi: 0.2 })).toBe('not_settled');
    expect(correlationVerdict({ ...base, r: null, interval_lo: null, interval_hi: null })).toBe('too_few');
  });
});

describe('court map on the committed data', () => {
  const team = INDEX.teams[0].team;
  it('shows the plain sentence, signs and tiers, and toggles to contest', () => {
    render(<TeamShotDefenceCourt data={TEAMS[team]} />);
    const court = screen.getByTestId('tsd-court');
    expect(court.getAttribute('data-kind')).toBe('share');
    const rim = TEAMS[team].zones.find((z) => z.zone === 'rim')!;
    expect(screen.getByTestId('tsd-sentence').textContent).toBe(tsdSentence(rim, 'share'));
    for (const z of TEAMS[team].zones) {
      const g = screen.getByTestId(`tsd-zone-${z.zone}`);
      expect(g.getAttribute('data-tier')).toBe(z.share.tier);
      if (z.share.value !== null) expect(g.getAttribute('data-sign')).toBe(z.share.value >= 0 ? 'more' : 'fewer');
    }
    fireEvent.click(screen.getByTestId('tsd-toggle-contest'));
    expect(court.getAttribute('data-kind')).toBe('contest');
    expect(screen.getByTestId('tsd-toggle-contest').getAttribute('aria-pressed')).toBe('true');
    expect(screen.getByTestId('tsd-sentence').textContent).toBe(tsdSentence(rim, 'contest'));
    // Hidden contest zones are labelled, not drawn.
    const hidden = TEAMS[team].zones.filter((z) => z.contest.tier === 'hidden');
    if (hidden.length) expect(within(court).getAllByText('not enough shots').length).toBeGreaterThanOrEqual(hidden.length);
  });

  it('labels an early read with its sample count in the detail', () => {
    const early = Object.values(TEAMS).find((t) => t.zones[0].share.tier === 'early_read');
    if (!early) return;
    render(<TeamShotDefenceCourt data={early} testIdPrefix="x" />);
    expect(screen.getByTestId('x-detail-tier').textContent).toContain(`Early read, unranked (${early.opponent_shots.toLocaleString('en-US')} opponent shots faced`);
  });
});

describe('Defense tab panel and team-page section', () => {
  it('renders the court, the scatter with tiers and both idea cards, without causal wording', () => {
    const { container } = render(<TeamShotDefencePanel index={INDEX} teams={TEAMS} />);
    expect(screen.getByTestId('tsd-court')).toBeTruthy();
    const dots = screen.getAllByTestId('tsd-scatter-dot');
    const shown = INDEX.scatter.filter((r) => r.rim.value !== null && r.three.value !== null);
    expect(dots.length).toBe(shown.length);
    const ranked = shown.filter((r) => r.rim.tier === 'ranked' && r.three.tier === 'ranked').length;
    expect(dots.filter((d) => d.getAttribute('data-tier') === 'ranked').length).toBe(ranked);
    expect(screen.getByTestId('tsd-idea-rim').textContent).toMatch(/Idea 1/);
    expect(screen.getByTestId('tsd-idea-mid').textContent).toMatch(/Idea 2/);
    expect(container.textContent).toMatch(/against this defence/);
    expect(container.textContent).toMatch(/opponents’ own shooting tendencies are not accounted for/);
    expect(container.textContent).not.toMatch(CAUSAL);
  });

  it('team section shows one defence and links to the Defense tab', () => {
    const team = INDEX.teams[1].team;
    render(<TeamShotDefencePanel index={INDEX} teams={{ [team]: TEAMS[team] }} fixedTeam={team} />);
    expect(screen.getByTestId('team-tsd-court').getAttribute('data-team')).toBe(team);
    expect(screen.queryByTestId('tsd-team-select')).toBeNull();
    expect(screen.getByTestId('team-tsd-defense-link').getAttribute('href')).toContain('view=team-shots');
  });
});
