/*
 * Landing-page welcome (front-office#309, LP-1, epic #307).
 *
 * index.html carries the whole welcome as plain HTML (the site sentence, three guide
 * questions and a static, dated example game marked "Example"), so it reads the same with
 * JavaScript off. With JavaScript this file:
 *   - swaps the static example for a live one from today's landing_digest.json, explained
 *     part by part (win chance for each team, the model's season record, a link to the
 *     game's detail). It reuses the digests digest.js already fetched (FODigest.loaded);
 *     nothing is fetched twice.
 *   - shows the "Pick a team to follow" button, which opens the team picker (picker.js).
 *   - stores the `fo-visited` flag. The inline script in <head> reads it before first
 *     paint and sets html[data-visited], which CSS uses to show the shortened welcome
 *     (no large example) to a returning visitor who follows no teams.
 * Pure helpers are exported on window.FOWelcome (and module.exports) for tests.
 */
(function (root) {
  'use strict';

  var D = root.FODigest || (typeof require === 'function' ? require('./digest.js') : null);
  var SPORTS = ['nfl', 'nba', 'wnba', 'mlb'];
  var LABEL = { nfl: 'NFL', nba: 'NBA', wnba: 'WNBA', mlb: 'MLB' };
  // Sports whose game details have the "Why the model said this" block (front-office#320).
  var WHY_SPORTS = { nba: true, nfl: true };
  var VISITED_KEY = 'fo-visited';

  function hasForecast(g) {
    return !!g && typeof g.home_win_prob === 'number' && typeof g.away_win_prob === 'number';
  }

  // The example game. In order:
  //   1. the first in-season sport (page order) whose Today list has a game with a forecast;
  //      a game still to be played beats one already over. Today's list is the digest's slate
  //      when it is for today, or for yesterday and not yet rolled over (front-office#417);
  //   2. else yesterday's graded game (hit or miss), from the freshest digest first, using the
  //      same Yesterday list as the page (the slate once it has rolled over);
  //   3. else null: the page keeps its static example, marked "Example".
  // digests: { sport: landing_digest.json }; a failed sport is simply missing.
  // A slate that is still Today's: dated today, or dated yesterday and not yet rolled over.
  function isCurrent(d, now) {
    var today = D.easternDate(now);
    if (d.slate_date === today) return true;
    return d.slate_date === D.addDays(today, -1) && !D.isRolledOver(d, now);
  }

  function pickExample(digests, now) {
    digests = digests || {};
    var loaded = SPORTS.filter(function (s) { return digests[s]; });
    for (var i = 0; i < loaded.length; i++) {
      var s = loaded[i], d = digests[s];
      if (d.season_state === 'offseason' || !isCurrent(d, now)) continue;
      var games = D.slateLists(d, now).today.filter(hasForecast);
      if (!games.length) continue;
      var open = games.filter(function (g) { return g.final !== true; });
      return { kind: 'today', sport: s, game: (open[0] || games[0]), record: d.record || null };
    }
    var byFresh = loaded.slice().sort(function (a, b) {
      return String(digests[b].slate_date || '').localeCompare(String(digests[a].slate_date || ''));
    });
    for (var j = 0; j < byFresh.length; j++) {
      var y = D.slateLists(digests[byFresh[j]], now).yesterday.filter(function (g) {
        return hasForecast(g) && typeof g.hit === 'boolean';
      });
      if (y.length) return { kind: 'yesterday', sport: byFresh[j], game: y[0], record: digests[byFresh[j]].record || null };
    }
    return null;
  }

  // Season record in words: { line: "140 right, 77 wrong", share: "65%" }, or null.
  function recordWords(record) {
    var s = record && record.season;
    if (!s || !s.games) return null;
    return { line: s.hits + ' right, ' + (s.games - s.hits) + ' wrong', share: Math.round((s.hits / s.games) * 100) + '%' };
  }

  // Everything the example shows, as text. nameOf(sport, code) gives a team's full name.
  function exampleView(ex, nameOf) {
    var g = ex.game, s = ex.sport;
    var name = function (code) { return (nameOf && nameOf(s, code)) || code; };
    var fav = D.favorite(g);
    var view = {
      kicker: ex.kind === 'today' ? 'Today’s example · ' + LABEL[s] : 'Yesterday’s example · ' + LABEL[s],
      matchup: name(g.away) + ' at ' + name(g.home),
      sides: [
        { team: g.away, name: name(g.away), p: g.away_win_prob, pct: Math.round(g.away_win_prob * 100) + '%', favored: !!fav && fav.team === g.away },
        { team: g.home, name: name(g.home), p: g.home_win_prob, pct: Math.round(g.home_win_prob * 100) + '%', favored: !!fav && fav.team === g.home }
      ],
      when: null,
      result: null,
      record: recordWords(ex.record),
      sportLabel: LABEL[s],
      // NBA and NFL game details open on the "Why the model said this" block (front-office#320).
      href: g.game_id
        ? s + '/matchups/?game=' + encodeURIComponent(String(g.game_id)) + (WHY_SPORTS[s] ? '&section=why' : '')
        : s + '/matchups/'
    };
    var scored = typeof g.home_score === 'number' && typeof g.away_score === 'number';
    if (scored && (g.final === true || ex.kind === 'yesterday')) {
      view.result = {
        text: 'Final: ' + D.scoreText(g),
        verdict: g.hit === true ? 'Hit: the team the model favored won' : g.hit === false ? 'Miss: the team the model favored lost' : D.hitText(g),
        cls: g.hit === true ? 'dg-hit' : g.hit === false ? 'dg-miss' : 'dg-muted'
      };
    } else if (ex.kind === 'today') {
      view.when = g.live_state === 'in' ? 'Live · ' + (g.live_detail || 'In progress') : 'Starts ' + D.formatStart(g.start_time_utc);
    }
    return view;
  }

  var api = { pickExample: pickExample, recordWords: recordWords, exampleView: exampleView, VISITED_KEY: VISITED_KEY };
  root.FOWelcome = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  if (typeof document === 'undefined') return;

  // ---- DOM ------------------------------------------------------------------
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

  // Same markup as the static example in index.html, so both share one stylesheet.
  function renderExample(box, view, sport) {
    var dl = el('dl', { className: 'lp-ex-parts' });
    view.sides.forEach(function (side) {
      dl.appendChild(el('div', { className: 'lp-ex-side' + (side.favored ? ' lp-ex-fav' : '') }, [
        el('dt', { text: 'Win chance for the ' + side.name }),
        el('dd', {}, [
          el('span', { className: 'lp-ex-pct', text: side.pct }),
          el('span', { className: 'lp-ex-bar', 'aria-hidden': 'true' }, [el('span', { style: 'width:' + Math.round(side.p * 100) + '%' })])
        ])
      ]));
    });
    if (view.record) {
      dl.appendChild(el('div', { className: 'lp-ex-record' }, [
        el('dt', { text: 'The model’s ' + view.sportLabel + ' record this season' }),
        el('dd', { text: view.record.line + ' (' + view.record.share + ' right)' })
      ]));
    }
    box.textContent = '';
    box.setAttribute('data-sport', sport);
    box.setAttribute('data-example', 'live');
    box.appendChild(el('p', { className: 'lp-ex-kicker', text: view.kicker }));
    box.appendChild(el('h3', { className: 'lp-ex-matchup', text: view.matchup }));
    if (view.when) box.appendChild(el('p', { className: 'lp-ex-when', text: view.when }));
    if (view.result) {
      box.appendChild(el('p', { className: 'lp-ex-when' }, [
        el('span', { text: view.result.text + ' · ' }),
        el('span', { className: view.result.cls, text: view.result.verdict })
      ]));
    }
    box.appendChild(dl);
    box.appendChild(el('a', { className: 'lp-ex-link', href: new URL(view.href, document.baseURI).href, text: 'Why the model thinks so' }));
  }

  function markVisited() {
    try { root.localStorage.setItem(VISITED_KEY, '1'); } catch (e) { /* private mode: every visit is a first visit */ }
  }

  function init() {
    var box = document.getElementById('lp-example');
    var follow = document.getElementById('lp-follow');
    if (follow && root.FOTeamPicker && root.FoMyTeams) {
      follow.hidden = false;
      follow.addEventListener('click', function () { root.FOTeamPicker.open(follow); });
    }
    markVisited();
    if (!box || !D || !D.loaded) return;
    var current = null;
    function draw() {
      if (!current) return;
      var picker = root.FOTeamPicker;
      renderExample(box, exampleView(current, picker ? picker.nameOf : null), current.sport);
    }
    D.loaded.then(function (st) {
      current = pickExample(st.digests, new Date());
      if (!current) return;
      if (current.kind === 'today' && D.todayGamesLive) {
        // Keep the example in step with the live-score overlay the Today list uses.
        var refresh = function () {
          var live = D.todayGamesLive(current.sport).filter(function (g) { return g.game_id === current.game.game_id; })[0];
          if (live) current = { kind: current.kind, sport: current.sport, game: live, record: current.record };
          draw();
        };
        root.addEventListener(D.UPDATE_EVENT, refresh);
      }
      draw();
      if (root.FOTeamPicker) root.FOTeamPicker.loadIndex(current.sport).then(draw);
    });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
  else init();
})(typeof window !== 'undefined' ? window : globalThis);
