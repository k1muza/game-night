// Game Night browser referee. Served by the host phone
// (lib/services/local_referee_io.dart) and connected to it over a WebSocket at
// /ws on the same address. The host is authoritative: this page shows the
// live card and sends the referee's decisions; the host checks every action
// against its own turn, card and clock and answers with the new state.
//
// Messages to the host:   hello {v}, ping {seq}, away, action {id, action,
//                         term?, turnId, cardId, cardInstanceId, stateVersion}
// Messages from the host: state {...}, result {id, accepted, reason},
//                         pong, ended {reason}, replaced, hostAway, reload
(function () {
  'use strict';

  var PROTOCOL = 1;
  var TEAM_COLORS = ['#2BB3A8', '#5CC8FF', '#FF7AB6', '#B4E33D', '#B89CFF', '#C9A27E'];
  var TEAM_SHAPES = [
    '<circle cx="10" cy="10" r="8"/>',
    '<polygon points="10,2 18.5,17 1.5,17"/>',
    '<rect x="3" y="3" width="14" height="14" rx="2"/>',
    '<polygon points="10,1.5 18.5,10 10,18.5 1.5,10"/>',
    '<polygon points="10,1.5 17.5,5.75 17.5,14.25 10,18.5 2.5,14.25 2.5,5.75"/>',
    '<polygon points="10,1.5 12.4,7.2 18.6,7.7 13.9,11.8 15.3,17.8 10,14.6 4.7,17.8 6.1,11.8 1.4,7.7 7.6,7.2"/>'
  ];
  var GAMES = { sprint: '30-Second Sprint', forbidden: 'Tabuu' };
  var REASONS = {
    stale_state: 'That card has changed. Showing the current one.',
    turn_not_active: 'The turn has ended.',
    action_not_allowed: 'That isn’t available right now.'
  };

  var $ = function (id) { return document.getElementById(id); };
  var view = $('view'), conn = $('conn'), banner = $('banner'), toastEl = $('toast'), gameEl = $('game');

  var ws = null, live = false, replaced = false, ended = null;
  var state = null, receivedAt = 0, renderedKey = null;
  var pending = {};           // action id -> description, until the host answers
  var lastHeard = 0, pingSeq = 0, retries = 0, retryTimer = null, buzzLockUntil = 0;
  var hostAway = false;

  // -------------------------------------------------------------- connection
  function connect() {
    clearTimeout(retryTimer);
    if (ws) { try { ws.close(); } catch (e) { /* already closed */ } }
    var socket;
    try {
      socket = new WebSocket((location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/ws');
    } catch (e) { scheduleRetry(); return; }
    ws = socket;
    socket.onopen = function () {
      if (ws !== socket) return;
      retries = 0;
      lastHeard = Date.now();
      if (!document.hidden) send({ type: 'hello', v: PROTOCOL });
    };
    socket.onmessage = function (e) {
      if (ws !== socket) return;
      lastHeard = Date.now();
      var msg;
      try { msg = JSON.parse(e.data); } catch (err) { return; }
      if (msg && typeof msg === 'object') onMessage(msg);
    };
    socket.onclose = function (e) {
      if (ws !== socket) return;
      ws = null;
      setLive(false);
      if (e.code === 4000) { replaced = true; render(true); return; }
      scheduleRetry();
    };
    socket.onerror = function () { /* onclose follows */ };
  }

  // A hidden page (screen off, other app) stays disconnected: the host must
  // not think a referee is watching. Showing the page again reconnects.
  function scheduleRetry() {
    if (replaced || document.hidden) return;
    clearTimeout(retryTimer);
    retryTimer = setTimeout(connect, Math.min(3000, 400 * Math.pow(2, retries++)));
  }

  function send(msg) {
    if (!ws || ws.readyState !== 1) return false;
    try { ws.send(JSON.stringify(msg)); return true; } catch (e) { return false; }
  }

  // Ping every second; a host that has gone quiet for 4 s is treated as lost
  // so the page reconnects instead of showing a frozen card.
  setInterval(function () {
    if (!ws || ws.readyState !== 1 || document.hidden) return;
    if (Date.now() - lastHeard > 4000) { ws.close(); return; }
    send({ type: 'ping', seq: ++pingSeq });
  }, 1000);

  document.addEventListener('visibilitychange', function () {
    if (document.hidden) {
      send({ type: 'away' });
    } else if (!replaced) {
      if (ws && ws.readyState === 1) send({ type: 'hello', v: PROTOCOL });
      else { retries = 0; connect(); }
    }
  });

  function onMessage(msg) {
    switch (msg.type) {
      case 'state':
        state = msg;
        receivedAt = performance.now();
        ended = null;
        hostAway = !!msg.hostAway;
        setLive(true);
        render(false);
        break;
      case 'result':
        var what = pending[msg.id];
        delete pending[msg.id];
        if (!msg.accepted) toast(REASONS[msg.reason] || 'The host didn’t accept that.', true);
        else if (what === 'buzz') toast('Buzz! −1 point', false);
        render(true);
        break;
      case 'ended':
        ended = msg.reason === 'classic' ? 'classic' : 'over';
        pending = {};
        render(true);
        break;
      case 'hostAway':
        hostAway = true;
        render(true);
        break;
      case 'replaced':
        replaced = true;
        break;
      case 'reload':
        location.reload();
        break;
    }
  }

  function setLive(on) {
    live = on;
    conn.className = 'pill' + (on ? ' live' : (state && !ended ? ' lost' : ''));
    conn.textContent = on ? 'Connected' : (ended ? 'Waiting for host' : (state ? 'Reconnecting…' : 'Connecting…'));
    if (!on) renderedKey = null;
    if (!on && state) render(true);
  }

  // ----------------------------------------------------------------- actions
  function act(action, term) {
    if (!live || !state) return;
    var id = Math.random().toString(36).slice(2, 10) + Date.now().toString(36);
    var msg = {
      type: 'action', id: id, action: action,
      turnId: state.turnId, cardId: state.cardId, cardInstanceId: state.cardInstanceId,
      stateVersion: state.stateVersion
    };
    if (typeof term === 'number') msg.term = term;
    if (!send(msg)) { toast('Not connected. Reconnecting…', true); return; }
    pending[id] = action;
    if (navigator.vibrate) { try { navigator.vibrate(action === 'buzz' ? 80 : 25); } catch (e) { /* unsupported */ } }
  }

  // --------------------------------------------------------------- rendering
  function el(tag, cls, text) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text !== undefined && text !== null) n.textContent = text;
    return n;
  }
  function add(parent) {
    for (var i = 1; i < arguments.length; i++) if (arguments[i]) parent.appendChild(arguments[i]);
    return parent;
  }
  function button(cls, text, onClick, disabled, label) {
    var b = el('button', cls, text);
    b.type = 'button';
    b.disabled = !!disabled;
    if (label) b.setAttribute('aria-label', label);
    b.addEventListener('click', onClick);
    return b;
  }
  function shape(index) {
    var i = Math.max(0, Math.min(5, index | 0));
    var span = el('span');
    span.innerHTML = '<svg viewBox="0 0 20 20" aria-hidden="true" fill="' + TEAM_COLORS[i] + '">' + TEAM_SHAPES[i] + '</svg>';
    return span.firstChild;
  }
  function teamBadge(team) {
    var t = el('span', 'team');
    t.style.color = TEAM_COLORS[Math.max(0, Math.min(5, team.paletteIndex | 0))];
    return add(t, shape(team.paletteIndex), el('span', null, team.name));
  }
  function scoreStrip(s) {
    var wrap = el('div', 'scores');
    for (var i = 0; i < s.teams.length; i++) {
      var chip = el('span', 'score' + (i === s.teamIndex ? ' active' : ''));
      add(chip, shape(s.teams[i].paletteIndex), el('span', null, s.teams[i].name), el('b', null, String(s.scores[i])));
      wrap.appendChild(chip);
    }
    return wrap;
  }
  function center(icon, title, text) {
    var c = el('section', 'center');
    return add(c, icon ? el('div', 'big-icon', icon) : null, el('h1', null, title), text ? el('p', 'muted', text) : null);
  }

  function remaining() {
    if (!state) return 0;
    if (state.paused || state.phase !== 'playing') return state.remainingMs;
    return Math.max(0, state.remainingMs - (performance.now() - receivedAt));
  }

  function controlsOn() {
    return live && !hostAway && state && state.phase === 'playing' && !state.paused && remaining() > 0 && !!state.cardId;
  }

  // Re-render when what is shown changes, not on every clock resync, so taps
  // never land on a button that is being replaced.
  function render(force) {
    var s = state;
    var key = JSON.stringify([
      s && s.stateVersion, s && s.paused, s && s.correctionRequested, s && s.phase,
      live, replaced, ended, hostAway, Object.keys(pending).length > 0
    ]);
    if (!force && key === renderedKey) { tickClock(); return; }
    renderedKey = key;

    document.body.className = s ? s.game : '';
    gameEl.textContent = 'Referee' + (s ? ' · ' + (GAMES[s.game] || '') : '');
    renderBanner();

    var next;
    if (replaced) {
      next = center('↔', 'Refereeing on another device',
        'Another phone or tab opened the referee page.');
      next.appendChild(button('btn primary', 'Referee from this phone', function () {
        replaced = false; retries = 0; connect();
      }));
    } else if (ended === 'classic') {
      next = center('📱', 'Back to one phone', 'The host switched to Classic play. This page reconnects if they host a referee again.');
    } else if (!s) {
      next = add(el('section', 'center'), el('div', 'spinner'), el('h1', null, 'Connecting to the host phone…'),
        el('p', 'muted', 'Stay on the same Wi-Fi or hotspot as the host.'));
    } else if (s.phase === 'gameResults' || ended === 'over') {
      next = finalView(s);
    } else if (s.phase === 'playing') {
      next = s.game === 'sprint' ? sprintView(s) : tabuuView(s);
    } else if (s.phase === 'turnReview' || s.phase === 'turnResults') {
      next = reviewView(s);
    } else {
      next = readyView(s);
    }
    view.replaceChildren ? view.replaceChildren(next) : (view.innerHTML = '', view.appendChild(next));
    tickClock();
  }

  function renderBanner() {
    var text = null;
    if (!live && state && !replaced && !ended) text = 'Lost the host phone. Reconnecting… The host’s turn is paused.';
    else if (hostAway && state && !ended) text = 'The host phone left Game Night. Waiting for it to come back.';
    banner.textContent = text || '';
    banner.className = text ? 'banner' : 'banner hidden';
  }

  function readyView(s) {
    var c = el('section', 'center');
    var team = s.teams[s.teamIndex];
    add(c,
      el('p', 'small', 'Round ' + s.round + ' of ' + s.rounds),
      el('h1', null, 'Up next'),
      teamBadge(team),
      el('p', 'muted', 'The card stays hidden until the host starts the clock.'),
      scoreStrip(s));
    return c;
  }

  function clockRow(s) {
    var row = el('div', 'clock');
    var bar = el('div', 'bar');
    bar.appendChild(el('i'));
    bar.setAttribute('aria-hidden', 'true');
    add(row, bar, el('span', 'secs'));
    return row;
  }

  function tickClock() {
    var s = state;
    var bar = view.querySelector('.bar > i'), secs = view.querySelector('.secs');
    var ms = remaining();
    document.body.classList.toggle('warm', !!(s && s.phase === 'playing' && ms > 0 && ms <= 5000));
    if (!bar || !secs || !s) return;
    var frac = s.durationMs > 0 ? Math.max(0, Math.min(1, ms / s.durationMs)) : 0;
    bar.style.transform = 'scaleX(' + frac + ')';
    secs.textContent = Math.ceil(ms / 1000) + 's';
    secs.className = 'secs' + (ms <= 5000 ? ' low' : '');
    // The clock reaching zero disables the controls before the host says so.
    var on = controlsOn();
    var buttons = view.querySelectorAll('[data-live]');
    for (var i = 0; i < buttons.length; i++) {
      if (!on) buttons[i].disabled = true;
    }
  }

  function playingFrame(s, body) {
    var wrap = el('section');
    wrap.style.cssText = 'display:flex;flex-direction:column;flex:1;min-height:0';
    add(wrap, teamBadge(s.teams[s.teamIndex]), clockRow(s),
      s.paused ? el('div', 'pill paused', 'Host paused the turn') : null,
      body);
    return wrap;
  }

  function sprintView(s) {
    if (!s.card) return center(null, 'Waiting for the card…');
    var on = controlsOn();
    var list = el('div', 'terms');
    s.card.terms.forEach(function (term, i) {
      var marked = s.marked.indexOf(i) >= 0, disq = s.disqualified.indexOf(i) >= 0;
      var row = el('div', 'term' + (marked ? ' marked' : '') + (disq ? ' disq' : ''));
      var words = add(el('div', 'words'), el('div', 'text', term.text), term.context ? el('div', 'ctx', term.context) : null);
      var yes = button(marked ? 'on' : '', '✓', function () { act(marked ? 'mark_term_pending' : 'mark_term_correct', i); },
        !on, (marked ? 'Undo correct: ' : 'Correct: ') + term.text);
      var no = button('no' + (disq ? ' on' : ''), disq ? '↺' : '✕', function () { act(disq ? 'mark_term_pending' : 'disqualify_term', i); },
        !on, (disq ? 'Reinstate: ' : 'Disqualify: ') + term.text);
      yes.setAttribute('data-live', '');
      no.setAttribute('data-live', '');
      yes.setAttribute('aria-pressed', marked ? 'true' : 'false');
      no.setAttribute('aria-pressed', disq ? 'true' : 'false');
      add(row, words, add(el('div', 'acts'), yes, no));
      list.appendChild(row);
    });
    var wrap = playingFrame(s, list);
    wrap.appendChild(el('p', 'small hint', '✓ when the team says it · ✕ to disqualify a term'));
    return wrap;
  }

  function tabuuView(s) {
    if (!s.card) return center(null, 'Waiting for the card…');
    var card = el('div', 'card');
    var clues = el('ul');
    s.card.clues.forEach(function (c) { clues.appendChild(el('li', null, c)); });
    add(card, el('div', 'label', 'Get them to say'), el('div', 'target', s.card.target),
      el('div', 'label', 'Don’t say'), clues);
    var buzz = button('buzz', 'BUZZ', function () {
      var now = Date.now();
      if (now < buzzLockUntil) return;
      buzzLockUntil = now + 350;
      act('buzz');
    }, !controlsOn(), 'Buzz: a forbidden word was said');
    buzz.setAttribute('data-live', '');
    var wrap = playingFrame(s, add(el('div', 'grow'), card));
    add(wrap, buzz, el('p', 'small hint', 'Tap when a forbidden word is said · −1 point'));
    return wrap;
  }

  function reviewView(s) {
    var r = s.review;
    var wrap = el('section', 'review');
    if (!r) return center('⏱', 'Turn finished');
    var awaiting = s.phase === 'turnReview';
    var pts = el('div', 'points' + (r.points < 0 ? ' neg' : ''), (r.points >= 0 ? '+' : '−') + Math.abs(r.points));
    add(wrap,
      el('h1', null, awaiting ? 'Turn review' : 'Turn confirmed'),
      teamBadge(s.teams[s.teamIndex]),
      pts,
      el('p', 'summary', s.game === 'sprint'
        ? r.correct + ' correct · ' + r.disqualified + ' disqualified · ' + r.passed + ' unanswered'
        : r.correct + ' got · ' + r.passed + ' passed · ' + r.buzzed + ' buzzed'));
    var on = live && !hostAway && awaiting;
    if (awaiting && !s.correctionRequested) {
      wrap.appendChild(button('btn outline', 'Request a correction', function () { act('request_correction'); },
        !on || Object.keys(pending).length > 0));
    } else if (awaiting) {
      wrap.appendChild(el('div', 'pill flag', 'Correction requested'));
      if (s.game === 'sprint' && s.card) {
        s.card.terms.forEach(function (term, i) {
          var outcome = s.marked.indexOf(i) >= 0 ? 'correct' : (s.disqualified.indexOf(i) >= 0 ? 'disqualified' : 'pass');
          wrap.appendChild(fixRow(term.text, outcome, [
            ['Correct', 'correct', 'review_term_correct'],
            ['Disqualify', 'disqualified', 'review_term_disqualified'],
            ['Unanswered', 'pass', 'review_term_pending']
          ], i, on));
        });
      } else if (s.game === 'forbidden') {
        r.events.forEach(function (event, i) {
          wrap.appendChild(fixRow(event.label, event.outcome, [
            ['Got it', 'correct', 'review_tabuu_correct'],
            ['Pass', 'pass', 'review_tabuu_pass'],
            ['Buzz', 'violation', 'review_tabuu_buzz']
          ], i, on));
        });
      }
    }
    wrap.appendChild(el('p', 'small hint', awaiting
      ? 'The host checks the result and confirms the score.'
      : 'Waiting for the next turn.'));
    wrap.appendChild(scoreStrip(s));
    return wrap;
  }

  function fixRow(name, outcome, options, index, on) {
    var row = add(el('div', 'fix'), el('div', 'name', name));
    var choices = el('div', 'choices');
    options.forEach(function (o) {
      var bad = o[1] === 'disqualified' || o[1] === 'violation';
      var b = button(o[1] === outcome ? 'on' + (bad ? ' bad' : '') : '', o[0], function () {
        if (o[1] !== outcome) act(o[2], index);
      }, !on, o[0] + ': ' + name);
      b.setAttribute('aria-pressed', o[1] === outcome ? 'true' : 'false');
      choices.appendChild(b);
    });
    return add(row, choices);
  }

  function finalView(s) {
    var best = Math.max.apply(null, s.scores);
    var winners = s.teams.filter(function (_, i) { return s.scores[i] === best; });
    var c = el('section', 'center');
    add(c,
      el('div', 'big-icon', '🏆'),
      el('h1', null, 'Game over'),
      winners.length === 1 ? teamBadge(winners[0]) : el('p', 'muted', 'It’s a tie!'),
      scoreStrip(Object.assign({}, s, { teamIndex: -1 })),
      el('p', 'small', 'Keep this page open: it picks up the host’s next referee game.'));
    return c;
  }

  // ------------------------------------------------------------------- toast
  var toastTimer = null;
  function toast(text, bad) {
    toastEl.textContent = text;
    toastEl.className = 'toast show' + (bad ? ' bad' : '');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { toastEl.className = 'toast' + (bad ? ' bad' : ''); }, 1800);
  }

  setInterval(function () { if (state && state.phase === 'playing') tickClock(); }, 100);
  connect();
})();
