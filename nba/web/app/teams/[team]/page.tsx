import React from 'react';
import Link from 'next/link';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';
import { notFound } from 'next/navigation';
import { TeamPageLayout, type TeamPageSection } from '@/components/fo-shared/TeamPageLayout';
import { ModelVsRealitySection } from '@/components/fo-shared/ModelVsReality';
import { ledgerGameHref, teamModelVsReality } from '@/lib/teamModelVsReality';
import { NbaFollowButton } from '@/lib/myTeams';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { PlayerDetailProvider } from '@/components/playerDetail/PlayerDetailContext';
import { PlayerName } from '@/components/playerDetail/PlayerName';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';
import { NBA_TEAMS_METADATA } from '@/lib/teams';
import { getRotationPilotSlugs } from '@/lib/rotationsData';
import { TeamShotDefencePanel } from '@/components/teamShotDefence/TeamShotDefencePanel';
import { readTeamShotDefence, readTeamShotDefenceIndex } from '@/lib/teamShotDefenceData';
import { TeamClutchSection } from '@/components/TeamClutch';
import { hasTeamClutch, readTeamClutch } from '@/lib/teamClutchData';
import {
  getTeamPageData,
  readCrosswalkTeams,
  type TeamPageData,
  type TeamScheduleGame,
} from '@/lib/teamPageData';

// Static export: one page per team in team_crosswalk.json.
export const dynamicParams = false;

export function generateStaticParams(): { team: string }[] {
  return readCrosswalkTeams().map((t) => ({ team: t.team.toUpperCase() }));
}

function teamFullName(team: string): string {
  return NBA_TEAMS_METADATA[team]?.fullName ?? team;
}

export function generateMetadata({ params }: { params: { team: string } }) {
  const name = teamFullName(params.team.toUpperCase());
  return {
    title: `${name}: Team Page`,
    description: `${name}: projected wins and standing, schedule and results, roster, payroll, coaching staff and rotations, from the site's published NBA data.`,
  };
}

const pct = (x: number): string => `${(x * 100).toFixed(1)}%`;
const money = (x: number | null): string => (x === null ? '—' : `$${x.toFixed(1)}M`);
const signedMoney = (x: number | null): string =>
  x === null ? '—' : `${x < 0 ? '−' : ''}$${Math.abs(x).toFixed(1)}M`;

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
            label="Record so far"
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
      <DataFreshness generatedAt={generatedAt} source={DATA_SOURCES.matchups} testId="team-schedule-freshness" />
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

// The roster mounts the shared player panel: a name opens it in place (front-office#285).
function RosterSection({ players }: { players: NonNullable<TeamPageData['roster']> }) {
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
              <tr key={`${p.player_id ?? ''}-${p.player_name}`} data-testid="team-roster-player">
                <td className="py-1.5 pr-3 font-sans">
                  <span data-player-id={p.player_id ?? undefined}>
                    <PlayerName id={p.player_id} name={p.player_name} />
                  </span>
                </td>
                <td className="py-1.5 pr-3 font-sans text-slate-300">{p.position ?? '—'}</td>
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
      <DataFreshness generatedAt={generatedAt} source={DATA_SOURCES.capSheet} testId="team-cap-freshness" />
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
        <Stat label="Payroll 2026-27" value={money(cap.totalPayroll2026)} />
        <Stat label="Cap tier" value={<span className="font-sans text-sm">{cap.cbaTier ?? '—'}</span>} />
        <Stat label="Room under tax line" value={signedMoney(cap.taxSpace2026)} />
        <Stat label="Room under first apron" value={signedMoney(cap.firstApronSpace2026)} />
        <Stat label="Luxury tax bill" value={money(cap.luxuryTaxBill)} note={cap.isRepeaterTax ? 'Repeater rates' : undefined} />
        <Stat label="Contracts listed" value={cap.contracts.length} />
      </dl>
      <p className="text-sm">
        <Link href="/cap-sheet" className="font-medium text-indigo-400 hover:underline">
          Cap sheet for every team
        </Link>
      </p>
    </div>
  );
}

