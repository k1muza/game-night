// Quest display client. Read-only: receives the public game state from the
// Game Night app and renders it with questBoard (the map) or questScoreboard
// (the table), whichever the host picked. Plain ES2015 + XHR for smart-TV
// browsers.
//
// A screen can pin one view with ?view=map or ?view=scores in its address,
// e.g. the map on the TV and the table on a laptop beside it.
//
// The state arrives through a transport:
//  - by default, long-polling the app's local web server
//    (GET api/state?rev=N answers when the state moves past N);
//  - on a Google Cast receiver, window.questTransport (cast_receiver/receiver.js)
//    delivers the same state as Cast messages.
// A transport calls the handlers it is started with: state(s), ended(text)
// and connection(ok).
(function () {
  'use strict';
  var $ = function (id) { return document.getElementById(id); };
  var stage = $('stage'), bg = $('bg'), svg = $('ov'), fxCanvas = $('fx');
  var board = window.questBoard;
  var scoreboard = window.questScoreboard;
  scoreboard.mount($('sb'));
  var rush = window.questRush;
  rush.mount($('rush'));
  var pinnedView = (/[?&]view=(map|scores)(?:&|$)/.exec(location.search) || [])[1] || null;
  var view = 'map', sbCelebrated = null;

  var ended = false;
  var latest = null;          // last state from the app
  var mapId = null, route = null, loadingMap = null;
  var sessionId = null, celebrated = null, lastScores = {}, winTimer = null;
  var hiRes = Math.max(screen.width || 0, window.innerWidth) * (window.devicePixelRatio || 1) > 2400;

  // ------------------------------------------------------------ transport
  var httpTransport = {
    start: function (on) {
      var clientId = Math.random().toString(36).slice(2, 12);
      var rev = -1, fails = 0;
      function poll() {
        var x = new XMLHttpRequest();
        x.open('GET', 'api/state?rev=' + rev + '&c=' + clientId + '&t=' + Date.now(), true);
        x.timeout = 40000;
        x.onload = function () {
          var msg = null;
          if (x.status === 200) { try { msg = JSON.parse(x.responseText); } catch (e) { msg = null; } }
          if (!msg) { fail(); return; }
          fails = 0;
          on.connection(true);
          if (msg.ended) {
            rev = -1;
            on.ended('The host ended the quest display. It comes back when they turn it on again.');
            setTimeout(poll, 3000);
            return;
          }
          rev = msg.rev;
          on.state(msg.state);
          setTimeout(poll, 30);
        };
        x.onerror = x.ontimeout = fail;
        x.send();
      }
      function fail() {
        fails++;
        // a short blip (Wi-Fi roam, phone briefly locked) stays invisible
        if (fails >= 2) on.connection(false);
        setTimeout(poll, Math.min(5000, 400 * Math.pow(2, fails)));
      }
      poll();
    }
  };

  // ------------------------------------------------------------ keep awake
  // TVs start their screensaver or ambient mode when nothing seems to play.
  // Where the browser allows it (secure contexts only, e.g. the HTTPS Cast
  // receiver), hold a Screen Wake Lock while a game is shown.
  //
  // Deliberately NOT done: a hidden looping video as a fallback for the
  // plain-HTTP page. Tried; on TVs the video's hardware layer under the map
  // made the whole screen flicker.
  var awake = { lock: null, on: false };
  function stayAwake(on) {
    awake.on = on;
    if (on && navigator.wakeLock && window.isSecureContext && !awake.lock) {
      navigator.wakeLock.request('screen').then(function (l) {
        awake.lock = l;
        l.addEventListener('release', function () { awake.lock = null; });
      }, function () { /* not allowed here */ });
    } else if (!on && awake.lock) {
      awake.lock.release(); awake.lock = null;
    }
  }
  function nudge() { if (awake.on) stayAwake(true); }
  // A wake lock is dropped whenever the page is hidden; take it again.
  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState === 'visible') nudge();
  });

  var handlers = {
    state: function (s) {
      ended = false;
      latest = s;
      stayAwake(true);
      render();
    },
    ended: function (text) {
      ended = true;
      latest = null;
      stayAwake(false);
      $('conn').classList.add('hidden');
      showIdle(text);
    },
    connection: function (ok) {
      if (ok || ended) $('conn').classList.add('hidden');
      else $('conn').classList.remove('hidden');
    }
  };

  // ------------------------------------------------------------ rendering
  function showIdle(text) {
    hideQuiz();
    hideRush();
    stage.classList.add('hidden');
    $('idle').classList.remove('hidden');
    $('idle').querySelector('.idle-text').textContent = text;
  }

  function render() {
    var s = latest;
    if (!s || s.status === 'idle') {
      showIdle('Connected. The map appears when the host sets up a game.');
      return;
    }
    if (s.map !== mapId) { loadMap(s.map); return; }
    if (loadingMap) return; // render() runs again when the map is ready
    $('idle').classList.add('hidden');
    stage.classList.remove('hidden');
    var next = pinnedView || (s.view === 'scores' ? 'scores' : 'map');
    var switched = next !== view;
    view = next;
    stage.classList.toggle('scores', view === 'scores');
    if (s.map === 'headrush' && arenaOn(s)) { hideQuiz(); renderArena(s, switched); resize(); return; }
    hideRush();
    if (s.status === 'lobby') { hideQuiz(); renderLobby(s); }
    else { renderQuiz(s); renderGame(s, switched); }
    resize();
  }

  // ------------------------------------------------------------ Head Rush
  // On the scoreboard view the arena is the whole show. On the map view it
  // takes over for each turn and its results, then hands back to the map,
  // where the team's pin walks the points it has just won.
  var RESULTS_MS = 9000;
  var arena = { on: false, session: null, turn: null, over: false, timer: null };

  function arenaOn(s) {
    if (view === 'scores') return true;
    if (s.status !== 'game' || s.finished || !s.rush || s.rush.stage === 'ready') return false;
    if (s.rush.stage !== 'results') return true;
    var key = s.session + ':' + s.rush.turn;
    if (arena.turn !== key) {
      arena.turn = key; arena.over = false;
      clearTimeout(arena.timer);
      arena.timer = setTimeout(function () { arena.over = true; render(); }, RESULTS_MS);
    }
    return !arena.over;
  }

  function renderArena(s, switched) {
    var entering = !arena.on;
    arena.on = true;
    document.body.classList.add('rush');
    $('rush').classList.remove('hidden');
    resize();
    hideWin();
    if (s.status === 'lobby') { rush.lobby(s); return; }
    var fresh = s.session !== arena.session;
    arena.session = s.session;
    // The hidden map waits at the scores from before this turn.
    if (s.session !== sessionId) {
      sessionId = s.session; celebrated = null; sbCelebrated = null; lastScores = {};
      var live = s.rush && s.rush.stage !== 'ready' ? s.rush.correct : 0;
      board.init({ route: route, svg: svg, stopCount: s.stops });
      board.applyState({ stopCount: s.stops, activeTeamId: null, teams: s.teams.map(function (t) {
        return { id: t.id, name: t.name, color: t.color, shape: t.shape, letter: t.letter, score: t.score - (t.id === s.activeTeam ? live : 0) };
      }) }, { instant: true });
    }
    rush.render(s, { fresh: fresh || switched || entering });
    if (!s.finished) sbCelebrated = null;
    else if (sbCelebrated !== s.session) {
      sbCelebrated = s.session;
      fireworks(fresh ? 4000 : 9000, { x: 0.5, y: 0.35 });
    }
  }

  function hideRush() {
    if (!arena.on) return;
    arena.on = false;
    rush.stop();
    document.body.classList.remove('rush');
    $('rush').classList.add('hidden');
  }

  function get(url, ok, bad) {
    var x = new XMLHttpRequest();
    x.open('GET', url, true);
    x.onload = function () { if (x.status === 200) ok(x.responseText); else bad(); };
    x.onerror = bad;
    x.send();
  }

  function loadMap(id) {
    if (loadingMap === id) return;
    loadingMap = id;
    bg.classList.remove('ready');
    get('maps/' + id + '.route.json', function (text) {
      if (loadingMap !== id) return;
      route = JSON.parse(text);
      var img = new Image();
      var shown = false;
      var show = function () {
        if (shown || loadingMap !== id) return;
        shown = true;
        bg.src = img.src;
        bg.classList.add('ready');
        scoreboard.backdrop(img);
        mapId = id; loadingMap = null;
        sessionId = null; celebrated = null; lastScores = {};
        board.init({ route: route, svg: svg, stopCount: 30 });
        document.title = route.title + ' · Game Night';
        render();
      };
      img.onload = show;
      img.onerror = function () {
        if (hiRes) { hiRes = false; img.src = 'maps/' + id + '.webp'; } else show();
      };
      img.src = 'maps/' + id + (hiRes ? '@2x' : '') + '.webp';
    }, function () {
      loadingMap = null;
      setTimeout(render, 2000);
    });
  }

  function renderLobby(s) {
    if (sessionId !== null) { board.init({ route: route, svg: svg, stopCount: 30 }); sessionId = null; celebrated = null; }
    board.applyState({ teams: [], activeTeamId: null });
    hideWin();
    setStatus(s.game, 'Get ready to set off…', null);
    $('chips').innerHTML = '';
    if (view === 'scores') scoreboard.lobby(s, route.title);
  }

  // switched: the view just changed between map and scoreboard, so the newly
  // shown one is drawn as it stands rather than animating old changes.
  function renderGame(s, switched) {
    var fresh = s.session !== sessionId;
    if (fresh) {
      if (sessionId !== null) board.init({ route: route, svg: svg, stopCount: s.stops });
      sessionId = s.session; celebrated = null; sbCelebrated = null; lastScores = {};
      hideWin();
    }
    var playingPhase = s.phase === 'ready' || s.phase === 'playing' || s.phase === 'turnReview';
    // Behind the scoreboard the map is kept current without animating, so
    // switching back shows it as it stands (the victory march waits for it).
    board.applyState({
      stopCount: s.stops,
      activeTeamId: playingPhase ? s.activeTeam : null,
      teams: s.teams.map(function (t) { return { id: t.id, name: t.name, color: t.color, shape: t.shape, letter: t.letter, score: t.score }; }),
    }, { instant: fresh || view === 'scores' });
    if (view === 'scores') {
      hideWin();
      scoreboard.render(s, route.title, { fresh: fresh || switched });
      if (!s.finished) sbCelebrated = null;
      else if (sbCelebrated !== s.session) {
        sbCelebrated = s.session;
        fireworks(fresh || switched ? 4000 : 9000, { x: 0.5, y: 0.3 });
      }
      return;
    }
    renderChips(s, fresh || switched);
    renderStatus(s);
    if (s.finished) {
      if (celebrated !== s.session) {
        celebrated = s.session;
        board.celebrate(s.winners, { instant: fresh }, function () { showWin(s); fireworks(fresh ? 4000 : 9000); });
      }
    } else hideWin();
  }

  function teamById(s, id) { return s.teams.filter(function (t) { return t.id === id; })[0]; }

  function setStatus(top, main, progress, team) {
    var st = $('status');
    st.innerHTML = '';
    var a = document.createElement('div'); a.className = 'st-top'; a.textContent = top; st.appendChild(a);
    var b = document.createElement('div'); b.className = 'st-main';
    if (team) { var dot = document.createElement('i'); dot.style.background = team.color; b.appendChild(dot); }
    b.appendChild(document.createTextNode(main));
    st.appendChild(b);
    if (progress != null) {
      var bar = document.createElement('div'); bar.className = 'st-bar';
      var fill = document.createElement('b'); fill.style.width = Math.round(progress * 100) + '%';
      bar.appendChild(fill); st.appendChild(bar);
    }
  }

  function renderStatus(s) {
    var top = s.game + ' · Round ' + s.round + ' of ' + s.rounds;
    var progress = s.totalTurns ? s.turnsPlayed / s.totalTurns : 0;
    var active = teamById(s, s.activeTeam);
    if (s.finished) {
      var names = s.winners.map(function (id) { var w = teamById(s, id); return w ? w.name : ''; });
      setStatus(s.game + (s.endedEarly ? ' · Ended early' : ' · Quest complete'),
        names.join(' & ') + (names.length === 1 ? ' wins!' : ' win!'), 1, names.length === 1 ? teamById(s, s.winners[0]) : null);
      return;
    }
    if (s.phase === 'playing' && active) setStatus(top, 'Now playing: ' + active.name, progress, active);
    else if (s.phase === 'turnReview' && active) setStatus(top, 'Checking ' + active.name + '’s turn', progress, active);
    else if (s.phase === 'turnResults' && s.lastTurn) {
      var t = teamById(s, s.lastTurn.team), p = s.lastTurn.points;
      var moved = p > 0 ? ' moves ' + p + (p === 1 ? ' step' : ' steps') : (p < 0 ? ' slips back ' + -p : ' stays put');
      setStatus(top, t.name + moved, progress, t);
    } else if (active) setStatus(top, 'Up next: ' + active.name, progress, active);
    else setStatus(top, '', progress);
  }

  function ordinal(n) { return n + (n % 10 === 1 && n % 100 !== 11 ? 'st' : n % 10 === 2 && n % 100 !== 12 ? 'nd' : n % 10 === 3 && n % 100 !== 13 ? 'rd' : 'th'); }

  function shapeSvg(t) {
    var s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    s.setAttribute('viewBox', '-12 -12 24 24');
    if (t.letter) {
      // The team's letter on its colour, as on its map pin.
      var disc = document.createElementNS('http://www.w3.org/2000/svg', 'circle');
      disc.setAttribute('r', '10.5'); disc.setAttribute('fill', t.color); disc.setAttribute('stroke', '#3b2b25'); disc.setAttribute('stroke-width', '1.6');
      var tx = document.createElementNS('http://www.w3.org/2000/svg', 'text');
      tx.setAttribute('text-anchor', 'middle'); tx.setAttribute('dominant-baseline', 'central'); tx.setAttribute('y', '0.5');
      tx.setAttribute('font-size', '13'); tx.setAttribute('font-weight', '900'); tx.setAttribute('fill', '#fff');
      tx.setAttribute('stroke', '#3b2b25'); tx.setAttribute('stroke-width', '2'); tx.setAttribute('paint-order', 'stroke');
      tx.textContent = t.letter;
      s.appendChild(disc); s.appendChild(tx);
      return s;
    }
    var p = document.createElementNS('http://www.w3.org/2000/svg', 'path');
    var d = { circle: 'M-9 0a9 9 0 1 0 18 0a9 9 0 1 0 -18 0Z', triangle: 'M0 -10L9.5 7.5L-9.5 7.5Z', square: 'M-8 -8H8V8H-8Z',
      diamond: 'M0 -10.5L10 0L0 10.5L-10 0Z', hex: 'M9.5 0L4.8 8.2L-4.8 8.2L-9.5 0L-4.8 -8.2L4.8 -8.2Z',
      star: 'M0 -10.5L2.8 -3.4L10.3 -3.2L4.4 1.4L6.5 8.6L0 4.4L-6.5 8.6L-4.4 1.4L-10.3 -3.2L-2.8 -3.4Z' }[t.shape] || 'M-9 0a9 9 0 1 0 18 0a9 9 0 1 0 -18 0Z';
    p.setAttribute('d', d); p.setAttribute('fill', t.color); p.setAttribute('stroke', '#3b2b25'); p.setAttribute('stroke-width', '2');
    p.setAttribute('stroke-linejoin', 'round');
    s.appendChild(p);
    return s;
  }

  function renderChips(s, fresh) {
    var box = $('chips');
    box.innerHTML = '';
    var playingPhase = s.phase === 'ready' || s.phase === 'playing' || s.phase === 'turnReview';
    s.teams.forEach(function (t) {
      var rank = 1 + s.teams.filter(function (o) { return o.score > t.score; }).length;
      var c = document.createElement('div');
      c.className = 'chip' + (playingPhase && t.id === s.activeTeam ? ' active' : '') +
        (!fresh && lastScores[t.id] != null && lastScores[t.id] !== t.score ? ' bump' : '');
      c.appendChild(shapeSvg(t));
      var nm = document.createElement('span'); nm.className = 'nm'; nm.textContent = t.name; c.appendChild(nm);
      var rk = document.createElement('span'); rk.className = 'rk'; rk.textContent = ordinal(rank); c.appendChild(rk);
      var sc = document.createElement('span'); sc.className = 'sc'; sc.textContent = t.score; c.appendChild(sc);
      box.appendChild(c);
      lastScores[t.id] = t.score;
    });
  }

  // ------------------------------------------------------------ trivia
  // While a Trivia question is live, the map moves left and the question and
  // its four options show beside it, lettered and shaped as on the phone.
  // The app sends which option is correct only after the answer is locked in
  // (or time runs out), so the TV can never give it away.
  var quizShapes = ['triangle', 'diamond', 'circle', 'square'];
  var quizClock = { timer: null, until: 0, total: 0, paused: false, left: 0 };

  function hideQuiz() {
    document.body.classList.remove('quiz');
    $('quiz').classList.add('hidden');
    clearInterval(quizClock.timer); quizClock.timer = null;
  }

  function renderQuiz(s) {
    var q = s.trivia;
    if (!q || s.finished) { hideQuiz(); return; }
    var box = $('quiz');
    document.body.classList.add('quiz');
    box.classList.remove('hidden');
    box.classList.toggle('revealed', !!q.revealed);
    box.querySelector('.qz-num').textContent = 'Question ' + q.number + ' of ' + q.of;
    box.querySelector('.qz-meta').textContent = [q.category, q.difficulty].filter(Boolean).join(' · ');

    var team = teamById(s, s.activeTeam), tm = box.querySelector('.qz-team');
    tm.innerHTML = '';
    if (team) {
      var dot = document.createElement('i'); dot.style.background = team.color; tm.appendChild(dot);
      tm.appendChild(document.createTextNode(team.name + (q.revealed ? '' : ' answering')));
    }
    box.querySelector('.qz-q').textContent = q.question;

    var list = box.querySelector('.qz-opts');
    list.innerHTML = '';
    q.options.forEach(function (text, i) {
      var li = document.createElement('li');
      var state = q.revealed ? (i === q.correct ? 'correct' : i === q.picked ? 'wrong' : 'other')
        : (i === q.selected ? 'selected' : '');
      li.className = 'qz-opt' + (state ? ' ' + state : '');
      var mark = document.createElement('span'); mark.className = 'qz-mark';
      mark.appendChild(shapeSvg({ shape: quizShapes[i], color: '#fbf4e2' }));
      var letter = document.createElement('b'); letter.textContent = 'ABCD'.charAt(i); mark.appendChild(letter);
      li.appendChild(mark);
      var tx = document.createElement('span'); tx.className = 'qz-text'; tx.textContent = text; li.appendChild(tx);
      var tag = { selected: 'Selected', correct: 'Answer', wrong: 'Their pick' }[state];
      if (tag) { var tg = document.createElement('span'); tg.className = 'qz-tag'; tg.textContent = tag; li.appendChild(tg); }
      list.appendChild(li);
    });

    var res = box.querySelector('.qz-result');
    res.className = 'qz-result' + (q.revealed ? ' ' + q.outcome : '');
    res.textContent = !q.revealed ? '' : q.outcome === 'correct' ? 'Correct! +1' :
      q.outcome === 'timeout' ? 'Time’s up' : 'Not quite';
    box.querySelector('.qz-explain').textContent = q.revealed ? (q.explanation || '') : '';

    // The clock: the phone sends what was left when the state was sent; the
    // TV counts down from there until the next update re-syncs it.
    clearInterval(quizClock.timer); quizClock.timer = null;
    box.querySelector('.qz-clock').classList.toggle('hidden', !!q.revealed || !q.totalMs);
    if (!q.revealed && q.totalMs) {
      quizClock.total = q.totalMs;
      quizClock.paused = !!q.paused;
      quizClock.left = q.remainingMs || 0;
      quizClock.until = Date.now() + quizClock.left;
      tickQuiz();
      if (!q.paused) quizClock.timer = setInterval(tickQuiz, 250);
    }
  }

  function tickQuiz() {
    var c = quizClock;
    var left = c.paused ? c.left : Math.max(0, c.until - Date.now());
    var box = $('quiz');
    box.querySelector('.qz-bar b').style.width = (100 * left / c.total).toFixed(1) + '%';
    var secs = box.querySelector('.qz-secs');
    secs.textContent = c.paused ? 'Paused' : Math.ceil(left / 1000) + 's';
    box.querySelector('.qz-clock').classList.toggle('low', !c.paused && left <= 5000);
    if (!left && c.timer) { clearInterval(c.timer); c.timer = null; }
  }

  // ------------------------------------------------------------ victory
  function showWin(s) {
    var winners = s.winners.map(function (id) { return teamById(s, id); }).filter(Boolean);
    var w = $('win');
    var dest = route.milestones && route.milestones.length ? route.milestones[route.milestones.length - 1].name : 'the destination';
    w.querySelector('.win-title').textContent = winners.length === 1 ? winners[0].name + ' wins!' :
      'A ' + winners.length + '-way tie!';
    w.querySelector('.win-sub').textContent = (winners.length === 1 ? 'First to ' : winners.map(function (t) { return t.name; }).join(' & ') + ' reach ') + dest;
    var sc = w.querySelector('.win-scores');
    sc.innerHTML = '';
    s.teams.slice().sort(function (a, b) { return b.score - a.score; }).forEach(function (t) {
      var span = document.createElement('span');
      var dot = document.createElement('i'); dot.style.background = t.color; span.appendChild(dot);
      span.appendChild(document.createTextNode(t.name + ' ' + t.score));
      sc.appendChild(span);
    });
    w.classList.remove('compact');
    w.classList.remove('hidden');
    clearTimeout(winTimer);
    // after the moment, shrink the banner so the finished map shows through
    winTimer = setTimeout(function () { w.classList.add('compact'); }, 10000);
  }
  function hideWin() { clearTimeout(winTimer); $('win').classList.add('hidden'); }

  // Canvas fireworks over the destination, plus confetti. Runs for `ms`, then stops.
  var fxRun = 0;
  // origin: where the bursts go off, as fractions of the stage (default: the destination).
  function fireworks(ms, origin) {
    if (window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    var run = ++fxRun;
    var ctx = fxCanvas.getContext('2d');
    var dpr = Math.min(1.5, window.devicePixelRatio || 1);
    var W = fxCanvas.width = Math.round(stage.clientWidth * dpr), H = fxCanvas.height = Math.round(stage.clientHeight * dpr);
    var f = origin || board.finishPoint();
    var parts = [], t0 = null, nextBurst = 0;
    var palette = ['#f2c94c', '#fff3b0', '#ff7ab6', '#5cc8ff', '#b4e33d', '#ffffff', '#ff9f43'];
    function burst(x, y, n, power) {
      var c = palette[Math.floor(Math.random() * palette.length)];
      for (var i = 0; i < n; i++) {
        var a = Math.random() * Math.PI * 2, v = (0.4 + Math.random()) * power * W / 1000;
        parts.push({ x: x, y: y, vx: Math.cos(a) * v, vy: Math.sin(a) * v - power * W / 4000, life: 1, decay: 0.008 + Math.random() * 0.01, c: c, r: (2 + Math.random() * 2) * dpr, kind: 'spark' });
      }
    }
    for (var i = 0; i < 140; i++) {
      parts.push({ x: Math.random() * W, y: -Math.random() * H * 0.6, vx: (Math.random() - 0.5) * W / 1500, vy: (0.8 + Math.random()) * H / 900,
        life: 1, decay: 0.0025, c: palette[i % palette.length], r: (3 + Math.random() * 3) * dpr, kind: 'confetti', spin: Math.random() * 6 });
    }
    function frame(now) {
      if (run !== fxRun) return;
      if (t0 === null) t0 = now;
      var el = now - t0;
      if (el < ms && el >= nextBurst) {
        var ox = f.x * W + (Math.random() - 0.5) * W * 0.18, oy = f.y * H - Math.random() * H * 0.22;
        burst(ox, oy, 46, 7 + Math.random() * 4);
        nextBurst = el + 420 + Math.random() * 520;
      }
      ctx.clearRect(0, 0, W, H);
      parts = parts.filter(function (p) { return p.life > 0 && p.y < H + 20; });
      parts.forEach(function (p) {
        p.x += p.vx; p.y += p.vy;
        if (p.kind === 'spark') { p.vy += 0.045 * dpr; p.vx *= 0.985; p.vy *= 0.985; }
        else { p.spin += 0.1; p.x += Math.sin(p.spin) * 0.6; }
        p.life -= p.decay;
        ctx.globalAlpha = Math.max(0, Math.min(1, p.life * 1.4));
        ctx.fillStyle = p.c;
        if (p.kind === 'spark') { ctx.beginPath(); ctx.arc(p.x, p.y, p.r, 0, 6.283); ctx.fill(); }
        else { ctx.fillRect(p.x, p.y, p.r * 1.6, p.r * (0.6 + Math.abs(Math.sin(p.spin)))); }
      });
      if (el < ms || parts.length) requestAnimationFrame(frame);
      else ctx.clearRect(0, 0, W, H);
    }
    requestAnimationFrame(frame);
  }

  // ------------------------------------------------------------ layout
  // --fw/--fh: the 16:9 frame that fits the screen. --u: 1% of its width,
  // the unit every HUD size is in (display.css shrinks it for the smaller
  // map shown beside a Trivia question). --s: 1% of the stage's width, the
  // scoreboard's unit, so the table scales with the stage.
  function resize() {
    var vw = window.innerWidth, vh = window.innerHeight;
    var fw = Math.min(vw, vh * 16 / 9) || stage.clientWidth;
    var root = document.documentElement.style;
    root.setProperty('--fw', fw + 'px');
    root.setProperty('--fh', (fw * 9 / 16) + 'px');
    root.setProperty('--u', (fw / 100) + 'px');
    root.setProperty('--s', (fw * (document.body.classList.contains('quiz') ? 0.63 : 1) / 100) + 'px');
  }
  window.addEventListener('resize', resize);
  resize();
  (window.questTransport || httpTransport).start(handlers);
})();
