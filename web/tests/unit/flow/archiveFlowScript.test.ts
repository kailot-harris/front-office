/**
 * scripts/archive-flow.mjs end to end against a local stand-in feed
 * (NFL_analytics#470): a final game with a penalty clause outside the field
 * tables is written without that clause's entry; the play keeps its text and
 * is marked `penaltyOmitted`, the omission is counted in the run summary, and
 * the game is not listed in `errors` or left pending.
 * The stand-in serves a captured summary with one play's sentence replaced by
 * an invented one carrying a 60-yard penalty (over the 49-yard cap).
 */
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { spawn } from 'node:child_process';
import { createServer, type Server } from 'node:http';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import regFixture from '../../fixtures/flow/espn_summary_car_tb_final.json';

const WEB = path.resolve(__dirname, '../../..');
const GAME = regFixture.header.id;

let server: Server;
let base = '';
let dir = '';

beforeAll(async () => {
  const summary = JSON.parse(JSON.stringify(regFixture)) as { drives: { previous: { plays: { text: string }[] }[] } };
  summary.drives.previous[0].plays[0].text = 'Kick. PENALTY on CAR-Q.Ramsey, Face Mask, 60 yards, enforced at TB 30 - No Play.';
  const comp = regFixture.header.competitions[0];
  const scoreboard = {
    events: [
      {
        id: GAME,
        date: comp.date,
        status: { clock: 0, displayClock: '0:00', period: 4, type: { name: 'STATUS_FINAL', state: 'post', completed: true, detail: 'Final' } },
        competitions: [
          {
            competitors: comp.competitors.map((c) => ({ homeAway: c.homeAway, score: String(c.score), team: { id: c.team.id, abbreviation: c.team.abbreviation } })),
          },
        ],
      },
    ],
  };
  server = createServer((req, res) => {
    const body = req.url?.includes('/scoreboard') ? scoreboard : req.url?.includes('/summary') ? summary : null;
    res.writeHead(body ? 200 : 404, { 'content-type': 'application/json' });
    res.end(JSON.stringify(body ?? {}));
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', () => r()));
  const addr = server.address();
  base = `http://127.0.0.1:${typeof addr === 'object' && addr ? addr.port : 0}`;
  dir = mkdtempSync(path.join(tmpdir(), 'flow-463-'));
});

afterAll(() => {
  server?.close();
  if (dir) rmSync(dir, { recursive: true, force: true });
});

describe('archive-flow.mjs: a game outside the field tables', () => {
  it('is written without the clause, marked and counted, and not left pending', async () => {
    const outDir = path.join(dir, 'flow');
    // The stand-in server runs on this thread, so the script runs as an async child.
    const r = await new Promise<{ status: number | null; stdout: string; stderr: string }>((resolve, reject) => {
      const child = spawn(process.execPath, ['scripts/archive-flow.mjs', '--date', '2026-11-30', '--out-dir', outDir, '--data-dir', dir, '--delay-ms', '0'], {
        cwd: WEB,
        env: { ...process.env, NEXT_PUBLIC_NFL_LIVE_FEED_BASE: base },
      });
      let stdout = '';
      let stderr = '';
      child.stdout.on('data', (d) => (stdout += d));
      child.stderr.on('data', (d) => (stderr += d));
      child.on('error', reject);
      child.on('close', (status) => resolve({ status, stdout, stderr }));
    });
    expect(r.status, r.stderr).toBe(0);
    const summary = JSON.parse(r.stdout.trim().split('\n').pop()!);
    expect(summary.errors).toEqual([]);
    expect(summary.written).toEqual([GAME]);
    expect(summary.playFields).toEqual([expect.objectContaining({ gameId: GAME, omitted: { clauseShape: 0, clauseYards: 1, structured: 0, kick: 0 } })]);
    const file = path.join(outDir, `${GAME}.json`);
    expect(existsSync(file)).toBe(true);
    const archive = JSON.parse(readFileSync(file, 'utf-8')) as { plays: { text: string; nfl: Record<string, unknown> }[] };
    const play = archive.plays.find((p) => p.text.includes('Face Mask, 60 yards'))!;
    expect(play.nfl.penaltyOmitted).toBe(true);
    expect(play.nfl.penalties).toBeUndefined();
    expect(play.nfl.noPlay).toBe(true);
    const state = JSON.parse(readFileSync(path.join(outDir, '_state.json'), 'utf-8'));
    expect(state.games[GAME].status).not.toBe('pending');
  }, 90_000);
});
