// Browser test for the settings store and the footer strip (NBA_analytics#643) on the landing
// page, the guide and how-it-works.
// Needs playwright, like tools/test_landing_states.mjs (PLAYWRIGHT_FROM=<dir with node_modules>).
// Run: node --test tools/test_fo_settings_browser.mjs
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const here = dirname(fileURLToPath(import.meta.url));
const { chromium } = process.env.PLAYWRIGHT_FROM
  ? createRequire(join(process.env.PLAYWRIGHT_FROM, 'noop.js'))('playwright')
  : await import('playwright');
const PORT = process.env.SETTINGS_TEST_PORT || '4198';
const BASE = `http://localhost:${PORT}/front-office/`;

let server;
let browser;
before(async () => {
  const env = { ...process.env, PORT };
  for (const s of ['nfl', 'nba', 'wnba', 'mlb']) env['LANDING_DATA_' + s.toUpperCase()] = join(here, 'fixtures', 'landing', s);
  server = spawn(process.execPath, [join(here, 'serve_landing_preview.mjs')], { env, stdio: 'ignore' });
  for (let i = 0; i < 50; i++) { try { await fetch(BASE); break; } catch { await new Promise((r) => setTimeout(r, 100)); } }
  browser = await chromium.launch();
});
after(async () => { await browser?.close(); server?.kill(); });

async function newContext(storage = {}) {
  const context = await browser.newContext({ colorScheme: 'light' });
  await context.route('https://site.api.espn.com/**', (r) => r.abort('failed'));
  await context.addInitScript((o) => {
    if (localStorage.getItem('test-seeded')) return;   // seed once, so later changes survive reloads and new tabs
    localStorage.setItem('test-seeded', '1');
    for (const k in o) localStorage.setItem(k, o[k]);
  }, storage);
  return context;
}
const look = (page) => page.evaluate(() => {
  const r = document.documentElement;
  const pressed = [...document.querySelectorAll('.fo-themes button[data-theme][aria-pressed="true"]')].map((b) => b.dataset.theme);
  return { theme: r.dataset.theme || 'marquee', mode: r.dataset.mode || '', motion: r.dataset.motion || '', icons: r.dataset.icons || '',
    surface: r.style.getPropertyValue('--fo-surface'), pressed };
});
const stored = (page, k) => page.evaluate((key) => localStorage.getItem(key), k);
const CHOICES = { 'fo-theme': 'lantern', 'fo-mode': 'dark', 'fo-motion': 'off', 'fo-icons': '2', 'fo-temp': '3000' };

for (const path of ['', 'guide/', 'how-it-works/']) {
  test(`/${path}: the footer strip works and survives a reload`, async () => {
    const context = await newContext();
    try {
      const page = await context.newPage();
      const errors = [];
      page.on('pageerror', (e) => errors.push(e.message));
      await page.goto(BASE + path);
      assert.deepEqual((await look(page)).pressed, ['marquee']);
      assert.equal(await page.locator('.fo-icons').getAttribute('data-set'), '1');
      assert.equal(await page.locator('.fo-motion').getAttribute('aria-pressed'), 'false');

      await page.locator('.fo-themes button[data-theme="lantern"]').click();
      await page.locator('.fo-mode').click();
      await page.locator('.fo-motion').click();
      await page.locator('.fo-icons').click();
      await page.locator('#fo-temp').fill('3000');
      const check = async () => {
        const v = await look(page);
        assert.deepEqual([v.theme, v.mode, v.motion, v.icons, v.pressed], ['lantern', 'dark', 'off', '2', ['lantern']]);
        assert.match(v.surface, /^oklch/);
        assert.equal(await page.locator('.fo-motion').getAttribute('aria-pressed'), 'true');
        assert.match(await page.locator('.fo-icons').getAttribute('title'), /^Icon set 2\. Click for no icons$/);
        assert.equal(await page.locator('#fo-temp').inputValue(), '3000');
        assert.equal(await page.locator('#fo-temp').getAttribute('aria-valuetext'), '3000 kelvin, warmer');
        assert.equal(await page.locator('.fo-temp-reset').textContent(), '3000K');
      };
      await check();
      await page.reload();
      await check();

      await page.locator('.fo-temp-reset').click();
      assert.equal((await look(page)).surface, '');
      await page.locator('.fo-icons').click();
      assert.equal(await page.locator('.fo-icons .fo-ic-n').textContent(), '0');
      await page.locator('.fo-icons').click();
      assert.equal(await page.locator('.fo-icons').getAttribute('data-set'), '1');
      await page.locator('.fo-motion').click();
      assert.equal((await look(page)).motion, '');
      await page.locator('.fo-mode').click();
      assert.equal((await look(page)).mode, 'light');
      assert.deepEqual(errors, []);
    } finally { await context.close(); }
  });

  // The switcher never arrives here, so whatever is on <html> came from the <head> script,
  // which runs before the body exists and so before the first paint.
  test(`/${path}: saved theme, mode and color temperature are set before the body is parsed`, async () => {
    const context = await newContext(CHOICES);
    try {
      const page = await context.newPage();
      await page.addInitScript(() => {
        new MutationObserver((_, o) => {
          if (!document.body) return;
          const r = document.documentElement;
          window.atBody = [r.dataset.theme, r.dataset.mode, r.dataset.motion, r.dataset.icons, r.style.getPropertyValue('--fo-surface')];
          o.disconnect();
        }).observe(document, { childList: true, subtree: true });
      });
      await page.route('**/assets/fo-switcher.js', (r) => r.abort());
      await page.goto(BASE + path);
      const early = await page.evaluate(() => window.atBody);
      assert.deepEqual(early.slice(0, 4), ['lantern', 'dark', 'off', '2']);
      assert.match(early[4], /^oklch/);
      // and working the tint out again on the finished page gives the same colors, so nothing
      // shifts later
      const styles = () => page.evaluate(() => document.documentElement.getAttribute('style'));
      const before = await styles();
      await page.evaluate(() => window.foSettings.set('fo-temp', 3000));
      assert.equal(await styles(), before);
    } finally { await context.close(); }
  });
}

