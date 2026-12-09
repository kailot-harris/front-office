/*
 * My Teams, plain-JS twin (front-office#312, MT-1) for the landing and guide pages,
 * which are not React. Used by LP-2 (#310) and SS-1 (#317).
 *
 * KEEP IN STEP with shared-ui/myTeams.ts: same localStorage key (`fo-teams`), same
 * versioned value, same rules, byte-identical serialized string:
 *
 *   {"v":1,"teams":[{"sport":"nba","team":"BOS"},{"sport":"nfl","team":"KC"}]}
 *
 * tools/test_fo_my_teams.mjs fails if the two disagree. Reading never throws (missing,
 * corrupt, blocked or other-version storage reads as no teams); when storage is blocked
 * the list lives in memory for this page. Changes from other tabs and the sport apps
 * arrive through the `storage` event; this page's own changes through `fo-teams-change`.
 *
 * API: window.FoMyTeams = { KEY, VERSION, EVENT, SPORTS, parse, serialize, normalize,
 *   read, write, isFollowed, follow, unfollow, toggle, move, subscribe,
 *   parseTeamsIndex, teamsIndexUrl, loadTeamsIndex, followLabel, bindFollowButtons }.
 *
 * Follow buttons: <button data-fo-follow data-sport="nba" data-team="BOS"
 *   data-team-name="Boston Celtics">Follow</button>, then FoMyTeams.bindFollowButtons().
 * Same accessible name as the React FollowButton: "Follow Boston Celtics" / "Following".
 */
