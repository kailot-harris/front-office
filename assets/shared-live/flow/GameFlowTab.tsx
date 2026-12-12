'use client';

/**
 * "Game flow" tab body for a game's detail view (front-office#434, from NBA_analytics#371).
 *
 * Loads the game's archive only while the tab is open (useFlowArchive) and hands it to the
 * sport (`renderArchive`), which usually renders GameFlowReplay plus anything of its own
 * (sub-tabs, stat lines). Loading, "not archived" and load errors look the same in every sport.
 *
 * SYNCED FILE: source front-office/shared-ui/live/flow/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import React, { type ReactNode } from 'react';
import type { FlowArchive } from './archive.js';
import { useFlowArchive, type FlowArchiveParser } from './useFlowArchive';

export const NO_REPLAY_MESSAGE = 'No replay archived for this game.';

export interface GameFlowTabProps<A extends FlowArchive = FlowArchive> {
  gameId: string;
  /** The sport app's base path, '' at the root (fetches <basePath>/data/flow/<gameId>.json). */
  basePath: string;
  renderArchive: (archive: A) => ReactNode;
  /** The sport's own file check when it narrows the shared format; shared parseArchive by default. Keep it module-level (stable). */
  parse?: FlowArchiveParser<A>;
}

const TAB_CSS = `
.fo-flow-state{padding:var(--fo-space-6,24px) var(--fo-space-4);text-align:center;font-size:var(--fo-text-sm);
  color:var(--fo-text);border:1px solid var(--fo-border);border-radius:var(--fo-radius);background:var(--fo-surface)}
.fo-flow-state[role="alert"]{border-color:var(--fo-negative,var(--fo-border))}
.fo-flow-state[role="status"]{color:var(--fo-text-muted)}
`;

export function GameFlowTab<A extends FlowArchive = FlowArchive>({ gameId, basePath, renderArchive, parse }: GameFlowTabProps<A>) {
  const state = useFlowArchive<A>(gameId, true, basePath, parse);
  if (state.status === 'ready') return <>{renderArchive(state.archive)}</>;
  let body: ReactNode;
  if (state.status === 'missing') {
    body = <div className="fo-flow-state" data-testid="flow-missing">{NO_REPLAY_MESSAGE}</div>;
  } else if (state.status === 'error') {
    body = <div className="fo-flow-state" role="alert">{`Replay could not be loaded: ${state.message}`}</div>;
  } else {
    body = <div className="fo-flow-state" role="status">Loading replay...</div>;
  }
  return (
    <>
      <style dangerouslySetInnerHTML={{ __html: TAB_CSS }} />
      {body}
    </>
  );
}
