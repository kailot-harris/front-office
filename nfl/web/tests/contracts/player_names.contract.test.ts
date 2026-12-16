/**
 * Player names contract (NFL_analytics#433).
 *
 * public/data/player_names.json (export_player_names.R, Stage 14.0z) is the one table of full
 * player names. This test checks the table, and that no published NFL data file shows a visitor a
 * play-by-play short form ("T.Lawrence") as a player name.
 *
 * The scan reads every .json under public/data and fails on any string that is, as a whole, a
 * short form: one or two initials each followed by a period, then a surname with no space
 * ("T.Lawrence", "J.J.McCarthy", "M.Penix Jr."). Full names that begin with initials
 * ("A.J. Brown", "C.J. Stroud", "J. Michael Sturdivant") have a space or period after them and do
 * not match, so they need no entry anywhere. The only allowlist is by KEY, for fields that are
 * matching keys for ESPN play text and are never shown: live_qb_rosters.json `starter`, `short`,
 * `espn_short` (lib/live/qbChange.ts matches play text against them; the page shows the full
 * `name` beside them).
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import { REPO_WEB_ROOT } from '../helpers/datasets';
import { playerNamesFromJson } from '@/lib/playerNames';

const DATA = path.join(REPO_WEB_ROOT, 'public', 'data');
const SHORT_FORM = /^([A-Z]\.){1,2}\p{Lu}[\p{L}'’-]+( (Jr\.|Sr\.|II|III|IV|V))?$/u;

/** Matching-key fields: file basename -> keys whose values are play-text match keys, not display names. */
const MATCH_KEY_FIELDS: Record<string, ReadonlySet<string>> = {
  'live_qb_rosters.json': new Set(['starter', 'short', 'espn_short']),
};
/** Fields that carry a table's own short forms for matching (player_names.json `short`). */
const NAMES_FILE_KEYS = new Set(['short']);

function jsonFiles(dir: string): string[] {
  const out: string[] = [];
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) out.push(...jsonFiles(p));
    else if (e.name.endsWith('.json')) out.push(p);
  }
  return out;
}

function scan(node: unknown, key: string | null, allow: ReadonlySet<string> | undefined, hits: Map<string, number>): void {
  if (typeof node === 'string') {
    if (SHORT_FORM.test(node) && !(key !== null && allow?.has(key))) hits.set(node, (hits.get(node) ?? 0) + 1);
  } else if (Array.isArray(node)) {
    for (const v of node) scan(v, key, allow, hits);
  } else if (node && typeof node === 'object') {
    for (const [k, v] of Object.entries(node)) scan(v, k, allow, hits);
  }
}

describe('player names table', () => {
  const raw = JSON.parse(fs.readFileSync(path.join(DATA, 'player_names.json'), 'utf-8'));
  const table = playerNamesFromJson(raw);

  it('has the envelope the exporter writes', () => {
    expect(raw.schema_version).toBe(1);
    expect(typeof raw.generated_at).toBe('string');
    expect(raw.player_count).toBe(raw.players.length);
    expect(table.rows.length).toBe(raw.players.length);
    expect(raw.espn_match_rate).toBeGreaterThanOrEqual(0.95);
  });

  it('has one row per GSIS id, each with a full name that is not a short form', () => {
    const ids = raw.players.map((p: { id: string }) => p.id);
    expect(new Set(ids).size).toBe(ids.length);
    for (const r of table.rows) {
      expect(r.id).toMatch(/^00-\d{7}$/);
      expect(SHORT_FORM.test(r.name), `${r.id} ${r.name}`).toBe(false);
    }
  });

  it('never lists one ESPN athlete id under two players', () => {
    const seen = new Map<string, string>();
    for (const r of table.rows) {
      if (!r.espn) continue;
      expect(seen.has(r.espn), `ESPN id ${r.espn} on ${seen.get(r.espn)} and ${r.id}`).toBe(false);
      seen.set(r.espn, r.id);
    }
  });

  it('covers every player the Play Style and Momentum files name, by GSIS id', () => {
    const dna = JSON.parse(fs.readFileSync(path.join(DATA, 'player_dna_profiles.json'), 'utf-8'));
    for (const p of dna.profiles) {
      expect(table.byGsis.get(p.playerId)?.name, `${p.playerId} ${p.playerName}`).toBe(p.playerName);
    }
  });
});

describe('no short-form player name in any published file', () => {
  const files = jsonFiles(DATA);
  const hitsByFile = new Map<string, Map<string, number>>();
  it('reads the data directory', () => {
    expect(files.length).toBeGreaterThan(100);
  });
  for (const f of files) {
    const base = path.basename(f);
    const rel = path.relative(DATA, f).split(path.sep).join('/');
    // The table's own `short` lists are the point of the table, not a display name.
    const allow = base === 'player_names.json' ? NAMES_FILE_KEYS : MATCH_KEY_FIELDS[base];
    const hits = new Map<string, number>();
    scan(JSON.parse(fs.readFileSync(f, 'utf-8')), null, allow, hits);
    if (hits.size) hitsByFile.set(rel, hits);
  }
  it('finds zero short-form names (unresolved count 0)', () => {
    const summary = [...hitsByFile.entries()].map(([f, h]) => `${f}: ${h.size} distinct, e.g. ${[...h.keys()].slice(0, 5).join(', ')}`);
    expect(summary).toEqual([]);
  });
});
