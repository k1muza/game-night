// Head Rush in a browser without motion sensors: the tap controls take over.
import { expect, test } from '@playwright/test';
import { boot, btn, startGame, tap } from './helpers';

for (const [w, h] of [[390, 844], [844, 390], [320, 568]]) {
  test(`Head Rush at ${w}x${h}: tap controls, results, fix, next team`, async ({ page }) => {
    const errors: string[] = [];
    page.on('console', (m) => { if (/overflow|RenderFlex|Exception/i.test(m.text())) errors.push(m.text()); });
    page.on('pageerror', (e) => errors.push(String(e)));
    await page.setViewportSize({ width: w, height: h });
    await boot(page);
    await startGame(page, /Head Rush/);
    await tap(page, /I.m ready/);
    await expect(btn(page, /^Start$/)).toBeVisible({ timeout: 10_000 });
    await page.screenshot({ path: `test-results/hr-${w}-position.png` });
    await tap(page, /^Start$/);
    await expect(btn(page, /^Got it/)).toBeVisible({ timeout: 10_000 });
    await page.waitForTimeout(500);
    await page.screenshot({ path: `test-results/hr-${w}-play.png` });
    await btn(page, /^Got it/).click();
    await page.waitForTimeout(700);
    await btn(page, /^Skip/).click();
    await page.waitForTimeout(700);
    await btn(page, /^Got it/).click();
    await page.waitForTimeout(700);
    await btn(page, /Pause/).click();
    await page.waitForTimeout(500);
    await page.screenshot({ path: `test-results/hr-${w}-paused.png` });
    await btn(page, 'End this turn now').click();
    await page.waitForTimeout(400);
    await page.screenshot({ path: `test-results/hr-${w}-confirm.png` });
    await btn(page, 'End turn').click();
    await page.waitForTimeout(1200);
    await page.screenshot({ path: `test-results/hr-${w}-after.png` });
    await expect(page.getByText(/Team A take the lead/).first()).toBeVisible({ timeout: 10_000 });
    // Correct a wrong tilt: the skipped word becomes a point.
    await btn(page, /: skipped\. Tap to change/).click();
    await expect(btn(page, /: skipped\. Tap to change/)).toHaveCount(0);
    await tap(page, /Next team/);
    await expect(btn(page, /I.m ready/)).toBeVisible();
    expect(errors).toEqual([]);
  });
}
