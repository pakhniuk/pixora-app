import { test, expect } from './fixtures';

test('uses a desktop workspace and preserves the review, compare and next-group flow', async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 1000 });
  await page.goto('/');
  const shell = await page.locator('.app-shell').boundingBox();
  expect(shell!.width).toBeGreaterThan(1000);
  const sidebar = await page.locator('.source-sidebar').boundingBox();
  const queue = await page.locator('.review-queue-panel').boundingBox();
  expect(queue!.x).toBeGreaterThan(sidebar!.x + sidebar!.width);
  await page.getByRole('link', { name: 'Review this group' }).click();
  await expect(page).toHaveURL('/review/by-the-lake');
  const preview = await page.locator('.preview-section').boundingBox();
  const footer = await page.locator('.review-footer').boundingBox();
  expect(footer!.x).toBeGreaterThan(preview!.x + preview!.width);
  await page.getByRole('button', { name: 'Compare', exact: true }).click();
  await expect(page.locator('.comparison figure')).toHaveCount(2);
  await page.getByRole('button', { name: 'Keep 1 · Delete 3', exact: true }).click();
  await page.getByRole('button', { name: 'Delete 3 photos', exact: true }).click();
  await expect(page).toHaveURL('/review/evening-walk');
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.screenshot({ path: 'test-results/browser-desktop-review.png' });
});
