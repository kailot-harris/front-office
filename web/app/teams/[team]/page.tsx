import React from 'react';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { TeamPageLayout, type TeamPageSection } from '@/components/fo-shared/TeamPageLayout';
import { FollowButton } from '@/components/fo-shared/FollowButton';
import { ModelVsRealitySection } from '@/components/fo-shared/ModelVsReality';
import { ledgerBacktestMadeOn, ledgerGameHref, teamModelVsReality } from '@/lib/teamModelVsReality';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { ScheduleSection } from '@/components/teamPage/TeamScheduleSection';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';
import { MLB_TEAMS_METADATA } from '@/lib/teams';
import { getCoachingStaffs } from '@/lib/data';
import type { CoachingTeam } from '@/lib/coaching/types';
import { coachAnchor, recordText, tenureText } from '@/lib/coaching/view';
import type { PlayerProjection } from '@/lib/types';
import {
  getTeamCodes,
  getTeamPageData,
  type TeamPageData,
} from '@/lib/teamPageData';

// Static export: one page per team in projections_season_teams.json.
export const dynamicParams = false;

export function generateStaticParams(): { team: string }[] {
  return getTeamCodes().map((team) => ({ team }));
}

function teamFullName(team: string): string {
  return MLB_TEAMS_METADATA[team]?.fullName ?? team;
}

export function generateMetadata({ params }: { params: { team: string } }) {
  const name = teamFullName(params.team);
  return {
    title: `${name}: Team Page`,
    description: `${name}: projected wins and standing, schedule and results, roster projections and payroll, from the site's published MLB data.`,
  };
}

const pct = (x: number): string => `${(x * 100).toFixed(1)}%`;
const money = (x: number | null): string => (x === null ? '—' : `$${x.toFixed(1)}M`);
const ordinal = (n: number): string => {
  const s = ['th', 'st', 'nd', 'rd'];
  const v = n % 100;
  return `${n}${s[(v - 20) % 10] ?? s[v] ?? s[0]}`;
};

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
  const runDiff = r ? r.runsFor - r.runsAgainst : 0;
  return (
    <div className="space-y-3">
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
        <Stat
          label="Projected wins"
          value={p.ensemble_mean_wins.toFixed(1)}
          note={`80% range ${p.ensemble_p10.toFixed(0)}–${p.ensemble_p90.toFixed(0)}`}
        />
        <Stat label="Elo rating" value={p.elo_rating.toFixed(0)} />
        <Stat
          label={`${p.division} rank`}
          value={`${ordinal(data.divisionRank)} of ${data.divisionSize}`}
          note={`${p.league}: ${ordinal(data.leagueRank)} of ${data.leagueSize}, by projected wins`}
        />
        <Stat label="Playoff chance" value={pct(p.ensemble_playoff_prob)} />
        <Stat label="World Series chance" value={pct(p.ensemble_title_prob)} />
        {r ? (
          <Stat
            label="Regular-season record"
            value={`${r.wins}-${r.losses}`}
            note={`Run diff ${runDiff > 0 ? '+' : runDiff < 0 ? '−' : ''}${Math.abs(runDiff)}`}
          />
        ) : null}
      </dl>
      <p className="text-sm">
        <Link href="/teams" className="font-medium text-indigo-400 hover:underline">
          Full standings table
        </Link>
      </p>
    </div>
  );
}

