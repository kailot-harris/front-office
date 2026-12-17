/**
 * Build-time reader for the team page "Model vs reality" section (front-office#300, SB-7).
 * Every figure comes from the shared ledgerStats.ts; this only loads the MLB ledger.
 * A missing or unreadable ledger, or a team under MODEL_VS_REALITY_MIN_GAMES finished
 * games, gives null and the section is left out.
 */
import fs from 'fs';
import path from 'path';
import {
  LEDGER_FILE,
  modelVsReality,
  type ForecastLedger,
  type ModelVsReality,
} from '@/components/fo-shared/ledgerStats';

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

export function teamModelVsReality(team: string, ledger: ForecastLedger | null = readForecastLedger()): ModelVsReality | null {
  return ledger ? modelVsReality(ledger, team.toUpperCase()) : null;
}

/** The game's detail panel on the Matchups page, the same link the team schedule uses (game_pk). */
export const ledgerGameHref = (gameId: string): string => `/matchups?game=${encodeURIComponent(gameId)}`;

/**
 * Day the ledger's newest backtest row was made ("8 December 2026"), or null without one.
 * The team page says so under a backtest "Model vs reality" section, because the Matchups page
 * may show a later replay of the same games (MLB-Analytics#299).
 */
export function ledgerBacktestMadeOn(ledger: ForecastLedger | null = readForecastLedger()): string | null {
  const stamps = (ledger?.rows ?? [])
    .filter((r) => r.kind === 'backtest' && typeof r.forecast_generated_at === 'string')
    .map((r) => Date.parse(r.forecast_generated_at))
    .filter((t) => Number.isFinite(t));
  if (stamps.length === 0) return null;
  return new Date(Math.max(...stamps)).toLocaleDateString('en-GB', {
    day: 'numeric',
    month: 'long',
    year: 'numeric',
    timeZone: 'UTC',
  });
}
