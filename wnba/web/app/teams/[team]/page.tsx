import React from 'react';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { TeamPageLayout, type TeamPageSection } from '@/components/fo-shared/TeamPageLayout';
import { FollowButton } from '@/components/fo-shared/FollowButton';
import { ModelVsRealitySection } from '@/components/fo-shared/ModelVsReality';
import { ledgerGameHref, teamModelVsReality } from '@/lib/teamModelVsReality';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { COACHING_NO_DATA } from '@/lib/coachingTypes';
import { DataStamp } from '@/components/DataStamp';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { WNBA_TEAMS_METADATA } from '@/lib/teams';
import { getTeamPageData, readTeamCodes, type TeamPageData, type TeamScheduleGame } from '@/lib/teamPageData';

// Static export: one page per team code in projections_season_teams.json.
export const dynamicParams = false;

export function generateStaticParams(): { team: string }[] {
  return readTeamCodes().map((team) => ({ team }));
}

function teamFullName(team: string, data?: TeamPageData): string {
  return WNBA_TEAMS_METADATA[team]?.fullName ?? data?.standing?.projection.team_name ?? team;
}

export function generateMetadata({ params }: { params: { team: string } }) {
  const name = teamFullName(params.team);
  return {
    title: `${name}: Team Page`,
    description: `${name}: projected wins and standing, schedule and results, roster, cap rules and coaching staff, from the site's published WNBA data.`,
  };
}

const pct = (x: number): string => `${(x * 100).toFixed(1)}%`;
const money = (x: number): string => `$${x.toFixed(2)}M`;

function Stat({ label, value, note }: { label: string; value: React.ReactNode; note?: React.ReactNode }) {
  return (
    <div className="rounded-lg border border-slate-800 bg-surface/60 p-3">
      <dt className="text-xs text-slate-400">{label}</dt>
      <dd className="mt-0.5 font-mono text-base font-bold text-slate-100">{value}</dd>
      {note ? <dd className="mt-0.5 text-xs text-slate-400">{note}</dd> : null}
    </div>
  );
}

function StandingSection({ data }: { data: NonNullable<TeamPageData['standing']> }) {
  const p = data.projection;
  const r = data.record;
  return (
    <div className="space-y-3">
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
        <Stat
          label="Projected wins"
          value={p.ensemble_mean_wins.toFixed(1)}
          note={`80% range ${p.ensemble_p10.toFixed(0)}–${p.ensemble_p90.toFixed(0)}`}
        />
        <Stat label="Projected record" value={`${p.proj_wins.toFixed(0)}-${p.proj_losses.toFixed(0)}`} />
        <Stat label={`${p.conference} rank`} value={`${data.conferenceRank} of ${data.conferenceSize}`} note="by projected wins" />
        <Stat label="Playoff chance" value={pct(p.ensemble_playoff_prob)} />
        <Stat label="Title chance" value={pct(p.ensemble_title_prob)} />
        {r ? (
          <Stat
            label="Regular-season record"
            value={`${r.wins}-${r.losses}`}
            note={`Point diff ${r.pointsFor - r.pointsAgainst > 0 ? '+' : ''}${r.pointsFor - r.pointsAgainst}`}
          />
        ) : null}
      </dl>
      <p className="text-sm">
        <Link href="/?tab=table" className="font-medium text-indigo-400 hover:underline">
          Full standings table
        </Link>
      </p>
    </div>
  );
}

