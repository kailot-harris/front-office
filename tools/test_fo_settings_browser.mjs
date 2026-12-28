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
