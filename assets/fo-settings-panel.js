/*
 * The settings panel behind the gear in the shared site header (NBA_analytics#644), for the
 * landing page, /guide/ and /how-it-works/, which are not React.
 *
 * KEEP IN STEP with shared-ui/SettingsPanel.tsx, the sport apps' version: same rows, words and
 * classes. The styles are in assets/site-header.css (tools/check_site_header_drift.mjs compares
 * them with the React copy). Tests: tools/test_fo_settings_browser.mjs.
 *
 * The gear is in each page's HTML, hidden until this script finds the settings store. The panel
 * is a native <dialog> built on first open. Every control reads and writes through
 * window.foSettings (assets/fo-settings.js); followed teams go through window.FoMyTeams.
 */
(function () {
  'use strict';
  var doc = document;
  var gear = doc.querySelector('[data-site-header] .fo-set-gear');
  if (!gear) return;
  // This file is <site root>/assets/fo-settings-panel.js, whichever page loads it.
  var SITE = new URL('..', doc.currentScript.src).href;
  var NEUTRAL = 6500;
  var dialog = null, refresh = null;

  var STYLES = [['marquee', 'Marquee'], ['vermilion', 'Vermilion'], ['terracotta', 'Terracotta'], ['amberpress', 'Amber Press'],
    ['verdant', 'Verdant'], ['lantern', 'Lantern'], ['current', 'Teal Current']];

  function el(tag, attrs, children) {
    var node = doc.createElement(tag);
    for (var k in attrs) {
      if (k === 'text') node.textContent = attrs[k];
      else if (k === 'click') node.addEventListener('click', attrs[k]);
      else node.setAttribute(k, attrs[k]);
    }
    (children || []).forEach(function (c) { node.appendChild(c); });
    return node;
  }
  function button(text, click, attrs) {
    var b = el('button', attrs || {});
    b.type = 'button';
    b.className = 'fo-set-btn';
    b.textContent = text;
    b.addEventListener('click', click);
    return b;
  }

  // One radio group. paint() is called on open and on every settings change.
  function choice(legend, options, cols, read, write) {
    var name = 'fo-set-' + legend.toLowerCase().replace(/\W+/g, '-');
    var inputs = [], swatches = [];
    var grid = el('div', { 'class': 'fo-set-opts', 'data-cols': cols });
    options.forEach(function (o) {
      var input = el('input', { type: 'radio', name: name, value: o[0] });
      input.addEventListener('change', function () { if (input.checked) write(o[0]); });
      inputs.push(input);
      var label = el('label', { 'class': 'fo-set-opt' }, [input, el('span', { 'class': 'fo-set-name', text: o[1] })]);
      if (options === STYLES) {
        var swatch = el('span', { 'class': 'fo-set-swatch', 'data-theme': o[0], 'aria-hidden': 'true' });
        swatches.push(swatch);
        label.appendChild(swatch);
      }
      grid.appendChild(label);
    });
    return {
      node: el('fieldset', {}, [el('legend', { text: legend }), grid]),
      paint: function () {
        var value = read(), mode = window.foSettings.get('fo-mode');
        inputs.forEach(function (i) { i.checked = i.value === value; });
        swatches.forEach(function (s) {
          if (mode) s.setAttribute('data-mode', mode); else s.removeAttribute('data-mode');
        });
      }
    };
  }

  function temperature() {
    var S = window.foSettings;
    var range = el('input', { id: 'fo-set-temp', type: 'range', min: '1000', max: '10000', step: '50' });
    var shown = el('span', { 'class': 'fo-set-kelvin', 'aria-hidden': 'true' });
    range.addEventListener('input', function () { S.set('fo-temp', Number(range.value)); });
    var reset = button('Reset', function () { S.set('fo-temp', NEUTRAL); }, { 'aria-label': 'Reset color temperature' });
    return {
      node: el('div', { 'class': 'fo-set-temp' }, [
        el('label', { 'for': 'fo-set-temp', text: 'Color temperature' }),
        el('div', { 'class': 'fo-set-row' }, [range, shown, reset])
      ]),
      paint: function () {
        var k = S.get('fo-temp');
        range.value = k;
        range.setAttribute('aria-valuetext', k + ' kelvin, ' + (k === NEUTRAL ? 'neutral' : k < NEUTRAL ? 'warmer' : 'cooler'));
        shown.textContent = k + 'K';
      }
    };
  }

  function myTeams() {
    var T = window.FoMyTeams;
    var names = {}, asked = {}, managing = false;
    var summary = el('p', { tabindex: '-1' });
    var list = el('ul', { id: 'fo-set-team-list', hidden: '' });
    var manage = button('Manage', function () { managing = !managing; paint(); });

    function nameOf(t) { return names[t.sport + ':' + t.team] || t.team; }
    function loadNames(teams) {
      teams.forEach(function (t) {
        if (asked[t.sport]) return;
        asked[t.sport] = true;
        T.loadTeamsIndex(t.sport, SITE).then(function (rows) {
          rows.forEach(function (r) { names[t.sport + ':' + r.team] = r.name; });
          // Only the words change, so a focused Remove button keeps its focus.
          Array.prototype.forEach.call(list.children, function (li) { li.foLabel(); });
        });
      });
    }
    function row(t, i) {
      var name = el('span', {});
      var remove = button('Remove', function () {
        T.unfollow(t.sport, t.team);   // repaints through subscribe
        var left = list.querySelectorAll('button');
        (left[Math.min(i, left.length - 1)] || summary).focus();
      });
      var li = el('li', {}, [name, remove]);
      li.foLabel = function () {
        name.textContent = nameOf(t) + ' (' + t.sport.toUpperCase() + ')';
        remove.setAttribute('aria-label', 'Stop following ' + name.textContent);
      };
      li.foLabel();
      return li;
    }
    function paint() {
      var teams = T.read(), open = managing && teams.length > 0;
      summary.textContent = teams.length === 0 ? 'You are not following any teams.'
        : 'You follow ' + teams.length + ' team' + (teams.length === 1 ? '' : 's') + '.';
      manage.hidden = teams.length === 0;
      manage.setAttribute('aria-expanded', String(open));
      if (open) manage.setAttribute('aria-controls', list.id); else manage.removeAttribute('aria-controls');
      list.hidden = !open;
      list.replaceChildren.apply(list, open ? teams.map(row) : []);
      if (open) loadNames(teams);
    }
    T.subscribe(paint);
    return {
      node: el('div', { 'class': 'fo-set-teams' }, [
        el('h4', { text: 'My teams' }), el('div', { 'class': 'fo-set-row' }, [summary, manage]), list
      ]),
      close: function () { managing = false; paint(); },
      paint: paint
    };
  }

  // Reset in two questions: the settings first, then (only if there are any) the followed teams.
  function resetAll() {
    var box = el('div', {});
    var status = el('p', { role: 'status' });

    function ask(question, yes, onYes, no, onNo) {
      var q = el('p', { id: 'fo-set-question', text: question });
      var safe = button(no, onNo, { 'aria-describedby': q.id });
      box.replaceChildren(q, el('div', { 'class': 'fo-set-row' }, [button(yes, onYes), safe]));
      safe.focus();   // the button that changes nothing
    }
    function start(message, focus) {
      var reset = button('Reset everything', function () {
        status.textContent = '';
        ask('Put every setting back to its default?', 'Reset settings', settings, 'Cancel', function () { start('', true); });
      });
      box.replaceChildren(el('div', { 'class': 'fo-set-row' }, [reset]));
      status.textContent = message;
      if (focus) reset.focus();
    }
    function settings() {
      window.foSettings.reset();
      var n = window.FoMyTeams.read().length;
      if (!n) { start('Settings reset.', true); return; }
      status.textContent = 'Settings reset.';
      ask('Also stop following your ' + (n === 1 ? 'team' : n + ' teams') + '?', 'Stop following all', function () {
        window.FoMyTeams.write([]);
        start('Settings reset. You no longer follow any teams.', true);
      }, 'Keep my teams', function () { start('Settings reset. Your teams are kept.', true); });
    }
    start('', false);
    return { nodes: [box, status], close: function () { start('', false); } };
  }

  function build() {
    var S = window.foSettings;
    var mode = choice('Mode', [['light', 'Light'], ['dark', 'Dark'], ['', 'System']], 3,
      function () { return S.get('fo-mode'); }, function (v) { S.set('fo-mode', v); });
    var style = choice('Style', STYLES, 2,
      function () { return S.get('fo-theme'); }, function (v) { S.set('fo-theme', v); });
    var motion = choice('Motion', [['', 'On'], ['off', 'Off']], 3,
      function () { return S.get('fo-motion'); }, function (v) { S.set('fo-motion', v); });
    var icons = choice('Icons', [['', 'Set 1'], ['2', 'Set 2'], ['off', 'Off']], 3,
      function () { var v = S.get('fo-icons'); return v === 'on' ? '' : v; }, function (v) { S.set('fo-icons', v); });
    var temp = temperature();
    var view = choice('Score view', [['raw', 'Raw'], ['percentile', 'Percentile'], ['z', 'Z-score']], 3,
      function () { return S.get('fo:score-view'); }, function (v) { S.set('fo:score-view', v); });
    var teams = myTeams();
    var reset = resetAll();

    dialog = el('dialog', { id: 'fo-set-panel', 'class': 'fo-set-panel', 'aria-labelledby': 'fo-set-title', tabindex: '-1' }, [
      el('div', { 'class': 'fo-set-head' }, [
        el('h2', { id: 'fo-set-title', text: 'Settings' }), button('Close', function () { dialog.close(); })
      ]),
      el('h3', { text: 'Appearance' }), mode.node, style.node, motion.node, icons.node, temp.node,
      el('h3', { text: 'Behavior' }), view.node, teams.node,
      el('div', { 'class': 'fo-set-foot' }, [el('p', { text: 'Saved in this browser only. No account.' })].concat(reset.nodes))
    ]);
    refresh = function () { [mode, style, motion, icons, temp, view, teams].forEach(function (c) { c.paint(); }); };

    dialog.addEventListener('close', function () {
      gear.setAttribute('aria-expanded', 'false');
      teams.close();
      reset.close();
      gear.focus();   // the browser does this too, except after a mouse click in Safari
    });
    // A click on the backdrop lands on the dialog element, outside its box.
    dialog.addEventListener('click', function (e) {
      if (e.target !== dialog) return;
      var r = dialog.getBoundingClientRect();
      if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) dialog.close();
    });
    // A modal <dialog> still lets Tab out to the browser's own buttons; go round instead, as
    // the React panel does. The first and last stops are always buttons.
    dialog.addEventListener('keydown', function (e) {
      if (e.key !== 'Tab') return;
      var buttons = dialog.querySelectorAll('button:not([hidden])');
      var first = buttons[0], last = buttons[buttons.length - 1], at = doc.activeElement;
      if (e.shiftKey && (at === first || at === dialog)) { e.preventDefault(); last.focus(); }
      else if (!e.shiftKey && at === last) { e.preventDefault(); first.focus(); }
    });
    doc.body.appendChild(dialog);
  }

  gear.addEventListener('click', function () {
    if (!dialog) build();
    refresh();
    dialog.showModal();
    gear.setAttribute('aria-expanded', 'true');
  });
  // Hidden until everything it needs is here: a cached page can load the store late.
  function ready() {
    if (window.foSettings && window.FoMyTeams && window.HTMLDialogElement) gear.hidden = false;
    if (dialog && dialog.open) refresh();
  }
  window.addEventListener('fo-settings-change', ready);
  ready();
})();
