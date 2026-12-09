/** Sidebar measurement helpers shared by layout.spec.ts (front-office#306). */
import type { Page } from '@playwright/test';

/** Where the sidebar ends and the content column starts, or null if there is no desktop sidebar. */
export async function measureSidebar(page: Page) {
  return page.evaluate(() => {
    const aside = document.querySelector('aside');
    if (!aside) return null;
    const asideBox = aside.getBoundingClientRect();
    if (asideBox.width === 0) return null; // collapsed below md:
    const content = document.querySelector('main > div');
    if (!content) return null;
    return {
      sidebarRight: Math.round(asideBox.right),
      contentLeft: Math.round(content.getBoundingClientRect().left),
    };
  });
}

/** Resize in place and wait two frames, so the measurement sees the reflowed layout. */
export async function resizeTo(page: Page, width: number) {
  await page.setViewportSize({ width, height: 900 });
  await page.evaluate(
    () => new Promise<void>((resolve) => requestAnimationFrame(() => requestAnimationFrame(() => resolve()))),
  );
}
