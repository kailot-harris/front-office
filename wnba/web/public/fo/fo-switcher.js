/* Front Office footer switcher: theme, light/dark, motion, icons and color temperature.
 * Only the controls; the values live in window.foSettings (assets/fo-settings.js).
 * Expects, anywhere in the page:
 *   <div class="fo-themes" role="group" aria-label="Color theme">
 *     <div class="fo-hive"><button data-theme="marquee">…</button> … one per theme</div>
 *     <button class="fo-mode"><span class="sr-only">Light or dark</span></button>
 *     <button class="fo-motion"><span class="sr-only">Pause motion</span></button>
 *     <button class="fo-icons"><span class="fo-ic-n"></span><span class="sr-only">Icons</span></button>
 *     <label class="sr-only" for="fo-temp">Color temperature</label>
 *     <input id="fo-temp" type="range" min="1000" max="10000" step="50" value="6500">
 *     <button class="fo-temp-reset">6500K</button>
 *   </div>
 * Listeners are on the document, so controls added after load work too. */
(function () {
  var script = document.currentScript;

  function start() {
    var S = window.foSettings;
    var all = function (sel, fn) { document.querySelectorAll(sel).forEach(fn); };

    // 'on' and unset both show icon set 1 (assets/fo-site.css)
    function iconState() { var v = S.get('fo-icons'); return v === '2' || v === 'off' ? v : '1'; }

    function sync() {
      var theme = S.get('fo-theme'), motionOff = S.get('fo-motion') === 'off', kelvin = S.get('fo-temp');
      all('.fo-themes button[data-theme]', function (b) { b.setAttribute('aria-pressed', String(b.dataset.theme === theme)); });
      all('.fo-motion', function (b) { b.setAttribute('aria-pressed', String(motionOff)); });
      var s = iconState(), next = s === '1' ? 'set 2' : s === '2' ? 'no icons' : 'set 1';
      var now = s === 'off' ? 'Icons off' : 'Icon set ' + s;
      all('.fo-icons', function (b) {
        b.setAttribute('aria-pressed', String(s !== 'off'));
        b.dataset.set = s;
        b.title = now + '. Click for ' + next;
        var n = b.querySelector('.fo-ic-n'); if (n) n.textContent = s === 'off' ? '0' : s;
        var t = b.querySelector('.sr-only'); if (t) t.textContent = now + ', click for ' + next;
      });
      all('#fo-temp', function (r) {
        r.value = kelvin;
        r.setAttribute('aria-valuetext', kelvin + ' kelvin, ' + (kelvin === 6500 ? 'neutral' : kelvin < 6500 ? 'warmer' : 'cooler'));
      });
      all('.fo-temp-reset', function (b) { b.textContent = kelvin + 'K'; });
    }

    var CLICKS = {
      '.fo-themes button[data-theme]': function (b) { S.set('fo-theme', b.dataset.theme); },
      '.fo-mode': function () {
        var m = S.get('fo-mode');
        var dark = m ? m === 'dark' : matchMedia('(prefers-color-scheme: dark)').matches;
        S.set('fo-mode', dark ? 'light' : 'dark');
      },
      '.fo-motion': function () { S.set('fo-motion', S.get('fo-motion') === 'off' ? '' : 'off'); },
      '.fo-icons': function () { var s = iconState(); S.set('fo-icons', s === '1' ? '2' : s === '2' ? 'off' : 'on'); },
      '.fo-temp-reset': function () { S.set('fo-temp', 6500); }
    };
    document.addEventListener('click', function (e) {
      if (!e.target.closest) return;
      for (var sel in CLICKS) { var b = e.target.closest(sel); if (b) { CLICKS[sel](b); return; } }
    });
    document.addEventListener('input', function (e) { if (e.target.id === 'fo-temp') S.set('fo-temp', e.target.value); });
    window.addEventListener('fo-settings-change', sync);
    sync();
  }

  if (window.foSettings) { start(); return; }
  // A page cached from before fo-settings.js existed has no <script> for it: load it from beside
  // this file.
  if (!script || !script.src) return;
  var s = document.createElement('script');
  s.src = script.src.replace('fo-switcher.js', 'fo-settings.js');
  s.onload = start;
  document.head.appendChild(s);
})();
