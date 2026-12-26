// The TV quest display engine (assets/quest/web) over both transports:
//  - HTTP long-polling, against a mock of the app's local display server;
//  - Google Cast, the built receiver page with a stand-in for the Cast
//    receiver SDK (cast_receiver/receiver.js does the transport).
// Runs without the Flutter web build: node serves the files directly.
import { test, expect, Page } from '@playwright/test';
import { createServer, IncomingMessage, Server, ServerResponse } from 'node:http';
import { readFile } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { extname, join, normalize } from 'node:path';

import type { AddressInfo } from 'node:net';

const app = join(__dirname, '..', '..');
const NS = 'urn:x-cast:com.gamenight.quest';
const CAF = 'https://www.gstatic.com/cast/sdk/libs/caf_receiver/v3/cast_receiver_framework.js';

test.use({ viewport: { width: 1280, height: 720 }, isMobile: false, hasTouch: false, deviceScaleFactor: 1 });

const types: Record<string, string> = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css',
  '.json': 'application/json', '.webp': 'image/webp', '.ttf': 'font/ttf',
};

function game(overrides: Record<string, unknown> = {}) {
  return {
    status: 'game', session: 's1', map: 'sprint', game: '30-Second Sprint', stops: 30,
    phase: 'playing', round: 1, rounds: 5, turnsPlayed: 0, totalTurns: 10, activeTeam: 't0',
    finished: false, endedEarly: false, winners: [],
    teams: [
      { id: 't0', name: 'Lions', color: '#2bb3a8', shape: 'circle', letter: 'A', score: 3 },
      { id: 't1', name: 'Eagles', color: '#ff7ab6', shape: 'triangle', letter: 'C', score: 1 },
    ],
    ...overrides,
  };
}

