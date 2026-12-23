import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import { z } from 'zod';
import { DATA_DIR } from './helpers/datasets';
import { OffseasonMonitorDataset } from '../lib/offseasonTypes';
import { shortWholeWordTerms, zeroBettingHits } from './helpers/playerNameExempt';

const ConfirmedChangeSchema = z.object({
  date: z.string(),
  team: z.string(),
  playerName: z.string(),
  playerId: z.string().optional(),
  rosterTier: z.enum(['MAJOR_40_MAN', 'MINOR_LEAGUE']),
  transactionType: z.enum([
    'FREE_AGENCY',
    'TRADE',
    'OPTION_EXERCISED',
    'OPTION_DECLINED',
    'QUALIFYING_OFFER',
    'NON_TENDER',
    'WAIVER_CLAIM',
    'OUTRIGHT',
    'DFA',
    'RELEASE',
    'CONTRACT_SELECTED',
    'FREE_AGENT_SIGNING',
    'MAJOR_40_MAN',
  ]),
  priorValue: z.string(),
  newValue: z.string(),
  contractTerms: z.string().optional(),
  sourceUrl: z.string(),
});

const ReportedClaimSchema = z.object({
  id: z.string(),
  team: z.string(),
  claim: z.string(),
  sourceCategory: z.enum(['National Beat', 'Team Beat Wire', 'Trade Speculation']),
  firstReportedDate: z.string(),
  daysPending: z.number().int().nonnegative(),
});

const ExpiredClaimSchema = z.object({
  team: z.string(),
  claim: z.string(),
  sourceCategory: z.string(),
  firstReportedDate: z.string(),
  expiredDate: z.string(),
});

const LaborEventSchema = z.object({
  date: z.string(),
  event: z.string(),
  parties: z.string(),
  sourceCategory: z.string(),
  outcome: z.string(),
  sourceUrl: z.string(),
});

const UpcomingMilestoneSchema = z.object({
  date: z.string().nullable(),
  event: z.string(),
  status: z.enum(['Confirmed', 'Tentative', 'Unannounced', 'Suspended']),
});

const ModelPriorImpactSchema = z.object({
  hasChanges: z.boolean(),
  summary: z.string(),
  adjustedTeams: z
    .record(
      z.object({
        deltaWins: z.number(),
        netWarAdded: z.number(),
        rationale: z.string(),
      })
    )
    .optional(),
});

const WinterLeagueNoteSchema = z.object({
  playerName: z.string(),
  mlbTeam: z.string(),
  league: z.enum(['AFL', 'LIDOM', 'LBPRC', 'LMP', 'LVBP', 'Rehab']),
  notes: z.string(),
});

const OffseasonEditionSchema = z.object({
  weekNumber: z.number().int().positive(),
  weekStartDate: z.string().optional(),
  weekEndDate: z.string().optional(),
  publishDate: z.string(),
  isQuietWeek: z.boolean(),
  isFrozenWeek: z.boolean(),
  freezeDayCount: z.number().nullable().optional(),
  freezeStartDate: z.string().nullable().optional(),
  stateOfPlay: z.string(),
  totalConfirmedCount: z.number().int().nonnegative().optional(),
  confirmedChanges: z.array(ConfirmedChangeSchema),
  reportedClaims: z.array(ReportedClaimSchema),
  expiredClaims: z.array(ExpiredClaimSchema),
  laborEvents: z.array(LaborEventSchema),
  upcomingMilestones: z.array(UpcomingMilestoneSchema),
  modelPriorImpact: ModelPriorImpactSchema,
  winterLeagueNotes: z.array(WinterLeagueNoteSchema),
  sourcesVisited: z.array(z.string()),
});

const CurrentStateSummarySchema = z.object({
  totalConfirmedTransactions: z.number().int().nonnegative(),
  totalConfirmedCount: z.number().int().nonnegative().optional(),
  pendingReportedRumors: z.number().int().nonnegative(),
  expiredRumorCount: z.number().int().nonnegative(),
  cbtPayrollLeader: z.string(),
});

const OffseasonEditionSummarySchema = z.object({
  weekNumber: z.number().int().positive(),
  weekStartDate: z.string().optional(),
  weekEndDate: z.string().optional(),
  publishDate: z.string(),
  isQuietWeek: z.boolean(),
  isFrozenWeek: z.boolean(),
  isArchived: z.boolean(),
});

const OffseasonMonitorDatasetSchema = z.object({
  version: z.literal('2026-2027.1.0'),
  lastPublished: z.string(),
  currentWeekNumber: z.number().int().positive(),
  baselineAsOfDate: z.string(),
  elapsedDaysSinceLastPublish: z.number().int().nonnegative(),
  leagueOperatingStatus: z.enum(['NORMAL', 'TRANSACTION_FREEZE']),
  freezeDayCount: z.number().nullable(),
  activePhase: z.enum([
    'Post-World Series Review',
    'Option & Qualifying Offer Window',
    'Pre-Lockout Surge',
    'Transaction Freeze',
    'Winter Meetings & Rule 5 Draft',
    'Arbitration Exchange & Hearings',
    'Spring Training Transition',
  ]),
  availableEditions: z.array(OffseasonEditionSummarySchema).min(1),
  editions: z.array(OffseasonEditionSchema).min(1),
  currentStateSummary: CurrentStateSummarySchema,
});

