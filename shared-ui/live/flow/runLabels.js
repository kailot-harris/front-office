/**
 * Unanswered run detection, causal win-probability deltas, and plain-text comeback pace
 * for shared Game Flow (front-office#482, approved Variant A).
 *
 * Pure, sport-neutral, framework- and I/O-free. All calculations are strictly causal:
 * given `upToIndex` / `index`, only plays `0..index` are inspected. Closing plays where
 * archives pin `homeWp` to 0 or 1 are excluded when computing run win-probability deltas.
 *
 * SYNCED FILE: source front-office/shared-ui/live/flow/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */

/** Default minimum unanswered points required to surface a run (owner decision #482). */
export const DEFAULT_MIN_RUN_POINTS = 10;

/** Percentage-point swing threshold used for visual emphasis on big runs. */
export const BIG_SWING_PP = 15;

/** Comeback pace line is hidden when at most this many seconds remain in the game. */
export const COMEBACK_MIN_SEC_LEFT = 60;

/** Default causal lookback window (seconds) for recent scoring pace in the comeback line. */
export const COMEBACK_LOOKBACK_SEC = 300;

/** Minimum elapsed minutes in the lookback window before reporting recent scoring pace. */
const MIN_RECENT_ELAPSED_MIN = 2.0;

/** Returns true when a stored homeWp is pinned to 0 or 1 (e.g. closing archive plays). */
export function isPinnedWp(wp) {
  return typeof wp === 'number' && (wp <= 0 || wp >= 1);
}

/** Returns true when a stored homeWp is a finite probability strictly between 0 and 1. */
function isUsableWp(wp) {
  return typeof wp === 'number' && Number.isFinite(wp) && wp > 0 && wp < 1;
}

/** Format seconds as M:SS (non-negative, rounded to nearest second). */
export function formatMinSec(sec) {
  const s = Math.max(0, Math.round(sec));
  const m = Math.floor(s / 60);
  const r = s % 60;
  return `${m}:${String(r).padStart(2, '0')}`;
}

/** Format a signed percentage-point delta, e.g. "+24 pp", "-3 pp", "0 pp". */
export function formatSignedPp(deltaWp) {
  const r = Math.round(deltaWp);
  return `${r > 0 ? '+' : ''}${r} pp`;
}

/** Format a run's win-probability shift summary, or null when WP is unavailable. */
export function formatRunWpSummary(run) {
  if (run.startTeamWp == null || run.endTeamWp == null || run.deltaWp == null) return null;
  return `${Math.round(run.startTeamWp)}% → ${Math.round(run.endTeamWp)}% (${formatSignedPp(run.deltaWp)})`;
}

/**
 * Compute causal win-probability delta for a run spanning plays[startIdx..endIdx],
 * excluding closing plays where archives pin `homeWp` to 0 or 1.
 */
export function computeRunWpDelta(plays, team, startIdx, endIdx) {
  const preIdx = Math.max(0, startIdx - 1);
  const startRawHome = plays[preIdx]?.homeWp;
  if (!isUsableWp(startRawHome)) {
    return { startTeamWp: null, endTeamWp: null, deltaWp: null };
  }
  let endRawHome = null;
  for (let j = endIdx; j >= startIdx; j--) {
    const wp = plays[j]?.homeWp;
    if (isUsableWp(wp)) {
      endRawHome = wp;
      break;
    }
  }
  if (endRawHome == null) {
    return { startTeamWp: null, endTeamWp: null, deltaWp: null };
  }
  const startTeam = team === 'home' ? startRawHome : 1 - startRawHome;
  const endTeam = team === 'home' ? endRawHome : 1 - endRawHome;
  const startTeamWp = +(startTeam * 100).toFixed(1);
  const endTeamWp = +(endTeam * 100).toFixed(1);
  const deltaWp = +((endTeam - startTeam) * 100).toFixed(1);
  return { startTeamWp, endTeamWp, deltaWp };
}

/**
 * Detect maximal unanswered scoring runs of at least `minPoints` using only plays[0..limit].
 *
 * Strictly causal: plays after `upToIndex` are never read. When `points` (FlowPoint[]) is
 * supplied, `startX` and `endX` use the chart x coordinates; otherwise they fall back to
 * play indices.
 *
 * The stored score can drop and recover between feed rows (NBA_analytics#687), so it is read
 * only on scoring plays and never allowed to fall: a point counts once.
 */
