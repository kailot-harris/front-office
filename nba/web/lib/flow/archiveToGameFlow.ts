/**
 * Saved flow archive (flow/<game_id>.json) to the GameFlowPayload the rotation game
 * panel's chart draws. The archive has every play; the chart wants one point per score
 * change, on the shared tip-off clock (lib/gameClock.ts), plus a linescore and the lead
 * summary. Deriving them here keeps the chart, and its link to the rotation map, unchanged.
 *
 * Definitions (matched against the three detail files that carry game_flow):
 * - a timeline point is the 0-0 start plus every play after which the score changed;
 * - a lead change is the leader switching sides (a tie in between does not hide it);
 * - a tie is a move into a tied score after the start.
 */
import type { GameFlowPayload } from '@/lib/gameDetailTypes';
import type { FlowArchive } from '@/lib/flow/nbaFlow';
import { OT_PERIOD_SEC, REGULATION_PERIODS, REGULATION_PERIOD_SEC, periodStartSec } from '@/lib/gameClock';

const elapsed = (period: number, clockSec: number): number => {
  const len = period <= REGULATION_PERIODS ? REGULATION_PERIOD_SEC : OT_PERIOD_SEC;
  return Math.round((periodStartSec(period) + len - clockSec) * 10) / 10;
};

export function archiveToGameFlow(archive: FlowArchive): GameFlowPayload {
  const periods = Math.max(REGULATION_PERIODS, archive.periods);
  const timeline: GameFlowPayload['timeline'] = [
    { elapsed_sec: 0, period: 1, home_score: 0, away_score: 0, margin: 0, model_home_win_prob: null },
  ];
  const homePts = new Array<number>(periods).fill(0);
  const awayPts = new Array<number>(periods).fill(0);
  let home = 0;
  let away = 0;
  let largestHome = 0;
  let largestAway = 0;
  let leadChanges = 0;
  let tied = 0;
  let leader: 'home' | 'away' | null = null;
  for (const p of archive.plays) {
    if (p.homeScore === home && p.awayScore === away) continue;
    const idx = Math.min(Math.max(p.period, 1), periods) - 1;
    homePts[idx] += p.homeScore - home;
    awayPts[idx] += p.awayScore - away;
    home = p.homeScore;
    away = p.awayScore;
    const margin = home - away;
    timeline.push({ elapsed_sec: elapsed(p.period, p.clockSec), period: p.period, home_score: home, away_score: away, margin, model_home_win_prob: null });
    largestHome = Math.max(largestHome, margin);
    largestAway = Math.max(largestAway, -margin);
    if (margin === 0) tied += 1;
    else {
      const side = margin > 0 ? 'home' : 'away';
      if (leader !== null && leader !== side) leadChanges += 1;
      leader = side;
    }
  }
  return {
    linescore: {
      periods: Array.from({ length: periods }, (_, i) => (i < REGULATION_PERIODS ? String(i + 1) : `OT${i + 1 - REGULATION_PERIODS}`)),
      away_period_pts: awayPts,
      home_period_pts: homePts,
    },
    largest_lead_home: largestHome,
    largest_lead_away: largestAway,
    lead_changes: leadChanges,
    times_tied: tied,
    timeline,
  };
}
