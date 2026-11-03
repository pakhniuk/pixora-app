import { test, expect } from './fixtures';

test('opens a group, previews independently of keep selections, and persists picks', async ({
  page,
}) => {
  await page.goto('/');
  await expect(
    page.getByRole('heading', { name: 'Keep the best. Let the rest go.' }),
  ).toBeVisible();
  await page.getByRole('link', { name: 'Review this group' }).click();
  await expect(page).toHaveURL(/\/review\/by-the-lake$/);
  await expect(page.getByRole('button', { name: 'Keep 1 · Delete 3' })).toBeVisible();
  await page.getByRole('button', { name: 'Preview photo 2.', exact: false }).click();
  await expect(page.getByRole('button', { name: 'Keep this photo' })).toHaveAttribute(
    'aria-pressed',
    'false',
  );
  await expect(page.getByRole('button', { name: 'Keep 1 · Delete 3' })).toBeVisible();
  await page.getByRole('button', { name: 'Keep this photo' }).click();
  await expect(page.getByRole('button', { name: 'Keep 2 · Delete 2' })).toBeVisible();
  await page.reload();
  await expect(page.getByRole('button', { name: 'Keep 2 · Delete 2' })).toBeVisible();
  await page.getByRole('link', { name: 'Groups', exact: true }).click();
  await expect(page).toHaveURL('/');
});

test('compares against Best shot without changing selections and prevents keeping zero', async ({
  page,
}) => {
  await page.goto('/review/by-the-lake');
  await page.getByRole('button', { name: 'Compare', exact: true }).click();
  await expect(page.locator('.comparison figure')).toHaveCount(2);
  await expect(page.getByRole('button', { name: 'Keep 1 · Delete 3' })).toBeVisible();
  await page.getByRole('button', { name: 'Single photo' }).click();
  await page.getByRole('button', { name: 'Preview photo 1, Best shot.', exact: false }).click();
  await page.getByRole('button', { name: 'Keep this photo' }).click();
  await expect(page.getByRole('button', { name: 'Keep 0 · Delete 4' })).toBeDisabled();
  await expect(page.getByText('Choose at least one photo to keep.')).toBeVisible();
});

test('cancels confirmation, confirms removal from the demo queue, and supports browser back', async ({
  page,
}) => {
  await page.goto('/');
  await page.getByRole('link', { name: 'Review this group' }).click();
  await page.getByRole('button', { name: 'Keep 1 · Delete 3' }).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Back to your picks' })).toBeFocused();
  await page.keyboard.press('Escape');
  await expect(dialog).toHaveCount(0);
  await page.getByRole('button', { name: 'Keep 1 · Delete 3' }).click();
  await page.getByRole('button', { name: 'Delete 3 photos', exact: true }).click();
  await expect(page).toHaveURL('/review/evening-walk');
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect(page.getByRole('heading', { name: 'Evening walk', exact: true })).toBeVisible();
  await page.goBack();
  await expect(page).toHaveURL('/');
  await page.reload();
  await expect(page.getByRole('heading', { name: 'By the lake', exact: true })).toHaveCount(0);
});

test('keeps every photo without a deletion dialog, reaches completion, and resets', async ({
  page,
}) => {
  await page.goto('/');
  for (const count of [4, 5, 3]) {
    await page.getByRole('link', { name: 'Review this group' }).click();
    for (let index = 2; index <= count; index++) {
      await page.getByRole('button', { name: `Preview photo ${index}.`, exact: false }).click();
      await page.getByRole('button', { name: 'Keep this photo' }).click();
    }
    await page.getByRole('button', { name: `Keep all ${count} photos` }).click();
    await expect(page).toHaveURL('/');
    await expect(page.getByRole('dialog')).toHaveCount(0);
  }
  await expect(page.getByText('ALL CAUGHT UP')).toBeVisible();
  await page.getByRole('button', { name: 'Try the demo again' }).click();
  await expect(page.getByRole('heading', { name: 'By the lake', exact: true })).toBeVisible();
});

test('handles invalid routes, broken saved data, and narrow layouts', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 760 });
  await page.goto('/');
  await page.evaluate(() => localStorage.setItem('pixora-library-v1', '{broken'));
  await page.goto('/review/not-a-group');
  await expect(page).toHaveURL('/');
  await page.getByRole('link', { name: 'Review this group' }).click();
  await expect(page.getByRole('button', { name: 'Keep 1 · Delete 3' })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.getByRole('button', { name: 'Skip', exact: true }).click();
  await expect(page).toHaveURL('/review/evening-walk');
  await expect(page.locator('.hero-photo img')).toHaveJSProperty('complete', true);
  expect(
    await page.locator('.hero-photo img').evaluate((img: HTMLImageElement) => img.naturalWidth),
  ).toBeGreaterThan(0);
});

test('continues through unreviewed groups, wraps around, and returns home after the final deletion', async ({
  page,
}) => {
  await page.goto('/review/mountain-weekend');
  for (const [extras, destination] of [
    [2, '/review/by-the-lake'],
    [3, '/review/evening-walk'],
    [4, '/'],
  ] as const) {
    await page.getByRole('button', { name: `Keep 1 · Delete ${extras}`, exact: true }).click();
    await page.getByRole('button', { name: `Delete ${extras} photos`, exact: true }).click();
    await expect(page).toHaveURL(destination);
    await expect(page.getByRole('dialog')).toHaveCount(0);
  }
  await expect(page.getByText('ALL CAUGHT UP')).toBeVisible();
});
