// @vitest-environment jsdom
// MLB-Analytics#351: payroll, salary, tax and surplus figures have no citable source, so no
// page shows them until they are rebuilt. Each surface says it is under construction.
import { readFileSync } from 'node:fs';
import React from 'react';
import { act } from 'react';
import { createRoot } from 'react-dom/client';
import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it, vi } from 'vitest';
import CapSheetPage from '@/app/cap-sheet/page';
import TeamPage, { generateMetadata as teamMetadata } from '@/app/teams/[team]/page';
import RetrospectivePage from '@/app/retrospective/page';
import MethodologyHubPage from '@/app/methodology/page';
import { OffseasonMonitorClient } from '@/components/OffseasonMonitorClient';
import { getOffseasonMonitorData } from '@/lib/offseasonData';

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;
(globalThis as { ResizeObserver?: unknown }).ResizeObserver ??= class {
  observe() {}
  unobserve() {}
  disconnect() {}
};

const NOTICE = 'data-testid="payroll-under-construction"';
const text = (html: string) => {
  const d = document.createElement('div');
  d.innerHTML = html;
  return d.textContent ?? '';
};

describe('unverified payroll figures are off the site (MLB-Analytics#351)', () => {
  it('cap sheet: the notice, and no dollar figure', () => {
    const html = renderToStaticMarkup(<CapSheetPage />);
    expect(html).toContain(NOTICE);
    expect(text(html)).toMatch(/under construction/i);
    expect(text(html)).not.toMatch(/\$\d/);
  });

  it('team page: the payroll section holds the notice and no contracts', () => {
    const html = renderToStaticMarkup(<TeamPage params={{ team: 'NYY' }} />);
    expect(html).toContain(NOTICE);
    expect(html).not.toContain('team-cap-contract');
    expect(text(html)).not.toMatch(/Payroll 202\d|CBT tax bill/);
  });

  it('retrospective: no payroll tab, card or cost per win', () => {
    const t = text(renderToStaticMarkup(<RetrospectivePage />));
    expect(t).not.toMatch(/CBT Payroll|Cost \/ Win|Mega Payrolls|payroll efficiency/i);
  });

  it('offseason monitor: no payroll leader in the header or the payroll tab', () => {
    vi.stubGlobal('fetch', () => Promise.resolve(new Response('[]', { status: 404 })));
    const host = document.createElement('div');
    const root = createRoot(host);
    act(() => root.render(<OffseasonMonitorClient initialDataset={getOffseasonMonitorData()} />));
    expect(host.textContent).not.toMatch(/Payroll Leader/i);
    const tab = Array.from(host.querySelectorAll('button')).find((b) => /^CBT /.test(b.textContent ?? ''))!;
    act(() => {
      tab.click();
    });
    expect(host.textContent).not.toMatch(/Payroll Leader|Interactive CBT Sheet/i);
    expect(host.innerHTML).toContain(NOTICE);
    expect(host.textContent).not.toMatch(/Payroll Matrix|CBT Payroll|Luxury Tax Matrix|Qualifying Offer\$|\$23\.15M/);
    act(() => root.unmount());
    vi.unstubAllGlobals();
  });

  it('metadata: no page description advertises payroll figures', () => {
    // The layout cannot be imported under vitest (next/font), so its description is read from source.
    const social = /const SOCIAL_DESCRIPTION =\s*'([^']*)'/.exec(readFileSync('app/layout.tsx', 'utf8'))![1];
    const described = JSON.stringify([social, teamMetadata({ params: { team: 'NYY' } })]);
    expect(described).not.toMatch(/payroll|luxury tax/i);
  });

  it('methodology: the cap sheet entry says under construction, not what it offers', () => {
    const t = text(renderToStaticMarkup(<MethodologyHubPage />));
    expect(t).toMatch(/Cap sheet.{0,40}under construction/i);
    expect(t).not.toMatch(/surplus/i);
  });
});
