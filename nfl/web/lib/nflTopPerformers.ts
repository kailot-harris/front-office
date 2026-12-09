/**
 * Empirical Top Performers strip for the NFL Player Box Score tab.
 *
 * Mirrors NBA's Top Performers strip in its game detail panel, using only empirical
 * box-score fields already present in games/<id>.json (no synthetic figures,
 * works identically on morning nflverse files and nightly espn_preliminary files).
 */
import type { NflPlayerBoxRow } from '@/lib/gameDetailTypes';

export type NflTopPerformerCategory = 'passing' | 'rushing' | 'receiving' | 'defense';

export interface NflTopPerformerItem {
  category: NflTopPerformerCategory;
  label: string;
  teamAbbr: string;
  playerId: string;
  playerName: string;
  statLine: string;
  metricLabel: string;
  metricValue: string;
}

const isFiniteNum = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v);
const fmtSigned = (v: number) => `${v >= 0 ? '+' : ''}${v.toFixed(1)}`;
const fmtHalf = (v: number) => (Number.isInteger(v) ? String(v) : v.toFixed(1));

function pickPassingLeader(players: readonly NflPlayerBoxRow[]): NflTopPerformerItem | null {
  const cands = players.filter((p) => (p.attempts ?? 0) > 0 || (p.passing_yards ?? 0) > 0);
  if (cands.length === 0) return null;
  const allHaveEpa = cands.some((p) => isFiniteNum(p.passing_epa));
  const best = [...cands].sort((a, b) => {
    if (allHaveEpa) {
      const ae = isFiniteNum(a.passing_epa) ? a.passing_epa : -Infinity;
      const be = isFiniteNum(b.passing_epa) ? b.passing_epa : -Infinity;
      if (be !== ae) return be - ae;
    }
    const ay = a.passing_yards ?? 0;
    const by = b.passing_yards ?? 0;
    if (by !== ay) return by - ay;
    return (b.passing_tds ?? 0) - (a.passing_tds ?? 0);
  })[0];

  const comp = best.completions ?? 0;
  const att = best.attempts ?? 0;
  const yds = best.passing_yards ?? 0;
  const tds = best.passing_tds ?? 0;
  const ints = best.passing_interceptions ?? 0;
  const parts = [`${comp}/${att}`, `${yds} YDS`, `${tds} TD`];
  if (ints > 0) parts.push(`${ints} INT`);

  return {
    category: 'passing',
    label: 'Passing',
    teamAbbr: best.teamAbbr,
    playerId: best.playerId,
    playerName: best.playerName,
    statLine: parts.join(' · '),
    metricLabel: isFiniteNum(best.passing_epa) ? 'EPA' : 'YDS',
    metricValue: isFiniteNum(best.passing_epa) ? fmtSigned(best.passing_epa) : String(yds),
  };
}

function pickRushingLeader(players: readonly NflPlayerBoxRow[]): NflTopPerformerItem | null {
  const cands = players.filter((p) => (p.carries ?? 0) > 0);
  if (cands.length === 0) return null;
  const best = [...cands].sort((a, b) => {
    const ay = a.rushing_yards ?? 0;
    const by = b.rushing_yards ?? 0;
    if (by !== ay) return by - ay;
    const at = a.rushing_tds ?? 0;
    const bt = b.rushing_tds ?? 0;
    if (bt !== at) return bt - at;
    const ae = isFiniteNum(a.rushing_epa) ? a.rushing_epa : -Infinity;
    const be = isFiniteNum(b.rushing_epa) ? b.rushing_epa : -Infinity;
    return be - ae;
  })[0];

  const car = best.carries ?? 0;
  const yds = best.rushing_yards ?? 0;
  const tds = best.rushing_tds ?? 0;
  const parts = [`${car} CAR`, `${yds} YDS`];
  if (tds > 0) parts.push(`${tds} TD`);

  return {
    category: 'rushing',
    label: 'Rushing',
    teamAbbr: best.teamAbbr,
    playerId: best.playerId,
    playerName: best.playerName,
    statLine: parts.join(' · '),
    metricLabel: isFiniteNum(best.rushing_epa) ? 'EPA' : 'YDS',
    metricValue: isFiniteNum(best.rushing_epa) ? fmtSigned(best.rushing_epa) : String(yds),
  };
}

