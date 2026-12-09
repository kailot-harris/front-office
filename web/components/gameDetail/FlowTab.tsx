'use client';

/** Game flow tab: its own archive file (flow/<ESPN event id>.json), independent of the game detail payload. */
import React from 'react';
import { NflGameFlowTab } from '@/components/flow/NflGameFlowTab';

export interface FlowTabProps {
  espnEventId: string | null;
}

export const FlowTab: React.FC<FlowTabProps> = ({ espnEventId }) => {
  return (
    <div role="tabpanel" id="panel-flow" aria-labelledby="tab-flow">
      <NflGameFlowTab espnEventId={espnEventId} />
    </div>
  );
};
