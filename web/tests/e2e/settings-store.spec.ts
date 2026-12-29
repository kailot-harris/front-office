import { expect, test, type Page } from '@playwright/test';

/**
 * The settings store (NBA_analytics#643, public/fo/fo-settings.js) on the static export:
 * the script in <head> applies stored choices before the first paint, a visitor with no
 * stored choices gets the defaults with nothing written, and the footer controls change
 * the page, survive a reload and return to the default.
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

  test('the footer controls change the page, survive a reload and go back to the default', async ({ page }) => {
    await page.goto('/', { waitUntil: 'networkidle' });
    const footer = page.locator('.fo-themes');
    const temperature = page.getByLabel('Color temperature');
    // To light and back: "dark" chosen by hand has another accent color than the system's dark.
    await footer.getByRole('button', { name: 'Light or dark' }).click();
    await footer.getByRole('button', { name: 'Light or dark' }).click();
    const start = await look(page);

    await footer.getByRole('button', { name: 'Verdant' }).click();
    await footer.getByRole('button', { name: 'Light or dark' }).click();
    await temperature.fill('3000');
    const chosen = await look(page);
    expect(chosen).toMatchObject({ theme: 'verdant', mode: 'light' });
    expect(await stored(page)).toMatchObject({ 'fo-theme': 'verdant', 'fo-mode': 'light', 'fo-temp': '3000' });

    await page.reload({ waitUntil: 'networkidle' });
    expect(await look(page)).toEqual(chosen);
    await expect(footer.getByRole('button', { name: 'Verdant' })).toHaveAttribute('aria-pressed', 'true');
    await expect(temperature).toHaveValue('3000');

    await footer.getByRole('button', { name: 'Marquee' }).click();
    await footer.getByRole('button', { name: 'Light or dark' }).click();
    await footer.getByRole('button', { name: '3000K' }).click();
    expect(await look(page)).toEqual(start);
    expect(await stored(page)).toMatchObject({ 'fo-theme': null, 'fo-mode': 'dark', 'fo-temp': null });
  });
});
