/**
 * Build-time reader for the team page "Model vs reality" section (front-office#300, SB-7).
 * Every figure comes from the shared ledgerStats.ts; this only loads the NFL ledger.
 * A missing or unreadable ledger, or a team under MODEL_VS_REALITY_MIN_GAMES finished
 * games, gives null and the section is left out.
 *
 * The ledger records playoff games too; the section counts regular-season games only
 * (NFL_analytics#525, as the main track record does, NFL_analytics#506). A row whose id
 * does not say which it is, is not counted and is named in a build warning. The warning
 * is not a build failure, so one bad id cannot take every team page down;
 * tests/unit/regularSeasonById.test.ts fails on such an id in the published ledger.
 */
import fs from 'fs';
import path from 'path';
import {
  LEDGER_FILE,
  modelVsReality,
  type ForecastLedger,
  type ModelVsReality,
} from '@/components/fo-shared/ledgerStats';
import { regularSeasonById } from '@/lib/regularSeasonById';

export function readForecastLedger(dataDir = path.join(process.cwd(), 'public', 'data')): ForecastLedger | null {
  const p = path.join(dataDir, LEDGER_FILE);
  if (!fs.existsSync(p)) return null;
  try {
    const ledger = JSON.parse(fs.readFileSync(p, 'utf-8')) as ForecastLedger;
    return Array.isArray(ledger?.rows) ? ledger : null;
  } catch {
    return null;
  }
}

/** Ids already warned about: the build asks once per team page. */
const warned = new Set<string>();

function regularSeasonOnly(ledger: ForecastLedger): ForecastLedger {
  const rows = ledger.rows.filter((r) => {
    const regular = regularSeasonById(r.game_id);
    if (regular === null && !warned.has(r.game_id)) {
      warned.add(r.game_id);
      console.warn(`Model vs reality: game id ${JSON.stringify(r.game_id)} could not be classified and is not counted.`);
    }
    return regular === true;
  });
  return { ...ledger, rows };
}

export function teamModelVsReality(team: string, ledger: ForecastLedger | null = readForecastLedger()): ModelVsReality | null {
  return ledger ? modelVsReality(regularSeasonOnly(ledger), team.toUpperCase()) : null;
}

/** The game's detail on the Matchups page, the same link the team schedule's "Game" link uses. */
export const ledgerGameHref = (gameId: string): string => `/matchups?game=${encodeURIComponent(gameId)}`;