test('two open tabs stay in step, footer strip included', async () => {
  const context = await newContext();
  try {
    const a = await context.newPage();
    const b = await context.newPage();
    await a.goto(BASE);
    await b.goto(BASE + 'guide/');
    await a.evaluate(() => window.foSettings.set('fo-theme', 'verdant'));
    await b.waitForFunction(() => document.documentElement.dataset.theme === 'verdant', null, { timeout: 3000 });
    assert.deepEqual((await look(b)).pressed, ['verdant']);
    await a.evaluate(() => window.foSettings.reset());
    await b.waitForFunction(() => !document.documentElement.dataset.theme, null, { timeout: 3000 });
    assert.deepEqual((await look(b)).pressed, ['marquee']);
  } finally { await context.close(); }
});

test('reset returns the page and the strip to the defaults, also after a reload', async () => {
  const context = await newContext({ ...CHOICES, 'fo-teams': '{"v":1,"teams":[{"sport":"nba","team":"BOS"}]}' });
  try {
    const page = await context.newPage();
    await page.goto(BASE);
    await page.evaluate(() => window.foSettings.reset());
    for (let i = 0; i < 2; i++) {
      assert.deepEqual(await look(page), { theme: 'marquee', mode: '', motion: '', icons: '', surface: '', pressed: ['marquee'] });
      assert.equal(await stored(page, 'fo-theme'), null);
      assert.equal(await page.locator('.fo-temp-reset').textContent(), '6500K');
      await page.reload();
    }
    assert.match(await stored(page, 'fo-teams'), /BOS/);
    assert.equal(await stored(page, 'fo-visited'), '1');
  } finally { await context.close(); }
});

test('controls added after load work', async () => {
  const context = await newContext();
  try {
    const page = await context.newPage();
    await page.goto(BASE);
    await page.evaluate(() => {
      const strip = document.querySelector('.fo-themes');
      const copy = strip.cloneNode(true);
      strip.remove();
      document.querySelector('main').prepend(copy);
    });
    await page.locator('.fo-themes button[data-theme="current"]').click();
    await page.locator('#fo-temp').fill('9000');
    const v = await look(page);
    assert.deepEqual([v.theme, v.pressed], ['current', ['current']]);
    assert.equal(await page.locator('.fo-temp-reset').textContent(), '9000K');
  } finally { await context.close(); }
});

