/*
 * Landing-page board (front-office#310, LP-2, epic #307): one card per followed team.
 *
 * When `fo-teams` (assets/fo-my-teams.js, MT-1 #312) holds at least one team, the welcome
 * shrinks to one line and this board takes its place. Each card is built only from that
 * sport's landing_digest.json, reusing the digests digest.js already fetched
 * (FODigest.loaded) and its live-score overlay (FODigest.todayGamesLive):
 *   - today's game (next, live or final) with the model's win chance for the team;
 *   - yesterday's result, marked hit or miss;
 *   - the team's rating move (movers.windows), when it appears there;
 *   - links to the team page and the game's detail.
 * A sport in the off-season shows its next milestone and no game rows; a team with no game
 * today or yesterday says so; a sport whose digest failed says so without touching the
 * other cards. Up to MAX_CARDS cards, then compact one-line rows. The digest only holds
 * today and yesterday, which the board states under the cards.
 * Pure helpers are exported on window.FOBoard (and module.exports) for tests.
 */
(function (root) {
  'use strict';

  var D = root.FODigest || (typeof require === 'function' ? require('./digest.js') : null);
  var LABEL = { nfl: 'NFL', nba: 'NBA', wnba: 'WNBA', mlb: 'MLB' };
  var MAX_CARDS = 6;
  var WINDOW_ORDER = ['7', '1', '21'];

  function involves(g, team) { return !!g && (g.home === team || g.away === team); }

  function teamPct(g, team) {
    var p = g.home === team ? g.home_win_prob : g.away_win_prob;
    return typeof p === 'number' ? Math.round(p * 100) + '%' : null;
  }

  function opponentText(g, team) {
    return g.home === team ? 'vs ' + g.away : 'at ' + g.home;
  }

  // The team's rating move: the 7-day window first, then 1 day, then 21 days.
  function ratingMove(digest, team) {
    var mv = (digest && digest.movers) || {}, windows = mv.windows || {};
    for (var i = 0; i < WINDOW_ORDER.length; i++) {
      var w = windows[WINDOW_ORDER[i]] || {};
      var hit = (w.items || []).filter(function (it) { return it && it.team === team; })[0];
      if (hit && typeof hit.delta === 'number') {
        var d = hit.delta;
        return {
          days: Number(WINDOW_ORDER[i]),
          delta: d,
          text: (d > 0 ? '+' : d < 0 ? '−' : '') + Math.abs(d).toFixed(1),
          metric: mv.metric ? String(mv.metric).replace(/_/g, ' ') : 'rating',
          cls: d > 0 ? 'dg-hit' : d < 0 ? 'dg-miss' : ''
        };
      }
    }
    return null;
  }

  function gameHref(sport, g) {
    return g && g.game_id ? sport + '/matchups/?game=' + encodeURIComponent(String(g.game_id)) : null;
  }

  // The card for one followed team. digest is the sport's landing_digest.json (null when it
  // failed to load); today is its Today list with any live scores applied (defaults to
  // digest.today). now defaults to the current time. After the league rolls over
  // (front-office#417) the slate is the team's "Yesterday" game and there is no Today game, as in
  // the Today and Yesterday lists. Returns { sport, team, state, next, last, move, milestone,
  // links }, with state 'failed' | 'offseason' | 'games' | 'none'.
  function teamCard(sport, team, digest, today, now) {
    var card = {
      sport: sport, team: team, state: 'none', next: null, last: null, move: null, milestone: null,
      links: [{ href: sport + '/teams/' + encodeURIComponent(team) + '/', text: 'Team page' }]
    };
    if (!digest) { card.state = 'failed'; return card; }
    if (digest.season_state === 'offseason') {
      card.state = 'offseason';
      var m = digest.next_milestone;
      if (m && m.label) card.milestone = 'Off-season. Next: ' + m.label + (m.date ? ' ' + formatDate(m.date) : '');
      else card.milestone = 'Off-season';
      return card;
    }
    var lists = D.slateLists(digest, now);
    var g = lists.rolledOver ? null
      : (today || lists.today).filter(function (x) { return involves(x, team); })[0];
    if (g) {
      var final = g.final === true && typeof g.home_score === 'number' && typeof g.away_score === 'number';
      card.next = {
        label: g.live_state === 'in' ? 'Live' : final ? 'Today, final' : 'Today',
        game: (final || g.live_state === 'in' ? D.scoreText(g) : g.away + ' at ' + g.home),
        detail: g.live_state === 'in' ? (g.live_detail || 'In progress') : final ? null : D.formatStart(g.start_time_utc),
        chance: teamPct(g, team) ? 'Win chance for ' + team + ': ' + teamPct(g, team) : D.predictionText(g),
        verdict: final ? D.hitText(g) : null,
        verdictCls: g.hit === true ? 'dg-hit' : g.hit === false ? 'dg-miss' : 'dg-muted'
      };
      var href = gameHref(sport, g);
      if (href) card.links.push({ href: href, text: 'Today’s game' });
    }
    var y = lists.yesterday.filter(function (x) { return involves(x, team); })[0];
    if (y) {
      var fav = D.favorite(y);
      card.last = {
        label: 'Yesterday',
        game: D.scoreText(y),
        chance: fav ? 'Model favored ' + fav.team + ' (' + Math.round(fav.p * 100) + '%)' : D.predictionText(y),
        verdict: D.hitText(y),
        verdictCls: y.hit === true ? 'dg-hit' : y.hit === false ? 'dg-miss' : 'dg-muted'
      };
      var yh = gameHref(sport, y);
      if (yh) card.links.push({ href: yh, text: 'Yesterday’s game' });
    }
    card.move = ratingMove(digest, team);
    card.state = card.next || card.last ? 'games' : 'none';
    return card;
  }

  function formatDate(iso) {
    var d = new Date(iso + 'T12:00:00Z');
    return isNaN(d) ? '' : d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' });
  }

  // One-line summary used for the compact rows past MAX_CARDS.
  function compactLine(card) {
    if (card.state === 'failed') return LABEL[card.sport] + ' data couldn’t be loaded';
    if (card.state === 'offseason') return card.milestone;
    if (card.next) return card.next.label + ': ' + card.next.game + ' · ' + card.next.chance;
    if (card.last) return 'Yesterday: ' + card.last.game + ' · ' + card.last.verdict;
    return 'No game today or yesterday';
  }

  // Split the followed teams into full cards and compact rows.
  function layout(teams) {
    var list = teams || [];
    return { cards: list.slice(0, MAX_CARDS), rows: list.slice(MAX_CARDS) };
  }

  var api = { MAX_CARDS: MAX_CARDS, teamCard: teamCard, ratingMove: ratingMove, compactLine: compactLine, layout: layout };
  root.FOBoard = api;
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
  function abs(href) { return new URL(href, document.baseURI).href; }

  var state = { loaded: false, digests: {}, failed: {} };

  function nameOf(sport, team) {
    return root.FOTeamPicker ? root.FOTeamPicker.nameOf(sport, team) : team;
  }

  function cardFor(t) {
    var d = state.digests[t.sport] || null;
    var today = d && D.todayGamesLive ? D.todayGamesLive(t.sport) : null;
    return teamCard(t.sport, t.team, d, today);
  }

  function gameBlock(row, cls) {
    return el('div', { className: 'lp-bc-game ' + cls }, [
      el('p', { className: 'lp-bc-label', text: row.label }),
      el('p', { className: 'lp-bc-line' }, [
        el('span', { text: row.game }),
        row.verdict ? el('span', { className: 'lp-bc-verdict ' + row.verdictCls, text: row.verdict }) : null
      ]),
      row.detail ? el('p', { className: 'lp-bc-sub', text: row.detail }) : null,
      el('p', { className: 'lp-bc-sub', text: row.chance })
    ]);
  }

  function renderCard(t) {
    var c = cardFor(t), name = nameOf(t.sport, t.team);
    var li = el('li', { className: 'lp-bc', 'data-sport': t.sport, 'data-team': t.team, 'data-state': state.loaded ? c.state : 'loading' });
    li.appendChild(el('h3', { className: 'lp-bc-name' }, [
      el('span', { className: 'sport-pip', 'aria-hidden': 'true' }),
      el('span', { text: name }),
      el('span', { className: 'lp-bc-sport', text: LABEL[t.sport] })
    ]));
    if (!state.loaded) li.appendChild(el('p', { className: 'lp-bc-sub', text: 'Loading' }));
    else if (c.state === 'failed') li.appendChild(el('p', { className: 'lp-bc-sub', text: LABEL[t.sport] + ': today’s data couldn’t be loaded.' }));
    else if (c.state === 'offseason') li.appendChild(el('p', { className: 'lp-bc-sub', text: c.milestone }));
    else if (c.state === 'none') li.appendChild(el('p', { className: 'lp-bc-sub', text: 'No game today or yesterday' }));
    else {
      if (c.next) li.appendChild(gameBlock(c.next, 'lp-bc-next'));
      if (c.last) li.appendChild(gameBlock(c.last, 'lp-bc-last'));
    }
    if (state.loaded && c.move) {
      li.appendChild(el('p', { className: 'lp-bc-sub lp-bc-move' }, [
        el('span', { text: 'Rating move, ' + c.move.days + (c.move.days === 1 ? ' day' : ' days') + ' (' + c.move.metric + '): ' }),
        el('span', { className: c.move.cls, text: c.move.text })
      ]));
    }
    var links = el('p', { className: 'lp-bc-links' });
    c.links.forEach(function (l) {
      links.appendChild(el('a', { href: abs(l.href), text: l.text, 'aria-label': name + ': ' + l.text }));
    });
    li.appendChild(links);
    return li;
  }

  function renderRow(t) {
    var c = cardFor(t), name = nameOf(t.sport, t.team);
    return el('li', { className: 'lp-br', 'data-sport': t.sport, 'data-team': t.team, 'data-state': state.loaded ? c.state : 'loading' }, [
      el('a', { href: abs(c.links[0].href), className: 'lp-br-name', text: name + ' (' + LABEL[t.sport] + ')' }),
      el('span', { className: 'lp-bc-sub', text: state.loaded ? compactLine(c) : 'Loading' })
    ]);
  }

  function render() {
    var M = root.FoMyTeams;
    var board = document.getElementById('lp-board');
    if (!M || !board) return;
    var teams = M.read();
    var on = teams.length > 0;
    document.documentElement.toggleAttribute('data-following', on);
    board.hidden = !on;
    if (!on) return;
    var parts = layout(teams);
    var cards = document.getElementById('lp-board-cards');
    var rows = document.getElementById('lp-board-rows');
    // Build off-page and swap only what changed, so a live-score poll that changes nothing
    // never moves keyboard focus out of the board.
    var nextCards = el('ul'), nextRows = el('ul');
    parts.cards.forEach(function (t) { nextCards.appendChild(renderCard(t)); });
    parts.rows.forEach(function (t) { nextRows.appendChild(renderRow(t)); });
    if (cards.innerHTML !== nextCards.innerHTML) cards.replaceChildren.apply(cards, Array.prototype.slice.call(nextCards.childNodes));
    if (rows.innerHTML !== nextRows.innerHTML) rows.replaceChildren.apply(rows, Array.prototype.slice.call(nextRows.childNodes));
    rows.hidden = !parts.rows.length;
    // Team names arrive with each sport's teams_index.json; redraw once they do.
    var sports = {};
    teams.forEach(function (t) { sports[t.sport] = true; });
    Object.keys(sports).forEach(function (s) {
      if (root.FOTeamPicker && !loadedNames[s]) {
        loadedNames[s] = true;
        root.FOTeamPicker.loadIndex(s).then(render);
      }
    });
  }
  var loadedNames = {};

  function init() {
    var M = root.FoMyTeams;
    if (!M) return;
    var edit = document.getElementById('lp-board-edit');
    if (edit && root.FOTeamPicker) edit.addEventListener('click', function () { root.FOTeamPicker.open(edit); });
    M.subscribe(render);
    render();
    if (D && D.loaded) {
      D.loaded.then(function (st) {
        state.loaded = true;
        state.digests = st.digests;
        state.failed = st.failed;
        render();
        root.addEventListener(D.UPDATE_EVENT, render);
      });
    }
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
  else init();
})(typeof window !== 'undefined' ? window : globalThis);