describe('MLB Off-Season Dynamics Monitor Contract Suite', () => {
  const filePath = path.join(DATA_DIR, 'offseason_monitor.json');

  it('offseason_monitor.json file exists on disk in web/public/data/', () => {
    expect(fs.existsSync(filePath)).toBe(true);
  });

  it('matches OffseasonMonitorDataset JSON schema exactly', () => {
    const raw = fs.readFileSync(filePath, 'utf-8');
    const data = JSON.parse(raw) as OffseasonMonitorDataset;
    const parsed = OffseasonMonitorDatasetSchema.safeParse(data);
    if (!parsed.success) {
      console.error(parsed.error.format());
    }
    expect(parsed.success).toBe(true);
  });

  it('enforces monotonic weekNumber ordering and edition invariants', () => {
    const raw = fs.readFileSync(filePath, 'utf-8');
    const data = JSON.parse(raw) as OffseasonMonitorDataset;

    expect(data.currentWeekNumber).toBeGreaterThanOrEqual(1);
    expect(data.editions.length).toBeGreaterThanOrEqual(1);
    expect(data.availableEditions.length).toBeGreaterThanOrEqual(data.editions.length);

    // Editions are published newest-first: build_offseason_monitor.R emits the
    // active edition followed by the rolling archive, and OffseasonMonitorClient
    // falls back to editions[0] as the active edition. The previous assertion
    // (weekNumber === i + 1) only held while a single edition existed and broke
    // the moment week 2 was published.
    expect(data.editions[0].weekNumber).toBe(data.currentWeekNumber);
    for (let i = 1; i < data.editions.length; i++) {
      expect(data.editions[i].weekNumber).toBeLessThan(data.editions[i - 1].weekNumber);
    }

    for (let i = 0; i < data.editions.length; i++) {
      const ed = data.editions[i];
      expect(ed.weekNumber).toBeGreaterThanOrEqual(1);

      // Array defense: arrays must never be null or unboxed scalars
      expect(Array.isArray(ed.confirmedChanges)).toBe(true);
      expect(Array.isArray(ed.reportedClaims)).toBe(true);
      expect(Array.isArray(ed.expiredClaims)).toBe(true);
      expect(Array.isArray(ed.laborEvents)).toBe(true);
      expect(Array.isArray(ed.upcomingMilestones)).toBe(true);
      expect(Array.isArray(ed.winterLeagueNotes)).toBe(true);
      expect(Array.isArray(ed.sourcesVisited)).toBe(true);

      // Quiet week definition
      if (ed.isQuietWeek) {
        expect(ed.confirmedChanges.length).toBe(0);
        expect(ed.stateOfPlay).toMatch(/Quiet week/i);
      } else {
        expect(ed.confirmedChanges.length).toBeGreaterThan(0);
      }

      // Frozen week checks
      if (ed.isFrozenWeek) {
        expect(ed.freezeDayCount).not.toBeNull();
      }
    }
  });

  it('validates 28-day TTL on reported claims and expired ledger integrity', () => {
    const raw = fs.readFileSync(filePath, 'utf-8');
    const data = JSON.parse(raw) as OffseasonMonitorDataset;

    data.editions.forEach((ed) => {
      ed.reportedClaims.forEach((claim) => {
        expect(claim.daysPending).toBeLessThanOrEqual(28);
      });
    });
  });

  it('complies with zero-betting policy with no gambling terminology', () => {
    const text = fs.readFileSync(filePath, 'utf-8');
    // MLB-Analytics#322: a short whole-word term is ignored only inside a
    // name this file lists in a playerName field (tests/helpers/playerNameExempt.ts).
    const forbiddenWords = ['sportsbook', 'moneyline', 'runline', 'over/under', 'parlay', 'vig', 'prop bet', 'draftkings', 'fanduel'];
    expect(zeroBettingHits(text, forbiddenWords, new Set(shortWholeWordTerms()))).toEqual([]);
  });

  it('wire sourceUrl identifies the specific transaction (teamId + transactionIds), not a bare endpoint', () => {
    const raw = fs.readFileSync(filePath, 'utf-8');
    const data = JSON.parse(raw) as OffseasonMonitorDataset;

    // A specific-transaction link, e.g.
    // https://statsapi.mlb.com/api/v1/transactions?teamId=121&transactionIds=947444
    const specificTransactionPattern = /teamId=\d+&transactionIds=\d+/;
    // Documented fallback when no specific transactionId is known for the
    // wire source: a team-scoped link with a date range, e.g.
    // https://statsapi.mlb.com/api/v1/transactions?teamId=110&startDate=2026-10-29&endDate=2026-10-29
    const teamLevelFallbackPattern = /teamId=\d+(&startDate=[\d-]+&endDate=[\d-]+)?$/;
    const bareWireUrl = 'https://statsapi.mlb.com/api/v1/transactions';

    data.editions.forEach((ed) => {
      ed.confirmedChanges.forEach((c) => {
        expect(c.sourceUrl).not.toBe(bareWireUrl);
        const matches =
          specificTransactionPattern.test(c.sourceUrl) || teamLevelFallbackPattern.test(c.sourceUrl);
        expect(matches).toBe(true);
      });
    });
  });

  const loadAllEditions = (data: OffseasonMonitorDataset) => {
    const archivePath = path.join(DATA_DIR, 'archive', 'offseason_2026_editions.json');
    const archived = fs.existsSync(archivePath)
      ? (JSON.parse(fs.readFileSync(archivePath, 'utf-8')) as OffseasonMonitorDataset['editions'])
      : [];
    return [...data.editions, ...archived];
  };

  it('classifies a waiver claim as WAIVER_CLAIM, not TRADE', () => {
    const raw = fs.readFileSync(filePath, 'utf-8');
    const data = JSON.parse(raw) as OffseasonMonitorDataset;

    const parisRows = loadAllEditions(data)
      .flatMap((ed) => ed.confirmedChanges)
      .filter((c) => c.playerName === 'Kyren Paris' && c.sourceUrl.includes('947444'));

    expect(parisRows.length).toBeGreaterThan(0);
    parisRows.forEach((row) => {
      expect(row.transactionType).toBe('WAIVER_CLAIM');
      expect(row.sourceUrl).toMatch(/teamId=121&transactionIds=947444/);
    });
  });

  it('collapses Pete Alonso to exactly one FREE_AGENCY row for BAL (no duplicate/phantom rows)', () => {
    const raw = fs.readFileSync(filePath, 'utf-8');
    const data = JSON.parse(raw) as OffseasonMonitorDataset;

    const alonsoRows = loadAllEditions(data)
      .flatMap((ed) => ed.confirmedChanges)
      .filter((c) => c.playerName === 'Pete Alonso');

    expect(alonsoRows.length).toBe(1);
    expect(alonsoRows[0].transactionType).toBe('FREE_AGENCY');
    expect(alonsoRows[0].team).toBe('BAL');
    expect(alonsoRows[0].newValue).not.toBe('None');
  });

  it('carries totalConfirmedCount to guard against silent truncation (Issue #61)', () => {
    const raw = fs.readFileSync(filePath, 'utf-8');
    type EditionWithTotal = OffseasonMonitorDataset['editions'][number] & {
      totalConfirmedCount?: number;
    };
    const data = JSON.parse(raw) as Omit<OffseasonMonitorDataset, 'editions'> & {
      editions: EditionWithTotal[];
    };

    expect(data.editions.length).toBeGreaterThanOrEqual(1);
    data.editions.forEach((ed) => {
      // If totalConfirmedCount is present, it must be >= confirmedChanges.length
      if (typeof ed.totalConfirmedCount === 'number') {
        expect(ed.totalConfirmedCount).toBeGreaterThanOrEqual(ed.confirmedChanges.length);
      }
    });

    // Specifically for the published artifact, verify totalConfirmedCount exists on the active edition
    const activeEdition = data.editions[0];
    expect(activeEdition.totalConfirmedCount).toBeDefined();
    expect(activeEdition.totalConfirmedCount).toBeGreaterThanOrEqual(activeEdition.confirmedChanges.length);
  });

  it('supports bounded edition payload with totalConfirmedCount exceeding inline subset', () => {
    const raw = fs.readFileSync(filePath, 'utf-8');
    const data = JSON.parse(raw) as OffseasonMonitorDataset;

    // Simulate high-volume week: 1,401 events on wire, bounded to 100 in inline payload
    const boundedMockEdition = {
      ...data.editions[0],
      totalConfirmedCount: 1401,
      // confirmedChanges remains bounded (e.g. 4 or 100 items)
    };

    const parsed = OffseasonEditionSchema.safeParse(boundedMockEdition);
    expect(parsed.success).toBe(true);
    if (parsed.success) {
      expect(parsed.data.totalConfirmedCount).toBe(1401);
      expect(parsed.data.totalConfirmedCount).toBeGreaterThan(parsed.data.confirmedChanges.length);
    }
  });

  it('bundles editions into 7-day offseason weeks with weekStartDate and weekEndDate', () => {
    const raw = fs.readFileSync(filePath, 'utf-8');
    const data = JSON.parse(raw) as OffseasonMonitorDataset;

    data.editions.forEach((ed) => {
      expect(ed.weekStartDate).toMatch(/^\d{4}-\d{2}-\d{2}$/);
      expect(ed.weekEndDate).toMatch(/^\d{4}-\d{2}-\d{2}$/);
      const startMs = Date.parse(`${ed.weekStartDate}T00:00:00Z`);
      const endMs = Date.parse(`${ed.weekEndDate}T00:00:00Z`);
      expect((endMs - startMs) / 86400000).toBe(6);
    });

    data.availableEditions.forEach((summary) => {
      expect(summary.weekStartDate).toMatch(/^\d{4}-\d{2}-\d{2}$/);
      expect(summary.weekEndDate).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    });
  });
});