function pickReceivingLeader(players: readonly NflPlayerBoxRow[]): NflTopPerformerItem | null {
  const cands = players.filter((p) => (p.receptions ?? 0) > 0 || (p.receiving_yards ?? 0) > 0);
  if (cands.length === 0) return null;
  const best = [...cands].sort((a, b) => {
    const ay = a.receiving_yards ?? 0;
    const by = b.receiving_yards ?? 0;
    if (by !== ay) return by - ay;
    const at = a.receiving_tds ?? 0;
    const bt = b.receiving_tds ?? 0;
    if (bt !== at) return bt - at;
    const ae = isFiniteNum(a.receiving_epa) ? a.receiving_epa : -Infinity;
    const be = isFiniteNum(b.receiving_epa) ? b.receiving_epa : -Infinity;
    return be - ae;
  })[0];

  const rec = best.receptions ?? 0;
  const yds = best.receiving_yards ?? 0;
  const tds = best.receiving_tds ?? 0;
  const parts = [`${rec} REC`, `${yds} YDS`];
  if (tds > 0) parts.push(`${tds} TD`);

  return {
    category: 'receiving',
    label: 'Receiving',
    teamAbbr: best.teamAbbr,
    playerId: best.playerId,
    playerName: best.playerName,
    statLine: parts.join(' · '),
    metricLabel: isFiniteNum(best.receiving_epa) ? 'EPA' : 'YDS',
    metricValue: isFiniteNum(best.receiving_epa) ? fmtSigned(best.receiving_epa) : String(yds),
  };
}

function pickDefenseLeader(players: readonly NflPlayerBoxRow[]): NflTopPerformerItem | null {
  const totalTkl = (p: NflPlayerBoxRow) => (p.def_tackles_solo ?? 0) + (p.def_tackle_assists ?? 0);
  const cands = players.filter(
    (p) =>
      totalTkl(p) > 0 ||
      (p.def_sacks ?? 0) > 0 ||
      (p.def_interceptions ?? 0) > 0 ||
      (p.def_fumbles_forced ?? 0) > 0 ||
      (p.def_tackles_for_loss ?? 0) > 0,
  );
  if (cands.length === 0) return null;

  // Deterministic empirical ranking: takeaways (INT + FF) & sacks first, then TFL, then total tackles.
  const best = [...cands].sort((a, b) => {
    const aImpact = (a.def_interceptions ?? 0) * 2 + (a.def_fumbles_forced ?? 0) * 1.5 + (a.def_sacks ?? 0);
    const bImpact = (b.def_interceptions ?? 0) * 2 + (b.def_fumbles_forced ?? 0) * 1.5 + (b.def_sacks ?? 0);
    if (bImpact !== aImpact) return bImpact - aImpact;
    const aTfl = a.def_tackles_for_loss ?? 0;
    const bTfl = b.def_tackles_for_loss ?? 0;
    if (bTfl !== aTfl) return bTfl - aTfl;
    return totalTkl(b) - totalTkl(a);
  })[0];

  const tkl = totalTkl(best);
  const sck = best.def_sacks ?? 0;
  const ints = best.def_interceptions ?? 0;
  const ff = best.def_fumbles_forced ?? 0;
  const tfl = best.def_tackles_for_loss ?? 0;

  const parts: string[] = [];
  if (tkl > 0) parts.push(`${tkl} TKL`);
  if (sck > 0) parts.push(`${fmtHalf(sck)} SCK`);
  if (ints > 0) parts.push(`${ints} INT`);
  if (ff > 0) parts.push(`${ff} FF`);
  if (tfl > 0 && parts.length < 3) parts.push(`${tfl} TFL`);

  let metricLabel = 'TKL';
  let metricValue = String(tkl);
  if (ints > 0) {
    metricLabel = 'INT';
    metricValue = String(ints);
  } else if (sck > 0) {
    metricLabel = 'SCK';
    metricValue = fmtHalf(sck);
  } else if (ff > 0) {
    metricLabel = 'FF';
    metricValue = String(ff);
  }

  return {
    category: 'defense',
    label: 'Defense',
    teamAbbr: best.teamAbbr,
    playerId: best.playerId,
    playerName: best.playerName,
    statLine: parts.join(' · '),
    metricLabel,
    metricValue,
  };
}

/** Return up to 4 empirical game leaders (Passing, Rushing, Receiving, Defense) across both teams. */
export function computeNflTopPerformers(
  awayPlayers: readonly NflPlayerBoxRow[],
  homePlayers: readonly NflPlayerBoxRow[],
): NflTopPerformerItem[] {
  const all = [...awayPlayers, ...homePlayers];
  if (all.length === 0) return [];
  const items = [
    pickPassingLeader(all),
    pickRushingLeader(all),
    pickReceivingLeader(all),
    pickDefenseLeader(all),
  ];
  return items.filter((x): x is NflTopPerformerItem => x !== null);
}
