// Quest board runtime: baked map art + route JSON -> stops, team pins and animation.
// Adapted from quest-illustrated/board/board.js (same look: stepping stones,
// milestone badges, floating map pins, hop/landing animation). Changes for Game Night:
//  - can be re-initialised for a new map or a new game (reset)
//  - pins carry the team's letter (A, B, ...) so teams never rely on colour alone
//  - celebrate(): winners march to the destination, then fireworks
//  - plain ES2015 and feature-guarded Web Animations for smart-TV browsers
(function () {
  'use strict';
  var NS = 'http://www.w3.org/2000/svg';
  var COLORS = ['#2bb3a8', '#5cc8ff', '#ff7ab6', '#b4e33d', '#b89cff', '#c9a27e'];

  function el(tag, attrs, parent) {
    var e = document.createElementNS(NS, tag);
    if (attrs) for (var k in attrs) e.setAttribute(k, attrs[k]);
    if (parent) parent.appendChild(e);
    return e;
  }
  // Web Animations where available; otherwise just finish after the duration.
  function anim(node, frames, opts, done) {
    if (node.animate) {
      try {
        var a = node.animate(frames, opts);
        if (done) a.onfinish = done;
        return;
      } catch (e) { /* fall through */ }
    }
    if (done) setTimeout(done, opts.duration || 0);
  }
  var reduced = !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);

  var gen = 0; // bumped by init(): animations from an older board stop
  var state, pos, pinned, queue, route, stops, svg, layers, badges, staticBoxes, tokens, idleWaiters, finishGlow;

  function clear() {
    state = { stopCount: 30, scoreAtFinish: 30, teams: [], activeTeamId: null };
    gen++;
    pos = {}; pinned = {}; queue = []; badges = []; staticBoxes = []; tokens = {}; idleWaiters = [];
    finishGlow = null;
  }
  clear();

  function injectCss() {
    if (document.getElementById('mk-css')) return;
    var s = document.createElement('style');
    s.id = 'mk-css';
    s.textContent = '.mk-float{animation:mkBob 1.9s ease-in-out infinite;transform-box:view-box}' +
      '.mk-shadow{animation:mkShadow 1.9s ease-in-out infinite;transform-box:fill-box;transform-origin:center}' +
      '.pawn .body{transform-box:fill-box;transform-origin:50% 100%}' +
      '@keyframes mkBob{0%,100%{transform:translateY(-4px)}50%{transform:translateY(-14px)}}' +
      '@keyframes mkShadow{0%,100%{transform:scale(1);opacity:.42}50%{transform:scale(.7);opacity:.24}}' +
      '.pawn.active .body{filter:drop-shadow(0 0 6px #fff7c2) drop-shadow(0 0 3px #fff7c2)}' +
      '.mnum{font-family:Cinzel,Georgia,serif;font-weight:700;font-size:19px;fill:#fff8e6}' +
      '.ban{font-family:Cinzel,Georgia,serif;font-weight:700;font-size:17px;fill:#fff8e6;letter-spacing:2px}' +
      '.mbadge{transition:transform .35s ease-out}' +
      '.finish-glow{animation:glow 2.2s ease-in-out infinite;transform-box:fill-box;transform-origin:center}' +
      '@keyframes glow{0%,100%{opacity:.25;transform:scale(.9)}50%{opacity:.75;transform:scale(1.25)}}' +
      '@media (prefers-reduced-motion: reduce){.mk-float,.mk-shadow,.finish-glow{animation:none}}';
    document.head.appendChild(s);
  }

  // cfg: { route, svg } — (re)builds the board for a map. Teams are cleared.
  function init(cfg) {
    injectCss();
    clear();
    route = cfg.route;
    svg = cfg.svg;
    while (svg.firstChild) svg.removeChild(svg.firstChild);
    svg.setAttribute('viewBox', '0 0 ' + (route.width || 1920) + ' ' + (route.height || 1080));
    layers = { glow: el('g', {}, svg), trail: el('g', {}, svg), stops: el('g', {}, svg), tokens: el('g', {}, svg), fx: el('g', {}, svg) };
    state.stopCount = cfg.stopCount || 30;
    state.scoreAtFinish = state.stopCount;
    buildStops();
  }

  // ------------------------------------------------------------------ geometry
  function along(sFrac) {
    // point on the actual road curve at fraction of total length
    var P = route.polyline, total = P[P.length - 1][2], s = sFrac * total;
    var lo = 0, hi = P.length - 1;
    while (hi - lo > 1) { var m = (lo + hi) >> 1; if (P[m][2] < s) lo = m; else hi = m; }
    var a = P[lo], b = P[hi], t = (s - a[2]) / ((b[2] - a[2]) || 1);
    return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
  }
  function kAt(i) { return (stops[i] && stops[i].k) || 1; }
  function scaleAt(i) { return 1.15 * Math.max(0.8, Math.min(1.15, kAt(i))); }

  // ------------------------------------------------------------------ stops
  function buildStops() {
    while (layers.stops.firstChild) layers.stops.removeChild(layers.stops.firstChild);
    while (layers.glow.firstChild) layers.glow.removeChild(layers.glow.firstChild);
    stops = route.stops[String(state.stopCount)];
    if (!stops) { state.stopCount = 30; stops = route.stops['30']; }
    var pano = route.view === 'panorama';
    var n = stops.length - 1;
    badges = [];
    var ry = pano ? 0.62 : 0.78;
    // fixed obstacles for badges: the baked labels (route.avoid) and every stone
    staticBoxes = (route.avoid || []).map(function (b) { return { x0: b[0], y0: b[1], x1: b[2], y1: b[3], w: 0.7 }; })
      .concat(stops.map(function (st, i) { var r = 13 * scaleAt(i); return { x0: st.x - r, x1: st.x + r, y0: st.y - r * ry, y1: st.y + r * ry, w: 0.5 }; }));
    stops.forEach(function (st, i) {
      var k = scaleAt(i);
      var isMile = i > 0 && i < n && i % 10 === 0;
      var r = (isMile ? 15 : 12) * k;
      // stepping stone: soft contact shadow, a darker rim (the stone's side) and a lit top face
      var g = el('g', { transform: 'translate(' + st.x + ' ' + st.y + ')' }, layers.stops);
      el('ellipse', { cx: 1.5 * k, cy: 3.2 * k, rx: r + 2.5 * k, ry: (r + 2.5 * k) * ry, fill: '#1d1626', opacity: 0.3 }, g);
      el('ellipse', { cy: 1.8 * k, rx: r, ry: r * ry, fill: isMile ? '#b98f3c' : '#a8977d', stroke: '#3b2b25', 'stroke-width': 1.7 * k }, g);
      el('ellipse', { cy: -0.6 * k, rx: r - 1.4 * k, ry: (r - 1.4 * k) * ry, fill: isMile ? '#ffe9a8' : '#fbf4e2' }, g);
      el('ellipse', { cx: -r * 0.28, cy: -r * ry * 0.3, rx: r * 0.42, ry: r * ry * 0.3, fill: '#fff', opacity: 0.55 }, g);
      if (isMile) {
        // badge: a numbered disc on a short stem; placement chosen in layout() so pins never hide it
        var bg = el('g', { 'class': 'mbadge' }, layers.stops);
        var stem = el('line', { x1: 0, y1: 0, x2: 0, y2: 0, stroke: '#3b2b25', 'stroke-width': 2.6 * k, 'stroke-linecap': 'round' }, bg);
        var disc = el('g', {}, bg);
        el('circle', { r: 16 * k, fill: '#3b2b25', stroke: '#fbf4e2', 'stroke-width': 2.6 * k }, disc);
        var t = el('text', { y: 6.8 * k, 'text-anchor': 'middle', 'class': 'mnum', style: 'font-size:' + (19 * k).toFixed(1) + 'px' }, disc);
        t.textContent = i;
        badges.push({ i: i, st: st, k: k, r: r, ry: ry, bg: bg, stem: stem, disc: disc, at: -1 });
      }
    });
    placeBadges([]);
    // start + finish markers
    var s0 = stops[0], sN = stops[n];
    banner(s0.x - 6, s0.y + 34 * scaleAt(0), 'START', scaleAt(0));
    finishGlow = el('ellipse', { cx: sN.x, cy: sN.y, rx: 34, ry: 22, fill: '#fff3b0', 'class': 'finish-glow' }, layers.glow);
    var f = el('g', { transform: 'translate(' + sN.x + ' ' + sN.y + ')' }, layers.stops);
    el('ellipse', { rx: 22, ry: 22 * 0.65, fill: '#f2c94c', stroke: '#3b2b25', 'stroke-width': 2.2 }, f);
    el('ellipse', { rx: 14, ry: 14 * 0.65, fill: 'none', stroke: '#3b2b25', 'stroke-width': 1.2, opacity: 0.7 }, f);
    var star = el('path', { d: starPath(0, -1, 9, 4), fill: '#fff8dc', stroke: '#3b2b25', 'stroke-width': 1.2 }, f);
    star.setAttribute('transform', 'scale(1 0.8)');
  }
  // Milestone badges sit above their stone by default. If a resting pin would cover that spot,
  // the badge moves to the first free side: below, then left or right, then the diagonals.
  var BADGE_SPOTS = [[0, -1], [0, 1], [-1, 0], [1, 0], [-0.8, 0.75], [0.8, 0.75], [-0.8, -0.8], [0.8, -0.8]];
  function placeBadges(boxes) {
    badges.forEach(function (b) {
      var R = 16 * b.k, d = b.r + R + 8 * b.k;
      var best = null, bestHit = Infinity;
      BADGE_SPOTS.forEach(function (spot, j) {
        var ux = spot[0], uy = spot[1];
        var dx = ux * d, dy = uy * (uy < 0 ? d + 4 * b.k : d * 0.85);
        var cx = b.st.x + dx, cy = b.st.y + dy;
        var hit = 0;
        var add = function (q, wgt) { var ox = Math.min(cx + R, q.x1) - Math.max(cx - R, q.x0), oy = Math.min(cy + R, q.y1) - Math.max(cy - R, q.y0); if (ox > 0 && oy > 0) hit += ox * oy * wgt; };
        boxes.forEach(function (q) { add(q, 1); });
        staticBoxes.forEach(function (q) { add(q, q.w); });
        if (hit + j * 0.01 < bestHit) { bestHit = hit + j * 0.01; best = [dx, dy, j]; }
      });
      if (best[2] === b.at) return;
      b.at = best[2];
      var dx = best[0], dy = best[1], L = Math.sqrt(dx * dx + dy * dy) || 1;
      b.bg.setAttribute('transform', 'translate(' + b.st.x + ' ' + b.st.y + ')');
      b.stem.setAttribute('x1', ((dx / L) * b.r * 0.9).toFixed(1)); b.stem.setAttribute('y1', ((dy / L) * b.r * b.ry * 0.9).toFixed(1));
      b.stem.setAttribute('x2', (dx - (dx / L) * 14 * b.k).toFixed(1)); b.stem.setAttribute('y2', (dy - (dy / L) * 14 * b.k).toFixed(1));
      b.disc.setAttribute('transform', 'translate(' + dx.toFixed(1) + ' ' + dy.toFixed(1) + ')');
    });
  }
  function banner(x, y, text, k) {
    var g = el('g', { transform: 'translate(' + x + ' ' + y + ') scale(' + k + ')' }, layers.stops);
    el('path', { d: 'M-44 -13 h88 l-8 13 l8 13 h-88 l8 -13z', fill: '#c83f38', stroke: '#3b2b25', 'stroke-width': 2 }, g);
    var t = el('text', { y: 6, 'text-anchor': 'middle', 'class': 'ban' }, g);
    t.textContent = text;
  }
  function poly(cx, cy, n, R, rot, r2) {
    var d = '';
    var count = r2 ? n * 2 : n;
    for (var i = 0; i < count; i++) {
      var a = rot + (i * Math.PI * 2) / count, rr = r2 && i % 2 ? r2 : R;
      d += (i ? 'L' : 'M') + (cx + Math.cos(a) * rr).toFixed(1) + ' ' + (cy + Math.sin(a) * rr).toFixed(1);
    }
    return d + 'Z';
  }
  function starPath(cx, cy, R, r) { return poly(cx, cy, 5, R, -Math.PI / 2, r); }

  // The team's shape from the app's palette (circle, triangle, square, diamond, hex, star).
  function shapePath(shape, cx, cy, s) {
    switch (shape) {
      case 'triangle': return poly(cx, cy + s * 0.12, 3, s * 1.12, -Math.PI / 2);
      case 'square': return poly(cx, cy, 4, s * 1.05, Math.PI / 4);
      case 'diamond': return poly(cx, cy, 4, s * 1.15, -Math.PI / 2);
      case 'hex': return poly(cx, cy, 6, s * 1.02, 0);
      case 'star': return poly(cx, cy, 5, s * 1.2, -Math.PI / 2, s * 0.52);
      default: return 'M' + (cx - s) + ' ' + cy + 'a' + s + ' ' + s + ' 0 1 0 ' + 2 * s + ' 0a' + s + ' ' + s + ' 0 1 0 ' + -2 * s + ' 0Z';
    }
  }

  // ------------------------------------------------------------------ tokens
  // Floating map-pin marker: hovers and bobs above its stop over a breathing ground shadow.
  var PIN = 'M0 -10 C-6 -18 -20.5 -26 -20.5 -44 A20.5 20.5 0 1 1 20.5 -44 C20.5 -26 6 -18 0 -10 Z';
  function pawn(team, idx) {
    var g = el('g', { 'class': 'pawn' }, layers.tokens);
    var c = team.color || COLORS[idx % 6];
    var delay = -(idx * 0.37).toFixed(2) + 's';
    var shadow = el('ellipse', { rx: 15, ry: 5.5, fill: '#1d1626', opacity: 0.4, 'class': 'mk-shadow' }, g);
    shadow.style.animationDelay = delay;
    var float = el('g', { 'class': 'mk-float' }, g);
    float.style.animationDelay = delay;
    var body = el('g', { 'class': 'body' }, float);
    el('path', { d: PIN, fill: '#1f1720', stroke: '#1f1720', 'stroke-width': 7, 'stroke-linejoin': 'round' }, body);
    el('path', { d: PIN, fill: c, stroke: '#fff', 'stroke-width': 3, 'stroke-linejoin': 'round' }, body);
    el('circle', { cx: 0, cy: -44, r: 14.5, fill: '#1f1720', opacity: 0.2 }, body);
    el('path', { d: 'M-13 -52 A14 14 0 0 1 -3 -59', fill: 'none', stroke: '#fff', 'stroke-width': 3.2, 'stroke-linecap': 'round', opacity: 0.75 }, body);
    if (team.letter) {
      var letter = el('text', { x: 0, y: -44, 'text-anchor': 'middle', 'dominant-baseline': 'central', 'font-family': 'Cinzel, Georgia, serif',
        'font-weight': 900, 'font-size': 21, fill: '#fff', stroke: '#1f1720', 'stroke-width': 3, 'stroke-linejoin': 'round', 'paint-order': 'stroke' }, body);
      letter.textContent = team.letter;
    } else {
      // An older app sends only the shape.
      el('path', { d: shapePath(team.shape, 0, -44, 8.5), fill: '#fff', stroke: '#1f1720', 'stroke-width': 2.4, 'stroke-linejoin': 'round' }, body);
    }
    var crown = el('path', { d: 'M-11 -69 L-11 -80 L-5.5 -74 L0 -82 L5.5 -74 L11 -80 L11 -69 Z', fill: '#f2c94c', stroke: '#1f1720', 'stroke-width': 1.8 }, body);
    crown.style.display = 'none';
    return { g: g, body: body, float: float, crown: crown, color: c, moving: false, walking: false, anim: null };
  }

  // formation offsets for teams sharing a stop (screen space, before scale)
  var FORM = {
    1: [[0, 0]], 2: [[-22, 0], [22, 0]], 3: [[-42, 2], [0, 5], [42, 2]],
    4: [[-22, 4], [22, 4], [-44, -24], [44, -24]], 5: [[-42, 4], [0, 6], [42, 4], [-21, -30], [21, -30]],
    6: [[-42, 4], [0, 6], [42, 4], [-42, -32], [0, -34], [42, -32]],
  };
  function posOf(id) { return pos[id] == null ? 0 : pos[id]; }

  function layout() {
    var groups = {};
    state.teams.forEach(function (t) { var p = Math.round(posOf(t.id)); (groups[p] = groups[p] || []).push(t); });
    var placed = [];
    state.teams.forEach(function (t) {
      var tk = tokens[t.id];
      var p = posOf(t.id);
      var moving = tk.moving && !!tk.anim; // no frame drawn yet: stay on the stone
      var x, y, k;
      if (moving) { x = tk.anim.x; y = tk.anim.y; k = tk.anim.k; }
      else {
        var grp = groups[Math.round(p)];
        var gi = grp.indexOf(t);
        var f = grp.length <= 6 ? FORM[grp.length][gi] : [Math.cos((gi / grp.length) * 6.283) * 30, Math.sin((gi / grp.length) * 6.283) * 14];
        var st = stops[Math.round(p)];
        k = scaleAt(Math.round(p));
        x = st.x + f[0] * k; y = st.y + f[1] * k;
      }
      tk.g.setAttribute('transform', 'translate(' + x.toFixed(1) + ' ' + y.toFixed(1) + ') scale(' + (k * (moving ? 1.12 : 1)).toFixed(3) + ')');
      placed.push({ y: y + (moving ? 1000 : 0), g: tk.g, box: moving ? null : { x0: x - 22 * k, x1: x + 22 * k, y0: y - 84 * k, y1: y - 6 * k } });
    });
    placed.sort(function (a, b) { return a.y - b.y; }).forEach(function (p) { layers.tokens.appendChild(p.g); });
    // keep milestone badges clear of resting pins (a hopping pin just passes over)
    placeBadges(placed.map(function (p) { return p.box; }).filter(Boolean));
    // leader crown + active highlight
    var best = Math.max.apply(null, state.teams.map(function (t) { return posOf(t.id); }).concat([0]));
    var leaders = state.teams.filter(function (x) { return Math.round(posOf(x.id)) === Math.round(best); }).length;
    state.teams.forEach(function (t) {
      var tk = tokens[t.id];
      tk.crown.style.display = best > 0 && leaders <= 2 && Math.round(posOf(t.id)) === Math.round(best) ? '' : 'none';
      var cls = 'pawn' + (t.id === state.activeTeamId ? ' active' : '');
      tk.g.setAttribute('class', cls);
    });
  }

  function stopFor(score) {
    return Math.max(0, Math.min(state.stopCount, Math.round((score / state.scoreAtFinish) * state.stopCount)));
  }
  function targetOf(t) { return pinned[t.id] != null ? pinned[t.id] : stopFor(t.score); }

  // snap: { stopCount, teams: [{id, name, color, shape, score}], activeTeamId }
  function applyState(snap, opt) {
    opt = opt || {};
    if (snap.stopCount && snap.stopCount !== state.stopCount) {
      state.stopCount = snap.stopCount; state.scoreAtFinish = snap.stopCount; buildStops();
    }
    if ('activeTeamId' in snap) state.activeTeamId = snap.activeTeamId;
    if (snap.teams) {
      // snapshots are authoritative: drop teams that are no longer present
      var keep = {};
      snap.teams.forEach(function (t) { keep[t.id] = true; });
      state.teams = state.teams.filter(function (t) {
        if (keep[t.id]) return true;
        layers.tokens.removeChild(tokens[t.id].g); delete tokens[t.id]; delete pos[t.id]; return false;
      });
      for (var i = queue.length - 1; i >= 0; i--) if (!keep[queue[i].id]) queue.splice(i, 1);
    }
    (snap.teams || []).forEach(function (t, idx) {
      if (!tokens[t.id]) { tokens[t.id] = pawn(t, idx); pos[t.id] = 0; state.teams.push(Object.assign({}, t)); }
      var st = state.teams.filter(function (x) { return x.id === t.id; })[0];
      Object.assign(st, t);
      var target = targetOf(st);
      // drop queued moves for this team; it walks straight to its latest target
      for (var j = queue.length - 1; j >= 0; j--) if (queue[j].id === t.id) queue.splice(j, 1);
      if ((opt.instant || reduced) && !tokens[t.id].walking) pos[t.id] = target;
      else if (target !== Math.round(posOf(t.id)) || tokens[t.id].walking) queue.push({ id: t.id, to: target });
    });
    layout();
    pump();
  }

  // ------------------------------------------------------------------ animation
  // Each team walks its own queue, so a burst of changes (a reconnect, the end
  // of the game) plays out at once instead of team after team.
  function walking() { for (var id in tokens) if (tokens[id].walking) return true; return false; }
  function pump() {
    for (var i = 0; i < queue.length;) {
      var mv = queue[i], tk = tokens[mv.id];
      if (!tk) { queue.splice(i, 1); continue; }
      if (tk.walking) { i++; continue; }
      queue.splice(i, 1);
      if (Math.round(posOf(mv.id)) !== mv.to) walk(mv, tk);
    }
    if (!queue.length && !walking()) { var w = idleWaiters; idleWaiters = []; w.forEach(function (f) { f(); }); }
  }
  function walk(mv, tk) {
    var g = gen;
    var from = Math.round(posOf(mv.id));
    var dir = mv.to > from ? 1 : -1;
    var cur = from;
    var n = state.stopCount;
    var steps = Math.abs(mv.to - from);
    // long walks (catching up after a reconnect, the victory march) hop faster
    var dur = Math.max(150, 300 - 12 * Math.max(0, steps - 4)) * (mv.victory ? 0.85 : 1);
    tk.walking = true;
    var step = function () {
      if (g !== gen) return;
      if (cur === mv.to) {
        tk.moving = false; tk.anim = null; pos[mv.id] = mv.to;
        layout(); land(tk, mv.to);
        setTimeout(function () { if (g !== gen) return; tk.walking = false; pump(); }, 250);
        return;
      }
      var nxt = cur + dir;
      var a0 = cur / n, a1 = nxt / n;
      var t0 = null;
      tk.moving = true;
      var frame = function (now) {
        if (g !== gen) return;
        if (t0 === null) t0 = now;
        var u = Math.min(1, (now - t0) / dur);
        var e = u < 0.5 ? 2 * u * u : 1 - Math.pow(-2 * u + 2, 2) / 2;
        var p = along(a0 + (a1 - a0) * e);
        var k = scaleAt(cur) + (scaleAt(nxt) - scaleAt(cur)) * e;
        tk.anim = { x: p[0], y: p[1] - Math.sin(Math.PI * u) * 30 * k, k: k };
        trail(p[0], p[1], tk.color, k);
        layout();
        if (u < 1) requestAnimationFrame(frame);
        else { cur = nxt; pos[mv.id] = cur; puff(p[0], p[1], k, 0.5); step(); }
      };
      requestAnimationFrame(frame);
    };
    step();
  }
  function trail(x, y, c, k) {
    var d = el('circle', { cx: x, cy: y, r: 7 * k, fill: c, opacity: 0.55 }, layers.trail);
    anim(d, [{ opacity: 0.55, transform: 'scale(1)' }, { opacity: 0, transform: 'scale(.4)' }], { duration: 1800, easing: 'ease-out' }, function () { d.remove ? d.remove() : d.parentNode.removeChild(d); });
    d.style.transformBox = 'fill-box'; d.style.transformOrigin = 'center';
  }
  function puff(x, y, k, strength) {
    strength = strength || 1;
    for (var i = 0; i < 6; i++) {
      (function (i) {
        var a = (i / 6) * Math.PI * 2;
        var c = el('circle', { cx: x, cy: y, r: 4 * k, fill: '#f6ecd2', opacity: 0.9 }, layers.fx);
        anim(c, [{ transform: 'translate(0px,0px)', opacity: 0.9 }, { transform: 'translate(' + Math.cos(a) * 18 * k * strength + 'px, ' + Math.sin(a) * 7 * k * strength + 'px)', opacity: 0 }], { duration: 520, easing: 'ease-out' }, function () { c.parentNode && c.parentNode.removeChild(c); });
      })(i);
    }
  }
  function land(tk, i) {
    var st = stops[i], k = scaleAt(i);
    puff(st.x, st.y, k, 1.4);
    var ring = el('ellipse', { cx: st.x, cy: st.y, rx: 10 * k, ry: 6 * k, fill: 'none', stroke: tk.color, 'stroke-width': 4 }, layers.fx);
    ring.style.transformBox = 'fill-box'; ring.style.transformOrigin = 'center';
    anim(ring, [{ transform: 'scale(1)', opacity: 1 }, { transform: 'scale(4.5)', opacity: 0 }], { duration: 900, easing: 'ease-out' }, function () { ring.parentNode && ring.parentNode.removeChild(ring); });
    anim(tk.body, [
      { transform: 'translateY(0) scale(1.22,0.78)', offset: 0 },
      { transform: 'translateY(-16px) scale(0.92,1.1)', offset: 0.28 },
      { transform: 'translateY(0) scale(1.12,0.88)', offset: 0.52 },
      { transform: 'translateY(-6px) scale(0.97,1.04)', offset: 0.72 },
      { transform: 'translateY(0) scale(1.04,0.96)', offset: 0.88 },
      { transform: 'translateY(0) scale(1,1)', offset: 1 },
    ], { duration: 760, easing: 'ease-out' });
  }

  // Winners walk the rest of the road; done() runs once everyone has arrived.
  function celebrate(ids, opt, done) {
    opt = opt || {};
    var n = state.stopCount;
    ids.forEach(function (id) {
      if (!tokens[id]) return;
      pinned[id] = n;
      for (var j = queue.length - 1; j >= 0; j--) if (queue[j].id === id) queue.splice(j, 1);
      if ((opt.instant || reduced) && !tokens[id].walking) pos[id] = n;
      else queue.push({ id: id, to: n, victory: true });
    });
    layout();
    if (done) idleWaiters.push(done);
    pump();
  }

  // Screen-space point of the destination (for the fireworks canvas), 0..1.
  function finishPoint() {
    var sN = stops[stops.length - 1];
    return { x: sN.x / (route.width || 1920), y: sN.y / (route.height || 1080) };
  }

  window.questBoard = {
    init: init,
    applyState: applyState,
    celebrate: celebrate,
    finishPoint: finishPoint,
    getState: function () { return JSON.parse(JSON.stringify(state)); },
    positions: function () { return Object.assign({}, pos); },
    idle: function () { return !walking() && !queue.length; },
  };
})();
