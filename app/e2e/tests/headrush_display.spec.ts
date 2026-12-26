// The Head Rush arena on the TV page (assets/quest/web/headrush.js), driven by
// the same long-poll the app serves. Screens are saved to test-results/rush-*.
import { test, expect, Page } from '@playwright/test';
import { createServer, Server, ServerResponse } from 'node:http';
import { readFile } from 'node:fs/promises';
import { extname, join } from 'node:path';
import type { AddressInfo } from 'node:net';

const assets = join(__dirname, '..', '..', 'assets');
const types: Record<string, string> = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.webp': 'image/webp', '.ttf': 'font/ttf' };
test.use({ viewport: { width: 1920, height: 1080 }, isMobile: false, hasTouch: false, deviceScaleFactor: 1 });

let server: Server, url: string, down = false;
let current: { rev: number; state: unknown } = { rev: 1, state: { status: 'idle' } };
let waiting: Array<() => void> = [];
const publish = (state: unknown) => { current = { rev: current.rev + 1, state }; waiting.splice(0).forEach((w) => w()); };

test.beforeAll(async () => {
  server = createServer(async (req, res: ServerResponse) => {
    const u = new URL(req.url!, 'http://x');
    if (u.pathname === '/api/state') {
      if (down) { req.socket.destroy(); return; }
      const answer = () => { if (!res.writableEnded) res.writeHead(200, { 'content-type': 'application/json' }).end(JSON.stringify(current)); };
      if (String(current.rev) === u.searchParams.get('rev')) waiting.push(answer); else answer();
      return;
    }
    const p = u.pathname === '/' ? '/index.html' : u.pathname;
    const file = p.startsWith('/maps/') ? join(assets, 'quest', p) : p.startsWith('/fonts/') && !p.includes('Cinzel') ? join(assets, p) : join(assets, 'quest/web', p);
    try { res.writeHead(200, { 'content-type': types[extname(file)] || 'application/octet-stream' }).end(await readFile(file)); } catch { res.writeHead(404).end(); }
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  url = `http://127.0.0.1:${(server.address() as AddressInfo).port}/`;
});
test.afterAll(() => { server.closeAllConnections(); server.close(); });
test.beforeEach(() => { down = false; waiting = []; current = { rev: 1, state: { status: 'idle' } }; });

const names = ['Lions', 'The Loud Neighbours', 'Eagles', 'Chaos', 'Mazoe Crew', 'Aunties United'];
const colors = ['#2bb3a8', '#5cc8ff', '#ff7ab6', '#b4e33d', '#b89cff', '#c9a27e'];
function game(rush: Record<string, unknown> | null, o: Record<string, unknown> = {}, scores = [12, 9]) {
  const marks = String(rush?.marks ?? '');
  return {
    status: 'game', view: 'map', session: 's1', map: 'headrush', game: 'Head Rush', stops: 50, phase: 'playing', round: 2, rounds: 5,
    turnsPlayed: 2, totalTurns: 10, activeTeam: 't1', finished: false, endedEarly: false, winners: [],
    teams: scores.map((score, i) => ({ id: `t${i}`, name: names[i], color: colors[i], shape: 'circle', letter: 'ABCDEF'[i], score, byRound: [score - 4, 4, null, null, null] })),
    ...(rush ? { rush: { turn: 2, midTurn: true, totalMs: 60000, remainingMs: 42000, correct: marks.split('c').length - 1, skipped: marks.split('s').length - 1, marks, ...rush } } : {}),
    ...o,
  };
}
const shot = (page: Page, n: string) => page.screenshot({ path: `test-results/rush-${n}.png` });
/** Nothing in the arena may spill outside the screen or be cut mid-element. */
async function inFrame(page: Page) {
  const bad = await page.evaluate(() => {
    const out: string[] = [];
    document.querySelectorAll<HTMLElement>('#rush .hr-frame *').forEach((e) => {
      if (!(e instanceof HTMLElement)) return;
      const r = e.getBoundingClientRect();
      if (r.width && (r.left < -1 || r.top < -1 || r.right > innerWidth + 1 || r.bottom > innerHeight + 1)) out.push(e.className);
    });
    document.querySelectorAll<HTMLElement>('.hr-name-text, .hr-chip-name, .hr-row-name, .hr-word-text').forEach((e) => {
      if (e.scrollWidth > e.clientWidth + 1) out.push('cut: ' + e.className + ' ' + e.textContent);
    });
    const rail = document.querySelector('.hr-rail')!.getBoundingClientRect();
    if (rail.height) document.querySelectorAll<HTMLElement>('#rush .hr-scene > *').forEach((e) => {
      if (e.getBoundingClientRect().bottom > rail.top + 1) out.push('over rail: ' + e.className);
    });
    return out;
  });
  expect(bad).toEqual([]);
}

test('a whole turn: raise, count, play, results, then the pin walks the map', async ({ page }) => {
  publish(game({ stage: 'position', midTurn: false, remainingMs: 60000, marks: '' }));
  await page.goto(url);
  await expect(page.locator('#rush')).toBeVisible();
  await expect(page.locator('.hr-name-text')).toHaveText('The Loud Neighbours');
  await page.waitForTimeout(500); await shot(page, '1-position'); await inFrame(page);

  publish(game({ stage: 'countdown', midTurn: false, countdownMs: 2900, marks: '' }));
  await expect(page.locator('.hr-digit')).toHaveText('3');
  await page.waitForTimeout(500); await shot(page, '2-count');
  await expect(page.locator('.hr-digit')).toHaveText('1', { timeout: 3000 });

  publish(game({ stage: 'playing', marks: 'ccs', remainingMs: 42000 }));
  await expect(page.locator('.hr-tally.c .hr-num')).toHaveText('2');
  await expect(page.locator('.hr-tally.s .hr-num')).toHaveText('1');
  publish(game({ stage: 'playing', marks: 'ccsccc', remainingMs: 38000 }, {}, [12, 12]));
  await expect(page.locator('.hr-callout')).toHaveText('3 in a row!');
  await expect(page.locator('.hr-chase').first()).toHaveText('Level at the top. One more!');
  await expect(page.locator('.hr-mark')).toHaveCount(6);
  await page.waitForTimeout(600); await shot(page, '3-play'); await inFrame(page);
  await page.waitForTimeout(1500);
  expect(Number(await page.locator('.hr-secs').textContent())).toBeLessThan(38);

  publish(game({ stage: 'paused', marks: 'ccsccc', remainingMs: 30000 }));
  await expect(page.locator('.hr-unit')).toHaveText('paused');
  await page.waitForTimeout(1100);
  await expect(page.locator('.hr-secs')).toHaveText('30');

  publish(game({ stage: 'playing', marks: 'ccsccccccc', remainingMs: 4500 }, {}, [12, 16]));
  await page.waitForTimeout(600);
  await expect(page.locator('#rush')).toHaveClass(/hot/);
  await shot(page, '4-last'); await inFrame(page);

  const words = ['Sadza', 'Democratic Republic of the Congo', 'Warthog', 'Beyoncé', 'Physiotherapist', 'Rio de Janeiro', 'Doomscrolling', 'Nhodo', 'Kombi', '<b>Mbira</b>'];
  publish(game({ stage: 'results', midTurn: false, remainingMs: 0, marks: 'ccsccccccc', recap: words.map((term, i) => ({ term, got: i !== 2 })) },
    { phase: 'turnResults', lastTurn: { team: 't1', points: 9 }, turnsPlayed: 3 }, [12, 18]));
  await expect(page.locator('.hr-word')).toHaveCount(10);
  await expect(page.locator('.hr-word-text').last()).toHaveText('<b>Mbira</b>');
  await page.waitForTimeout(1500); await shot(page, '5-results'); await inFrame(page);
  await expect(page.locator('#rush')).toBeHidden({ timeout: 10000 });
  await expect(page.locator('#stage')).toBeVisible();
  await expect.poll(() => page.evaluate(() => (window as any).questBoard.positions().t1), { timeout: 15000 }).toBe(18);
  await shot(page, '6-map');
});

test('scoreboard view: six teams, long lists, 720p and 4:3, final', async ({ page }) => {
  const six = [12, 9, 22, 7, 15, 11], v = { view: 'scores' };
  publish({ status: 'lobby', view: 'scores', map: 'headrush', game: 'Head Rush' });
  await page.goto(url);
  await expect(page.locator('.hr-title')).toBeVisible(); await page.waitForTimeout(500); await shot(page, '7-lobby');
  for (const [w, h] of [[1280, 720], [3840, 2160], [1024, 768]]) {
    await page.setViewportSize({ width: w, height: h });
    publish(game({ stage: 'ready', marks: '', midTurn: false }, { ...v, phase: 'ready' }, six));
    await expect(page.locator('.hr-row')).toHaveCount(6); await page.waitForTimeout(900); await inFrame(page); if (w === 1280) await shot(page, '8-ready');
    publish(game({ stage: 'playing', marks: 'cs'.repeat(14) }, v, six));
    await expect(page.locator('.hr-mark')).toHaveCount(18); await page.waitForTimeout(400); await inFrame(page); await shot(page, `9-play-${w}`);
    publish(game({ stage: 'results', marks: 'c'.repeat(26), recap: Array.from({ length: 26 }, (_, i) => ({ term: i % 3 ? 'Bungee jumping' : 'Democratic Republic of the Congo', got: i % 4 > 0 })) }, { ...v, phase: 'turnResults', lastTurn: { team: 't1', points: 20 } }, six));
    await expect(page.locator('.hr-word')).toHaveCount(20); await page.waitForTimeout(2300); await inFrame(page); if (w === 1280) await shot(page, '10-many');
  }
  await page.setViewportSize({ width: 1920, height: 1080 });
  publish(game(null, { ...v, phase: 'gameResults', finished: true, activeTeam: null, winners: ['t2'], turnsPlayed: 30 }, six));
  await expect(page.locator('.hr-name-text')).toHaveText('Eagles win!');
  await page.waitForTimeout(1500); await shot(page, '11-final'); await inFrame(page);
  publish(game(null, { ...v, session: 's2', phase: 'gameResults', finished: true, activeTeam: null, winners: ['t0', 't1'] }, [9, 9]));
  await expect(page.locator('.hr-name-text')).toHaveText('Lions & The Loud Neighbours tie!'); await page.waitForTimeout(500); await inFrame(page);
});

test('connection drop: the clock keeps running, then catches up', async ({ page }) => {
  publish(game({ stage: 'playing', marks: 'c', remainingMs: 20000 }));
  await page.goto(url);
  await expect(page.locator('.hr-tally.c .hr-num')).toHaveText('1');
  down = true; waiting = []; server.closeAllConnections();
  await expect(page.locator('#conn')).toBeVisible({ timeout: 10000 });
  await shot(page, '12-dropped');
  expect(Number(await page.locator('.hr-secs').textContent())).toBeLessThan(20);
  current = { rev: 90, state: game({ stage: 'playing', marks: 'cccs', remainingMs: 9000 }) };
  down = false;
  await expect(page.locator('.hr-tally.c .hr-num')).toHaveText('3', { timeout: 10000 });
  await expect(page.locator('#conn')).toBeHidden();
});