(function (root) {
  'use strict';
  var KEY = 'fo-teams';
  var VERSION = 1;
  var EVENT = 'fo-teams-change';
  var SPORTS = ['mlb', 'nba', 'nfl', 'wnba'];
  var TEAM_CODE = /^[A-Za-z0-9_-]{1,12}$/;
  var memoryRaw = null;
  var refused = false;

  function isSport(v) { return typeof v === 'string' && SPORTS.indexOf(v) !== -1; }

  function normalize(rows) {
    if (!Array.isArray(rows)) return [];
    var out = [], seen = {};
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i];
      if (!r || typeof r !== 'object') continue;
      if (!isSport(r.sport) || typeof r.team !== 'string') continue;
      var team = r.team.trim();
      if (!TEAM_CODE.test(team)) continue;
      var id = r.sport + ':' + team;
      if (seen[id]) continue;
      seen[id] = true;
      out.push({ sport: r.sport, team: team });
    }
    return out;
  }

  function parse(raw) {
    if (typeof raw !== 'string' || raw === '') return [];
    var value;
    try { value = JSON.parse(raw); } catch (e) { return []; }
    if (!value || typeof value !== 'object' || value.v !== VERSION) return [];
    return normalize(value.teams);
  }

  function serialize(teams) {
    return JSON.stringify({
      v: VERSION,
      teams: normalize(teams).map(function (t) { return { sport: t.sport, team: t.team }; })
    });
  }

  function storage() {
    try { return root.localStorage || null; } catch (e) { return null; }
  }

  function readRaw() {
    var s = storage();
    if (s && !refused) {
      try { return s.getItem(KEY); } catch (e) { /* fall through to memory */ }
    }
    return memoryRaw;
  }

  function read() { return parse(readRaw()); }

  function write(teams) {
    var raw = serialize(teams), s = storage(), saved = false;
    memoryRaw = raw;
    if (s) {
      try { s.setItem(KEY, raw); saved = true; } catch (e) { saved = false; }
      refused = !saved;
    }
    try {
      if (typeof root.dispatchEvent === 'function' && typeof Event === 'function') root.dispatchEvent(new Event(EVENT));
    } catch (e) { /* listeners catch up on their next read */ }
    return saved;
  }

  function isFollowed(sport, team, teams) {
    var list = teams || read();
    for (var i = 0; i < list.length; i++) if (list[i].sport === sport && list[i].team === team) return true;
    return false;
  }
  function follow(sport, team) { return write(read().concat([{ sport: sport, team: team }])); }
  function unfollow(sport, team) {
    return write(read().filter(function (t) { return !(t.sport === sport && t.team === team); }));
  }
  function toggle(sport, team) { return isFollowed(sport, team) ? unfollow(sport, team) : follow(sport, team); }
  function move(from, to) {
    var list = read();
    if (from < 0 || from >= list.length) return false;
    var item = list.splice(from, 1)[0];
    list.splice(Math.max(0, Math.min(list.length, to)), 0, item);
    return write(list);
  }

  function subscribe(onChange) {
    if (typeof root.addEventListener !== 'function') return function () {};
    var onStorage = function (e) { if (e.key === KEY || e.key === null) onChange(); };
    root.addEventListener('storage', onStorage);
    root.addEventListener(EVENT, onChange);
    return function () {
      root.removeEventListener('storage', onStorage);
      root.removeEventListener(EVENT, onChange);
    };
  }

  // teams_index.json (MT-2..MT-5). PROPOSED shape, as in myTeams.ts: { teams: [...] } or a bare array.
  function parseTeamsIndex(json) {
    var rows = Array.isArray(json) ? json : (json && typeof json === 'object' && Array.isArray(json.teams) ? json.teams : []);
    var out = [], seen = {};
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i];
      if (!r || typeof r !== 'object') continue;
      var team = typeof r.team === 'string' ? r.team.trim() : '';
      if (!TEAM_CODE.test(team) || seen[team]) continue;
      seen[team] = true;
      var e = { team: team, name: typeof r.name === 'string' && r.name.trim() ? r.name.trim() : team };
      if (typeof r.short_name === 'string' && r.short_name.trim()) e.short_name = r.short_name.trim();
      if (typeof r.espn_abbr === 'string' && r.espn_abbr.trim()) e.espn_abbr = r.espn_abbr.trim();
      out.push(e);
    }
    return out;
  }
  function teamsIndexUrl(sport, siteBase) {
    return String(siteBase || '').replace(/\/+$/, '') + '/' + sport + '/data/teams_index.json';
  }
  // Never rejects: a missing or unreadable file gives [] (that sport shows no teams).
  function loadTeamsIndex(sport, siteBase, fetchImpl) {
    var f = fetchImpl || (typeof root.fetch === 'function' ? root.fetch.bind(root) : null);
    if (!f) return Promise.resolve([]);
    return Promise.resolve()
      .then(function () { return f(teamsIndexUrl(sport, siteBase)); })
      .then(function (res) { return res && res.ok ? res.json().then(parseTeamsIndex) : []; })
      .catch(function () { return []; });
  }

  function label(followed, teamName) { return followed ? 'Following' : 'Follow ' + teamName; }

  // Wire every [data-fo-follow] button under `scope` (default: the document). Idempotent.
  function bindFollowButtons(scope) {
    var doc = root.document;
    var base = scope || doc;
    if (!base || typeof base.querySelectorAll !== 'function') return;
    var buttons = base.querySelectorAll('button[data-fo-follow]');
    function paint() {
      var teams = read();
      for (var i = 0; i < buttons.length; i++) {
        var b = buttons[i], on = isFollowed(b.getAttribute('data-sport'), b.getAttribute('data-team'), teams);
        b.setAttribute('aria-pressed', on ? 'true' : 'false');
        b.setAttribute('aria-label', label(on, b.getAttribute('data-team-name') || b.getAttribute('data-team')));
      }
    }
    for (var i = 0; i < buttons.length; i++) {
      var b = buttons[i];
      if (b.getAttribute('data-fo-bound') === '1') continue;
      b.setAttribute('data-fo-bound', '1');
      b.setAttribute('type', 'button');
      b.addEventListener('click', (function (btn) {
        return function () {
          var sport = btn.getAttribute('data-sport');
          if (isSport(sport)) toggle(sport, btn.getAttribute('data-team') || '');
        };
      })(b));
    }
    subscribe(paint);
    paint();
  }

  root.FoMyTeams = {
    KEY: KEY, VERSION: VERSION, EVENT: EVENT, SPORTS: SPORTS.slice(),
    parse: parse, serialize: serialize, normalize: normalize,
    read: read, write: write, isFollowed: isFollowed,
    follow: follow, unfollow: unfollow, toggle: toggle, move: move, subscribe: subscribe,
    parseTeamsIndex: parseTeamsIndex, teamsIndexUrl: teamsIndexUrl, loadTeamsIndex: loadTeamsIndex,
    followLabel: label, bindFollowButtons: bindFollowButtons
  };
})(typeof window !== 'undefined' ? window : globalThis);
