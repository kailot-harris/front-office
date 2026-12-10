/*
 * Landing-page daily digest (front-office#202-#204, epic #200).
 * Reads each sport's web/public/data/landing_digest.json and data_manifest.json, published at
 * /front-office/<sport>/data/. URLs resolve against document.baseURI so they keep the
 * /front-office/ base path in production; there are no root-relative paths.
 * Pure helpers are exported on window.FODigest (and module.exports) for tests.
 */
(function (root) {
  'use strict';

  var SPORTS = ['nfl', 'nba', 'wnba', 'mlb'];
  var LABEL = { nfl: 'NFL', nba: 'NBA', wnba: 'WNBA', mlb: 'MLB' };
  var STATE_LABEL = {
    regular: 'In-Season',
    postseason: 'Postseason',
    preseason: 'Preseason',
    offseason: 'Off-Season'
  };
  var WINDOWS = ['1', '7', '21'];

  // ---- pure helpers -------------------------------------------------------
  function easternDate(now) {
    // en-CA formats as YYYY-MM-DD.
    return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York' }).format(now || new Date());
  }

  function isStale(digest, now) {
    return !!digest && digest.slate_date !== easternDate(now);
  }

  function formatDate(iso) {
    if (!iso) return '';
    var d = new Date(iso + 'T12:00:00Z');
    return d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' });
  }

  function formatStart(utc) {
    if (!utc) return 'Time TBD';
    var d = new Date(utc);
    if (isNaN(d)) return 'Time TBD';
    return d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit', timeZoneName: 'short' });
  }

  function pct(p) {
    return Math.round(p * 100) + '%';
  }

  // The favored side and its probability, or null when there is no prediction.
  function favorite(game) {
    var h = game.home_win_prob, a = game.away_win_prob;
    if (typeof h !== 'number' || typeof a !== 'number') return null;
    return h >= a ? { team: game.home, p: h } : { team: game.away, p: a };
  }

  function predictionText(game) {
    var fav = favorite(game);
    if (fav) return fav.team + ' ' + pct(fav.p);
    if (game.prediction_status === 'no_model') return 'No model prediction';
    return 'Prediction pending';
  }

  function hitText(game) {
    if (game.hit === true) return 'Hit';
    if (game.hit === false) return 'Miss';
    var s = String(game.status || '').toLowerCase();
    if (s.indexOf('postpon') !== -1) return 'Postponed';
    if (s.indexOf('cancel') !== -1) return 'Canceled';
    if (!game.final) return 'Not final';
    return 'Not graded';
  }

  // "AWY 101, HOM 99" when the score is known, else "AWY at HOM".
  function scoreText(game) {
    return typeof game.home_score === 'number' && typeof game.away_score === 'number'
      ? game.away + ' ' + game.away_score + ', ' + game.home + ' ' + game.home_score
      : game.away + ' at ' + game.home;
  }

  // Row content for a finished game: score, the model's prediction, and hit/miss.
  function resultRow(game) {
    var fav = favorite(game);
    return {
      primary: scoreText(game),
      secondary: fav ? 'Model: ' + fav.team + ' ' + pct(fav.p) : predictionText(game),
      right: hitText(game),
      rightClass: game.hit === true ? 'dg-hit' : game.hit === false ? 'dg-miss' : 'dg-muted'
    };
  }

  // Row content for a Today game. A final game with both scores shows its result like
  // Yesterday does; anything else (including digests without the `final` field) shows
  // the start time and the prediction.
  function todayRow(game) {
    if (game.live_state === 'in') return liveRow(game);
    if (game.final === true && typeof game.home_score === 'number' && typeof game.away_score === 'number') {
      return resultRow(game);
    }
    return {
      primary: game.away + ' at ' + game.home,
      secondary: formatStart(game.start_time_utc),
      right: predictionText(game),
      rightClass: favorite(game) ? '' : 'dg-muted'
    };
  }

  // The muted line shown when a sport has no Today rows.
  function todayEmptyLine(digest) {
    if (digest.today_pending === true) return 'Today’s games and predictions post after the morning update';
    var text = digest.season_state === 'offseason' ? 'Off-season' : 'No games today';
    if (digest.next_milestone && digest.next_milestone.label) {
      text += '. Next: ' + digest.next_milestone.label +
        (digest.next_milestone.date ? ' ' + formatDate(digest.next_milestone.date) : '');
    }
    return text;
  }

  function recordText(record) {
    if (!record || !record.season || !record.season.games) return '';
    var s = record.season, l = record.last_7 || { hits: 0, games: 0, excluded: 0 };
    var parts = ['Model: ' + s.hits + '–' + (s.games - s.hits) + ' season'];
    if (l.games) parts.push(l.hits + '–' + (l.games - l.hits) + ' last 7 days');
    var ex = (s.excluded || 0);
    if (ex) parts.push(ex + ' excluded');
    return parts.join(' · ');
  }

  // Sports whose apps archive finished games for a Game flow replay. NFL archives are keyed
  // by ESPN event id, so its digest game_id (nflverse) goes through nfl_team_crosswalk.json.
  var REPLAY_SPORTS = { nba: { crosswalk: false }, nfl: { crosswalk: true } };

  // Archive keys from a sport's flow/_state.json: games whose status is "archived".
  function archivedIds(state) {
    var out = {};
    var games = state && state.games;
    if (!games || typeof games !== 'object') return out;
    Object.keys(games).forEach(function (id) {
      if (games[id] && games[id].status === 'archived') out[id] = true;
    });
    return out;
  }

  // nflverse game_id -> ESPN event id, from nfl_team_crosswalk.json.
  function eventIdMap(crosswalk) {
    var out = {};
    ((crosswalk && crosswalk.games) || []).forEach(function (g) {
      var ev = g && g.espn_event_id;
      if (g && typeof g.game_id === 'string' && (typeof ev === 'string' && ev || typeof ev === 'number')) {
        out[g.game_id] = String(ev);
      }
    });
    return out;
  }

  // Relative link to a finished game's Game flow replay in its sport app, or null when the
  // sport has no replays, the game isn't final, or its archive isn't published yet.
  // replay = { archived: {key: true}, eventIds: {game_id: key} | null }.
  function replayHref(sport, game, replay) {
    if (!REPLAY_SPORTS[sport] || !replay || !game || game.final !== true || !game.game_id) return null;
    var id = String(game.game_id);
    var key = REPLAY_SPORTS[sport].crosswalk ? (replay.eventIds || {})[id] : id;
    if (!key || !replay.archived[key]) return null;
    return sport + '/matchups/?game=' + encodeURIComponent(id) + '&section=flow';
  }

  // First sport (in page order) that is not in the off-season; else the first sport loaded.
  function defaultSport(digests) {
    var loaded = SPORTS.filter(function (s) { return digests[s]; });
    for (var i = 0; i < loaded.length; i++) {
      if (digests[loaded[i]].season_state !== 'offseason') return loaded[i];
    }
    return loaded[0] || null;
  }

  // Freshness summary from a sport's data_manifest.json. The staleness rule itself lives in
  // assets/landing/staleness.js, shared with the guide pages' live examples (front-office#218).
  var Staleness = root.FOStaleness ||
    (typeof require === 'function' ? require('./staleness.js') : null);
  function freshness(manifest) {
    return Staleness.freshness(manifest);
  }


  // ---- live scores (Today list) --------------------------------------------
  // The Today list updates in the browser from ESPN's public scoreboard (CORS-open), so
  // scores and finals show without waiting for the next site deploy.
  var ESPN_SCOREBOARD = 'https://site.api.espn.com/apis/site/v2/sports/';
  var ESPN_PATH = { nfl: 'football/nfl', nba: 'basketball/nba', wnba: 'basketball/wnba', mlb: 'baseball/mlb' };
  // Sports whose matchups page has the live companion and opens a game from ?live=<game_id>.
  var LIVE_FLOW_SPORTS = { nba: true, nfl: true };

  function scoreboardUrl(sport, ymd) {
    return ESPN_SCOREBOARD + ESPN_PATH[sport] + '/scoreboard?dates=' + ymd;
  }

  // YYYYMMDD keys for the dates of the listed games (their own game_date, not the reader's clock).
  // The NFL digest has no game_date, so fall back to the Eastern date of start_time_utc,
  // which is the date ESPN files the game under.
  function gameDate(g) {
    if (!g) return '';
    if (typeof g.game_date === 'string') return g.game_date;
    var t = typeof g.start_time_utc === 'string' ? new Date(g.start_time_utc) : null;
    return t && !isNaN(t.getTime()) ? easternDate(t) : '';
  }
  function scoreboardDates(games) {
    var out = [];
    (games || []).forEach(function (g) {
      var d = gameDate(g).replace(/-/g, '');
      if (/^\d{8}$/.test(d) && out.indexOf(d) === -1) out.push(d);
    });
    return out;
  }

  // One scoreboard payload -> { eventId: {state, detail, completed, home, away} }.
  // state is ESPN's 'pre' | 'in' | 'post'; home/away = {abbr, score|null}.
  function parseScoreboard(json) {
    var out = {};
    ((json && json.events) || []).forEach(function (ev) {
      var comp = ev && ev.competitions && ev.competitions[0];
      if (!comp || !ev.id) return;
      var status = comp.status || ev.status || {};
      var st = status.type || {};
      var side = {};
      (comp.competitors || []).forEach(function (c) {
        var n = Number(c.score);
        side[c.homeAway] = {
          abbr: c.team && c.team.abbreviation || '',
          score: c.score === undefined || c.score === '' || isNaN(n) ? null : n
        };
      });
      if (!side.home || !side.away) return;
      out[String(ev.id)] = {
        state: st.state || 'pre', detail: st.shortDetail || st.detail || '',
        completed: st.completed === true, home: side.home, away: side.away,
        // Period, clock and break feed the clutch rules of the shared budget (front-office#350).
        period: Number(status.period) || 0,
        clockSec: typeof status.clock === 'number' && isFinite(status.clock) ? status.clock : null,
        inBreak: st.name === 'STATUS_HALFTIME' || st.name === 'STATUS_END_PERIOD'
      };
    });
    return out;
  }

  // The ESPN event for a digest game: its own id when numeric (NBA), the crosswalk for NFL,
  // else the matching home/away abbreviations.
  function findEvent(game, events, eventIds) {
    if (!game || !events) return null;
    var id = String(game.game_id || '');
    if (/^\d+$/.test(id) && events[id]) return events[id];
    if (eventIds && eventIds[id] && events[eventIds[id]]) return events[eventIds[id]];
    var keys = Object.keys(events);
    for (var i = 0; i < keys.length; i++) {
      var e = events[keys[i]];
      if (e.home.abbr === game.home && e.away.abbr === game.away) return e;
    }
    return null;
  }

  // The digest game with live scores applied. A completed game becomes final and is graded
  // against the model's favorite (ties stay ungraded).
  function applyLive(game, ev) {
    if (!ev || ev.state === 'pre') return game;
    var g = {};
    Object.keys(game).forEach(function (k) { g[k] = game[k]; });
    if (typeof ev.home.score === 'number' && typeof ev.away.score === 'number') {
      g.home_score = ev.home.score;
      g.away_score = ev.away.score;
    }
    g.live_state = ev.state;
    g.live_detail = ev.detail;
    g.live_period = ev.period;
    g.live_clock_sec = ev.clockSec;
    g.live_in_break = ev.inBreak;
    if (ev.state === 'post' && ev.completed && typeof g.home_score === 'number') {
      g.final = true;
      var fav = favorite(game);
      if (fav && g.home_score !== g.away_score && typeof game.hit !== 'boolean') {
        g.hit = (g.home_score > g.away_score) === (fav.team === game.home);
      }
    }
    return g;
  }

  // Row for a game in progress: live score, ESPN's clock text, and the pre-game prediction.
  function liveRow(game) {
    return {
      primary: scoreText(game),
      secondary: 'Live · ' + (game.live_detail || 'In progress'),
      right: predictionText(game),
      rightClass: favorite(game) ? '' : 'dg-muted'
    };
  }

  // Relative link to the sport's live companion for a game in progress or finished today.
  function liveFlowHref(sport, game) {
    if (!LIVE_FLOW_SPORTS[sport] || !game || !game.game_id) return null;
    if (game.live_state !== 'in' && game.live_state !== 'post') return null;
    return sport + '/matchups/?live=' + encodeURIComponent(String(game.game_id));
  }

  // Digest games (with live scores applied) in the shape the shared request budget reads
  // (shared-ui/liveBudget.js nextPollMs and isClutch, front-office#350).
  function budgetGames(games) {
    return (games || []).map(function (g) {
      var state = g.final === true || g.live_state === 'post' ? 'post' : g.live_state === 'in' ? 'in' : 'pre';
      return {
        state: state,
        startTime: typeof g.start_time_utc === 'string' ? g.start_time_utc : '',
        period: g.live_period, clockSec: g.live_clock_sec, inBreak: g.live_in_break === true,
        homeScore: g.home_score, awayScore: g.away_score
      };
    });
  }

  // A failed ESPN fetch (front-office#268). ESPN's endpoint is unofficial and, under load, can
  // answer with an error that carries no CORS header, which the browser reports as a network
  // failure. The shared budget does not retry at once: the next try waits for its backoff
  // (30 s, 60 s, 2, 4 then 10 min; it stops after 5 failures in a row). Meanwhile the Today
  // list keeps the published rows with LIVE_UNAVAILABLE as a muted note, and nothing is logged.
  // The same note shows when live scores are switched off site-wide (live-config.json).
  var LIVE_UNAVAILABLE = 'Live scores unavailable; showing last published results';
  var LIVE_CREDIT = 'Live scores: ESPN';

  var api = {
    SPORTS: SPORTS, easternDate: easternDate, isStale: isStale, formatStart: formatStart,
    favorite: favorite, predictionText: predictionText, hitText: hitText, recordText: recordText,
    defaultSport: defaultSport, freshness: freshness, scoreText: scoreText, resultRow: resultRow,
    todayRow: todayRow, todayEmptyLine: todayEmptyLine, archivedIds: archivedIds,
    eventIdMap: eventIdMap, replayHref: replayHref, scoreboardUrl: scoreboardUrl,
    scoreboardDates: scoreboardDates, parseScoreboard: parseScoreboard, findEvent: findEvent,
    applyLive: applyLive, liveRow: liveRow, liveFlowHref: liveFlowHref, budgetGames: budgetGames,
    LIVE_UNAVAILABLE: LIVE_UNAVAILABLE, LIVE_CREDIT: LIVE_CREDIT
  };
  root.FODigest = api;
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

  function url(sport, file) {
    return new URL(sport + '/data/' + file, document.baseURI).href;
  }

  function getJson(u) {
    return fetch(u, { cache: 'no-cache' }).then(function (r) {
      if (!r.ok) throw new Error(r.status);
      return r.json();
    });
  }

  var state = { digests: {}, manifests: {}, failed: {}, replays: {}, live: {}, liveFailed: {}, eventIds: {}, sport: null, window: '7' };

  // Shared with the welcome and the board (front-office#309, #310) so the digests are fetched
  // once: FODigest.loaded resolves after the first render with { digests, failed }, and
  // UPDATE_EVENT fires on window each time live scores or replay links re-render Today.
  var UPDATE_EVENT = 'fo-digest-update';
  var resolveLoaded;
  api.loaded = new Promise(function (r) { resolveLoaded = r; });
  api.UPDATE_EVENT = UPDATE_EVENT;
  api.todayGamesLive = function (sport) { return todayGames(sport); };
  api.dataUrl = url;
  function announceUpdate() {
    try { window.dispatchEvent(new Event(UPDATE_EVENT)); } catch (e) { /* listeners re-read on their next render */ }
  }

  function sportHeading(sport, digest, level) {
    var h = el(level, { className: 'dg-sport', 'data-sport': sport }, [
      el('span', { className: 'sport-pip', 'aria-hidden': 'true' }),
      el('span', { text: LABEL[sport] })
    ]);
    if (digest && isStale(digest)) {
      h.appendChild(el('span', { className: 'dg-stale', text: 'Data as of ' + formatDate(digest.slate_date) }));
    }
    return h;
  }

  function gameRow(primary, secondary, right, rightClass, replay) {
    return el('li', { className: 'dg-row' }, [
      el('span', { className: 'dg-game' }, [
        el('span', { text: primary }),
        el('span', { className: 'dg-sub', text: secondary })
      ]),
      replay ? el('a', {
        className: 'dg-replay' + (replay.live ? ' dg-live-link' : ''), href: replay.href,
        'aria-label': (replay.live ? 'Follow ' : 'Replay ') + primary + ': game flow',
        text: replay.live ? 'Game flow' : 'Replay'
      }) : null,
      el('span', { className: 'dg-right ' + (rightClass || ''), text: right })
    ]);
  }

  function rowReplay(sport, game) {
    var href = replayHref(sport, game, state.replays[sport]);
    if (href) return { href: new URL(href, document.baseURI).href, live: false };
    var live = liveFlowHref(sport, game);
    return live ? { href: new URL(live, document.baseURI).href, live: true } : null;
  }

  // Today's digest games with any live scores applied.
  function todayGames(sport) {
    var d = state.digests[sport];
    return ((d && d.today) || []).map(function (g) {
      return applyLive(g, findEvent(g, state.live[sport], state.eventIds[sport]));
    });
  }

  function renderToday() {
    var box = document.getElementById('dg-today-body');
    box.textContent = '';
    SPORTS.forEach(function (s) {
      var d = state.digests[s];
      if (!d) { if (state.failed[s]) box.appendChild(failedNote(s)); return; }
      var group = el('div', { className: 'dg-group' }, [sportHeading(s, d, 'h4')]);
      if (d.today && d.today.length) {
        var ul = el('ul', { className: 'dg-list' });
        todayGames(s).forEach(function (g) {
          var r = todayRow(g);
          ul.appendChild(gameRow(r.primary, r.secondary, r.right, r.rightClass, rowReplay(s, g)));
        });
        group.appendChild(ul);
        if (state.liveFailed[s]) group.appendChild(el('p', { className: 'dg-note dg-live-unavailable', text: LIVE_UNAVAILABLE }));
      } else {
        group.appendChild(el('p', { className: 'dg-muted dg-line', text: todayEmptyLine(d) }));
      }
      box.appendChild(group);
    });
    // Credit the source once live scores are on the page (front-office#350).
    if (Object.keys(state.live).length) box.appendChild(el('p', { className: 'dg-note dg-live-credit', text: LIVE_CREDIT }));
  }

  function renderYesterday() {
    var box = document.getElementById('dg-yesterday-body');
    box.textContent = '';
    SPORTS.forEach(function (s) {
      var d = state.digests[s];
      if (!d) return;
      var games = d.yesterday || [];
      var rec = recordText(d.record);
      if (!games.length && !rec) return;
      var group = el('div', { className: 'dg-group' }, [sportHeading(s, d, 'h4')]);
      if (games.length) {
        var ul = el('ul', { className: 'dg-list' });
        games.forEach(function (g) {
          var r = resultRow(g);
          ul.appendChild(gameRow(r.primary, r.secondary, r.right, r.rightClass, rowReplay(s, g)));
        });
        group.appendChild(ul);
      } else {
        group.appendChild(el('p', { className: 'dg-muted dg-line', text: 'No games yesterday' }));
      }
      if (rec) group.appendChild(el('p', { className: 'dg-record', text: rec }));
      box.appendChild(group);
    });
    if (!box.childNodes.length) box.appendChild(el('p', { className: 'dg-muted', text: 'No results yesterday.' }));
  }

  function failedNote(s) {
    return el('p', { className: 'dg-muted dg-line', text: LABEL[s] + ': today’s data couldn’t be loaded.' });
  }

  function renderFreshness() {
    var ul = document.getElementById('dg-fresh');
    ul.textContent = '';
    SPORTS.forEach(function (s) {
      var f = freshness(state.manifests[s]);
      var text, cls = 'dg-chip';
      if (state.failed[s] && !f) { text = LABEL[s] + ' data unavailable'; cls += ' dg-chip-warn'; }
      else if (!f) return;
      else {
        text = LABEL[s] + (f.through ? ' data through ' + formatDate(f.through) : ' no dated data');
        if (f.stale) { text += ' · ' + f.stale + ' stale'; cls += ' dg-chip-warn'; }
        if (f.undated) text += ' · ' + f.undated + ' undated';
      }
      ul.appendChild(el('li', { className: cls, 'data-sport': s, text: text }));
    });
  }

  function renderBadges() {
    SPORTS.forEach(function (s) {
      var badge = document.querySelector('.card[data-sport="' + s + '"] .card-badge');
      var d = state.digests[s];
      if (!badge) return;
      badge.textContent = d && STATE_LABEL[d.season_state] ? STATE_LABEL[d.season_state] : 'Season status unavailable';
    });
  }

  function tabs(container, items, selected, onSelect, label) {
    container.textContent = '';
    container.setAttribute('role', 'tablist');
    container.setAttribute('aria-label', label);
    var buttons = items.map(function (it) {
      var b = el('button', {
        type: 'button', role: 'tab', id: container.id + '-' + it.value,
        'aria-selected': it.value === selected ? 'true' : 'false',
        'aria-controls': container.getAttribute('data-controls'),
        className: 'dg-tab', text: it.label
      });
      if (it.value !== selected) b.setAttribute('tabindex', '-1');
      b.addEventListener('click', function () { onSelect(it.value, false); });
      container.appendChild(b);
      return b;
    });
    container.onkeydown = function (e) {
      var i = buttons.indexOf(document.activeElement);
      if (i === -1) return;
      var step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
      var next = step ? (i + step + buttons.length) % buttons.length
        : e.key === 'Home' ? 0 : e.key === 'End' ? buttons.length - 1 : -1;
      if (next === -1) return;
      e.preventDefault();
      onSelect(items[next].value, true);
    };
  }

  function renderInsights(focusId) {
    var avail = SPORTS.filter(function (s) { return state.digests[s]; });
    var picker = document.getElementById('dg-picker');
    if (!avail.length) { document.getElementById('dg-insights').hidden = true; return; }
    tabs(picker, avail.map(function (s) { return { value: s, label: LABEL[s] }; }), state.sport,
      function (v, focus) { state.sport = v; renderInsights(focus ? picker.id + '-' + v : null); }, 'Choose a league');
    var panel = document.getElementById('dg-insights-panel');
    panel.setAttribute('aria-labelledby', picker.id + '-' + state.sport);
    renderCalibration(state.digests[state.sport]);
    renderMovers(state.digests[state.sport], focusId);
    if (focusId) document.getElementById(focusId).focus();
  }

  function renderCalibration(d) {
    var box = document.getElementById('dg-cal');
    box.textContent = '';
    var buckets = (d.calibration || []).filter(function (b) { return b && typeof b.lo === 'number'; });
    var rec = recordText(d.record);
    if (rec) box.appendChild(el('p', { className: 'dg-record', text: rec }));
    if (!buckets.length) { box.appendChild(el('p', { className: 'dg-muted', text: 'No graded predictions yet.' })); return; }
    var chart = el('div', { className: 'dg-cal', 'aria-hidden': 'true' });
    var table = el('table', { className: 'fo-sr-only' }, [
      el('caption', { text: LABEL[state.sport] + ' model calibration: predicted versus actual win rate by confidence bucket' }),
      el('thead', {}, [el('tr', {}, ['Model said', 'Predicted', 'Actual', 'Games'].map(function (h) {
        return el('th', { scope: 'col', text: h });
      }))])
    ]);
    var tbody = el('tbody');
    buckets.forEach(function (b) {
      var name = Math.round(b.lo * (b.lo <= 1 ? 100 : 1)) + '–' + Math.round(b.hi * (b.hi <= 1 ? 100 : 1)) + '%';
      var enough = b.games >= 20 && typeof b.actual_rate === 'number';
      var row = el('div', { className: 'dg-cal-row' }, [
        el('span', { className: 'dg-cal-label', text: name }),
        el('span', { className: 'dg-cal-track' }, enough ? [
          el('span', { className: 'dg-cal-bar', style: 'width:' + Math.round(b.actual_rate * 100) + '%' }),
          typeof b.predicted_mean === 'number'
            ? el('span', { className: 'dg-cal-tick', style: 'left:' + Math.round(b.predicted_mean * 100) + '%' }) : null
        ] : []),
        el('span', { className: 'dg-cal-val', text: enough ? pct(b.actual_rate) + ' · ' + b.games : 'Not enough games yet' })
      ]);
      chart.appendChild(row);
      tbody.appendChild(el('tr', {}, [
        el('th', { scope: 'row', text: name }),
        el('td', { text: typeof b.predicted_mean === 'number' ? pct(b.predicted_mean) : 'n/a' }),
        el('td', { text: enough ? pct(b.actual_rate) : 'not enough games' }),
        el('td', { text: String(b.games || 0) })
      ]));
    });
    table.appendChild(tbody);
    box.appendChild(chart);
    box.appendChild(el('p', { className: 'dg-note', 'aria-hidden': 'true', text: 'Bar: actual win rate. Tick: what the model said.' }));
    box.appendChild(table);
  }

  function renderMovers(d, focusId) {
    var wbar = document.getElementById('dg-window');
    tabs(wbar, WINDOWS.map(function (w) { return { value: w, label: w + 'd' }; }), state.window,
      function (v, focus) { state.window = v; renderMovers(state.digests[state.sport], focus ? wbar.id + '-' + v : null); },
      'Rating change window');
    if (focusId && focusId.indexOf(wbar.id) === 0) document.getElementById(focusId).focus();
    var box = document.getElementById('dg-movers');
    box.textContent = '';
    var mv = d.movers || {};
    var w = (mv.windows || {})[state.window] || {};
    var metric = mv.metric ? String(mv.metric).replace(/_/g, ' ') : 'rating';
    document.getElementById('dg-movers-metric').textContent = LABEL[state.sport] + ' · ' + metric;
    var items = w.items || [];
    if (!items.length) {
      box.appendChild(el('p', { className: 'dg-muted', text: w.compared_to
        ? 'No rating changes since ' + formatDate(w.compared_to) + '.'
        : 'Not enough rating history yet.' }));
      return;
    }
    var ul = el('ul', { className: 'dg-list' });
    items.forEach(function (it) {
      var delta = Number(it.delta);
      ul.appendChild(el('li', { className: 'dg-row' }, [
        el('span', { text: it.team }),
        el('span', { className: 'dg-right ' + (delta > 0 ? 'dg-hit' : delta < 0 ? 'dg-miss' : ''),
          text: (delta > 0 ? '+' : delta < 0 ? '−' : '') + Math.abs(delta).toFixed(1) })
      ]));
    });
    box.appendChild(ul);
    if (w.compared_to) box.appendChild(el('p', { className: 'dg-note', text: 'vs ' + formatDate(w.compared_to) }));
  }

  function renderAll() {
    renderFreshness();
    renderBadges();
    renderToday();
    renderYesterday();
    if (!state.sport) state.sport = defaultSport(state.digests);
    renderInsights(null);
  }

  function load() {
    var status = document.getElementById('dg-status');
    var jobs = [];
    SPORTS.forEach(function (s) {
      jobs.push(getJson(url(s, 'landing_digest.json'))
        .then(function (j) { state.digests[s] = j; })
        .catch(function () { state.failed[s] = true; }));
      jobs.push(getJson(url(s, 'data_manifest.json'))
        .then(function (j) { state.manifests[s] = j; })
        .catch(function () {}));
    });
    Promise.all(jobs).then(function () {
      document.getElementById('digest').removeAttribute('aria-busy');
      renderAll();
      var n = Object.keys(state.digests).length;
      status.textContent = n
        ? 'Daily digest loaded for ' + n + ' of 4 leagues.'
        : 'The daily digest couldn’t be loaded. Try again later.';
      resolveLoaded({ digests: state.digests, failed: state.failed });
      loadReplays();
      startLive();
    });
  }

  // Live scores: poll ESPN's scoreboard for each sport with games listed today, on the shared
  // request budget (shared-ui/liveBudget.js, front-office#350) as a 'card' view: every 30 s
  // while a game is on, 5 s in a clutch window, nothing between games (it sleeps until the next
  // start), and stopped once all are over. Paused while the tab is hidden. live-config.json at
  // the site root can switch it off; a missing or invalid file, or a budget module that fails
  // to load, means off. The budget module is loaded on demand so this script stays classic.
  var liveTimer = null;
  var budget = null; // { B: module, fetcher, cfg, cfgAt }
  function liveSports() {
    return SPORTS.filter(function (s) {
      var d = state.digests[s];
      return d && d.today && d.today.length && !isStale(d) && ESPN_PATH[s];
    });
  }
  function ensureBudget() {
    var now = Date.now();
    if (budget && now - budget.cfgAt < budget.B.BUDGET.configRefreshMs) return Promise.resolve(budget);
    var load = budget ? Promise.resolve(budget.B)
      : import(new URL('shared-ui/liveBudget.js', document.baseURI).href);
    return load.then(function (B) {
      return B.loadLiveConfig(new URL('live-config.json', document.baseURI).href).then(function (cfg) {
        budget = { B: B, fetcher: budget ? budget.fetcher : B.createBudgetFetcher(), cfg: cfg, cfgAt: now };
        return budget;
      });
    }).catch(function () { return null; });
  }
  function sportUrls(s) {
    return scoreboardDates(state.digests[s].today).map(function (ymd) { return scoreboardUrl(s, ymd); });
  }
  function nextDelay(b) {
    var best = null;
    liveSports().forEach(function (s) {
      var failures = 0, retryAfterMs = 0;
      sportUrls(s).forEach(function (u) {
        var f = b.fetcher.failuresFor(u);
        failures = Math.max(failures, f.count);
        retryAfterMs = Math.max(retryAfterMs, f.retryAfterMs);
      });
      var d = b.B.nextPollMs({
        view: 'card', sport: s, games: budgetGames(todayGames(s)), nowMs: Date.now(),
        failures: failures, retryAfterMs: retryAfterMs, config: b.cfg
      });
      if (d !== null && (best === null || d < best)) best = d;
    });
    return best;
  }
  function refreshLive() {
    liveTimer = null;
    var sports = liveSports();
    if (!sports.length) return;
    ensureBudget().then(function (b) {
      if (!b || !b.cfg.enabled) {
        // Switched off (or the budget could not load): keep the published rows and say so.
        sports.forEach(function (s) { state.liveFailed[s] = true; });
        renderToday();
        announceUpdate();
        return;
      }
      var jobs = sports.map(function (s) {
        var crosswalk = s === 'nfl' && !state.eventIds.nfl
          ? getJson(url('nfl', 'nfl_team_crosswalk.json')).then(function (j) { state.eventIds.nfl = eventIdMap(j); })
            .catch(function () { state.eventIds.nfl = {}; })
          : Promise.resolve();
        var clutch = budgetGames(todayGames(s)).some(function (g) { return b.B.isClutch(s, g); });
        var minAge = clutch ? Math.max(b.B.BUDGET.clutchMs, b.cfg.clutchMs) : b.cfg.cardMs;
        return crosswalk.then(function () {
          return Promise.all(sportUrls(s).map(function (u) { return b.fetcher.getJson(u, minAge); }));
        }).then(function (boards) {
          var events = {};
          boards.forEach(function (bd) {
            var p = parseScoreboard(bd);
            Object.keys(p).forEach(function (k) { events[k] = p[k]; });
          });
          state.live[s] = events;
          state.liveFailed[s] = false;
        }).catch(function () {
          // No immediate retry: keep the last good scores (or the digest's rows) and say so.
          state.liveFailed[s] = true;
        });
      });
      return Promise.all(jobs).then(function () {
        renderToday();
        announceUpdate();
        scheduleLive(b);
      });
    });
  }
  function scheduleLive(b) {
    if (liveTimer || document.hidden) return;
    var delay = nextDelay(b);
    if (delay !== null) liveTimer = setTimeout(refreshLive, delay);
  }
  function startLive() {
    if (!liveSports().length) return;
    document.addEventListener('visibilitychange', function () {
      if (document.hidden) { if (liveTimer) { clearTimeout(liveTimer); liveTimer = null; } }
      else if (!liveTimer) refreshLive();
    });
    refreshLive();
  }

  // Replay links are extra: fetched after the digest renders, and only for sports with a
  // final game listed. A failed fetch just leaves that sport's rows without links.
  function loadReplays() {
    var jobs = Object.keys(REPLAY_SPORTS).filter(function (s) {
      var d = state.digests[s];
      return d && (d.today || []).concat(d.yesterday || []).some(function (g) { return g && g.final === true; });
    }).map(function (s) {
      var parts = [getJson(url(s, 'flow/_state.json'))];
      if (REPLAY_SPORTS[s].crosswalk) parts.push(getJson(url(s, 'nfl_team_crosswalk.json')));
      return Promise.all(parts).then(function (r) {
        state.replays[s] = { archived: archivedIds(r[0]), eventIds: r[1] ? eventIdMap(r[1]) : null };
      }).catch(function () {});
    });
    if (!jobs.length) return;
    Promise.all(jobs).then(function () {
      renderToday();
      renderYesterday();
    });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', load);
  else load();
})(typeof window !== 'undefined' ? window : globalThis);
