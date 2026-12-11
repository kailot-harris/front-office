'use client';

/**
 * Raw / Percentile / z-score view for the Players hub (front-office#383, owner decisions
 * 2026-12-10).
 *
 * One small context, provided once by the Players page, drives the projections table,
 * the league leader cards and the player panel together:
 * - raw (default): the values as before, with the shared outlier marker where the old
 *   pill was. No tooltip or percentile component is mounted.
 * - percentile: the raw value with its position percentile beside it (PercentileCell).
 * - z: the raw value with its position z beside it ("48.5 · z +2.87"), same tooltip
 *   and marker (ZScoreCell below).
 *
 * The choice is kept in localStorage under `fo:score-view` (raw | percentile | z). The
 * site is a static export, so the server render is always raw; storage is read in an
 * effect after mount, so the hydrated HTML always matches the prerendered HTML.
 *
 * The provider also renders the one page-level copy of the outlier marker's CSS, so
 * every marker on the page can use withStyles={false}.
 */
import React, { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import {
  FO_OUTLIER_CSS,
  FO_PERCENTILE_CELL_CSS,
  OutlierMarker,
  PercentileCell,
  StandardScoreTooltip,
  formatStatValue,
  formatZ,
  percentileOrdinal,
  showsOutlierMarker,
  standardScoreDisplay,
  type StandardScoreData,
} from '@/components/fo-shared';

export type ScoreView = 'raw' | 'percentile' | 'z';

export const SCORE_VIEW_STORAGE_KEY = 'fo:score-view';

/** The three views, in switcher order, with their visible labels. */
export const SCORE_VIEWS: { value: ScoreView; label: string }[] = [
  { value: 'raw', label: 'Raw' },
  { value: 'percentile', label: 'Percentile' },
  { value: 'z', label: 'z-score' },
];

/** A stored value as a view; anything else (missing, old, edited by hand) is null. */
export function parseScoreView(v: unknown): ScoreView | null {
  return v === 'raw' || v === 'percentile' || v === 'z' ? v : null;
}

/** The stored view, or null when storage is empty, invalid or unavailable (private mode). */
export function readStoredScoreView(): ScoreView | null {
  try {
    return parseScoreView(window.localStorage.getItem(SCORE_VIEW_STORAGE_KEY));
  } catch {
    return null;
  }
}

function writeStoredScoreView(view: ScoreView): void {
  try {
    window.localStorage.setItem(SCORE_VIEW_STORAGE_KEY, view);
  } catch {
    // Storage full or blocked: the choice still applies to this page view.
  }
}

interface ScoreViewState {
  view: ScoreView;
  setView: (view: ScoreView) => void;
}

const ScoreViewContext = createContext<ScoreViewState | null>(null);

export function ScoreViewProvider({
  children,
  initialView = 'raw',
}: {
  children?: ReactNode;
  /** First render's view. The page leaves it raw (static export); tests may pass another. */
  initialView?: ScoreView;
}) {
  const [view, setViewState] = useState<ScoreView>(initialView);

  // After mount only: the prerendered HTML is raw, so reading storage during render
  // would make the first client render differ from it (a hydration mismatch).
  useEffect(() => {
    const stored = readStoredScoreView();
    if (stored) setViewState(stored);
  }, []);

  const setView = useCallback((next: ScoreView) => {
    setViewState(next);
    writeStoredScoreView(next);
  }, []);

  const value = useMemo(() => ({ view, setView }), [view, setView]);
  return (
    <ScoreViewContext.Provider value={value}>
      {/* The one page-level copy of the marker CSS; every marker under it skips its own. */}
      <style dangerouslySetInnerHTML={{ __html: FO_OUTLIER_CSS }} />
      {children}
    </ScoreViewContext.Provider>
  );
}

/**
 * The current view. Outside a provider (the player panel on other pages) it is raw, and
 * `pageStyles` is false so a marker there brings its own CSS.
 */
export function useScoreView(): ScoreViewState & { pageStyles: boolean } {
  const ctx = useContext(ScoreViewContext);
  if (!ctx) return { view: 'raw', setView: () => undefined, pageStyles: false };
  return { ...ctx, pageStyles: true };
}

// ---------------------------------------------------------------------------
// Deferral

/**
 * False until the element comes within `rootMargin` of the viewport, or `activate()` is
 * called (focus, hover). Without IntersectionObserver (tests, old browsers) it is live
 * at once. Once live it stays live.
 */
export function useNearViewport<T extends Element>(rootMargin = '200px 0px', target?: (el: T) => Element | null) {
  const ref = useRef<T>(null);
  const [live, setLive] = useState(false);
  const activate = useCallback(() => setLive(true), []);
  const targetRef = useRef(target);
  targetRef.current = target;

  useEffect(() => {
    if (live) return undefined;
    if (typeof IntersectionObserver === 'undefined') {
      setLive(true);
      return undefined;
    }
    const el = ref.current;
    const observed = el ? (targetRef.current ? targetRef.current(el) : el) : null;
    if (!observed) return undefined;
    const io = new IntersectionObserver(
      (entries) => {
        if (entries.some((e) => e.isIntersecting)) {
          setLive(true);
          io.disconnect();
        }
      },
      { rootMargin },
    );
    io.observe(observed);
    return () => io.disconnect();
  }, [live, rootMargin]);

  return { ref, live, activate };
}

// ---------------------------------------------------------------------------
// z-score cell

/** "z +2.87" (true minus sign below zero); null when there is no z. */
export function zText(z: number | null | undefined): string | null {
  return typeof z === 'number' && Number.isFinite(z) ? `z ${formatZ(z)}` : null;
}

/** Whether the z view shows a z for this figure: ranked, with a published z. */
export function showsZ(data: StandardScoreData): boolean {
  return standardScoreDisplay(data) === 'ranked' && zText(data.z) !== null;
}

/**
 * The z-score view's cell: the raw value, then "· z +2.87", "projected" for projections
 * and the outlier marker, in one StandardScoreTooltip button (same tooltip as the
 * percentile cell). Early reads and value-only figures look exactly like PercentileCell's,
 * so they are delegated to it. A z is never shown without its value.
 */
export function ZScoreCell({
  compactMarker = false,
  testId = 'z-cell',
  ...data
}: StandardScoreData & { compactMarker?: boolean; testId?: string }) {
  if (standardScoreDisplay(data) !== 'ranked') return <PercentileCell {...data} testId={testId} />;
  // Ranked with no published z: value only.
  if (!showsZ(data)) return <PercentileCell {...data} status={null} testId={testId} />;
  return (
    <>
      <style dangerouslySetInnerHTML={{ __html: FO_PERCENTILE_CELL_CSS }} />
      <span className="fo-ss-cell" data-state="ranked" data-view="z" data-testid={testId}>
        <StandardScoreTooltip {...data} testId={testId}>
          <ZScoreCellText data={data} testId={testId} compactMarker={compactMarker} />
        </StandardScoreTooltip>
      </span>
    </>
  );
}

/** The visible text of a ranked z cell; shared with the static stand-ins. */
export function ZScoreCellText({
  data,
  testId,
  compactMarker = false,
}: {
  data: StandardScoreData;
  testId: string;
  compactMarker?: boolean;
}) {
  return (
    <>
      <span className="fo-ss-value">{formatStatValue(data.value, data.digits)}</span>{' '}
      <span className="fo-ss-ordinal" data-testid={`${testId}-z`}>
        <span aria-hidden="true">· </span>
        {zText(data.z)}
      </span>
      {data.basis === 'projection' ? (
        <>
          {' '}
          <span className="fo-ss-projected">projected</span>
        </>
      ) : null}
      {showsOutlierMarker(data) ? (
        <>
          {' '}
          <OutlierMarker z={data.z} peerLabel={data.peerLabel} outlierAbsZ={data.outlierAbsZ} compact={compactMarker} withStyles={false} />
        </>
      ) : null}
    </>
  );
}

/** Percentile view in PercentileCell, z view in ZScoreCell (the raw view has its own cells). */
export function ScoreCell({
  view,
  ...props
}: StandardScoreData & { view: Exclude<ScoreView, 'raw'>; compactMarker?: boolean; testId?: string }) {
  return view === 'z' ? <ZScoreCell {...props} /> : <PercentileCell {...props} />;
}

/**
 * Non-interactive score text for places that cannot hold a button (a list row that is
 * itself a button): the value, then the ordinal (percentile view) or "· z +2.87" (z view)
 * and the outlier marker, all as plain text. Early reads say "early read"; value-only
 * figures show the value alone. The raw view returns the page's own text unchanged. The
 * tooltip is on the player panel instead.
 */
export function StaticScoreText({
  data,
  view,
  testId,
  valueText,
}: {
  data: StandardScoreData;
  view: ScoreView;
  testId: string;
  /** The page's own value text (e.g. "+2.1%"); default: the value at data.digits. */
  valueText?: string;
}) {
  const value = valueText ?? formatStatValue(data.value, data.digits);
  // Raw view: exactly the page's own text, nothing added.
  if (view === 'raw') return <>{value}</>;
  let state = standardScoreDisplay(data);
  if (state === 'ranked' && view === 'z' && !showsZ(data)) state = 'value';
  // The value keeps the row's own colour (no fo-ss-value class); the score parts are muted.
  return (
    <span className="fo-ss-cell" data-state={state} data-view={view} data-testid={testId}>
      <span>{value}</span>
      {state === 'early_read' ? (
        <>
          {' '}
          <span className="fo-ss-early">early read</span>
        </>
      ) : null}
      {state === 'ranked' ? (
        <>
          {' '}
          <span className="fo-ss-ordinal" data-testid={`${testId}-score`}>
            {view === 'z' ? (
              <>
                <span aria-hidden="true">· </span>
                {zText(data.z)}
              </>
            ) : (
              <>
                {percentileOrdinal(data.percentile)} <span className="fo-ss-sr">percentile</span>
              </>
            )}
          </span>
          {showsOutlierMarker(data) ? (
            <>
              {' '}
              <OutlierMarker z={data.z} peerLabel={data.peerLabel} outlierAbsZ={data.outlierAbsZ} compact withStyles={false} />
            </>
          ) : null}
        </>
      ) : null}
    </span>
  );
}
