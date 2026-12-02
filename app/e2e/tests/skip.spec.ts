import { expect, test } from '@playwright/test';
import { boot, btn, startGame, startTurn } from './helpers';
test.use({ viewport: { width: 390, height: 844 } });
test('Sprint: no Skip card; Done ends the turn and scores the ticked terms', async ({ page }) => {
  await boot(page);
  await startGame(page, /30-Second Sprint/);
  await startTurn(page);
  await expect(btn(page, /Skip/)).toHaveCount(0);
  await page.getByRole('switch').first().click();
  await page.screenshot({ path: 'shots/390x844/06b-sprint-done.png' });
  await btn(page, /^Done/).click();
  await expect(btn(page, /^Done/)).toHaveCount(0);
  await expect(page.getByText('1 / 5 terms').first()).toBeVisible({ timeout: 10_000 });
  await expect(page.getByText('Team A take the lead!').first()).toBeVisible();
});

test('full screen: toggle on Home, restored by Start after the browser exits it', async ({ page }) => {
  await boot(page);
  const isFull = () => page.evaluate(() => document.fullscreenElement !== null);
  await btn(page, 'Full screen').click();
  await expect.poll(isFull).toBe(true);
  await expect(btn(page, 'Exit full screen')).toBeVisible();
  await page.evaluate(() => document.exitFullscreen()); // e.g. Android back gesture
  await expect.poll(isFull).toBe(false);
  await startGame(page, /Charades/); // the Start tap brings it back
  await expect.poll(isFull).toBe(true);
});
