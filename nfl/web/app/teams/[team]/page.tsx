import React from 'react';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { TeamPageLayout, type TeamPageSection } from '@/components/fo-shared/TeamPageLayout';
import { FollowButton } from '@/components/fo-shared/FollowButton';
import { ModelVsRealitySection } from '@/components/fo-shared/ModelVsReality';
import { ledgerGameHref, teamModelVsReality } from '@/lib/teamModelVsReality';
import { NFL_TEAMS_METADATA } from '@/lib/teams';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { TeamFreshness } from '@/components/teamPage/TeamFreshness';
import { LeaderSources } from '@/components/LeaderSources';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { DATA_SOURCES } from '@/lib/dataStamp';
import { getDefenceDeterrence, getLiveEventIds } from '@/lib/data';
import { teamSlice } from '@/lib/defenceDeterrence';
import { DefenceDeterrencePanel } from '@/components/defence/DefenceDeterrencePanel';
import type { CoachingFigure } from '@/lib/types';
import type { LeaderFormat } from '@/lib/playerLeadersTypes';
import {
  getTeamCodes,
  getTeamPageData,
  type TeamPageData,
  type TeamScheduleGame,
} from '@/lib/teamPageData';

// Static export: one page per team in team_epa_profiles.json.
export const dynamicParams = false;

export function generateStaticParams(): { team: string }[] {
  return getTeamCodes().map((team) => ({ team }));
}

export function generateMetadata({ params }: { params: { team: string } }) {
  const { data } = getTeamPageData(params.team);
  return {
    title: `${data.teamName}: Team Page`,
    description: `${data.teamName}: standing and projection, schedule and results, players, cap spending and head coach, from the site's published NFL data.`,
  };
}

const pct = (x: number | null | undefined, digits = 1): string =>
  typeof x === 'number' && Number.isFinite(x) ? `${(x * 100).toFixed(digits)}%` : '—';
const signed = (x: number, digits: number): string => `${x > 0 ? '+' : x < 0 ? '−' : ''}${Math.abs(x).toFixed(digits)}`;
const money = (x: number): string => `$${x.toFixed(1)}M`;
const ordinal = (n: number): string => {
  const s = ['th', 'st', 'nd', 'rd'];
  const v = n % 100;
  return `${n}${s[(v - 20) % 10] ?? s[v] ?? s[0]}`;
};
/**
 * Full club name for a forecast-ledger team code (nflverse codes, as on the team pages); the
 * code itself if unknown. Reads lib/teams.ts directly: TeamLink's teamPageCode lives in a
 * client module, so this server page cannot call it.
 */
const teamFullName = (t: string): string => NFL_TEAMS_METADATA[t.toUpperCase()]?.fullName ?? t;
const recordText = (w: number, l: number, t: number): string => (t > 0 ? `${w}-${l}-${t}` : `${w}-${l}`);

/**
 * Same display rules as formatLeaderValue in LeagueLeadersPanel. That module is a client
 * component, so its helper cannot be called while this server page renders.
 */
function leaderValue(value: number, format: LeaderFormat): string {
  if (!Number.isFinite(value)) return '—';
  switch (format) {
    case 'pct':
      return `${(value * 100).toFixed(1)}%`;
    case 'cpoe':
    case 'epa_total':
      return signed(value, 1);
    case 'epa_play':
      return signed(value, 2);
    case 'yards_play':
      return value.toFixed(2);
    case 'count':
      return Number.isInteger(value) ? String(value) : value.toFixed(1);
    default:
      return value.toFixed(1);
  }
}

function Stat({ label, value, note }: { label: string; value: React.ReactNode; note?: React.ReactNode }) {
  return (
    <div className="rounded-lg border border-slate-800 bg-surface/60 p-3">
      <dt className="text-xs text-slate-400">{label}</dt>
      <dd className="mt-0.5 font-mono text-base font-bold text-slate-100">{value}</dd>
      {note ? <dd className="mt-0.5 text-xs text-slate-400">{note}</dd> : null}
    </div>
  );
}

const captionCls = 'text-left text-xs font-semibold uppercase tracking-wide text-slate-400 pb-1';
const linkCls = 'font-medium text-indigo-400 hover:underline';

