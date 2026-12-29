/**
 * Which rolling shot-quality rows may be blank, for the contract and component tests that
 * gate publishing. R/team_shot_quality.R leaves both ends of a team's row blank, with a
 * reason, when a game in the window has no play-by-play. That is accepted; any other blank
 * is a defect.
 */
import type { TeamShotQualityBlock, TeamShotQualityEnd, TeamShotQualityRow } from '@/lib/momentumTypes';

/** The reason end_block() in R/team_shot_quality.R writes. */
export const MISSING_PLAY_BY_PLAY = 'play-by-play missing for at least one game in the window';

/** Two missing games. More than that points at the feed or the pipeline, so publishing should stop. */
export const MAX_BLANK_TEAMS = 4;

const ENDS = ['offence', 'defence'] as const;
/** Always a number in a complete row. */
const REQUIRED = [
  'attempts', 'xefg', 'xefg_raw', 'actual_efg', 'gap', 'gap_raw', 'gap_low', 'gap_high', 'gap_se',
] as const satisfies readonly (keyof TeamShotQualityEnd)[];
/** Also null in a blank row; a complete row may leave the ranks null. */
const DERIVED = [
  'xefg_rank', 'gap_interval_includes_zero', 'gap_rank', 'gap_reading',
] as const satisfies readonly (keyof TeamShotQualityEnd)[];

export const isBlankShotQualityRow = (row: TeamShotQualityRow): boolean => row.complete === false;

export function blankShotQualityTeams(block: TeamShotQualityBlock): Set<string> {
  return new Set(
    block.windows.flatMap((k) => block.by_window[k].rows.filter(isBlankShotQualityRow).map((r) => r.team)),
  );
}

/** Every way the block's blanks break the rule, in words. Empty when it is fine to publish. */
export function shotQualityBlankProblems(block: TeamShotQualityBlock): string[] {
  const problems: string[] = [];
  for (const k of block.windows) {
    for (const row of block.by_window[k].rows) {
      for (const e of ENDS) {
        const end = row[e];
        const at = `${k} ${row.team} ${e}`;
        if (!isBlankShotQualityRow(row)) {
          for (const f of REQUIRED) {
            if (typeof end[f] !== 'number') problems.push(`${at} ${f} is not a number in a complete row`);
          }
          continue;
        }
        for (const f of [...REQUIRED, ...DERIVED]) {
          if (end[f] !== null) problems.push(`${at} ${f} has a value in an incomplete row`);
        }
        if (end.null_reasons?.row !== MISSING_PLAY_BY_PLAY) problems.push(`${at} is blank without the missing-game reason`);
      }
    }
  }
  const blank = blankShotQualityTeams(block);
  if (blank.size > MAX_BLANK_TEAMS) {
    problems.push(`${blank.size} teams are blank (${[...blank].join(', ')}); at most ${MAX_BLANK_TEAMS} are accepted`);
  }
  return problems;
}
