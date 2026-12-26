// Head Rush arena: the TV's full-screen game show for one forehead turn.
//
//   questRush.mount(el)            build into #rush
//   questRush.render(s, opts)      a game snapshot; opts.fresh skips animations
//   questRush.lobby(s)             the game is being set up
//   questRush.stop()               hidden: stop the clock
//
// The player holding the phone may be facing this screen, so it only ever
// shows what the app sends in s.rush: the clock and how many were got or
// skipped. Terms arrive in s.rush.recap, after the turn is over. Text goes in
// through textContent only. Plain ES5 for smart-TV browsers.
(function () {
  'use strict';
  var reduced = !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
  var NS = 'http://www.w3.org/2000/svg';
  var RING = 2 * Math.PI * 44;
  var root, scene, ui = {}, sceneName = '', last = { turn: null, marks: '' };
  var clock = { timer: null, until: 0, left: 0, total: 1, running: false, kind: '' };
  var calloutTimer = null;

  function div(cls, parent, text) {
    var e = document.createElement('div');
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    if (parent) parent.appendChild(e);
    return e;
  }
  function svg(tag, attrs, parent) {
    var e = document.createElementNS(NS, tag);
    for (var k in attrs) e.setAttribute(k, attrs[k]);
    if (parent) parent.appendChild(e);
    return e;
  }
  var ICON = {
    c: 'M4 12.5 L9.5 18 L20 6.5',
    s: 'M5 6 L11 12 L5 18 M13 6 L19 12 L13 18'
  };
  function icon(kind, parent) {
    var s = svg('svg', { viewBox: '0 0 24 24', 'class': 'hr-ico', 'aria-hidden': 'true' }, parent);
    svg('path', { d: ICON[kind], fill: 'none', stroke: 'currentColor', 'stroke-width': 4, 'stroke-linecap': 'round', 'stroke-linejoin': 'round' }, s);
    return s;
  }
  function badge(t, parent, cls) {
    var b = div('hr-badge' + (cls ? ' ' + cls : ''), parent, t.letter || '');
    b.style.background = t.color;
    return b;
  }
  // Names and words are shrunk to fit before the ellipsis has to cut them.
  function fit() {
    var all = root.querySelectorAll('.hr-name-text, .hr-chip-name, .hr-row-name, .hr-word-text');
    for (var i = 0; i < all.length; i++) {
      var e = all[i];
      e.style.fontSize = '';
      for (var k = 0.94; k > 0.5 && (e.scrollWidth > e.clientWidth + 1 || e.scrollHeight > e.clientHeight * 1.25 + 1); k -= 0.06) {
        e.style.fontSize = k.toFixed(2) + 'em';
      }
    }
  }
  function team(s, id) { return s.teams.filter(function (t) { return t.id === id; })[0]; }
  function plural(n, w) { return n + ' ' + w + (n === 1 ? '' : 's'); }

  function mount(el) {
    root = el;
    root.innerHTML = '';
    var waves = svg('svg', { viewBox: '0 0 160 90', preserveAspectRatio: 'xMidYMid slice', 'class': 'hr-waves', 'aria-hidden': 'true' }, root);
    for (var i = 0; i < 6; i++) svg('circle', { cx: 160, cy: 45, r: 22 + i * 21 }, waves);
    var frame = div('hr-frame', root);
    var top = div('hr-top', frame);
    div('hr-logo', top, 'Head Rush');
    ui.round = div('hr-round', top);
    scene = div('hr-scene', frame);
    ui.rail = div('hr-rail', frame);
    ui.callout = div('hr-callout', root);
    // Sizes were measured in a fallback font if the real one came later.
    if (document.fonts && document.fonts.addEventListener) document.fonts.addEventListener('loadingdone', fit);
    window.addEventListener('resize', function () { setTimeout(fit, 0); });
  }

  // A new scene replaces the old one; the same scene is updated in place, so
  // numbers can move without the whole screen flickering.
  function setScene(name) {
    if (sceneName === name) return false;
    sceneName = name;
    scene.innerHTML = '';
    scene.className = 'hr-scene ' + name.split(':')[0];
    root.setAttribute('data-scene', name.split(':')[0]);
    if (!reduced) { void scene.offsetWidth; scene.classList.add('in'); }
    return true;
  }
  function pop(e) {
    if (reduced) return;
    e.classList.remove('pop'); void e.offsetWidth; e.classList.add('pop');
  }

  // ------------------------------------------------------------- standings
  function rail(s, show) {
    ui.rail.style.display = show ? '' : 'none';
    ui.rail.innerHTML = '';
    if (!show) return;
    var top = Math.max.apply(null, s.teams.map(function (t) { return t.score; }));
    s.teams.forEach(function (t) {
      var c = div('hr-chip' + (t.id === s.activeTeam ? ' on' : '') + (top > 0 && t.score === top ? ' lead' : ''), ui.rail);
      c.style.setProperty('--tc', t.color);
      badge(t, c);
      div('hr-chip-name', c, t.name);
      div('hr-chip-score', c, t.score);
    });
    ui.rail.setAttribute('data-n', s.teams.length > 4 ? 'many' : 'few');
  }

  // What this turn means for the table, as something to cheer for.
  function chase(s, me) {
    var best = -Infinity;
    s.teams.forEach(function (t) { if (t.id !== me.id) best = Math.max(best, t.score); });
    var gap = best - me.score;
    if (gap > 0) return (gap + 1) + ' more to take the lead';
    if (gap === 0) return me.score === 0 ? 'First point takes the lead' : 'Level at the top. One more!';
    return 'In front by ' + -gap;
  }

  // ----------------------------------------------------------------- clock
  function startClock(kind, left, total, running) {
    clearInterval(clock.timer);
    clock.timer = null;
    clock.kind = kind; clock.left = left; clock.total = total || 1; clock.running = running;
    clock.until = Date.now() + left;
    tick();
    if (running) clock.timer = setInterval(tick, 100);
  }
  function stop() { clearInterval(clock.timer); clock.timer = null; }
  function tick() {
    var left = clock.running ? Math.max(0, clock.until - Date.now()) : clock.left;
    var secs = Math.ceil(left / 1000);
    if (clock.kind === 'count') {
      var n = String(Math.max(1, secs));
      if (ui.digit.textContent !== n) { ui.digit.textContent = n; pop(ui.digit); }
      return;
    }
    if (!ui.secs) return;
    if (ui.secs.textContent !== String(secs)) {
      ui.secs.textContent = secs;
      if (clock.running && secs <= 5) pop(ui.secs);
    }
    ui.arc.setAttribute('stroke-dashoffset', (RING * (1 - Math.min(1, left / clock.total))).toFixed(1));
    var hot = clock.running && secs <= 5, warm = clock.running && secs <= 10 && !hot;
    root.classList.toggle('hot', hot);
    root.classList.toggle('warm', warm);
    ui.unit.textContent = clock.running ? (secs === 0 ? 'time!' : 'seconds') : 'paused';
  }

  // ---------------------------------------------------------------- scenes
  function who(s, t, label) {
    var w = div('hr-who', scene);
    div('hr-label', w, label);
    var n = div('hr-name', w);
    badge(t, n);
    div('hr-name-text', n, t.name);
    return w;
  }

  function position(s, t, r) {
    if (setScene('position:' + r.turn)) {
      var w = who(s, t, r.midTurn ? 'Back in a moment' : 'Phones up');
      div('hr-line', w, 'Phone on the forehead, screen facing the team.');
      var how = div('hr-how', scene);
      [['c', 'Tilt down', 'Got it'], ['s', 'Tilt up', 'Skip']].forEach(function (h) {
        var c = div('hr-move ' + h[0], how);
        icon(h[0], c);
        div('hr-move-a', c, h[1]);
        div('hr-move-b', c, h[2]);
      });
    }
  }

  function countdown(s, t, r) {
    if (setScene('count:' + r.turn)) {
      ui.digit = div('hr-digit', scene);
      div('hr-line', scene, t.name + ', get loud!');
    }
    startClock('count', r.countdownMs || 0, 3000, true);
  }

  function play(s, t, r) {
    var built = setScene('play:' + r.turn);
    if (built) {
      var ring = div('hr-ring', scene);
      var g = svg('svg', { viewBox: '0 0 100 100', 'aria-hidden': 'true' }, ring);
      svg('circle', { cx: 50, cy: 50, r: 44, 'class': 'track' }, g);
      ui.arc = svg('circle', { cx: 50, cy: 50, r: 44, 'class': 'arc', 'stroke-dasharray': RING.toFixed(1), transform: 'rotate(-90 50 50)' }, g);
      var mid = div('hr-ring-mid', ring);
      ui.secs = div('hr-secs', mid);
      ui.unit = div('hr-unit', mid);
      var side = div('hr-side', scene);
      var n = div('hr-name', side);
      badge(t, n);
      div('hr-name-text', n, t.name);
      var tallies = div('hr-tallies', side);
      var got = div('hr-tally c', tallies);
      icon('c', got);
      ui.got = div('hr-num', got);
      div('hr-tally-label', got, 'got it');
      var sk = div('hr-tally s', tallies);
      icon('s', sk);
      ui.skipped = div('hr-num', sk);
      div('hr-tally-label', sk, 'skipped');
      ui.chase = div('hr-chase', side);
      ui.lane = div('hr-lane', side);
    }
    ui.got.textContent = r.correct;
    ui.skipped.textContent = r.skipped;
    ui.chase.textContent = chase(s, t);
    ui.chase.style.color = '';

    var marks = r.marks || '', prev = last.turn === r.turn ? last.marks : '';
    var added = !built && marks.length > prev.length && marks.indexOf(prev) === 0;
    // The latest answers stay in view however long the run.
    var shown = marks.slice(-18);
    ui.lane.innerHTML = '';
    for (var i = 0; i < shown.length; i++) {
      var m = div('hr-mark ' + shown.charAt(i), ui.lane);
      icon(shown.charAt(i), m);
      if (added && i === shown.length - 1) pop(m);
    }
    if (added) {
      var got1 = marks.charAt(marks.length - 1) === 'c';
      pop(got1 ? ui.got : ui.skipped);
      flash(got1);
      var run = /c*$/.exec(marks)[0].length;
      if (got1 && run >= 3) callout(run >= 7 ? 'Unstoppable! ' + run + ' in a row' : run >= 5 ? 'On fire! ' + run + ' in a row' : run + ' in a row!');
    }
    startClock('turn', r.remainingMs || 0, r.totalMs, r.stage === 'playing');
  }

  function flash(good) {
    if (reduced) return;
    root.classList.remove('flash-c', 'flash-s'); void root.offsetWidth;
    root.classList.add(good ? 'flash-c' : 'flash-s');
  }
  function callout(text) {
    ui.callout.textContent = text;
    ui.callout.classList.remove('show'); void ui.callout.offsetWidth;
    ui.callout.classList.add('show');
    clearTimeout(calloutTimer);
    calloutTimer = setTimeout(function () { ui.callout.classList.remove('show'); }, 1500);
  }

  function results(s, t, r) {
    // Rebuilt when a wrong tilt is corrected on the phone; only the first
    // showing cascades in.
    var key = 'results:' + r.turn, first = setScene(key);
    scene.innerHTML = '';
    var left = div('hr-res-main', scene);
    var n = div('hr-name', left);
    badge(t, n);
    div('hr-name-text', n, t.name);
    div('hr-res-num', left, r.correct);
    div('hr-line', left, r.correct === 0 ? 'Tough round. Next time!' : (r.correct === 1 ? 'point' : 'points') + ' this turn');
    div('hr-chase', left, chase(s, t));
    var words = r.recap || [];
    if (!words.length) return;
    var box = div('hr-words', scene);
    // A very fast turn: the first 20 fit; the rest are counted.
    var max = 20, list = words.slice(0, words.length > max ? max - 1 : max);
    box.setAttribute('data-n', words.length > 10 ? 'many' : 'few');
    list.forEach(function (w, i) {
      var e = div('hr-word ' + (w.got ? 'c' : 's'), box);
      icon(w.got ? 'c' : 's', e);
      div('hr-word-text', e, w.term);
      if (first && !reduced) { e.style.animationDelay = (0.25 + i * 0.07) + 's'; e.classList.add('deal'); }
    });
    if (words.length > max) div('hr-word more', box, '+' + (words.length - list.length) + ' more');
  }

  // Between turns and at the end: every team, ranked, round by round.
  function table(s, finished) {
    var up = team(s, s.activeTeam);
    var winners = s.teams.filter(function (t) { return (s.winners || []).indexOf(t.id) >= 0; });
    setScene((finished ? 'final:' : 'ready:') + s.turnsPlayed);
    scene.innerHTML = '';
    if (finished) {
      var w = div('hr-who', scene);
      div('hr-label', w, s.endedEarly ? 'Game ended early' : 'Head Rush champions');
      var n = div('hr-name', w);
      winners.forEach(function (t) { badge(t, n); });
      div('hr-name-text', n, winners.map(function (t) { return t.name; }).join(' & ') + (winners.length > 1 ? ' tie!' : ' win!'));
    } else if (up) {
      who(s, up, s.turnsPlayed ? 'Up next' : 'First up');
    }
    var list = div('hr-table', scene);
    list.setAttribute('data-n', s.teams.length > 4 ? 'many' : 'few');
    s.teams.slice().map(function (t, i) { return { t: t, i: i }; })
      .sort(function (a, b) { return b.t.score - a.t.score || a.i - b.i; })
      .forEach(function (o, idx) {
        var t = o.t, rank = 1 + s.teams.filter(function (x) { return x.score > t.score; }).length;
        var row = div('hr-row' + (finished && winners.indexOf(t) >= 0 ? ' champ' : '') + (!finished && t.id === s.activeTeam ? ' on' : ''), list);
        row.style.animationDelay = (idx * 0.08) + 's';
        div('hr-rank', row, rank);
        badge(t, row);
        div('hr-row-name', row, t.name);
        var cells = div('hr-cells', row);
        (t.byRound || []).forEach(function (v) { div('hr-cell' + (v == null ? ' none' : ''), cells, v == null ? '' : v); });
        div('hr-row-score', row, t.score);
      });
  }

  // --------------------------------------------------------------- public
  function render(s, opts) {
    var r = s.rush, t = team(s, s.activeTeam);
    ui.round.textContent = s.finished ? plural(s.turnsPlayed, 'turn') + ' played' : 'Round ' + s.round + ' of ' + s.rounds;
    if (opts && opts.fresh) sceneName = '';
    if (s.finished) { stop(); calm(null); table(s, true); rail(s, false); fit(); return; }
    if (!r) return;
    var stage = r.stage;
    if (stage === 'results' && s.lastTurn) t = team(s, s.lastTurn.team);
    if (!t) return;
    root.style.setProperty('--team', t.color);
    if (stage !== 'playing' && stage !== 'paused') calm(stage);
    if (stage === 'countdown') countdown(s, t, r);
    else if (stage === 'position') position(s, t, r);
    else if (stage === 'playing' || stage === 'paused') play(s, t, r);
    else if (stage === 'results') results(s, t, r);
    else table(s, false);
    rail(s, stage !== 'ready' && stage !== 'countdown');
    fit();
    last = { turn: r.turn, marks: r.marks || '' };
  }
  function calm(stage) {
    root.classList.remove('hot', 'warm');
    if (stage !== 'countdown') stop();
  }

  function lobby(s) {
    stop(); calm(null);
    root.style.setProperty('--team', '#ff5cad');
    ui.round.textContent = '';
    if (setScene('lobby')) {
      div('hr-title', scene, 'Head Rush');
      div('hr-line', scene, 'Pick your teams. Clear your throats.');
    }
    rail(s, false);
  }

  window.questRush = { mount: mount, render: render, lobby: lobby, stop: stop };
})();