function StandingSection({ data }: { data: NonNullable<TeamPageData['standing']> }) {
  const s = data.standing;
  const r = data.record;
  const e = data.epa;
  return (
    <div className="space-y-3">
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4">
        {r ? (
          <Stat
            label="Record"
            value={recordText(r.wins, r.losses, r.ties)}
            note={`Points ${r.pointsFor}-${r.pointsAgainst} (${signed(r.pointsFor - r.pointsAgainst, 0)})`}
          />
        ) : null}
        <Stat
          label={`${s.division} place`}
          value={`${ordinal(data.divisionRank)} of ${data.divisionSize}`}
          note="By win %, then power rating"
        />
        {data.seed ? (
          <Stat
            label={`${data.seed.conference} seed`}
            value={data.seed.seed}
            note={data.seed.role === 'division_winner' ? 'Division leader' : 'Wild card'}
          />
        ) : null}
        <Stat label="Power rating" value={s.power_rating.toFixed(1)} note={`League rank ${s.rank} of 32`} />
        {s.projected_wins !== null ? (
          <Stat
            label="Projected wins"
            value={s.projected_wins.toFixed(1)}
            note={`80% range ${s.wins_p10}–${s.wins_p90}`}
          />
        ) : null}
        <Stat label="Playoff probability" value={pct(s.playoff_prob)} />
        <Stat label="Division title probability" value={pct(s.division_title_prob)} />
        <Stat label="Super Bowl probability" value={pct(s.super_bowl_prob)} />
        {e ? (
          <Stat
            label="Net EPA per play"
            value={signed(e.net_epa_per_play, 3)}
            note={`Offense ${signed(e.off_epa_per_play, 3)}, defense ${signed(e.def_epa_per_play, 3)} (last ${e.games_in_sample} games)`}
          />
        ) : null}
      </dl>
      <p className="text-sm">
        <Link href="/" className={linkCls}>
          Full standings
        </Link>
        {' · '}
        <Link href="/playoffs" className={linkCls}>
          Playoff picture
        </Link>
      </p>
    </div>
  );
}

function ScheduleRow({ g }: { g: TeamScheduleGame }) {
  const outcome = g.result
    ? `${g.result} ${g.team_score}-${g.opponent_score}`
    : g.win_prob !== null
      ? `Model: ${pct(g.win_prob)} win chance`
      : 'Not yet played';
  return (
    <tr data-testid="team-schedule-game" data-game-id={g.game_id} data-completed={g.is_completed ? 'true' : 'false'}>
      <td className="py-1.5 pr-3 font-mono text-xs text-slate-300 whitespace-nowrap">Wk {g.week}</td>
      <td className="py-1.5 pr-3 font-mono text-xs text-slate-300 whitespace-nowrap">{g.gameday}</td>
      <td className="py-1.5 pr-3 text-slate-200">
        <span className="text-slate-400">{g.home ? 'vs' : '@'}</span>{' '}
        <TeamLink team={g.opponent}>{g.opponent_name}</TeamLink>
      </td>
      <td
        className={`py-1.5 pr-3 font-mono text-xs ${
          g.result === 'W' ? 'text-emerald-300' : g.result === 'L' ? 'text-rose-300' : 'text-slate-300'
        }`}
      >
        {outcome}
      </td>
      <td className="py-1.5 text-right">
        <Link
          href={`/matchups?game=${encodeURIComponent(g.game_id)}`}
          className="text-xs font-medium text-indigo-400 hover:underline"
          data-testid="team-schedule-game-link"
          aria-label={`Game details: week ${g.week} ${g.home ? 'vs' : 'at'} ${g.opponent_name}`}
        >
          Game
        </Link>
      </td>
    </tr>
  );
}

function ScheduleTable({ caption, games }: { caption: string; games: TeamScheduleGame[] }) {
  return (
    <div className="overflow-x-auto">
      <table className="w-full text-sm">
        <caption className={captionCls}>
          {caption} ({games.length})
        </caption>
        <thead className="sr-only">
          <tr>
            <th scope="col">Week</th>
            <th scope="col">Date</th>
            <th scope="col">Opponent</th>
            <th scope="col">Result or model win chance</th>
            <th scope="col">Game details</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-slate-800/60">
          {games.map((g) => (
            <ScheduleRow key={g.game_id} g={g} />
          ))}
        </tbody>
      </table>
    </div>
  );
}

