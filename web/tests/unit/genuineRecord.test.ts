import { describe, expect, it } from 'vitest';
import { genuineRecordRows } from '../helpers/genuineRecord';

const row = (game_id: string, home_won: boolean | null = true, kind = 'genuine') => ({ game_id, kind, home_won });
const ids = (rows: { game_id: string }[]) => genuineRecordRows(rows as ReturnType<typeof row>[]).map((r) => r.game_id);

describe('genuineRecordRows', () => {
  it('leaves out graded playoff games of all four rounds', () => {
    expect(ids([
      row('2026_18_MIA_BUF'),
      row('2026_19_KC_DEN'),
      row('2026_20_BUF_DEN', false),
      row('2026_21_DEN_BAL'),
      row('2026_22_DEN_SEA'),
    ])).toEqual(['2026_18_MIA_BUF']);
  });

  it('leaves out games without a result and backtest rows', () => {
    expect(ids([row('2026_17_MIA_BUF', null), row('2026_16_MIA_BUF', true, 'backtest'), row('2026_15_MIA_BUF', false)]))
      .toEqual(['2026_15_MIA_BUF']);
  });

  it('keeps an id it cannot classify, so the count check fails instead of hiding it', () => {
    expect(ids([row('2026_00_MIA_BUF')])).toEqual(['2026_00_MIA_BUF']);
  });
});
