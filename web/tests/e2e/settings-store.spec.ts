import { expect, test, type Page } from '@playwright/test';

/**
 * The settings store (NBA_analytics#643, public/fo/fo-settings.js) on the static export:
 * the script in <head> applies stored choices before the first paint, a visitor with no
 * stored choices gets the defaults with nothing written, and the settings panel behind the
 * gear (NBA_analytics#644) changes the page, survives a reload and returns to the default.
 */
declare global {
  interface Window { __looks: string[] }
}

/** The theme state of <html>: its settings attributes and three resolved colors. */
const LOOK = `(() => {
  const r = document.documentElement, cs = getComputedStyle(r);
  return JSON.stringify({
    theme: r.getAttribute('data-theme'), mode: r.getAttribute('data-mode'),
    icons: r.getAttribute('data-icons'), motion: r.getAttribute('data-motion'),
    colors: ['--fo-surface', '--fo-text', '--fo-accent'].map((t) => cs.getPropertyValue(t).trim()),
  });
})()`;
const look = async (page: Page) => JSON.parse((await page.evaluate(LOOK)) as string);

/** Records every different look from the moment <body> exists, so before anything is painted. */
const RECORD = `
  window.__looks = [];
  const note = () => {
    const now = ${LOOK};
    if (window.__looks[window.__looks.length - 1] !== now) window.__looks.push(now);
  };
  new MutationObserver((_, o) => {
    if (!document.body) return;
    o.disconnect();
    note();
    new MutationObserver(note).observe(document.documentElement, { attributes: true });
    const frame = () => { note(); requestAnimationFrame(frame); };
    requestAnimationFrame(frame);
  }).observe(document, { childList: true, subtree: true });
`;

const stored = (page: Page) =>
  page.evaluate(() => Object.fromEntries(['fo-theme', 'fo-mode', 'fo-temp', 'fo-icons', 'fo-motion'].map((k) => [k, localStorage.getItem(k)])));

test.use({ colorScheme: 'dark' });

test.describe('settings store', () => {
  test('stored theme, mode and color temperature are on the page before the first paint', async ({ page }) => {
    await page.goto('/', { waitUntil: 'networkidle' });
    const defaults = await look(page);
    await page.evaluate(() => {
      localStorage.setItem('fo-theme', 'verdant');
      localStorage.setItem('fo-mode', 'light');
      localStorage.setItem('fo-temp', '3000');
      localStorage.setItem('fo-icons', '2');
      localStorage.setItem('fo-motion', 'off');
    });
    await page.addInitScript(RECORD);
    await page.reload({ waitUntil: 'networkidle' });

    const looks = (await page.evaluate(() => window.__looks)).map((l) => JSON.parse(l));
    expect(looks, 'the page changed its look while loading').toHaveLength(1);
    expect(looks[0]).toMatchObject({ theme: 'verdant', mode: 'light', icons: '2', motion: 'off' });
    expect(looks[0].colors).not.toEqual(defaults.colors);
  });

  test('with nothing stored the page has the defaults and writes nothing', async ({ page }) => {
    await page.addInitScript(RECORD);
    await page.goto('/', { waitUntil: 'networkidle' });
    const looks = (await page.evaluate(() => window.__looks)).map((l) => JSON.parse(l));
    expect(looks).toHaveLength(1);
    expect(looks[0]).toMatchObject({ theme: null, mode: null, icons: null, motion: null });
    expect(Object.values(await stored(page))).toEqual([null, null, null, null, null]);
  });

  test('the settings panel changes the page, survives a reload and goes back to the default', async ({ page }) => {
    const panel = page.getByRole('dialog', { name: 'Settings' });
    const pick = (name: string) => panel.getByRole('radio', { name, exact: true }).check();
    const temperature = panel.getByRole('slider', { name: 'Color temperature' });
    const openPanel = async () => {
      await page.getByRole('button', { name: 'Settings', exact: true }).click();
      await expect(panel).toBeVisible();
    };

    await page.goto('/', { waitUntil: 'networkidle' });
    await openPanel();
    // "Dark" chosen by hand has another accent color than the system's dark.
    await pick('Dark');
    const start = await look(page);

    await pick('Verdant');
    await pick('Light');
    await temperature.fill('3000');
    const chosen = await look(page);
    expect(chosen).toMatchObject({ theme: 'verdant', mode: 'light' });
    expect(await stored(page)).toMatchObject({ 'fo-theme': 'verdant', 'fo-mode': 'light', 'fo-temp': '3000' });

    await page.reload({ waitUntil: 'networkidle' });
    expect(await look(page)).toEqual(chosen);
    await openPanel();
    await expect(panel.getByRole('radio', { name: 'Verdant', exact: true })).toBeChecked();
    await expect(temperature).toHaveValue('3000');

    await pick('Marquee');
    await pick('Dark');
    await panel.getByRole('button', { name: 'Reset color temperature' }).click();
    expect(await look(page)).toEqual(start);
    expect(await stored(page)).toMatchObject({ 'fo-theme': null, 'fo-mode': 'dark', 'fo-temp': null });

    await page.keyboard.press('Escape');
    await expect(panel).toHaveCount(0);
  });
});