function ScheduleSection({
  team,
  games,
  generatedAt,
  eventIds,
}: {
  team: string;
  games: TeamScheduleGame[];
  generatedAt: string | undefined;
  eventIds: Record<string, string>;
}) {
  const played = games.filter((g) => g.is_completed).reverse();
  const upcoming = games.filter((g) => !g.is_completed);
  return (
    <div className="space-y-4">
      <TeamFreshness generatedAt={generatedAt} source={DATA_SOURCES.nflverse} />
      {/* Live scores and not-yet-published finals for today's games (front-office#351). */}
      <LiveResultStrip
        testId="team-live-results"
        games={upcoming
          .filter((g) => eventIds[g.game_id])
          .map((g) => ({
            game_id: g.game_id,
            event_id: eventIds[g.game_id],
            game_date: g.gameday,
            home_team: g.home ? team : g.opponent,
            away_team: g.home ? g.opponent : team,
            predicted_winner: g.predicted_winner,
          }))}
      />
      {upcoming.length > 0 ? <ScheduleTable caption="Upcoming" games={upcoming} /> : null}
      {played.length > 0 ? <ScheduleTable caption="Results, latest first" games={played} /> : null}
    </div>
  );
}

function RosterSection({ roster, generatedAt }: { roster: NonNullable<TeamPageData['roster']>; generatedAt: string | undefined }) {
  return (
    <div className="space-y-4">
      <TeamFreshness generatedAt={generatedAt} source={DATA_SOURCES.nflverse} />
      <p className="text-xs text-slate-400">
        The site publishes no full NFL roster. This lists the quarterbacks on file for live games, the
        skill-position players with a play style profile, and this team&apos;s players in the league-leader top 10s.
      </p>
      {roster.qbs.length > 0 ? (
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <caption className={captionCls}>Quarterbacks ({roster.qbs.length})</caption>
            <thead className="sr-only">
              <tr>
                <th scope="col">Player</th>
                <th scope="col">Role</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60 text-slate-200">
              {roster.qbs.map((q) => (
                <tr key={q.player_id} data-testid="team-roster-player">
                  <td className="py-1.5 pr-3">
                    <span data-player-id={q.player_id}><PlayerName id={q.player_id} name={q.name} /></span>
                  </td>
                  <td className="py-1.5 text-xs text-slate-400">{q.starter ? 'Current starter' : ''}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
      {roster.dna.length > 0 ? (
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <caption className={captionCls}>Play style profiles ({roster.dna.length})</caption>
            <thead>
              <tr className="text-left text-xs text-slate-400">
                <th scope="col" className="py-1.5 pr-3 font-semibold">Player</th>
                <th scope="col" className="py-1.5 pr-3 font-semibold">Pos</th>
                <th scope="col" className="py-1.5 pr-3 font-semibold">Archetype</th>
                <th scope="col" className="py-1.5 pr-3 text-right font-semibold">Games</th>
                <th scope="col" className="py-1.5 pr-3 text-right font-semibold">Rating</th>
                <th scope="col" className="py-1.5 text-right font-semibold">EPA/play</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60 text-slate-200">
              {roster.dna.map((p) => (
                <tr key={p.playerId} data-testid="team-roster-player">
                  <td className="py-1.5 pr-3">
                    <span data-player-id={p.playerId}><PlayerName id={p.playerId} name={p.playerName} /></span>
                  </td>
                  <td className="py-1.5 pr-3 text-slate-300">{p.position}</td>
                  <td className="py-1.5 pr-3 text-slate-300">{p.archetype ?? '—'}</td>
                  <td className="py-1.5 pr-3 text-right font-mono">{p.statsSummary.games}</td>
                  <td className="py-1.5 pr-3 text-right font-mono">
                    {p.overallRating !== null ? p.overallRating.toFixed(1) : '—'}
                  </td>
                  <td className="py-1.5 text-right font-mono">
                    {p.statsSummary.epaPerPlay !== null ? signed(p.statsSummary.epaPerPlay, 3) : '—'}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
      {roster.leaders.length > 0 ? (
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <caption className={captionCls}>League leaders, top 10 ({roster.leaders.length})</caption>
            <thead>
              <tr className="text-left text-xs text-slate-400">
                <th scope="col" className="py-1.5 pr-3 font-semibold">Player</th>
                <th scope="col" className="py-1.5 pr-3 font-semibold">Category</th>
                <th scope="col" className="py-1.5 pr-3 text-right font-semibold">Rank</th>
                <th scope="col" className="py-1.5 text-right font-semibold">Value</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60 text-slate-200">
              {roster.leaders.map((l) => (
                <tr key={`${l.card}-${l.player_id}`} data-testid="team-leader-row">
                  <td className="py-1.5 pr-3">
                    <span data-player-id={l.player_id}><PlayerName id={l.player_id} name={l.player} /></span>
                    {l.position ? <span className="ml-1.5 text-xs text-slate-400">{l.position}</span> : null}
                  </td>
                  <td className="py-1.5 pr-3 text-slate-300">{l.card}</td>
                  <td className="py-1.5 pr-3 text-right font-mono">{l.rank}</td>
                  <td className="py-1.5 text-right font-mono">{leaderValue(l.value, l.format)}</td>
                </tr>
              ))}
            </tbody>
          </table>
          <LeaderSources sources={roster.leaders.map((l) => l.source)} className="mt-1 text-[11px] text-slate-500" />
        </div>
      ) : null}
      <p className="text-sm">
        <Link href="/players" className={linkCls}>
          All players
        </Link>
        {' · '}
        <Link href="/player-dna" className={linkCls}>
          Play Style
        </Link>
      </p>
    </div>
  );
}

function CapSection({ cap, generatedAt }: { cap: NonNullable<TeamPageData['cap']>; generatedAt: string | undefined }) {
  const p = cap.profile;
  const groups = Object.entries(p.positional_spending).sort((a, b) => b[1].apy - a[1].apy);
  return (
    <div className="space-y-3">
      <TeamFreshness generatedAt={generatedAt} source={cap.source} />
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        <Stat label="Active contracts" value={p.total_active_contracts} />
        <Stat
          label="Average per year, all contracts"
          value={money(p.total_active_apy)}
          note={`${cap.season} cap ${money(cap.capCeiling)}`}
        />
        <Stat label="Total guaranteed" value={money(p.total_guaranteed)} />
      </dl>
      {groups.length > 0 ? (
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <caption className={captionCls}>Spending by position group</caption>
            <thead>
              <tr className="text-left text-xs text-slate-400">
                <th scope="col" className="py-1.5 pr-3 font-semibold">Group</th>
                <th scope="col" className="py-1.5 pr-3 text-right font-semibold">Contracts</th>
                <th scope="col" className="py-1.5 pr-3 text-right font-semibold">Per year</th>
                <th scope="col" className="py-1.5 text-right font-semibold">Share</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60 text-slate-200">
              {groups.map(([group, g]) => (
                <tr key={group}>
                  <td className="py-1.5 pr-3">{group}</td>
                  <td className="py-1.5 pr-3 text-right font-mono">{g.count}</td>
                  <td className="py-1.5 pr-3 text-right font-mono">{money(g.apy)}</td>
                  <td className="py-1.5 text-right font-mono">{g.pct.toFixed(1)}%</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
      {p.top_paid_players.length > 0 ? (
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <caption className={captionCls}>Highest paid ({p.top_paid_players.length})</caption>
            <thead>
              <tr className="text-left text-xs text-slate-400">
                <th scope="col" className="py-1.5 pr-3 font-semibold">Player</th>
                <th scope="col" className="py-1.5 pr-3 font-semibold">Pos</th>
                <th scope="col" className="py-1.5 pr-3 text-right font-semibold">Per year</th>
                <th scope="col" className="py-1.5 text-right font-semibold">Guaranteed</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60 text-slate-200">
              {p.top_paid_players.map((c) => (
                <tr key={`${c.player}-${c.position}`} data-testid="team-cap-contract">
                  <td className="py-1.5 pr-3">{c.player}</td>
                  <td className="py-1.5 pr-3 text-slate-300">{c.position}</td>
                  <td className="py-1.5 pr-3 text-right font-mono">{money(c.apy)}</td>
                  <td className="py-1.5 text-right font-mono">{money(c.guaranteed)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
      <p className="text-sm">
        <Link href="/cap-sheet" className={linkCls}>
          Cap sheet for every team
        </Link>
      </p>
    </div>
  );
}

const figure = (f: CoachingFigure, unit: string, digits = 1): string =>
  f.value === null ? `Too few (${f.n} of ${f.min_n})` : `${f.value.toFixed(digits)}${unit}`;

function CoachSection({ coach, generatedAt }: { coach: NonNullable<TeamPageData['coach']>; generatedAt: string | undefined }) {
  return (
    <div className="space-y-3">
      <TeamFreshness generatedAt={generatedAt} source={DATA_SOURCES.nflverseFtn} />
      <p className="text-sm text-slate-300">
        <span className="font-semibold text-white">{coach.head_coach}</span>, head coach
        {coach.since_week !== null ? ` since week ${coach.since_week}` : ''} ({coach.games_coached} games this season,{' '}
        {coach.tenure_seasons} {coach.tenure_seasons === 1 ? 'season' : 'seasons'} with the team).
      </p>
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4">
        <Stat
          label="Career record"
          value={coach.career_record}
          note={coach.super_bowl_wins > 0 ? `${coach.super_bowl_wins} Super Bowl wins` : undefined}
        />
        <Stat label="4th-down go rate" value={figure(coach.fourth_down_go_rate, '%')} />
        <Stat label="Pass rate over expected" value={figure(coach.pass_rate_over_expected, ' pts')} />
        <Stat label="Seconds per play (neutral)" value={figure(coach.seconds_per_play, 's')} />
      </dl>
      <p className="text-sm">
        <Link href="/coaches" className={linkCls}>
          All head coaches
        </Link>
      </p>
    </div>
  );
}

/**
 * Defence deterrence and contest (front-office#339). Rendered after the shared TeamPageLayout
 * with the same section markup, because the layout's section ids are a closed list owned by
 * the shared UI lane (fo-shared); moving it inside needs a 'defence' id there.
 */
function DefenceSection({ team }: { team: string }) {
  const payload = getDefenceDeterrence();
  const slice = payload ? teamSlice(payload, team) : null;
  if (!payload || !slice) return null;
  return (
    <section className="fo-team-section mt-6" aria-labelledby="team-section-defence" data-testid="team-section-defence">
      <h2 id="team-section-defence">Against this defense</h2>
      <div className="space-y-3">
        <TeamFreshness generatedAt={payload.generated_at} source={DATA_SOURCES.nflverse} />
        <p className="text-sm text-slate-300">
          Where opponents threw and ran against this defense, and how those plays went, compared with what the same offenses
          did against every other defense.
        </p>
        <DefenceDeterrencePanel
          team={slice}
          season={payload.season}
          throughWeek={payload.through_week}
          limits={payload.limits}
          defaults={payload.default_view ?? null}
        />
        <p className="text-sm">
          <Link href="/passing" className={linkCls}>
            Every defense on the passing charts page
          </Link>
          {' · '}
          <Link href="/methodology/#defence-deterrence" className={linkCls}>
            How these are measured
          </Link>
        </p>
      </div>
    </section>
  );
}

export default function TeamPage({ params }: { params: { team: string } }) {
  const team = params.team;
  if (!getTeamCodes().includes(team)) notFound();
  const bundle = getTeamPageData(team);
  const { data } = bundle;

  const sections: TeamPageSection[] = [];
  if (data.standing) {
    sections.push({ id: 'standing', title: 'Standing and projection', content: <StandingSection data={data.standing} /> });
  }
  if (data.schedule) {
    sections.push({
      id: 'schedule',
      title: 'Schedule and results',
      content: <ScheduleSection team={team} games={data.schedule} generatedAt={bundle.scheduleGeneratedAt} eventIds={getLiveEventIds()} />,
    });
  }
  if (data.roster) {
    sections.push({
      id: 'roster',
      title: 'Players',
      content: <RosterSection roster={data.roster} generatedAt={bundle.rosterGeneratedAt} />,
    });
  }
  if (data.cap) {
    sections.push({ id: 'cap', title: 'Cap spending', content: <CapSection cap={data.cap} generatedAt={bundle.capGeneratedAt} /> });
  }
  if (data.coach) {
    sections.push({
      id: 'coach',
      title: 'Head coach',
      content: <CoachSection coach={data.coach} generatedAt={bundle.coachGeneratedAt} />,
    });
  }

  // Model vs reality (front-office#300, SB-7): forecast ledger only; absent below 10 games.
  const mvr = teamModelVsReality(team);
  if (mvr) {
    sections.push({
      id: 'model-vs-reality',
      title: 'Model vs reality',
      content: (
        <ModelVsRealitySection
          stats={mvr}
          teamName={data.teamName}
          gameHref={ledgerGameHref}
          teamLabel={(t) => <TeamLink team={t}>{teamFullName(t)}</TeamLink>}
        />
      ),
    });
  }

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8">
      {/* One player panel for the page: roster and leader names open it in place (front-office#285). */}
      <PlayerDetailProvider>
      <TeamPageLayout
        team={team}
        teamName={data.teamName}
        logo={<TeamLogo team={team} size="xl" />}
        backHref="/teams"
        subtitle={
          <>
            {data.division ? <span>{data.division}</span> : null}
            <TeamFreshness generatedAt={bundle.standingGeneratedAt} source={DATA_SOURCES.nflverse} testId="data-stamp" />
            {/* My Teams (front-office#314): saved in this browser only; the shared button reads it after hydration. */}
            <div className="mt-2">
              <FollowButton sport="nfl" team={team} teamName={data.teamName} />
            </div>
          </>
        }
        sections={sections}
      />
      <DefenceSection team={team} />
      </PlayerDetailProvider>
    </div>
  );
}