function ScheduleRow({ g }: { g: TeamScheduleGame }) {
  const outcome = g.result
    ? `${g.result} ${g.team_score}-${g.opponent_score}`
    : g.is_completed
      ? 'Final'
      : g.win_prob !== null
        ? `Model: ${pct(g.win_prob)} win chance`
        : 'Scheduled';
  return (
    <tr data-testid="team-schedule-game" data-game-id={g.game_id} data-completed={g.is_completed ? 'true' : 'false'}>
      <td className="py-1.5 pr-3 font-mono text-xs text-slate-300 whitespace-nowrap">{g.game_date}</td>
      <td className="py-1.5 pr-3 text-slate-200">
        <span className="text-slate-400">{g.home ? 'vs' : '@'}</span>{' '}
        <TeamLink team={g.opponent}>{g.opponent_name}</TeamLink>
        {g.season_type === 'postseason' ? <span className="ml-2 text-xs text-amber-300">Playoffs</span> : null}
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
          aria-label={`Game details: ${g.home ? 'vs' : 'at'} ${g.opponent_name}, ${g.game_date}`}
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
        <caption className="text-left text-xs font-semibold uppercase tracking-wide text-slate-400 pb-1">
          {caption} ({games.length})
        </caption>
        <thead className="sr-only">
          <tr>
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

function ScheduleSection({ team, games, generatedAt }: { team: string; games: TeamScheduleGame[]; generatedAt: string | null }) {
  const played = games.filter((g) => g.is_completed).reverse();
  const upcoming = games.filter((g) => !g.is_completed);
  return (
    <div className="space-y-4">
      <DataStamp generatedAt={generatedAt} source="ESPN schedules and box scores via wehoop (SportsDataverse, CC BY 4.0)" />
      {/* Live scores and not-yet-published finals for today's games (front-office#351). */}
      <LiveResultStrip
        testId="team-live-results"
        games={upcoming.map((g) => ({
          game_id: g.game_id,
          game_date: g.game_date,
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

function RosterSection({ players }: { players: NonNullable<TeamPageData['roster']> }) {
  // The roster mounts the page's player panel (front-office#285): names open it in place.
  return (
    <PlayerDetailProvider>
      <div className="overflow-x-auto">
        <table className="w-full text-sm">
          <caption className="sr-only">Roster with season projections</caption>
          <thead>
            <tr className="text-left text-xs text-slate-400">
              <th scope="col" className="py-1.5 pr-3 font-semibold">Player</th>
              <th scope="col" className="py-1.5 pr-3 font-semibold">Pos</th>
              <th scope="col" className="py-1.5 pr-3 text-right font-semibold">Games</th>
              <th scope="col" className="py-1.5 pr-3 text-right font-semibold">MPG</th>
              <th scope="col" className="py-1.5 pr-3 text-right font-semibold">PTS</th>
              <th scope="col" className="py-1.5 pr-3 text-right font-semibold">REB</th>
              <th scope="col" className="py-1.5 text-right font-semibold">AST</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-800/60 font-mono text-slate-200">
            {players.map((p) => (
              <tr key={`${p.player_id}-${p.player_name}`} data-testid="team-roster-player">
                <td className="py-1.5 pr-3 font-sans">
                  <span data-player-id={p.player_id || undefined}>
                    <PlayerName id={p.player_id} name={p.player_name} />
                  </span>
                </td>
                <td className="py-1.5 pr-3 font-sans text-slate-300">{p.position || '—'}</td>
                <td className="py-1.5 pr-3 text-right">{p.proj_games.toFixed(0)}</td>
                <td className="py-1.5 pr-3 text-right">{p.proj_mpg.toFixed(1)}</td>
                <td className="py-1.5 pr-3 text-right">{p.proj_pts.toFixed(1)}</td>
                <td className="py-1.5 pr-3 text-right">{p.proj_reb.toFixed(1)}</td>
                <td className="py-1.5 text-right">{p.proj_ast.toFixed(1)}</td>
              </tr>
            ))}
          </tbody>
        </table>
        <p className="mt-2 text-xs text-slate-400">Per-game season projections. Sorted by projected minutes.</p>
      </div>
    </PlayerDetailProvider>
  );
}

function CapSection({ cap, generatedAt }: { cap: NonNullable<TeamPageData['cap']>; generatedAt: string | null }) {
  return (
    <div className="space-y-3">
      <DataStamp generatedAt={generatedAt} source="WNBA CBA cap rules; rosters from ESPN via wehoop (SportsDataverse, CC BY 4.0)" />
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        <Stat label="Hard salary cap" value={money(cap.hardSalaryCap)} />
        <Stat label="Cap floor" value={money(cap.capFloor)} />
        <Stat label="Players rostered" value={cap.rosterCount} />
        {cap.corePlayer ? <Stat label="Core player" value={<span className="font-sans text-sm">{cap.corePlayer}</span>} /> : null}
      </dl>
      <p className="text-xs text-slate-400">
        Team payroll is not shown: no verified WNBA contract data is published yet.
      </p>
    </div>
  );
}

function CoachSection({ coach }: { coach: NonNullable<TeamPageData['coach']> }) {
  const m = coach.metrics;
  const h = coach.headCoach;
  return (
    <div className="space-y-3">
      <p className="text-sm text-slate-200">
        <span className="font-semibold text-white">{h.name}</span>, head coach since {h.tenureStart} ({h.tenureYears}{' '}
        {h.tenureYears === 1 ? 'season' : 'seasons'})
      </p>
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
        <Stat
          label="Coach impact rating"
          value={m.coachImpactRating == null ? COACHING_NO_DATA : m.coachImpactRating.toFixed(0)}
          note={m.coachImpactRating == null ? 'not rated: no challenge rate' : '0-100 composite'}
        />
        <Stat
          label="Wins vs roster talent"
          value={`${m.coachingWinsAdded > 0 ? '+' : ''}${m.coachingWinsAdded.toFixed(1)}`}
          note="model residual, not a measured effect"
        />
        <Stat label="After-timeout offense" value={m.atoOffensivePpp.toFixed(3)} note={`pts per possession, ${m.atoOffPossessions} poss.`} />
        <Stat label="After-timeout defense" value={m.atoDefensivePppAllowed.toFixed(3)} note="pts allowed per possession" />
        <Stat
          label="Challenge success"
          value={m.challengeSuccessRate == null ? COACHING_NO_DATA : pct(m.challengeSuccessRate)}
          note={`${m.challengeAttempts} challenges`}
        />
      </dl>
      <p className="text-sm">
        <Link href="/coaches" className="font-medium text-indigo-400 hover:underline">
          All coaching staffs
        </Link>
      </p>
    </div>
  );
}

export default function TeamPage({ params }: { params: { team: string } }) {
  const team = params.team;
  if (!readTeamCodes().includes(team)) notFound();
  const data = getTeamPageData(team);
  const name = teamFullName(team, data);
  const p = data.standing?.projection;

  const sections: TeamPageSection[] = [];
  if (data.standing) {
    sections.push({ id: 'standing', title: 'Standing and projection', content: <StandingSection data={data.standing} /> });
  }
  if (data.schedule) {
    sections.push({
      id: 'schedule',
      title: 'Schedule and results',
      content: <ScheduleSection team={team} games={data.schedule} generatedAt={data.scheduleGeneratedAt} />,
    });
  }
  if (data.roster) {
    sections.push({ id: 'roster', title: 'Roster', content: <RosterSection players={data.roster} /> });
  }
  if (data.cap) {
    sections.push({ id: 'cap', title: 'Salary cap', content: <CapSection cap={data.cap} generatedAt={data.capGeneratedAt} /> });
  }
  if (data.coach) {
    sections.push({ id: 'coach', title: 'Coaching staff', content: <CoachSection coach={data.coach} /> });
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
          teamName={name}
          gameHref={ledgerGameHref}
          teamLabel={(t) => <TeamLink team={t}>{teamFullName(t)}</TeamLink>}
        />
      ),
    });
  }

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8">
      <TeamPageLayout
        team={team}
        teamName={name}
        logo={<TeamLogo team={team} size="xl" />}
        backHref="/teams"
        subtitle={
          <>
            {p ? <span>{p.conference}ern Conference</span> : null}
            <DataStamp generatedAt={data.standingGeneratedAt} source="ESPN box scores and schedules via wehoop (SportsDataverse, CC BY 4.0)" />
            {/* My Teams (front-office#315): saved in this browser only; renders "Follow" until hydrated. */}
            <div className="mt-2">
              <FollowButton sport="wnba" team={team} teamName={name} />
            </div>
          </>
        }
        sections={sections}
      />
    </div>
  );
}
