/*
 * Landing-page site search (front-office#317, SS-1). Plain JS, no dependencies.
 *
 * Searches search-index.json (built at deploy by tools/build_search_index.mjs):
 * pages, teams and players across the four sports. The index is fetched the
 * first time the box gets focus, never on page load.
 *
 * Keys: "/" focuses the box (not while typing in another field), Up/Down move
 * through results, Enter opens the highlighted result (the first one if none
 * is highlighted), Esc clears. Results are grouped by kind (Teams, Players,
 * Pages), each labelled with its sport; followed teams (My Teams, #312, read
 * through window.FoMyTeams) come first among teams.
 *
 * ARIA 1.2 combobox: input[role=combobox] controls a listbox of option rows
 * in labelled groups; the highlighted option is aria-activedescendant, so focus
 * stays in the box. The section is hidden without JavaScript.
 *
 * Pure helpers (normalize, prepare, search) are exported on window.FoSearch
 * for tests.
 */
(function (root) {
  'use strict';

  var SPORT_LABEL = { nfl: 'NFL', nba: 'NBA', wnba: 'WNBA', mlb: 'MLB' };
  // PROPOSED (owner decision, #317): group order and how many results each shows.
  var GROUPS = [
    { kind: 'tm', label: 'Teams', max: 6 },
    { kind: 'pl', label: 'Players', max: 8 },
    { kind: 'pg', label: 'Pages', max: 6 }
  ];

  function normalize(s) {
    var t = String(s == null ? '' : s);
    if (t.normalize) t = t.normalize('NFD').replace(/[̀-ͯ]/g, '');
    return t.toLowerCase();
  }
  function words(s) { return normalize(s).split(/[^a-z0-9]+/).filter(Boolean); }

  // Precompute what each entry is matched on.
  function prepare(index) {
    var rows = index && Array.isArray(index.e) ? index.e : [];
    var out = [];
    for (var i = 0; i < rows.length; i++) {
      var e = rows[i];
      if (!e || typeof e.l !== 'string' || typeof e.u !== 'string' || !SPORT_LABEL[e.s]) continue;
      out.push({
        e: e,
        name: normalize(e.l),
        nameWords: words(e.l),
        otherWords: words((e.x || '') + ' ' + SPORT_LABEL[e.s])
      });
    }
    return out;
  }

  function hasPrefix(list, token) {
    for (var i = 0; i < list.length; i++) if (list[i].indexOf(token) === 0) return true;
    return false;
  }

  // Lower is better; -1 = no match.
  function score(p, q, tokens) {
    if (p.name === q) return 0;
    if (p.name.indexOf(q) === 0) return 1;
    var inName = 0;
    for (var i = 0; i < tokens.length; i++) {
      if (hasPrefix(p.nameWords, tokens[i])) inName++;
      else if (!hasPrefix(p.otherWords, tokens[i])) return p.name.indexOf(q) !== -1 ? 4 : -1;
    }
    if (inName === tokens.length) return 2;
    return inName ? 3 : 5;
  }

  /**
   * @param prepared from prepare()
   * @param query    what the visitor typed
   * @param followed [{ sport, team }] (My Teams)
   * @returns [{ kind, label, items: [entry] }] non-empty groups in GROUPS order
   */
  function search(prepared, query, followed) {
    var q = normalize(query).replace(/\s+/g, ' ').trim();
    if (!q) return [];
    var tokens = words(q);
    if (!tokens.length) return [];
    var fol = {};
    (followed || []).forEach(function (t) { fol[t.sport + ':' + t.team] = true; });
    var buckets = { tm: [], pl: [], pg: [] };
    for (var i = 0; i < prepared.length; i++) {
      var p = prepared[i];
      if (!buckets[p.e.k]) continue;
      var sc = score(p, q, tokens);
      if (sc < 0) continue;
      var f = p.e.k === 'tm' && fol[p.e.s + ':' + p.e.x] ? 0 : 1;
      buckets[p.e.k].push({ p: p, sc: sc, f: f });
    }
    var out = [];
    GROUPS.forEach(function (g) {
      var list = buckets[g.kind];
      if (!list.length) return;
      list.sort(function (a, b) {
        return (a.f - b.f) || (a.sc - b.sc) || (a.p.e.l.length - b.p.e.l.length) ||
          (a.p.e.l < b.p.e.l ? -1 : a.p.e.l > b.p.e.l ? 1 : 0);
      });
      out.push({
        kind: g.kind,
        label: g.label,
        items: list.slice(0, g.max).map(function (r) {
          return { e: r.p.e, followed: r.f === 0 };
        })
      });
    });
    return out;
  }

  root.FoSearch = { normalize: normalize, prepare: prepare, search: search, GROUPS: GROUPS, SPORT_LABEL: SPORT_LABEL };

  // ---------------------------------------------------------------- UI
  var doc = root.document;
  if (!doc) return;

  function init() {
    var box = doc.getElementById('fo-search');
    var input = doc.getElementById('fo-search-input');
    var list = doc.getElementById('fo-search-list');
    var status = doc.getElementById('fo-search-status');
    if (!box || !input || !list || !status) return;
    box.hidden = false;

    var prepared = null;
    var loading = null;
    var options = [];
    var active = -1;

    function followed() {
      try { return root.FoMyTeams ? root.FoMyTeams.read() : []; } catch (e) { return []; }
    }

    function load() {
      if (loading) return loading;
      status.textContent = 'Loading search.';
      loading = fetch(input.getAttribute('data-index') || 'search-index.json')
        .then(function (r) { if (!r.ok) throw new Error('HTTP ' + r.status); return r.json(); })
        .then(function (json) { prepared = prepare(json); status.textContent = ''; render(); })
        .catch(function () {
          loading = null; // try again on the next focus
          status.textContent = 'Search is not available right now.';
        });
      return loading;
    }

    function setActive(i) {
      if (options[active]) options[active].setAttribute('aria-selected', 'false');
      active = i;
      if (options[active]) {
        options[active].setAttribute('aria-selected', 'true');
        input.setAttribute('aria-activedescendant', options[active].id);
        if (options[active].scrollIntoView) options[active].scrollIntoView({ block: 'nearest' });
      } else {
        input.removeAttribute('aria-activedescendant');
      }
    }

    function close() {
      list.hidden = true;
      list.textContent = '';
      options = [];
      active = -1;
      input.setAttribute('aria-expanded', 'false');
      input.removeAttribute('aria-activedescendant');
    }

    function el(tag, cls, text) {
      var n = doc.createElement(tag);
      if (cls) n.className = cls;
      if (text != null) n.textContent = text;
      return n;
    }

    function render() {
      var q = input.value;
      if (!prepared || !q.trim()) {
        close();
        if (prepared) status.textContent = '';
        return;
      }
      var groups = search(prepared, q, followed());
      list.textContent = '';
      options = [];
      active = -1;
      input.removeAttribute('aria-activedescendant');
      var n = 0;
      groups.forEach(function (g) {
        var group = el('div', 'fo-search__group');
        group.setAttribute('role', 'group');
        group.setAttribute('aria-label', g.label);
        var head = el('div', 'fo-search__head', g.label);
        head.setAttribute('aria-hidden', 'true');
        group.appendChild(head);
        g.items.forEach(function (it) {
          var e = it.e;
          var opt = el('div', 'fo-search__opt');
          opt.id = 'fo-search-o' + n++;
          opt.setAttribute('role', 'option');
          opt.setAttribute('aria-selected', 'false');
          opt.setAttribute('data-url', e.u);
          opt.setAttribute('data-sport', e.s);
          opt.appendChild(el('span', 'fo-search__sport', SPORT_LABEL[e.s]));
          opt.appendChild(el('span', 'fo-search__label', e.l));
          if (e.x) opt.appendChild(el('span', 'fo-search__sub', e.x));
          if (it.followed) opt.appendChild(el('span', 'fo-search__mine', 'Following'));
          opt.addEventListener('mousedown', function (ev) { ev.preventDefault(); });
          opt.addEventListener('click', function () { go(e.u); });
          group.appendChild(opt);
          options.push(opt);
        });
        list.appendChild(group);
      });
      if (!n) {
        close();
        status.textContent = 'No matches.';
        return;
      }
      list.hidden = false;
      input.setAttribute('aria-expanded', 'true');
      status.textContent = n + (n === 1 ? ' result.' : ' results.') + ' Use the up and down arrows to choose, Enter to open.';
    }

    function go(url) { root.location.assign(url); }

    input.addEventListener('focus', function () { load(); if (prepared && input.value.trim()) render(); });
    input.addEventListener('input', render);
    input.addEventListener('blur', function () { close(); });
    input.addEventListener('keydown', function (ev) {
      if (ev.key === 'ArrowDown' || ev.key === 'Down') {
        if (!options.length) render();
        if (options.length) setActive(active + 1 >= options.length ? 0 : active + 1);
        ev.preventDefault();
      } else if (ev.key === 'ArrowUp' || ev.key === 'Up') {
        if (options.length) setActive(active <= 0 ? options.length - 1 : active - 1);
        ev.preventDefault();
      } else if (ev.key === 'Enter') {
        var opt = options[active >= 0 ? active : 0];
        if (opt) go(opt.getAttribute('data-url'));
        ev.preventDefault();
      } else if (ev.key === 'Escape' || ev.key === 'Esc') {
        if (input.value || options.length) { input.value = ''; close(); status.textContent = ''; ev.preventDefault(); }
      }
    });
    box.addEventListener('submit', function (ev) { ev.preventDefault(); });

    // "/" focuses the box, unless the visitor is typing in a field or using a modifier.
    doc.addEventListener('keydown', function (ev) {
      if (ev.key !== '/' || ev.ctrlKey || ev.metaKey || ev.altKey || ev.defaultPrevented) return;
      var t = ev.target;
      var tag = t && t.tagName ? t.tagName.toLowerCase() : '';
      if (tag === 'input' || tag === 'textarea' || tag === 'select' || (t && t.isContentEditable)) return;
      ev.preventDefault();
      input.focus();
    });
  }

  if (doc.readyState === 'loading') doc.addEventListener('DOMContentLoaded', init);
  else init();
})(typeof window !== 'undefined' ? window : globalThis);