/** Static files plus an optional handler for dynamic paths. */
async function serve(root: string, dynamic?: (req: IncomingMessage, res: ServerResponse, path: string) => boolean) {
  const server = createServer(async (req, res) => {
    const path = decodeURIComponent(new URL(req.url!, 'http://x').pathname);
    if (dynamic && dynamic(req, res, path)) return;
    let file = normalize(join(root, path === '/' ? 'index.html' : path));
    if (path.startsWith('/maps/') && root.endsWith('web')) file = join(app, 'assets/quest', path);
    try {
      const body = await readFile(file);
      res.writeHead(200, { 'content-type': types[extname(file)] || 'application/octet-stream' }).end(body);
    } catch {
      res.writeHead(404).end();
    }
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  return { server, url: `http://127.0.0.1:${(server.address() as AddressInfo).port}/` };
}

/** A team with points per round; its score is their sum. */
function team(i: number, name: string, byRound: Array<number | null>) {
  const colors = ['#2bb3a8', '#5cc8ff', '#ff7ab6', '#b4e33d'];
  return { id: `t${i}`, name, color: colors[i], shape: 'circle', letter: 'ABCD'[i],
    score: byRound.reduce<number>((a, v) => a + (v ?? 0), 0), byRound };
}

const chips = (page: Page) => page.locator('#chips .chip .nm');
const status = (page: Page) => page.locator('#status .st-main');

test.describe('browser display (HTTP long-poll)', () => {
  let server: Server, url: string;
  let current: { rev: number; state: unknown } | { rev: -1; ended: true };
  let failing = false;
  const waiting: Array<() => void> = [];
  let polls = 0;

  function publish(next: typeof current) {
    current = next;
    waiting.splice(0).forEach((w) => w());
  }

  test.beforeAll(async () => {
    ({ server, url } = await serve(join(app, 'assets/quest/web'), (req, res, path) => {
      if (path !== '/api/state') return false;
      polls++;
      if (failing) { req.socket.destroy(); return true; }
      const rev = new URL(req.url!, 'http://x').searchParams.get('rev');
      const answer = () => {
        if (!res.writableEnded) res.writeHead(200, { 'content-type': 'application/json' }).end(JSON.stringify(current));
      };
      if (String(current.rev) === rev) {
        waiting.push(answer);
        setTimeout(answer, 1000);
      } else answer();
      return true;
    }));
  });
  test.afterAll(() => new Promise<void>((r) => server.close(() => r())));
  test.beforeEach(() => { failing = false; polls = 0; current = { rev: 1, state: { status: 'idle' } }; });

  test('follows setup and game progress live', async ({ page }) => {
    await page.goto(url);
    await expect(page.locator('#idle .idle-text')).toContainText('The map appears when the host sets up a game');

    publish({ rev: 2, state: { status: 'lobby', map: 'sprint', game: '30-Second Sprint' } });
    await expect(page.locator('#stage')).toBeVisible();
    await expect(page.locator('#bg')).toHaveClass(/ready/);
    await expect(status(page)).toHaveText('Get ready to set off…');

    publish({ rev: 3, state: game() });
    await expect(chips(page)).toHaveText(['Lions', 'Eagles']);
    await expect(status(page)).toHaveText('Now playing: Lions');
    await expect(page.locator('#chips .chip.active .nm')).toHaveText('Lions');
    // Teams are told apart by letter on their pins and chips, not by colour.
    await expect(page.locator('#ov .pawn text')).toHaveText(['A', 'C']);
    await expect(page.locator('#chips .chip svg text')).toHaveText(['A', 'C']);
    await page.screenshot({ path: 'test-results/quest-letters.png' });

    publish({ rev: 4, state: game({ phase: 'turnResults', lastTurn: { team: 't0', points: 2 },
      teams: [{ id: 't0', name: 'Lions', color: '#2bb3a8', shape: 'circle', letter: 'A', score: 5 }, { id: 't1', name: 'Eagles', color: '#ff7ab6', shape: 'triangle', letter: 'C', score: 1 }] }) });
    await expect(status(page)).toHaveText('Lions moves 2 steps');
    await expect(page.locator('#chips .chip .sc').first()).toHaveText('5');
  });

  test('shows the live Trivia question beside the map, and the answer only once revealed', async ({ page }) => {
    const options = ['Consent', 'Authority', 'License', 'Liberty'];
    const question = { number: 2, of: 5, category: 'Words', difficulty: 'Easy',
      question: 'What is freely given permission to take part in an activity called?', options };
    const trivia = (t: Record<string, unknown>) => game({ map: 'trivia', game: 'Trivia Challenge', trivia: { ...question, ...t } });
    const opts = page.locator('#quiz .qz-opt');

    publish({ rev: 1, state: trivia({ selected: null, revealed: false, remainingMs: 18000, totalMs: 20000, paused: false }) });
    await page.goto(url);
    await expect(page.locator('#quiz')).toBeVisible();
    await expect(page.locator('body')).toHaveClass(/quiz/);
    await expect(page.locator('#quiz .qz-q')).toHaveText(question.question);
    await expect(page.locator('#quiz .qz-num')).toHaveText('Question 2 of 5');
    await expect(page.locator('#quiz .qz-team')).toHaveText('Lions answering');
    await expect(opts.locator('.qz-text')).toHaveText(options);
    await expect(opts.locator('.qz-mark b')).toHaveText(['A', 'B', 'C', 'D']);
    await expect(page.locator('#quiz .qz-secs')).toHaveText(/^1[78]s$/);
    await expect(page.locator('#quiz .qz-opt.correct')).toHaveCount(0);
    // The map sits to the left of the panel, not under it.
    const map = (await page.locator('#stage').boundingBox())!, panel = (await page.locator('#quiz').boundingBox())!;
    expect(map.x + map.width).toBeLessThanOrEqual(panel.x);

    publish({ rev: 2, state: trivia({ selected: 2, revealed: false, remainingMs: 9000, totalMs: 20000, paused: false }) });
    await expect(opts.nth(2)).toHaveClass(/selected/);
    await expect(page.locator('#quiz .qz-result')).toBeEmpty();

    publish({ rev: 3, state: trivia({ selected: null, revealed: true, correct: 0, picked: 2, outcome: 'wrong',
      explanation: 'Consent means agreeing freely.' }) });
    await expect(opts.nth(0)).toHaveClass(/correct/);
    await expect(opts.nth(2)).toHaveClass(/wrong/);
    await expect(opts.nth(1)).toHaveClass(/other/);
    await expect(page.locator('#quiz .qz-result')).toHaveText('Not quite');
    await expect(page.locator('#quiz .qz-explain')).toHaveText('Consent means agreeing freely.');
    await expect(page.locator('#quiz .qz-clock')).toBeHidden();

    // The turn ends: the question goes and the map takes the whole screen again.
    publish({ rev: 4, state: game({ map: 'trivia', game: 'Trivia Challenge', phase: 'turnResults', lastTurn: { team: 't0', points: 1 } }) });
    await expect(page.locator('#quiz')).toBeHidden();
    await expect(page.locator('body')).not.toHaveClass(/quiz/);
  });

  test('shows the scoreboard the host picks, live, and switches back to the map', async ({ page }) => {
    const sb = page.locator('#sb');
    const names = page.locator('#sb .sb-row .sb-name');
    const scores = (o: Record<string, unknown> = {}) => game({
      view: 'scores', round: 2, turnsPlayed: 3, activeTeam: 't1',
      teams: [team(0, 'Lions', [3, 2, null]), team(1, 'Eagles', [1, 1, null]), team(2, 'Owls', [4, null, null])],
      rounds: 3, totalTurns: 9, ...o,
    });

    publish({ rev: 1, state: scores() });
    await page.goto(url);
    await expect(sb).toBeVisible();
    await expect(page.locator('#stage')).toHaveClass(/scores/);
    await expect(page.locator('#hud')).toBeHidden();
    // Ranked by score, with every round's points and the total.
    await expect(names).toHaveText(['Lions', 'Owls', 'Eagles']);
    await expect(page.locator('#sb .sb-medal')).toHaveText(['1', '2', '3']);
    await expect(page.locator('#sb .sb-row').first().locator('.sb-pt')).toHaveText(['3', '2', '']);
    await expect(page.locator('#sb .sb-num')).toHaveText(['5', '4', '2']);
    await expect(page.locator('#sb .sb-c-r')).toHaveText(['R1', 'R2', 'R3']);
    // Round 1 is complete: its best score is picked out.
    await expect(page.locator('#sb .sb-pt.best')).toHaveText(['4']);
    await expect(page.locator('#sb .sb-row.active .sb-name')).toHaveText('Eagles');
    await expect(page.locator('#sb .sb-row.active .sb-sub')).toHaveText('Now playing');
    await expect(page.locator('#sb .sb-row.active .sb-pt.live')).toHaveText('1');
    await expect(page.locator('#sb .sb-status')).toHaveText('BNow playing: Eagles');
    await expect(page.locator('#sb .sb-turns')).toHaveText('Turn 4 of 9');
    await expect(page.locator('#sb .sb-round-label')).toHaveText('Round 2 of 3');
    await page.screenshot({ path: 'test-results/quest-scoreboard.png' });

    // Eagles score 5 live and overtake everyone; the table re-ranks.
    publish({ rev: 2, state: scores({ teams: [team(0, 'Lions', [3, 2, null]), team(1, 'Eagles', [1, 5, null]), team(2, 'Owls', [4, null, null])] }) });
    await expect(names).toHaveText(['Eagles', 'Lions', 'Owls']);
    await expect(page.locator('#sb .sb-num').first()).toHaveText('6');
    await expect(page.locator('#sb .sb-row').first().locator('.sb-sub')).toHaveText('Now playing');
    await expect(page.locator('#sb .sb-row').nth(1).locator('.sb-sub')).toHaveText('1 point behind');

    // The turn's result, then the host switches the TV back to the map.
    publish({ rev: 3, state: scores({ phase: 'turnResults', turnsPlayed: 4, lastTurn: { team: 't1', points: 4 },
      teams: [team(0, 'Lions', [3, 2, null]), team(1, 'Eagles', [1, 4, null]), team(2, 'Owls', [4, null, null])] }) });
    await expect(page.locator('#sb .sb-status')).toHaveText('BEagles scores 4 points');
    await expect(page.locator('#sb .sb-delta.up')).toHaveText('+4');
    await expect(page.locator('#sb .sb-medal[data-tie="="]')).toHaveCount(2);
    publish({ rev: 4, state: scores({ view: 'map', phase: 'turnResults', turnsPlayed: 4, lastTurn: { team: 't1', points: 4 },
      teams: [team(0, 'Lions', [3, 2, null]), team(1, 'Eagles', [1, 4, null]), team(2, 'Owls', [4, null, null])] }) });
    await expect(sb).toBeHidden();
    await expect(chips(page)).toHaveText(['Lions', 'Eagles', 'Owls']);
    await expect(status(page)).toHaveText('Eagles moves 4 steps');
  });

  test('scoreboard: lobby, the Trivia question beside it, and the champions', async ({ page }) => {
    publish({ rev: 1, state: { status: 'lobby', view: 'scores', map: 'trivia', game: 'Trivia Challenge' } });
    await page.goto(url);
    await expect(page.locator('#sb .sb-ghost-note')).toHaveText('Teams line up here when the game starts');
    await expect(page.locator('#sb .sb-title')).toHaveText('Trivia Quest');

    const teams = [team(0, 'Lions', [1, 1]), team(1, 'Eagles', [0, 1])];
    publish({ rev: 2, state: game({ view: 'scores', map: 'trivia', game: 'Trivia Challenge', rounds: 2, round: 2, teams,
      trivia: { number: 1, of: 3, category: 'Words', difficulty: 'Easy', question: 'Q?', options: ['a', 'b', 'c', 'd'],
        selected: null, revealed: false, remainingMs: 9000, totalMs: 20000, paused: false } }) });
    await expect(page.locator('#sb .sb-ghost')).toHaveCount(0);
    await expect(page.locator('#quiz')).toBeVisible();
    await expect(page.locator('#sb .sb-row')).toHaveCount(2);
    const table = (await page.locator('#sb').boundingBox())!, panel = (await page.locator('#quiz').boundingBox())!;
    expect(table.x + table.width).toBeLessThanOrEqual(panel.x);

    publish({ rev: 3, state: game({ view: 'scores', map: 'trivia', game: 'Trivia Challenge', rounds: 2, round: 2, teams,
      phase: 'gameResults', finished: true, activeTeam: null, turnsPlayed: 4, totalTurns: 4, winners: ['t0'] }) });
    await expect(page.locator('#quiz')).toBeHidden();
    await expect(page.locator('#sb .sb-title')).toHaveText('Lions wins!');
    await expect(page.locator('#sb .sb-row.champ .sb-name')).toHaveText('Lions');
    await expect(page.locator('#sb .sb-row.champ .sb-sub')).toHaveText('Champions');
    await expect(page.locator('#sb .sb-turns')).toHaveText('All 4 turns played');
    await expect(page.locator('#win')).toBeHidden();
  });

  test('a screen can pin a view in its address', async ({ page }) => {
    publish({ rev: 1, state: game({ view: 'map', teams: [team(0, 'Lions', [2, null, null, null, null]), team(1, 'Eagles', [1, null, null, null, null])] }) });
    await page.goto(url + '?view=scores');
    await expect(page.locator('#sb .sb-name')).toHaveText(['Lions', 'Eagles']);
    await expect(page.locator('#hud')).toBeHidden();
    publish({ rev: 2, state: game({ view: 'scores' }) });
    await page.goto(url + '?view=map');
    await expect(chips(page)).toHaveText(['Lions', 'Eagles']);
    await expect(page.locator('#sb')).toBeHidden();
  });

  test('shows reconnecting while the phone is unreachable, then catches up', async ({ page }) => {
    publish({ rev: 1, state: game() });
    await page.goto(url);
    await expect(status(page)).toHaveText('Now playing: Lions');

    failing = true;
    publish({ rev: 2, state: game() }); // release the held poll so the next one fails
    await expect(page.locator('#conn')).toBeVisible({ timeout: 10_000 });
    // The last map stays on screen during the outage.
    await expect(page.locator('#stage')).toBeVisible();

    // The game moved on meanwhile; the display catches up on reconnect.
    current = { rev: 7, state: game({ activeTeam: 't1', turnsPlayed: 1 }) };
    failing = false;
    await expect(page.locator('#conn')).toBeHidden({ timeout: 10_000 });
    await expect(status(page)).toHaveText('Now playing: Eagles');
  });

  test('never puts a video on the TV page (it made TVs flicker)', async ({ page }) => {
    publish({ rev: 1, state: game() });
    await page.goto(url);
    await expect(status(page)).toHaveText('Now playing: Lions');
    await page.waitForTimeout(500);
    await expect(page.locator('video')).toHaveCount(0);
  });

  test('shows the ended screen when the host turns the display off', async ({ page }) => {
    publish({ rev: 1, state: game() });
    await page.goto(url);
    await expect(status(page)).toHaveText('Now playing: Lions');
    publish({ rev: -1, ended: true });
    await expect(page.locator('#idle .idle-text')).toContainText('The host ended the quest display');
    await expect(page.locator('#stage')).toBeHidden();
    publish({ rev: 9, state: game() }); // turned back on
    await expect(status(page)).toHaveText('Now playing: Lions', { timeout: 10_000 });
  });
});

// Stand-in for the Cast receiver SDK: records what receiver.js registers and
// lets the test play the platform (senders joining/leaving, messages).
const fakeCaf = `
(function () {
  var ctx = {
    custom: {}, listeners: {}, senders: [], sent: [], options: null, stopped: false,
    addCustomMessageListener: function (ns, fn) { this.custom[ns] = fn; },
    addEventListener: function (t, fn) { (this.listeners[t] = this.listeners[t] || []).push(fn); },
    getSenders: function () { return this.senders.slice(); },
    sendCustomMessage: function (ns, id, msg) { this.sent.push({ ns: ns, id: id, msg: msg }); },
    start: function (o) { this.options = o; },
    stop: function () { this.stopped = true; }
  };
  function fire(t, e) { (ctx.listeners[t] || []).forEach(function (fn) { fn(e); }); }
  window.cast = { framework: {
    system: { EventType: { SENDER_CONNECTED: 'senderconnected', SENDER_DISCONNECTED: 'senderdisconnected' },
              MessageType: { JSON: 'json' } },
    CastReceiverOptions: function () {},
    CastReceiverContext: { getInstance: function () { return ctx; } }
  } };
  window.fakeCast = {
    ctx: ctx,
    join: function (id) { ctx.senders.push({ id: id }); fire('senderconnected', { senderId: id }); },
    leave: function (id) { ctx.senders = ctx.senders.filter(function (s) { return s.id !== id; });
      fire('senderdisconnected', { senderId: id, reason: 'requested_by_sender' }); },
    send: function (data) { ctx.custom['${NS}']({ data: data, senderId: 'phone' }); }
  };
})();`;

test.describe('Google Cast receiver', () => {
  let server: Server, url: string, out: string;

  test.beforeAll(async () => {
    out = mkdtempSync(join(tmpdir(), 'cast-receiver-'));
    execFileSync('dart', ['run', 'tool/build_cast_receiver.dart', out], { cwd: app, shell: true, stdio: 'pipe' });
    ({ server, url } = await serve(out));
  });
  test.afterAll(async () => {
    await new Promise<void>((r) => server.close(() => r()));
    rmSync(out, { recursive: true, force: true });
  });

  async function open(page: Page) {
    let polled = 0;
    await page.route(CAF, (route) => route.fulfill({ contentType: 'text/javascript', body: fakeCaf }));
    await page.route('**/api/state**', (route) => { polled++; return route.abort(); });
    await page.goto(url);
    return () => polled;
  }
  const send = (page: Page, data: unknown) => page.evaluate((d) => (window as any).fakeCast.send(d), data);

  test('starts the Cast receiver and renders pushed state without polling', async ({ page }) => {
    const polled = await open(page);
    const options = await page.evaluate(() => (window as any).fakeCast.ctx.options);
    expect(options.customNamespaces).toEqual({ [NS]: 'json' });
    expect(options.disableIdleTimeout).toBe(true);
    expect(options.skipPlayersLoad).toBe(true);

    await page.evaluate(() => (window as any).fakeCast.join('phone'));
    const sent = await page.evaluate(() => (window as any).fakeCast.ctx.sent);
    expect(sent).toEqual([{ ns: NS, id: 'phone', msg: { type: 'sync' } }]);

    await send(page, { type: 'state', rev: 1, state: game() });
    await expect(chips(page)).toHaveText(['Lions', 'Eagles']);
    await expect(status(page)).toHaveText('Now playing: Lions');
    // A JSON string payload works too, and progress keeps flowing.
    await send(page, JSON.stringify({ type: 'state', rev: 2, state: game({ activeTeam: 't1' }) }));
    await expect(status(page)).toHaveText('Now playing: Eagles');
    // The receiver carries the scoreboard too.
    await send(page, { type: 'state', rev: 3, state: game({ view: 'scores', activeTeam: 't1',
      teams: [team(0, 'Lions', [3, null, null, null, null]), team(1, 'Eagles', [1, null, null, null, null])] }) });
    await expect(page.locator('#sb .sb-name')).toHaveText(['Lions', 'Eagles']);
    expect(polled()).toBe(0);
  });

  test('ignores malformed messages', async ({ page }) => {
    await open(page);
    await page.evaluate(() => (window as any).fakeCast.join('phone'));
    await send(page, { type: 'state', rev: 1, state: game() });
    await expect(status(page)).toHaveText('Now playing: Lions');
    for (const junk of ['{not json', null, 42, { type: 'state' }, { type: 'state', state: 'x' }, { type: 'card', text: 'secret' }]) {
      await send(page, junk);
    }
    await expect(status(page)).toHaveText('Now playing: Lions');
    await expect(page.locator('body')).not.toContainText('secret');
  });

  test('rides out a phone dropping off, then shows reconnecting, then recovers', async ({ page }) => {
    await page.clock.install();
    await open(page);
    await page.evaluate(() => (window as any).fakeCast.join('phone'));
    await send(page, { type: 'state', rev: 1, state: game() });
    await expect(status(page)).toHaveText('Now playing: Lions');

    // Short blip: no visible change.
    await page.evaluate(() => (window as any).fakeCast.leave('phone'));
    await page.clock.runFor(2000);
    await page.evaluate(() => (window as any).fakeCast.join('phone'));
    await page.clock.runFor(3000);
    await expect(page.locator('#conn')).toBeHidden();

    // Longer outage: the map stays, with a reconnecting note.
    await page.evaluate(() => (window as any).fakeCast.leave('phone'));
    await page.clock.runFor(4500);
    await expect(page.locator('#conn')).toBeVisible();
    await expect(page.locator('#stage')).toBeVisible();

    // The phone comes back (rejoins the same receiver) and catches up.
    await page.evaluate(() => (window as any).fakeCast.join('phone'));
    await expect(page.locator('#conn')).toBeHidden();
    await send(page, { type: 'state', rev: 1, state: game({ activeTeam: 't1', turnsPlayed: 1 }) });
    await expect(status(page)).toHaveText('Now playing: Eagles');
    expect(await page.evaluate(() => (window as any).fakeCast.ctx.stopped)).toBe(false);
  });

  test('closes itself after ten minutes without a phone', async ({ page }) => {
    await page.clock.install();
    await open(page);
    await page.evaluate(() => (window as any).fakeCast.join('phone'));
    await page.evaluate(() => (window as any).fakeCast.leave('phone'));
    await page.clock.runFor(4000 + 9 * 60_000);
    expect(await page.evaluate(() => (window as any).fakeCast.ctx.stopped)).toBe(false);
    await page.clock.runFor(61_000);
    expect(await page.evaluate(() => (window as any).fakeCast.ctx.stopped)).toBe(true);
  });

  test('shows the ended screen when the host stops casting', async ({ page }) => {
    await open(page);
    await page.evaluate(() => (window as any).fakeCast.join('phone'));
    await send(page, { type: 'state', rev: 1, state: game() });
    await expect(status(page)).toHaveText('Now playing: Lions');
    await send(page, { type: 'ended' });
    await expect(page.locator('#idle .idle-text')).toHaveText('The host stopped casting the quest map.');
  });
});
