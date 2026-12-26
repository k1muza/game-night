// Head Rush's quest map: the Trivia island after dark.
//
//   node build_night_map.mjs
//
// Re-lights the packaged map (assets/quest/maps/trivia*) as a night scene with
// a neon road and lit towns, retitles its cartouche, and writes
// headrush*.webp, headrush.route.json and the maps.json entry. Run it again
// after tool/import_quest_maps.py changes the Trivia map.
import { chromium } from '@playwright/test';
import { readFileSync, writeFileSync } from 'node:fs';
const Q = new URL('../assets/quest/', import.meta.url);
const read = (p) => readFileSync(new URL(p, Q));
const route = JSON.parse(read('maps/trivia.route.json'));
const title = 'Head Rush Quest', subtitle = 'Highcrown After Dark';

const browser = await chromium.launch();
const page = await browser.newPage();
await page.setContent(`<style>@font-face{font-family:C;src:url(data:font/ttf;base64,${read('web/fonts/Cinzel.ttf').toString('base64')});font-weight:400 900}</style><p style="font-family:C;font-weight:700">x</p>`);
const out = await page.evaluate(async ({ art, line, title, subtitle }) => {
  await document.fonts.load('700 40px C'); await document.fonts.ready;
  const paint = async (src, k) => {
    const img = new Image(); img.src = src; await img.decode();
    const c = document.createElement('canvas'); c.width = 1920 * k; c.height = 1080 * k;
    const x = c.getContext('2d'); x.drawImage(img, 0, 0, c.width, c.height); x.scale(k, k);
    x.globalCompositeOperation = 'color'; x.fillStyle = 'rgba(66,48,170,.42)'; x.fillRect(0, 0, 1920, 1080);
    x.globalCompositeOperation = 'multiply';
    const sky = x.createRadialGradient(1000, 520, 200, 960, 540, 1200);
    sky.addColorStop(0, '#8d80d6'); sky.addColorStop(.62, '#5a4aa6'); sky.addColorStop(1, '#2a1f5c');
    x.fillStyle = sky; x.fillRect(0, 0, 1920, 1080);
    x.globalCompositeOperation = 'screen';
    const glow = (px, py, r, col, a) => { const g = x.createRadialGradient(px, py, 0, px, py, r); g.addColorStop(0, col + a + ')'); g.addColorStop(1, col + '0)'); x.fillStyle = g; x.fillRect(px - r, py - r, r * 2, r * 2); };
    for (const [px, py, r] of [[510, 828, 130], [960, 770, 170], [1075, 500, 110], [1720, 725, 110], [1490, 780, 90], [1310, 495, 90], [820, 925, 110]]) glow(px, py, r, 'rgba(255,190,90,', .55);
    glow(1655, 215, 260, 'rgba(255,92,173,', .75); glow(575, 320, 170, 'rgba(255,110,50,', .8);
    x.lineJoin = x.lineCap = 'round';
    for (const [w, col] of [[30, 'rgba(255,92,173,.22)'], [14, 'rgba(255,92,173,.4)'], [4, 'rgba(255,190,225,.75)']]) {
      x.lineWidth = w; x.strokeStyle = col; x.beginPath(); line.forEach(([px, py], i) => i ? x.lineTo(px, py) : x.moveTo(px, py)); x.stroke();
    }
    x.globalCompositeOperation = 'source-over';
    let s = 7; const rnd = () => (s = s * 16807 % 2147483647) / 2147483647;
    for (let i = 0; i < 190; i++) { const px = 20 + rnd() * 1880, py = 20 + rnd() * 1040; if (px > 280 && px < 1860 && py > 160) continue; x.fillStyle = `rgba(255,248,236,${.25 + rnd() * .6})`; x.beginPath(); x.arc(px, py, .7 + rnd() * 1.4, 0, 7); x.fill(); }
    x.fillStyle = '#1b1733'; x.strokeStyle = '#ff5cad'; x.lineWidth = 4; x.beginPath(); x.roundRect(38, 30, 474, 125, 12); x.fill(); x.stroke();
    x.textAlign = 'center'; x.fillStyle = '#fff8ec'; x.font = '700 42px C'; x.fillText(title, 275, 96, 440);
    x.fillStyle = '#ff9fcf'; x.font = 'italic 24px Georgia'; x.fillText(subtitle, 275, 134, 440);
    return c;
  };
  const one = await paint(art[0], 1), two = await paint(art[1], 2);
  const th = document.createElement('canvas'); th.width = 640; th.height = 360; const t = th.getContext('2d'); t.imageSmoothingQuality = 'high'; t.drawImage(one, 0, 0, 640, 360);
  return { '': one.toDataURL('image/webp', .88), '@2x': two.toDataURL('image/webp', .82), '-thumb': th.toDataURL('image/webp', .82) };
}, { art: ['maps/trivia.webp', 'maps/trivia@2x.webp'].map((p) => 'data:image/webp;base64,' + read(p).toString('base64')), line: route.polyline, title, subtitle });
await browser.close();
for (const [suffix, url] of Object.entries(out)) writeFileSync(new URL(`maps/headrush${suffix}.webp`, Q), Buffer.from(url.split(',')[1], 'base64'));
writeFileSync(new URL('maps/headrush.route.json', Q), JSON.stringify({ ...route, id: 'headrush', title, subtitle }));
const catalog = JSON.parse(read('maps.json'));
const base = catalog.maps.find((m) => m.game === 'trivia');
catalog.maps = [...catalog.maps.filter((m) => m.game !== 'headrush'), { ...base, game: 'headrush', title, subtitle }];
writeFileSync(new URL('maps.json', Q), JSON.stringify(catalog, null, 2));