test('a cached page without the settings script in its head still gets a working strip', async () => {
  const context = await newContext();
  try {
    const page = await context.newPage();
    await page.route(BASE + 'guide/', async (r) => {
      const res = await r.fetch();
      await r.fulfill({ response: res, body: (await res.text()).replace(/<script src="[^"]*fo-settings\.js"><\/script>/, '') });
    });
    await page.goto(BASE + 'guide/');
    await page.waitForFunction(() => window.foSettings, null, { timeout: 3000 });
    await page.locator('.fo-themes button[data-theme="vermilion"]').click();
    assert.deepEqual((await look(page)).pressed, ['vermilion']);
  } finally { await context.close(); }
});

// ---- the gear button and the settings panel (NBA_analytics#644) ----
const TWO_TEAMS = { 'fo-teams': '{"v":1,"teams":[{"sport":"nba","team":"BOS"},{"sport":"nfl","team":"KC"}]}' };
const gearOf = (page) => page.getByRole('button', { name: 'Settings', exact: true });
const panelOf = (page) => page.getByRole('dialog', { name: 'Settings' });
const pick = (page, group, option) =>
  panelOf(page).getByRole('group', { name: group }).getByRole('radio', { name: option, exact: true }).check();
const chosen = (page) => panelOf(page).locator('label:has(input:checked) .fo-set-name').allTextContents();
// The dialog's close event comes a moment after it closes, so wait for the gear to have both.
const backOnGear = (page) => page.waitForFunction(() =>
  document.activeElement.matches('.fo-set-gear[aria-expanded="false"]'), null, { timeout: 5000 });
const focusIn = (page) => page.evaluate(() => !!document.activeElement.closest('dialog.fo-set-panel'));

for (const path of ['', 'guide/', 'how-it-works/']) {
  test(`/${path}: the panel opens from the keyboard, keeps focus and gives it back`, async () => {
    const context = await newContext();
    try {
      const page = await context.newPage();
      const errors = [];
      page.on('pageerror', (e) => errors.push(e.message));
      await page.goto(BASE + path);
      const gear = gearOf(page);
      await page.locator('.site-header__list a').last().focus();
      await page.keyboard.press('Tab');
      assert.equal(await gear.evaluate((b) => b === document.activeElement), true);
      assert.equal(await gear.getAttribute('aria-expanded'), 'false');
      const box = await gear.boundingBox();
      assert.ok(box.width >= 44 && box.height >= 44, JSON.stringify(box));

      const place = () => page.evaluate(() => JSON.stringify([...document.querySelectorAll('.site-header, main, main > *')].map((e) => e.getBoundingClientRect())));
      const before = await place();
      await page.keyboard.press('Enter');
      await panelOf(page).waitFor();
      assert.equal(await place(), before);   // nothing on the page moved
      assert.equal(await page.locator('[data-site-header] dialog').count(), 0);
      assert.equal(await gear.getAttribute('aria-expanded'), 'true');
      for (let i = 0; i < 14; i++) {
        assert.equal(await focusIn(page), true, `after ${i} Tabs`);
        await page.keyboard.press('Tab');
      }
      for (let i = 0; i < 14; i++) {
        assert.equal(await focusIn(page), true, `after ${i} Shift+Tabs`);
        await page.keyboard.press('Shift+Tab');
      }
      await page.keyboard.press('Escape');
      assert.equal(await panelOf(page).count(), 0);
      await backOnGear(page);

      await gear.click();
      await panelOf(page).getByRole('button', { name: 'Close' }).click();
      assert.equal(await panelOf(page).count(), 0);
      await gear.click();
      await page.mouse.click(5, 500);
      assert.equal(await panelOf(page).count(), 0);

      // Safari does not focus a clicked button, so the browser alone would not come back to it.
      await gear.evaluate((b) => { document.activeElement.blur(); b.click(); });
      await panelOf(page).getByRole('button', { name: 'Close' }).click();
      await backOnGear(page);
      assert.deepEqual(errors, []);
    } finally { await context.close(); }
  });

  test(`/${path}: every control in the panel changes the page at once and survives a reload`, async () => {
    const context = await newContext();
    try {
      const page = await context.newPage();
      await page.goto(BASE + path);
      await gearOf(page).click();
      assert.deepEqual(await chosen(page), ['System', 'Marquee', 'On', 'Set 1', 'Raw']);
      assert.deepEqual(await panelOf(page).locator('h2, h3, h4').allTextContents(), ['Settings', 'Appearance', 'Behavior', 'My teams']);
      assert.deepEqual(await panelOf(page).locator('legend, .fo-set-temp label').allTextContents(), ['Mode', 'Style', 'Motion', 'Icons', 'Color temperature', 'Score view']);
      await pick(page, 'Mode', 'Dark');
      await pick(page, 'Style', 'Lantern');
      await pick(page, 'Motion', 'Off');
      await pick(page, 'Icons', 'Set 2');
      await pick(page, 'Score view', 'Percentile');
      const slider = panelOf(page).getByRole('slider', { name: 'Color temperature' });
      await slider.fill('3000');
      const check = async () => {
        const v = await look(page);
        assert.deepEqual([v.theme, v.mode, v.motion, v.icons, v.pressed], ['lantern', 'dark', 'off', '2', ['lantern']]);
        assert.match(v.surface, /^oklch/);
        assert.equal(await stored(page, 'fo:score-view'), 'percentile');
        assert.deepEqual(await chosen(page), ['Dark', 'Lantern', 'Off', 'Set 2', 'Percentile']);
        assert.equal(await slider.getAttribute('aria-valuetext'), '3000 kelvin, warmer');
      };
      await check();
      await page.reload();
      await gearOf(page).click();
      await check();
      await panelOf(page).getByRole('button', { name: 'Reset color temperature' }).click();
      assert.equal((await look(page)).surface, '');
      await page.evaluate(() => window.foSettings.set('fo-theme', 'verdant'));   // a change made elsewhere
      assert.equal((await chosen(page))[1], 'Verdant');
    } finally { await context.close(); }
  });

  test(`/${path}: Manage removes a team, and reset asks twice before clearing teams`, async () => {
    const context = await newContext({ ...CHOICES, ...TWO_TEAMS });
    try {
      const page = await context.newPage();
      await page.route('**/data/teams_index.json', (r) =>
        r.fulfill({ json: { teams: r.request().url().endsWith('/front-office/nba/data/teams_index.json') ? [{ team: 'BOS', name: 'Boston Celtics' }] : [{ team: 'KC', name: 'Kansas City Chiefs' }] } }));
      await page.goto(BASE + path);
      await gearOf(page).click();
      const panel = panelOf(page);
      const press = (name) => panel.getByRole('button', { name, exact: true }).click();
      await panel.getByText('You follow 2 teams.').waitFor();
      await press('Manage');
      await press('Stop following Boston Celtics (NBA)');
      await panel.getByText('You follow 1 team.').waitFor();
      assert.equal(await stored(page, 'fo-teams'), '{"v":1,"teams":[{"sport":"nfl","team":"KC"}]}');
      assert.equal(await page.evaluate(() => document.activeElement.getAttribute('aria-label')), 'Stop following Kansas City Chiefs (NFL)');

      await press('Reset everything');
      await press('Cancel');
      assert.equal((await look(page)).theme, 'lantern');
      await press('Reset everything');
      await press('Reset settings');
      assert.deepEqual(await look(page), { theme: 'marquee', mode: '', motion: '', icons: '', surface: '', pressed: ['marquee'] });
      assert.match(await stored(page, 'fo-teams'), /KC/);
      assert.equal(await focusIn(page), true);
      await press('Keep my teams');
      assert.match(await stored(page, 'fo-teams'), /KC/);
      await press('Reset everything');
      await press('Reset settings');
      await press('Stop following all');
      assert.doesNotMatch(await stored(page, 'fo-teams'), /KC/);
      assert.equal(await panel.getByRole('status').textContent(), 'Settings reset. You no longer follow any teams.');
      assert.equal(await stored(page, 'fo-visited'), path === '' ? '1' : null);
    } finally { await context.close(); }
  });

  test(`/${path}: without JavaScript there is no gear, and a phone shows it beside Menu`, async () => {
    const off = await browser.newContext({ javaScriptEnabled: false });
    const phone = await browser.newContext({ viewport: { width: 390, height: 844 } });
    try {
      const plain = await off.newPage();
      await plain.goto(BASE + path);
      assert.equal(await plain.locator('.site-header .fo-set-gear').count(), 1);
      assert.equal(await gearOf(plain).count(), 0);
      const page = await phone.newPage();
      await page.goto(BASE + path);
      const menu = await page.getByRole('button', { name: 'Menu' }).boundingBox();
      const gear = await gearOf(page).boundingBox();
      assert.ok(gear.x >= menu.x + menu.width && gear.y < menu.y + menu.height, JSON.stringify({ menu, gear }));
      assert.ok(gear.x + gear.width <= 390);
      await gearOf(page).click();
      assert.deepEqual(await panelOf(page).boundingBox(), { x: 0, y: 0, width: 390, height: 844 });
      for (const width of [390, 320]) {
        await page.setViewportSize({ width, height: 844 });
        assert.equal(await panelOf(page).evaluate((d) => d.scrollWidth > d.clientWidth), false);
        const broken = await panelOf(page).locator('.fo-set-name').evaluateAll((names) => names
          .filter((n) => !n.textContent.includes(' ') && n.offsetHeight > 1.6 * parseFloat(getComputedStyle(n).fontSize))
          .map((n) => n.textContent));
        assert.deepEqual(broken, [], `words broken over two lines at ${width} px`);
      }
    } finally { await off.close(); await phone.close(); }
  });
}
