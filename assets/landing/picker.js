/*
 * Landing-page team picker (front-office#309, #310), the plain-JS twin of
 * shared-ui/TeamPicker.tsx (MT-1, #312): "Your teams" in order with move up, move down
 * and remove, a filter box, and one checkbox per team for each sport. Reads and writes
 * the followed teams only through window.FoMyTeams (assets/fo-my-teams.js), so the
 * sport apps and other tabs see the same list.
 *
 * Team names come from each sport's teams_index.json, loaded at most once per page
 * (FOTeamPicker.loadIndex is shared with the board). A sport whose file is missing
 * shows "No team list yet"; the others still work.
 *
 * API: window.FOTeamPicker = { LABEL, siteBase, loadIndex, nameOf, open }.
 */
(function (root) {
  'use strict';

  var LABEL = { nfl: 'NFL', nba: 'NBA', wnba: 'WNBA', mlb: 'MLB' };
  var ORDER = ['nfl', 'nba', 'wnba', 'mlb'];
  var indexes = {};   // sport -> Promise<entries[]>
  var loaded = {};    // sport -> entries[] once settled

  function siteBase() {
    // The landing page lives at the site root, so the directory of the page is the base.
    return new URL('.', document.baseURI).href.replace(/\/+$/, '');
  }

  function loadIndex(sport) {
    if (!indexes[sport]) {
      var M = root.FoMyTeams;
      indexes[sport] = (M ? M.loadTeamsIndex(sport, siteBase()) : Promise.resolve([]))
        .then(function (rows) { loaded[sport] = rows; return rows; });
    }
    return indexes[sport];
  }

  // Full team name when the sport's index has loaded, else the team code.
  function nameOf(sport, team) {
    var rows = loaded[sport] || [];
    for (var i = 0; i < rows.length; i++) if (rows[i].team === team) return rows[i].name;
    return team;
  }

  function el(tag, attrs, children) {
    var n = document.createElement(tag);
    Object.keys(attrs || {}).forEach(function (k) {
      if (k === 'text') n.textContent = attrs[k];
      else if (k === 'className') n.className = attrs[k];
      else n.setAttribute(k, attrs[k]);
    });
    (children || []).forEach(function (c) { if (c) n.appendChild(c); });
    return n;
  }

  var dialog = null, mine = null, grids = {}, filter = null, opener = null;

  function build() {
    filter = el('input', { id: 'lp-picker-filter', className: 'lp-picker-filter', type: 'search', autocomplete: 'off' });
    mine = el('div', { className: 'lp-picker-mine' });
    var sports = ORDER.map(function (s) {
      grids[s] = el('div', { className: 'lp-picker-grid' }, [el('p', { className: 'lp-note', text: 'Loading teams' })]);
      return el('fieldset', { 'data-sport': s }, [el('legend', { text: LABEL[s] }), grids[s]]);
    });
    var close = el('button', { type: 'button', className: 'lp-btn lp-picker-close', text: 'Done' });
    close.addEventListener('click', function () { dialog.close(); });
    dialog = el('dialog', { id: 'lp-picker', className: 'lp-picker', 'aria-labelledby': 'lp-picker-title' }, [
      el('div', { className: 'lp-picker-head' }, [
        el('h2', { id: 'lp-picker-title', text: 'Teams you follow' }),
        close
      ]),
      el('section', { 'aria-labelledby': 'lp-picker-mine-h' }, [
        el('h3', { id: 'lp-picker-mine-h', text: 'Your teams' }),
        mine
      ]),
      el('section', { 'aria-labelledby': 'lp-picker-choose-h' }, [
        el('h3', { id: 'lp-picker-choose-h', text: 'Choose teams' }),
        el('label', { className: 'lp-note', 'for': 'lp-picker-filter', text: 'Filter teams' }),
        filter
      ].concat(sports))
    ]);
    filter.addEventListener('input', renderGrids);
    dialog.addEventListener('close', function () {
      if (opener && document.contains(opener)) opener.focus();
    });
    document.body.appendChild(dialog);
    // A follow change re-draws "Your teams" and re-ticks the boxes in place, so focus stays put.
    if (root.FoMyTeams) root.FoMyTeams.subscribe(function () { if (dialog.open) { renderMine(); syncChecks(); } });
    ORDER.forEach(function (s) { loadIndex(s).then(function () { if (dialog.open) render(); }); });
  }

  function renderMine() {
    var M = root.FoMyTeams, teams = M.read();
    mine.textContent = '';
    if (!teams.length) { mine.appendChild(el('p', { className: 'lp-note', text: 'You are not following any teams yet.' })); return; }
    var ol = el('ol', {});
    teams.forEach(function (t, i) {
      var name = nameOf(t.sport, t.team) + ' (' + LABEL[t.sport] + ')';
      function btn(sym, label, disabled, fn, cls) {
        var b = el('button', { type: 'button', className: 'lp-btn lp-btn-icon' + (cls ? ' ' + cls : ''), 'aria-label': label }, [el('span', { 'aria-hidden': 'true', text: sym })]);
        if (disabled) b.disabled = true;
        b.addEventListener('click', function () { fn(); focusAfter(cls, i); });
        return b;
      }
      ol.appendChild(el('li', {}, [
        el('span', { className: 'lp-picker-name', text: name }),
        btn('↑', 'Move ' + name + ' up', i === 0, function () { M.move(i, i - 1); }, 'lp-up'),
        btn('↓', 'Move ' + name + ' down', i === teams.length - 1, function () { M.move(i, i + 1); }, 'lp-down'),
        btn('×', 'Stop following ' + name, false, function () { M.unfollow(t.sport, t.team); }, 'lp-remove')
      ]));
    });
    mine.appendChild(ol);
  }

  // Keep keyboard focus near the row that moved or was removed after the list re-renders.
  function focusAfter(cls, i) {
    var rows = mine.querySelectorAll('li');
    if (!rows.length) { filter.focus(); return; }
    var target = cls === 'lp-up' ? i - 1 : cls === 'lp-down' ? i + 1 : Math.min(i, rows.length - 1);
    var row = rows[Math.max(0, Math.min(rows.length - 1, target))];
    var b = row.querySelector('.' + (cls === 'lp-remove' ? 'lp-remove' : cls));
    if (!b || b.disabled) b = row.querySelector('.lp-remove');
    if (b) b.focus();
  }

  function renderGrids() {
    var M = root.FoMyTeams, teams = M.read(), q = filter.value.trim().toLowerCase();
    ORDER.forEach(function (s) {
      var box = grids[s], rows = loaded[s];
      box.textContent = '';
      if (rows === undefined) { box.appendChild(el('p', { className: 'lp-note', text: 'Loading teams' })); return; }
      if (!rows.length) { box.appendChild(el('p', { className: 'lp-note', text: 'No team list yet' })); return; }
      var shown = rows.filter(function (t) {
        return !q || [t.team, t.name, t.short_name || ''].some(function (v) { return v.toLowerCase().indexOf(q) !== -1; });
      });
      if (!shown.length) { box.appendChild(el('p', { className: 'lp-note', text: 'No matching teams' })); return; }
      shown.forEach(function (t) {
        var cb = el('input', { type: 'checkbox', 'data-sport': s, 'data-team': t.team });
        cb.checked = M.isFollowed(s, t.team, teams);
        cb.addEventListener('change', function () { M.toggle(s, t.team); });
        box.appendChild(el('label', {}, [cb, el('span', { text: t.name })]));
      });
    });
  }

  function syncChecks() {
    var M = root.FoMyTeams, teams = M.read();
    Array.prototype.forEach.call(dialog.querySelectorAll('input[type=checkbox][data-team]'), function (cb) {
      cb.checked = M.isFollowed(cb.getAttribute('data-sport'), cb.getAttribute('data-team'), teams);
    });
  }

  function render() { renderMine(); renderGrids(); }

  function open(from) {
    if (!root.FoMyTeams) return;
    if (!dialog) build();
    opener = from || document.activeElement;
    render();
    if (typeof dialog.showModal === 'function') dialog.showModal();
    else dialog.setAttribute('open', '');
    filter.focus();
  }

  root.FOTeamPicker = { LABEL: LABEL, siteBase: siteBase, loadIndex: loadIndex, nameOf: nameOf, open: open };
})(typeof window !== 'undefined' ? window : globalThis);