export function detectUnansweredRuns(plays, options = {}) {
  if (!Array.isArray(plays) || plays.length === 0) return [];
  const minPoints = options.minPoints ?? DEFAULT_MIN_RUN_POINTS;
  const points = options.points ?? null;
  const rawLimit = options.upToIndex == null ? plays.length - 1 : Math.floor(options.upToIndex);
  const limit = Math.min(plays.length - 1, rawLimit);
  if (limit < 0) return [];

  const runs = [];
  let prevH = 0;
  let prevA = 0;
  let runTeam = null;
  let runPts = 0;
  let runStartIdx = -1;
  let runEndIdx = -1;

  const pushRun = (active) => {
    if (runTeam == null || runPts < minPoints || runStartIdx < 0 || runEndIdx < 0) return;
    const { startTeamWp, endTeamWp, deltaWp } = computeRunWpDelta(plays, runTeam, runStartIdx, runEndIdx);
    const startPlay = plays[runStartIdx];
    const endPlay = plays[runEndIdx];
    const startX = points && points[runStartIdx] ? points[runStartIdx].x : runStartIdx;
    const endX = points && points[runEndIdx] ? points[runEndIdx].x : runEndIdx;
    runs.push({
      team: runTeam,
      points: runPts,
      startIdx: runStartIdx,
      endIdx: runEndIdx,
      startX,
      endX,
      startPeriod: startPlay.period,
      endPeriod: endPlay.period,
      startClockSec: startPlay.clockSec,
      endClockSec: endPlay.clockSec,
      startTeamWp,
      endTeamWp,
      deltaWp,
      isBigSwing: deltaWp != null && Math.abs(deltaWp) >= BIG_SWING_PP,
      active,
    });
  };

  for (let i = 0; i <= limit; i++) {
    const p = plays[i];
    if (!p.scoring) continue;
    const homeScore = Math.max(prevH, p.homeScore);
    const awayScore = Math.max(prevA, p.awayScore);
    const dh = homeScore - prevH;
    const da = awayScore - prevA;
    prevH = homeScore;
    prevA = awayScore;

    if (dh > 0 && da === 0) {
      if (runTeam === 'home') {
        runPts += dh;
        runEndIdx = i;
      } else {
        pushRun(false);
        runTeam = 'home';
        runPts = dh;
        runStartIdx = i;
        runEndIdx = i;
      }
    } else if (da > 0 && dh === 0) {
      if (runTeam === 'away') {
        runPts += da;
        runEndIdx = i;
      } else {
        pushRun(false);
        runTeam = 'away';
        runPts = da;
        runStartIdx = i;
        runEndIdx = i;
      }
    } else if (dh > 0 && da > 0) {
      pushRun(false);
      runTeam = null;
      runPts = 0;
      runStartIdx = -1;
      runEndIdx = -1;
    }
  }

  pushRun(true);
  return runs;
}

/**
 * Compute the plain-text comeback pace description from score and clock only (causal at `index`).
 *
 * Returns `null` when at most `minSecLeft` seconds remain (default 60 s) or when inputs are empty.
 * Wording is purely descriptive from score and clock (never phrased as a forecast).
 */
export function computeComebackPace(plays, points, options) {
  if (!Array.isArray(plays) || plays.length === 0 || !Array.isArray(points) || points.length === 0) {
    return null;
  }
  const {
    index,
    totalX,
    homeAbbr,
    awayAbbr,
    minSecLeft = COMEBACK_MIN_SEC_LEFT,
    lookbackSec = COMEBACK_LOOKBACK_SEC,
  } = options;

  const idx = Math.max(0, Math.min(plays.length - 1, Math.min(points.length - 1, Math.floor(index))));
  const curPlay = plays[idx];
  const curPoint = points[idx];
  if (!curPlay || !curPoint || !Number.isFinite(totalX) || totalX <= 0) return null;

  const secLeft = totalX - curPoint.x;
  if (secLeft <= minSecLeft) return null;

  const margin = curPlay.homeScore - curPlay.awayScore;
  if (margin === 0) {
    return {
      tied: true,
      trailingTeam: null,
      trailingAbbr: null,
      leadingAbbr: null,
      deficit: 0,
      secLeft,
      requiredPerMin: 0,
      recentElapsedMin: null,
      recentRatePerMin: null,
      text: `Tied at ${curPlay.homeScore}–${curPlay.awayScore} with ${formatMinSec(secLeft)} left.`,
    };
  }

  const trailingTeam = margin > 0 ? 'away' : 'home';
  const trailingAbbr = trailingTeam === 'away' ? awayAbbr : homeAbbr;
  const leadingAbbr = trailingTeam === 'away' ? homeAbbr : awayAbbr;
  const deficit = Math.abs(margin);
  const minsLeft = secLeft / 60;
  const requiredPerMin = +(deficit / minsLeft).toFixed(1);

  const targetX = Math.max(0, curPoint.x - lookbackSec);
  let pastIdx = 0;
  for (let i = idx; i >= 0; i--) {
    if (points[i].x <= targetX) {
      pastIdx = i;
      break;
    }
  }

  const elapsedMin = (curPoint.x - points[pastIdx].x) / 60;
  let recentElapsedMin = null;
  let recentRatePerMin = null;
  let recentStr = '';

  if (elapsedMin >= MIN_RECENT_ELAPSED_MIN) {
    const pastMargin = plays[pastIdx].homeScore - plays[pastIdx].awayScore;
    const recentGain = margin > 0 ? pastMargin - margin : margin - pastMargin;
    const rate = recentGain / elapsedMin;
    recentElapsedMin = +elapsedMin.toFixed(1);
    recentRatePerMin = +rate.toFixed(1);
    if (rate > 0.05) {
      recentStr = ` Over the last ${elapsedMin.toFixed(1)} min they have outscored ${leadingAbbr} by ${rate.toFixed(1)} a minute.`;
    } else if (rate < -0.05) {
      recentStr = ` Over the last ${elapsedMin.toFixed(1)} min they have been outscored by ${Math.abs(rate).toFixed(1)} a minute.`;
    } else {
      recentStr = ` Over the last ${elapsedMin.toFixed(1)} min the two teams are even.`;
    }
  }

  const text = `${trailingAbbr} trail by ${deficit} with ${formatMinSec(secLeft)} left. To draw level they need to outscore ${leadingAbbr} by ${requiredPerMin.toFixed(1)} a minute.${recentStr}`;

  return {
    tied: false,
    trailingTeam,
    trailingAbbr,
    leadingAbbr,
    deficit,
    secLeft,
    requiredPerMin,
    recentElapsedMin,
    recentRatePerMin,
    text,
  };
}
