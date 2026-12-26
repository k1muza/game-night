// Quest scoreboard: the TV's alternative to the map. A table of every team's
// points round by round, ranked, with the journey each has made and a live
// total. Rows are kept per team so rank changes slide (FLIP), totals count up
// and every point floats a "+1". Plain ES5 for smart-TV browsers.
//
//   questScoreboard.mount(el)                  build into #sb
//   questScoreboard.backdrop(img)               blurred map art behind the table
//   questScoreboard.lobby(s, mapTitle)          the game is being set up
//   questScoreboard.render(s, mapTitle, opts)   a game snapshot; opts.fresh skips animations
(function () {
  'use strict';
  var reduced = !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
  var SVGNS = 'http://www.w3.org/2000/svg';

  var root, bgCanvas, ui = {}, rows = {}, shown = {}, ghosts = null;
  var lastRounds = -1, lastSession = null, enterTimer = null;

  function div(cls, parent, text) {
    var e = document.createElement('div');
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    if (parent) parent.appendChild(e);
    return e;
  }
  function svgEl(tag, attrs, parent) {
    var e = document.createElementNS(SVGNS, tag);
    for (var k in attrs) e.setAttribute(k, attrs[k]);
    if (parent) parent.appendChild(e);
    return e;
  }
  function rgba(hex, a) {
    var m = /^#?([0-9a-f]{6})$/i.exec(hex || '');
    if (!m) return 'rgba(251,244,226,' + a + ')';
    var n = parseInt(m[1], 16);
    return 'rgba(' + (n >> 16 & 255) + ',' + (n >> 8 & 255) + ',' + (n & 255) + ',' + a + ')';
  }
  function crown(parent, cls) {
    var s = svgEl('svg', { viewBox: '-13 -15 26 17', 'class': cls, 'aria-hidden': 'true' }, parent);
    svgEl('path', { d: 'M-11 0 L-11 -11 L-5.5 -5 L0 -13 L5.5 -5 L11 -11 L11 0 Z' }, s);
    return s;
  }
  function flag(parent) {
    var s = svgEl('svg', { viewBox: '0 0 16 20', 'class': 'sb-flag', 'aria-hidden': 'true' }, parent);
    svgEl('path', { d: 'M3 19 V2', 'class': 'pole' }, s);
    svgEl('path', { d: 'M3 2.5 H14 L11 6.5 L14 10.5 H3 Z', 'class': 'cloth' }, s);
    return s;
  }
  function plural(n, one, many) { return n + ' ' + (n === 1 ? one : many); }
  function signed(n) { return n > 0 ? '+' + n : n < 0 ? '\u2212' + -n : '\u00b10'; }
  function num(n) { return n < 0 ? '\u2212' + -n : String(n); }

  // ------------------------------------------------------------------ build
  function mount(el) {
    root = el;
    root.innerHTML = '';
    bgCanvas = document.createElement('canvas');
    bgCanvas.className = 'sb-bg';
    bgCanvas.setAttribute('aria-hidden', 'true');
    root.appendChild(bgCanvas);
    div('sb-shade', root);
    var frame = div('sb-frame', root);
    ['tl', 'tr', 'bl', 'br'].forEach(function (c) { div('sb-corner ' + c, frame); });

    var head = div('sb-head', frame);
    var titles = div('sb-titles', head);
    ui.eyebrow = div('sb-eyebrow', titles);
    ui.title = div('sb-title', titles);
    var round = div('sb-round', head);
    ui.roundLabel = div('sb-round-label', round);
    ui.pips = div('sb-pips', round);

    var table = div('sb-table', frame);
    table.setAttribute('role', 'table');
    ui.cols = div('sb-cols', table);
    ui.cols.setAttribute('role', 'row');
    ui.rows = div('sb-rows', table);
    ui.rows.setAttribute('role', 'rowgroup');

    var foot = div('sb-foot', frame);
    ui.status = div('sb-status', foot);
    ui.turns = div('sb-turns', foot);
    var prog = div('sb-progress', frame);
    ui.progress = document.createElement('b');
    prog.appendChild(ui.progress);
    rows = {}; shown = {}; ghosts = null; lastRounds = -1; lastSession = null;
  }

  // The map art, shrunk to a few pixels and stretched back: a soft, cheap
  // blur that works on every TV (no CSS filters, which some TVs render slowly).
  function backdrop(img) {
    if (!bgCanvas || !img || !img.naturalWidth) return;
    try {
      var mid = document.createElement('canvas');
      mid.width = 480; mid.height = 270;
      mid.getContext('2d').drawImage(img, 0, 0, 480, 270);
      bgCanvas.width = 160; bgCanvas.height = 90;
      var ctx = bgCanvas.getContext('2d');
      if ('filter' in ctx) ctx.filter = 'blur(3px) saturate(1.15)';
      ctx.drawImage(mid, -8, -6, 176, 102);
      root.classList.add('has-bg');
    } catch (e) { /* the shade alone still reads well */ }
  }

  // Replays the rows' entrance cascade (a new game, or the view switching to the table).
  function enter() {
    if (reduced) return;
    root.classList.remove('enter');
    void root.offsetWidth;
    root.classList.add('enter');
    clearTimeout(enterTimer);
    enterTimer = setTimeout(function () { root.classList.remove('enter'); }, 1600);
  }

  // ------------------------------------------------------------------ header
  function header(eyebrow, title, roundsTotal, round, done, finished) {
    ui.eyebrow.textContent = eyebrow;
    ui.title.textContent = title;
    ui.title.classList.toggle('win', !!finished);
    ui.pips.innerHTML = '';
    if (!roundsTotal) { ui.roundLabel.textContent = ''; return; }
    ui.roundLabel.innerHTML = '';
    if (finished) ui.roundLabel.textContent = plural(done, 'round', 'rounds') + ' played';
    else {
      ui.roundLabel.appendChild(document.createTextNode('Round '));
      var b = document.createElement('b'); b.textContent = round; ui.roundLabel.appendChild(b);
      ui.roundLabel.appendChild(document.createTextNode(' of ' + roundsTotal));
    }
    for (var i = 1; i <= roundsTotal; i++) {
      div('sb-pip' + (i <= done ? ' done' : '') + (!finished && i === round ? ' now' : ''), ui.pips);
    }
  }

  // Column labels; rebuilt only when the number of rounds changes.
  function columns(roundsTotal, current) {
    if (roundsTotal !== lastRounds) {
      lastRounds = roundsTotal;
      ui.cols.innerHTML = '';
      div('sb-c sb-c-rank', ui.cols, '#');
      div('sb-c sb-c-team', ui.cols, 'Team');
      var box = div('sb-c sb-c-rounds', ui.cols);
      for (var r = 1; r <= roundsTotal; r++) {
        var c = div('sb-c-r', box);
        var small = document.createElement('small'); small.textContent = 'R'; c.appendChild(small);
        c.appendChild(document.createTextNode(r));
      }
      div('sb-c sb-c-journey', ui.cols, roundsTotal ? 'Journey' : '');
      div('sb-c sb-c-total', ui.cols, roundsTotal ? 'Total' : '');
    }
    // the round in play is picked out in gold
    var cells = ui.cols.querySelectorAll('.sb-c-r');
    for (var i = 0; i < cells.length; i++) cells[i].classList.toggle('now', i === current - 1);
  }

  function layoutVars(teamCount, roundsTotal) {
    // Fewer teams get taller rows, up to a comfortable maximum.
    var avail = 34.5, gap = 0.85;
    var rh = Math.min(9.6, (avail - gap * (teamCount - 1)) / Math.max(1, teamCount));
    root.style.setProperty('--rh', 'calc(var(--s) * ' + rh.toFixed(2) + ')');
    root.style.setProperty('--rounds', roundsTotal);
    root.setAttribute('data-rounds', roundsTotal > 7 ? 'many' : 'few');
  }

  // ------------------------------------------------------------------ lobby
  function lobby(s, mapTitle) {
    if (!root) return;
    clearRows();
    lastSession = null;
    root.classList.remove('finished');
    root.classList.add('lobby');
    header(s.game + ' \u00b7 Scoreboard', mapTitle || s.game, 0, 0, 0, false);
    columns(0, 0);
    layoutVars(4, 0);
    if (!ghosts) {
      ghosts = div('sb-ghosts', ui.rows);
      for (var i = 0; i < 4; i++) {
        var g = div('sb-row sb-ghost', ghosts);
        g.style.animationDelay = (i * 0.18) + 's';
      }
      var note = div('sb-ghost-note', ghosts);
      note.textContent = 'Teams line up here when the game starts';
    }
    setStatus('Get ready\u2026', null);
    ui.turns.textContent = '';
    ui.progress.style.width = '0%';
  }

  function clearRows() {
    for (var id in rows) if (rows[id].el.parentNode) rows[id].el.parentNode.removeChild(rows[id].el);
    rows = {}; shown = {};
    if (ghosts && ghosts.parentNode) ghosts.parentNode.removeChild(ghosts);
    ghosts = null;
  }

  // ------------------------------------------------------------------ rows
  function makeRow(t) {
    var el = div('sb-row');
    el.setAttribute('role', 'row');
    var r = { el: el, cells: [] };
    div('sb-sweep', el).appendChild(document.createElement('b'));
    var rank = div('sb-cell sb-rank', el);
    r.medal = div('sb-medal', rank);
    r.crown = crown(rank, 'sb-crown');

    var team = div('sb-cell sb-team', el);
    r.badge = div('sb-badge', team);
    var names = div('sb-names', team);
    r.name = div('sb-name', names);
    r.sub = div('sb-sub', names);

    r.roundBox = div('sb-cell sb-rounds', el);

    var j = div('sb-cell sb-journey', el);
    var track = div('sb-track', j);
    r.fill = div('sb-fill', track);
    r.marker = div('sb-marker', track);
    flag(j);

    var total = div('sb-cell sb-total', el);
    r.total = div('sb-num', total);
    r.delta = div('sb-delta', total);
    r.totalBox = total;
    return r;
  }

  function roundCells(r, n) {
    if (r.cells.length === n) return;
    r.roundBox.innerHTML = '';
    r.cells = [];
    for (var i = 0; i < n; i++) r.cells.push(div('sb-pt', r.roundBox));
  }

  // Counts a total up (or down) to its new value.
  function countTo(r, id, to, fresh) {
    var from = shown[id];
    shown[id] = to;
    if (r.tween) { cancelAnimationFrame(r.tween); r.tween = null; }
    if (fresh || reduced || from == null || from === to || !window.requestAnimationFrame) {
      r.total.textContent = num(to);
      return;
    }
    var dur = Math.min(1100, 380 + 140 * Math.abs(to - from)), t0 = null;
    var step = function (now) {
      if (t0 === null) t0 = now;
      var u = Math.min(1, (now - t0) / dur);
      var e = 1 - Math.pow(1 - u, 3);
      r.total.textContent = num(Math.round(from + (to - from) * e));
      r.tween = u < 1 ? requestAnimationFrame(step) : null;
    };
    r.tween = requestAnimationFrame(step);
    // the point itself floats off the total, and the row flashes
    var fl = div('sb-float ' + (to > from ? 'up' : 'down'), r.totalBox, signed(to - from));
    setTimeout(function () { if (fl.parentNode) fl.parentNode.removeChild(fl); }, 1400);
    r.el.classList.remove('flash', 'flash-down');
    void r.el.offsetWidth;
    r.el.classList.add(to > from ? 'flash' : 'flash-down');
  }

  function render(s, mapTitle, opts) {
    if (!root) return;
    opts = opts || {};
    var fresh = !!opts.fresh || s.session !== lastSession;
    if (s.session !== lastSession) { clearRows(); lastSession = s.session; }
    if (ghosts) { ghosts.parentNode.removeChild(ghosts); ghosts = null; }
    root.classList.remove('lobby');
    if (fresh) enter();

    var R = s.rounds || 0;
    var finished = !!s.finished;
    var playing = !finished && (s.phase === 'playing' || s.phase === 'turnReview');
    var liveRound = playing ? s.round - 1 : -1;
    var teams = s.teams || [];
    var top = teams.reduce(function (m, t) { return Math.max(m, t.score); }, -Infinity);
    var leaders = teams.filter(function (t) { return t.score === top; }).length;
    var anyPoints = teams.some(function (t) { return t.score !== 0; }) || s.turnsPlayed > 0;
    var winners = {};
    (s.winners || []).forEach(function (id) { winners[id] = true; });

    // Rounds completed by everyone: the best score in each gets the gold.
    var roundBest = [];
    for (var c = 0; c < R; c++) {
      var best = -Infinity, complete = true;
      teams.forEach(function (t) {
        var v = t.byRound ? t.byRound[c] : null;
        if (v == null || (c === liveRound && t.id === s.activeTeam)) complete = false;
        else best = Math.max(best, v);
      });
      roundBest.push(complete && best > 0 ? best : null);
    }
    var roundsDone = 0;
    for (c = 0; c < R; c++) {
      var all = teams.length > 0 && teams.every(function (t) { return t.byRound && t.byRound[c] != null; });
      if (all && !(c === liveRound)) roundsDone = c + 1;
    }
    if (finished) roundsDone = Math.max(roundsDone, s.endedEarly ? roundsDone : R);

    // header + columns
    var names = (s.winners || []).map(function (id) {
      var w = teams.filter(function (t) { return t.id === id; })[0];
      return w ? w.name : '';
    });
    var title = finished ? (names.length === 1 ? names[0] + ' wins!' : names.join(' & ') + ' win!') : (mapTitle || s.game);
    header(s.game + ' \u00b7 ' + (finished ? (s.endedEarly ? 'Ended early' : 'Final standings') : 'Standings'),
      title, R, s.round, roundsDone, finished);
    columns(R, finished ? -1 : s.round);
    layoutVars(teams.length, R);
    root.classList.toggle('finished', finished);

    // order: score, then the original team order (stable for ties)
    var order = teams.map(function (t, i) { return { t: t, i: i }; });
    order.sort(function (a, b) { return b.t.score - a.t.score || a.i - b.i; });

    var before = {};
    if (!fresh && !reduced) for (var id in rows) before[id] = rows[id].el.getBoundingClientRect().top;
    var keep = {};

    order.forEach(function (o, idx) {
      var t = o.t;
      keep[t.id] = true;
      var r = rows[t.id];
      var isNew = !r;
      if (isNew) r = rows[t.id] = makeRow(t);
      ui.rows.appendChild(r.el); // (re)ordered by rank
      r.el.style.setProperty('--tc', t.color);
      r.el.style.setProperty('--tc-soft', rgba(t.color, 0.26));
      r.el.style.setProperty('--tc-faint', rgba(t.color, 0.1));
      r.el.style.setProperty('--i', idx);

      var rank = 1 + teams.filter(function (x) { return x.score > t.score; }).length;
      var tied = teams.filter(function (x) { return x.score === t.score; }).length > 1;
      var active = !finished && t.id === s.activeTeam && s.phase !== 'turnResults';
      var champ = finished && winners[t.id];
      r.el.className = 'sb-row' + (active ? ' active' : '') + (champ ? ' champ' : '') +
        (rank <= 3 && anyPoints ? ' rank' + rank : '') + (r.el.classList.contains('flash') ? ' flash' : '') +
        (r.el.classList.contains('flash-down') ? ' flash-down' : '');
      r.medal.textContent = rank;
      r.medal.setAttribute('data-tie', tied && anyPoints ? '=' : '');
      r.crown.style.visibility = anyPoints && t.score === top && top > 0 ? 'visible' : 'hidden';

      r.badge.textContent = t.letter || '';
      r.badge.style.background = t.color;
      r.name.textContent = t.name;

      var gap = top - t.score, sub = '', live = false;
      if (active && s.phase === 'playing') { sub = 'Now playing'; live = true; }
      else if (active && s.phase === 'turnReview') { sub = 'Checking the turn'; live = true; }
      else if (active) sub = 'Up next';
      else if (champ) sub = leaders > 1 ? 'Joint champions' : 'Champions';
      else if (!anyPoints) sub = '';
      else if (gap === 0) sub = leaders > 1 ? 'Joint leader' : 'In the lead';
      else sub = plural(gap, 'point', 'points') + ' behind';
      r.sub.textContent = sub;
      r.sub.className = 'sb-sub' + (live ? ' live' : '');

      roundCells(r, R);
      for (var k = 0; k < R; k++) {
        var v = t.byRound ? t.byRound[k] : null, cell = r.cells[k];
        var isLive = k === liveRound && t.id === s.activeTeam;
        cell.className = 'sb-pt' + (v == null ? ' none' : v < 0 ? ' neg' : v === 0 ? ' zero' : '') +
          (isLive ? ' live' : '') + (roundBest[k] != null && v === roundBest[k] ? ' best' : '');
        cell.textContent = v == null ? (isLive ? '0' : '') : num(v);
      }

      var frac = s.stops ? Math.max(0, Math.min(1, t.score / s.stops)) : 0;
      var pct = (frac * 100).toFixed(1) + '%';
      r.fill.style.width = pct;
      r.marker.style.left = pct;
      r.el.classList.toggle('home', frac >= 1);

      countTo(r, t.id, t.score, fresh || isNew);
      var showDelta = s.phase === 'turnResults' && s.lastTurn && s.lastTurn.team === t.id;
      r.delta.textContent = showDelta ? signed(s.lastTurn.points) : '';
      r.delta.className = 'sb-delta' + (showDelta ? (s.lastTurn.points > 0 ? ' up' : s.lastTurn.points < 0 ? ' down' : ' even') : '');
    });
    for (var gone in rows) if (!keep[gone]) {
      if (rows[gone].el.parentNode) rows[gone].el.parentNode.removeChild(rows[gone].el);
      delete rows[gone]; delete shown[gone];
    }

    // FLIP: rows that changed place glide there, climbers glow on the way up
    if (!fresh && !reduced) {
      order.forEach(function (o) {
        var r = rows[o.t.id], was = before[o.t.id];
        if (was == null) return;
        var dy = was - r.el.getBoundingClientRect().top;
        if (Math.abs(dy) < 1) return;
        r.el.style.transition = 'none';
        r.el.style.transform = 'translateY(' + dy + 'px)';
        void r.el.offsetWidth;
        r.el.style.transition = '';
        r.el.style.transform = '';
        if (dy > 0) {
          r.el.classList.add('climb');
          setTimeout(function () { r.el.classList.remove('climb'); }, 1300);
        }
      });
    }

    // footer
    var active = teams.filter(function (t) { return t.id === s.activeTeam; })[0];
    if (finished) setStatus(title, names.length === 1 ? teams.filter(function (t) { return t.id === s.winners[0]; })[0] : null);
    else if (s.phase === 'playing' && active) setStatus('Now playing: ' + active.name, active);
    else if (s.phase === 'turnReview' && active) setStatus('Checking ' + active.name + '\u2019s turn', active);
    else if (s.phase === 'turnResults' && s.lastTurn) {
      var lt = teams.filter(function (t) { return t.id === s.lastTurn.team; })[0], p = s.lastTurn.points;
      if (lt) setStatus(p > 0 ? lt.name + ' scores ' + plural(p, 'point', 'points') :
        p < 0 ? lt.name + ' loses ' + plural(-p, 'point', 'points') : 'No points for ' + lt.name, lt);
    } else if (active) setStatus('Up next: ' + active.name, active);
    else setStatus('', null);
    // turnsPlayed already counts a turn in review or just finished
    var turn = s.turnsPlayed + (s.phase === 'ready' || s.phase === 'playing' ? 1 : 0);
    ui.turns.textContent = s.totalTurns ? 'Turn ' + Math.max(1, Math.min(s.totalTurns, turn)) + ' of ' + s.totalTurns : '';
    if (finished) ui.turns.textContent = s.endedEarly ? 'Ended after ' + plural(s.turnsPlayed, 'turn', 'turns') : 'All ' + s.totalTurns + ' turns played';
    ui.progress.style.width = (s.totalTurns ? Math.min(1, s.turnsPlayed / s.totalTurns) * 100 : 0).toFixed(1) + '%';
  }

  function setStatus(text, team) {
    ui.status.innerHTML = '';
    if (!text) return;
    if (team) {
      var dot = document.createElement('i');
      dot.style.background = team.color;
      dot.textContent = team.letter || '';
      ui.status.appendChild(dot);
    }
    var span = document.createElement('span');
    span.textContent = text;
    ui.status.appendChild(span);
  }

  window.questScoreboard = { mount: mount, backdrop: backdrop, lobby: lobby, render: render, enter: enter };
})();
