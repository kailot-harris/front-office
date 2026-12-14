import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';
import { afterAll, describe, expect, it } from 'vitest';
import { excusedGameIds, isExcusedGame, REFRESH_STATE_ENV } from '../helpers/refreshState';

const ON = { [REFRESH_STATE_ENV]: '1' };
const fresh = { source: 'espn_preliminary', data: { explainability: null } };

describe('refresh-state allowance', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'refresh-state-'));
  fs.writeFileSync(path.join(dir, 'a.json'), JSON.stringify(fresh));
  fs.writeFileSync(path.join(dir, 'b.json'), JSON.stringify({ data: { explainability: null } }));
  afterAll(() => fs.rmSync(dir, { recursive: true, force: true }));

  it('is strict unless the variable is exactly "1"', () => {
    for (const env of [{}, { [REFRESH_STATE_ENV]: 'true' }, { [REFRESH_STATE_ENV]: '0' }, { CI: 'true' }]) {
      expect(isExcusedGame(fresh, env)).toBe(false);
      expect(excusedGameIds(env, dir).size).toBe(0);
    }
  });

  it('excuses only a preliminary game that has no attribution', () => {
    expect(isExcusedGame(fresh, ON)).toBe(true);
    expect(isExcusedGame({ data: { explainability: null } }, ON)).toBe(false);
    expect(isExcusedGame({ source: 'other_preliminary', data: { explainability: null } }, ON)).toBe(false);
    expect(isExcusedGame({ source: 'espn_preliminary', data: { explainability: {} } }, ON)).toBe(false);
    expect(isExcusedGame({ source: 'espn_preliminary', data: {} }, ON)).toBe(false);
    expect([...excusedGameIds(ON, dir)]).toEqual(['a']);
  });

  it('is never named by the publish gate or a scheduled wrapper', () => {
    const repo = path.resolve(__dirname, '../../..');
    const files = [
      'tools/publish_web.R',
      ...fs.readdirSync(repo).filter((f) => f.startsWith('schedule_')),
    ];
    expect(files.length).toBeGreaterThan(2);
    for (const f of files) {
      expect(fs.readFileSync(path.join(repo, f), 'utf8'), f).not.toContain(REFRESH_STATE_ENV);
    }
  });
});
