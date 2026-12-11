/**
 * "Percentiles, z-scores and outliers" section of /methodology (front-office#385,
 * convention docs/zscore-convention.md on front-office#344). Server component: the
 * per-stat table is read at build time from the two published blocks
 * (player_leaders.json and projections_season_players.standard_scores.json);
 * nothing here is computed. The clutch and spatial stats have no reliability curve
 * yet (front-office#335) and are listed as pending in prose.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import type { PlayerLeadersPayload } from '@/lib/playerLeadersTypes';
import { standardScoreMethodRows } from '@/lib/standardScoreDisplay';

function readJson<T>(file: string): T | null {
  try {
    return JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', file), 'utf-8')) as T;
  } catch {
    return null;
  }
}

const card = 'rounded-xl border border-slate-800 bg-surface-raised/60 p-4';
const tableWrap = 'relative overflow-x-auto rounded-lg border border-slate-800';
const th = 'px-3 py-2 font-semibold text-left';
const td = 'px-3 py-2';
const mono = 'font-mono tabular-nums';

export function StandardScoresMethodology() {
  const leaders = readJson<PlayerLeadersPayload>('player_leaders.json');
  const projections = readJson<{ standard_scores?: StandardScoresBlock }>(
    'projections_season_players.standard_scores.json',
  )?.standard_scores ?? null;
  const leaderBlock = leaders?.standard_scores ?? null;
  const rows = standardScoreMethodRows(
    leaders ? { cards: leaders.cards, block: leaderBlock } : null,
    projections,
  );
  const threshold = leaderBlock?.outlier_abs_z ?? projections?.outlier_abs_z ?? 2;
  const season = leaderBlock?.season ?? projections?.season ?? null;

  return (
    <div className="space-y-3" data-testid="standard-scores-methodology">
      <div className={`${card} space-y-3`}>
        <ul className="list-disc pl-5 space-y-2">
          <li>
            <strong className="text-slate-100">Percentile (mid-rank):</strong> 100 &times; (players below the value +
            half of the players tied with it) / players in the group, counting the player. It is never exactly 0 or 100
            and is shown as a whole-number ordinal (&ldquo;92nd&rdquo;). It follows the raw value: for stats where lower
            is better (ERA, strikeout rate for a batter) the figure is not flipped, and the tooltip says so in words.
          </li>
          <li>
            <strong className="text-slate-100">z-score, five types:</strong> <em>standard</em> is (value &minus; group
            mean) / group standard deviation, for stats that are roughly bell-shaped (wOBA, xFIP);{' '}
            <em>square-root scale</em> does the same on the square root of the value, for counts (home runs, saves,
            innings); <em>log-odds scale</em> uses the log-odds of a rate, built from the player&rsquo;s own plate
            appearances or batters faced, for rates such as strikeout and walk rate; <em>log scale</em> uses the
            natural log; <em>rank-based</em> turns the percentile into a normal score, for skewed stats (ERA) and for
            any declared-standard stat whose values turn out strongly skewed.
          </li>
          <li>
            <strong className="text-slate-100">Peer groups:</strong> the headline compares a player with others in
            the same leader-card group: infielders, outfielders, or catchers and designated hitters for batters;
            starting or relief pitchers (half or more of appearances started) for pitchers. The league line compares
            with every batter or every pitcher. A group with fewer than 10 players publishes no percentile or z-score;
            groups are never merged to make up the number.
          </li>
          <li>
            <strong className="text-slate-100">Minimums from the reliability study:</strong> a leader-card stat is
            ranked once its split-half agreement reaches 0.7 at the player&rsquo;s sample; the minimum is the first
            sample size in the study where it does. The percentile pool is every player past that minimum, not only
            the qualifiers listed on the card. Between 0.5 and 0.7 it is an <em>early read</em>: the value is shown
            greyed with the words &ldquo;early read&rdquo; and no percentile. Below 0.5 it is hidden: no percentile
            at all (the card still shows its values).
          </li>
          <li>
            <strong className="text-slate-100">Projections:</strong> the Players table&rsquo;s projected rates and
            counts are ranked and labelled projected. A projection has no observed sample, so no sample gate applies;
            the percentile compares projections with other players&rsquo; projections. Projected strikeout and walk
            rates for pitchers use projected outs (three per projected inning) as the log-odds sample.
          </li>
          <li>
            <strong className="text-slate-100">Outlier:</strong> |z| &ge; {threshold}, on the z-score rounded to 2
            decimals, in the player&rsquo;s position group, for ranked stats only. It is marked with a diamond outline,
            an arrow for the direction and the word &ldquo;Outlier&rdquo;, never colour alone. An outlier is a rare
            value, not a verdict on the player. The Players table&rsquo;s raw view keeps its earlier rule and badge.
          </li>
          <li data-testid="standard-scores-switcher">
            <strong className="text-slate-100">Raw, Percentile or z-score:</strong> from 16 December 2026 the
            Players page has a Raw / Percentile / z-score switcher that defaults to raw values, and the choice is
            remembered in this browser.
          </li>
          <li>
            <strong className="text-slate-100">Not ranked yet:</strong> clutch splits (high-leverage and RISP wOBA,
            strand rate from inherited runners) and Statcast summaries (exit velocity, velocity, whiff and zone rates)
            have no reliability study yet, so they publish no percentile until one exists.
          </li>
        </ul>
      </div>
      {rows.length > 0 && (
        <div className={tableWrap} role="region" aria-label="Percentile status per stat" tabIndex={0}>
          <table className="w-full text-xs" data-testid="standard-scores-table">
            <caption className="sr-only">Percentile status per stat{season ? `, ${season}` : ''}</caption>
            <thead className="bg-surface/80 text-slate-400">
              <tr>
                <th scope="col" className={th}>Stat</th>
                <th scope="col" className={th}>Status</th>
                <th scope="col" className={th}>z type</th>
                <th scope="col" className={th}>Minimum</th>
                <th scope="col" className={th}>Split-half agreement</th>
                <th scope="col" className={th}>Players ranked (league)</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/70 text-slate-300">
              {rows.map((r) => (
                <tr key={`${r.source}-${r.key}`} data-testid={`standard-score-row-${r.key}`}>
                  <th scope="row" className={`${td} text-left font-medium text-slate-100`}>{r.label}</th>
                  <td className={td}>{r.statusText}</td>
                  <td className={td}>{r.zType}</td>
                  <td className={`${td} ${mono}`}>{r.minimumText}</td>
                  <td className={`${td} ${mono}`}>{r.splitHalf}</td>
                  <td className={`${td} ${mono}`}>{r.leagueCount === null ? '—' : r.leagueCount.toLocaleString('en-US')}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}

export default StandardScoresMethodology;