function RosterTable({ caption, players, workload }: { caption: string; players: PlayerProjection[]; workload: string }) {
  const first = players[0];
  return (
    <div className="overflow-x-auto">
      <table className="w-full text-sm">
        <caption className="text-left text-xs font-semibold uppercase tracking-wide text-slate-400 pb-1">
          {caption} ({players.length})
        </caption>
        <thead>
          <tr className="text-left text-xs text-slate-400">
            <th scope="col" className="py-1.5 pr-3 font-semibold">Player</th>
            <th scope="col" className="py-1.5 pr-3 font-semibold">Pos</th>
            <th scope="col" className="py-1.5 pr-3 text-right font-semibold">Age</th>
            <th scope="col" className="py-1.5 pr-3 text-right font-semibold">{workload}</th>
            <th scope="col" className="py-1.5 pr-3 text-right font-semibold">{first.stat1_label}</th>
            <th scope="col" className="py-1.5 pr-3 text-right font-semibold">{first.stat2_label}</th>
            <th scope="col" className="py-1.5 text-right font-semibold">{first.count1_label}</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-slate-800/60 font-mono text-slate-200">
          {players.map((p) => (
            <tr key={p.player_id} data-testid="team-roster-player">
              <td className="py-1.5 pr-3 font-sans">
                <span data-player-id={p.player_id}>
                  <PlayerName id={p.player_id} name={p.player_name} />
                </span>
              </td>
              <td className="py-1.5 pr-3 font-sans text-slate-300">{p.position}</td>
              <td className="py-1.5 pr-3 text-right">{p.age}</td>
              <td className="py-1.5 pr-3 text-right">{p.proj_workload.toFixed(0)}</td>
              <td className="py-1.5 pr-3 text-right">
                {p.player_type === 'Batter' ? p.stat1_pooled.toFixed(3) : p.stat1_pooled.toFixed(2)}
              </td>
              <td className="py-1.5 pr-3 text-right">
                {p.player_type === 'Batter' ? p.stat2_pooled.toFixed(3) : p.stat2_pooled.toFixed(2)}
              </td>
              <td className="py-1.5 text-right">{p.count1_val.toFixed(0)}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function RosterSection({ roster }: { roster: NonNullable<TeamPageData['roster']> }) {
  return (
    <div className="space-y-4">
      {roster.batters.length > 0 ? <RosterTable caption="Hitters" players={roster.batters} workload="Proj PA" /> : null}
      {roster.pitchers.length > 0 ? <RosterTable caption="Pitchers" players={roster.pitchers} workload="Proj IP" /> : null}
      <p className="text-xs text-slate-400">
        Season projections from the players model.{' '}
        <Link href="/players" className="font-medium text-indigo-400 hover:underline">
          All player projections
        </Link>
      </p>
    </div>
  );
}

function CapSection({ cap, generatedAt }: { cap: NonNullable<TeamPageData['cap']>; generatedAt: string | undefined }) {
  const top = [...cap.contracts].sort((a, b) => (b.salary2026 ?? 0) - (a.salary2026 ?? 0));
  return (
    <div className="space-y-3">
      <DataFreshness generatedAt={generatedAt} />
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
        <Stat label="Payroll 2026" value={money(cap.payroll2026)} />
        <Stat label="Payroll 2027" value={money(cap.payroll2027)} />
        <Stat label="CBT tier" value={<span className="font-sans text-sm">{cap.cbtTier}</span>} />
        <Stat label="Room under CBT threshold" value={money(cap.cbtSpace2026)} />
        <Stat label="CBT tax bill" value={money(cap.cbtTaxBill)} note={cap.isRepeater ? 'Repeater rates' : undefined} />
      </dl>
      {top.length > 0 ? (
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <caption className="text-left text-xs font-semibold uppercase tracking-wide text-slate-400 pb-1">
              Contracts listed ({top.length})
            </caption>
            <thead>
              <tr className="text-left text-xs text-slate-400">
                <th scope="col" className="py-1.5 pr-3 font-semibold">Player</th>
                <th scope="col" className="py-1.5 pr-3 font-semibold">Pos</th>
                <th scope="col" className="py-1.5 pr-3 font-semibold">Type</th>
                <th scope="col" className="py-1.5 text-right font-semibold">2026 salary</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/60 text-slate-200">
              {top.map((c, i) => (
                <tr key={`${c.playerId}-${i}`} data-testid="team-cap-contract">
                  <td className="py-1.5 pr-3">
                    <span data-player-id={c.playerId}>
                      <PlayerName id={c.playerId} name={c.playerName} />
                    </span>
                  </td>
                  <td className="py-1.5 pr-3 text-slate-300">{c.position}</td>
                  <td className="py-1.5 pr-3 text-slate-300">{c.contractType}</td>
                  <td className="py-1.5 text-right font-mono">{money(c.salary2026)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : null}
      <p className="text-sm">
        <Link href="/cap-sheet" className="font-medium text-indigo-400 hover:underline">
          Payroll sheet for every team
        </Link>
      </p>
    </div>
  );
}

// Coaching (front-office#291): manager and records from coaching_staffs.json, linking to
// the club's entry on /coaches.
function CoachingSection({ entry, season, staffAsOf }: { entry: CoachingTeam; season: number; staffAsOf: string }) {
  const m = entry.manager;
  return (
    <div className="space-y-3" data-testid="team-coaching">
      {m ? (
        <dl className="grid grid-cols-2 gap-3 sm:grid-cols-3">
          <Stat
            label={m.interim ? 'Interim manager' : 'Manager'}
            value={<span className="font-sans text-sm">{m.name}</span>}
            note={tenureText(entry, season)}
          />
          <Stat label="Record with the club" value={recordText(m.club_record)} note="Regular season" />
          <Stat label="Career record" value={recordText(m.career_record)} note="Regular season" />
        </dl>
      ) : (
        <p className="text-sm text-slate-400">MLB lists no manager for this club as of {staffAsOf}.</p>
      )}
      <p className="text-sm">
        <Link
          href={`/coaches#${coachAnchor(entry.team)}`}
          className="font-medium text-indigo-400 hover:underline"
          data-testid="team-coaching-link"
        >
          Coaching staff and manager tendencies
        </Link>
      </p>
    </div>
  );
}

export default function TeamPage({ params }: { params: { team: string } }) {
  const team = params.team;
  if (!getTeamCodes().includes(team)) notFound();
  const { data, standingGeneratedAt, scheduleGeneratedAt, capGeneratedAt } = getTeamPageData(team);
  const name = data.standing?.projection.full_name ?? teamFullName(team);
  const p = data.standing?.projection;

  const sections: TeamPageSection[] = [];
  if (data.standing) {
    sections.push({ id: 'standing', title: 'Standing and projection', content: <StandingSection data={data.standing} /> });
  }
  if (data.schedule) {
    sections.push({
      id: 'schedule',
      title: 'Schedule and results',
      content: <ScheduleSection team={team} games={data.schedule} generatedAt={scheduleGeneratedAt} />,
    });
  }
  if (data.roster) {
    sections.push({ id: 'roster', title: 'Roster', content: <RosterSection roster={data.roster} /> });
  }
  if (data.cap) {
    sections.push({ id: 'cap', title: 'Payroll and CBT', content: <CapSection cap={data.cap} generatedAt={capGeneratedAt} /> });
  }

  const coaching = getCoachingStaffs();
  const coachEntry = coaching?.teams.find((t) => t.team === team);
  if (coaching && coachEntry) {
    sections.push({
      id: 'coach',
      title: 'Coaching',
      content: <CoachingSection entry={coachEntry} season={coaching.season} staffAsOf={coaching.staff_as_of} />,
    });
  }

  // Model vs reality (front-office#300, SB-7): forecast ledger only; absent below 10 games.
  const mvr = teamModelVsReality(team);
  const backtestMadeOn = ledgerBacktestMadeOn();
  if (mvr) {
    sections.push({
      id: 'model-vs-reality',
      title: 'Model vs reality',
      content: (
        <>
          <ModelVsRealitySection
            stats={mvr}
            teamName={name}
            gameHref={ledgerGameHref}
            teamLabel={(t) => <TeamLink team={t}>{teamFullName(t)}</TeamLink>}
          />
          {mvr.kind === 'backtest' && backtestMadeOn ? (
            <p className="mt-3 text-xs text-slate-400" data-testid="model-vs-reality-backtest-note">
              This backtest was made on {backtestMadeOn} with the model settings in use then. The Matchups page shows
              the current model replayed over the season, so a game&apos;s percentage there can differ from the one
              here.{' '}
              <Link href="/matchups/methodology/#replay" className="text-indigo-400 underline">
                What changed
              </Link>
            </p>
          ) : null}
        </>
      ),
    });
  }

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8">
      <PlayerDetailProvider>
      <TeamPageLayout
        team={team}
        teamName={name}
        logo={<TeamLogo team={team} size="xl" />}
        backHref="/teams"
        subtitle={
          <>
            {p ? <span>{p.division}</span> : null}
            <DataFreshness generatedAt={standingGeneratedAt} source={DATA_SOURCES.standings} />
            {/* My Teams (front-office#316): shared toggle; shows "Follow" until hydration. */}
            <div className="mt-2">
              <FollowButton sport="mlb" team={team} teamName={name} />
            </div>
          </>
        }
        sections={sections}
      />
      </PlayerDetailProvider>
    </div>
  );
}