function CoachSection({ coach }: { coach: NonNullable<TeamPageData['coach']> }) {
  const m = coach.metrics;
  const fmt = (x: number | null, d: number) => (x === null ? '—' : x.toFixed(d));
  return (
    <div className="space-y-3">
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
        <Stat label="Coach impact rating" value={fmt(m.coachImpactRating, 1)} note="0-100 composite" />
        <Stat
          label="Wins vs roster talent"
          value={`${m.coachingWinsAdded > 0 ? '+' : ''}${m.coachingWinsAdded.toFixed(1)}`}
          note="model residual, not a measured effect"
        />
        <Stat label="After-timeout offense" value={fmt(m.atoOffensivePpp, 3)} note={`pts per possession, ${m.atoOffPossessions} poss.`} />
        <Stat label="After-timeout defense" value={fmt(m.atoDefensivePppAllowed, 3)} note={`pts allowed per possession`} />
        <Stat
          label="Challenge success"
          value={m.challengeSuccessRate === null ? '—' : pct(m.challengeSuccessRate)}
          note={`${m.challengeAttempts} challenges`}
        />
      </dl>
      <DataFreshness generatedAt={coach.provenance.generatedAt} source="ESPN play-by-play via hoopR (SportsDataverse, CC BY 4.0); the model’s own variants" testId="team-coach-freshness" />
      <p className="text-sm">
        <Link href="/coaches" className="font-medium text-indigo-400 hover:underline">
          All coaching staffs
        </Link>
      </p>
    </div>
  );
}

export default async function TeamPage({ params }: { params: { team: string } }) {
  const team = params.team.toUpperCase();
  const known = readCrosswalkTeams().some((t) => t.team.toUpperCase() === team);
  if (!known) notFound();
  const data = getTeamPageData(team, await getRotationPilotSlugs());
  const name = teamFullName(team);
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
    sections.push({ id: 'cap', title: 'Payroll and cap', content: <CapSection cap={data.cap} generatedAt={data.capGeneratedAt} /> });
  }
  if (data.coach) {
    sections.push({ id: 'coach', title: 'Coaching staff', content: <CoachSection coach={data.coach} /> });
  }
  // Team defensive shot chart (front-office#337 DS-1): against this defence, vs the league.
  // TeamPageLayout (shared UI, synced from front-office) has a fixed list of section ids,
  // so this section is rendered after it with the same section styling until the shared
  // layout gains a slot for it.
  const shotIndex = readTeamShotDefenceIndex();
  const shotTeam = readTeamShotDefence(team);
  // Team clutch exposure (front-office#326, MB-2): rendered after the layout the same
  // way, as the Shot defence section above is.
  const clutch = readTeamClutch();
  if (data.rotationsSlug) {
    sections.push({
      id: 'rotations',
      title: 'Rotations',
      content: (
        <p className="text-sm text-slate-300">
          Lineups, pairings and minutes for the {name}:{' '}
          <Link href={`/rotations/${data.rotationsSlug}`} className="font-medium text-indigo-400 hover:underline" data-testid="team-rotations-link">
            {name} rotations
          </Link>
        </p>
      ),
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
            {p ? (
              <span>
                {p.conference}ern Conference · {p.division} Division
              </span>
            ) : null}
            <DataFreshness generatedAt={data.standingGeneratedAt} source={DATA_SOURCES.standings} className="mt-1" />
            {/* My Teams (front-office#313): the shared Follow button, mounted after hydration (see NbaFollowButton). */}
            <div className="mt-2 flex flex-wrap items-center gap-3">
              <NbaFollowButton team={team} teamName={name} />
              <Link
                href={`/teams/${team}/report`}
                className="text-sm font-medium text-indigo-400 hover:underline"
                data-testid="team-report-link"
              >
                Printable report
              </Link>
            </div>
          </>
        }
        sections={sections}
      />
      {shotIndex && shotTeam ? (
        <section
          className="fo-team-section mt-6"
          aria-labelledby="team-section-shot-defence"
          data-testid="team-section-shot-defence"
        >
          <h2 id="team-section-shot-defence">Shot defense</h2>
          <TeamShotDefencePanel index={shotIndex} teams={{ [team]: shotTeam }} fixedTeam={team} />
        </section>
      ) : null}
      {hasTeamClutch(clutch, team) ? (
        <section className="fo-team-section mt-6" aria-labelledby="team-section-clutch" data-testid="team-section-clutch">
          <h2 id="team-section-clutch">Clutch exposure</h2>
          <TeamClutchSection team={team} block={clutch.block} methods={clutch.methods} />
          <p className="mt-3 text-sm">
            <Link href="/momentum?view=clutch" className="font-medium text-indigo-400 hover:underline">
              Every team on the Momentum Board
            </Link>
          </p>
        </section>
      ) : null}
    </div>
  );
}
