import { test, expect } from './fixtures';
import { copyFile, mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

let fixtures: string;
let photos: string;
let invalid: string;
let unreadable: string;
let largeGroup: string;

test.beforeAll(async () => {
  fixtures = await mkdtemp(join(tmpdir(), 'pixora-import-'));
  photos = join(fixtures, 'Holiday photos');
  invalid = join(fixtures, 'Documents');
  unreadable = join(fixtures, 'Unreadable');
  largeGroup = join(fixtures, 'Many similar photos');
  await Promise.all([
    mkdir(join(photos, 'Walks'), { recursive: true }),
    mkdir(invalid),
    mkdir(unreadable),
    mkdir(largeGroup),
  ]);
  await Promise.all([
    copyFile('public/photos/lake.jpg', join(photos, '01-lake.jpg')),
    copyFile('public/photos/lake.jpg', join(photos, '02-lake-copy.jpg')),
    copyFile('public/photos/forest.jpg', join(photos, 'Walks', 'forest.jpg')),
    writeFile(join(photos, 'broken.heic'), 'not a decodable image'),
    writeFile(join(photos, 'notes.txt'), 'An unrelated file, not a photo'),
    writeFile(join(invalid, 'notes.txt'), 'No photos here'),
    writeFile(join(unreadable, 'broken.jpg'), 'not a JPEG'),
    ...Array.from({ length: 7 }, (_, i) =>
      copyFile('public/photos/lake.jpg', join(largeGroup, `lake-${i}.jpg`)),
    ),
  ]);
});

test.afterAll(async () => {
  await rm(fixtures, { recursive: true, force: true });
});

test('chooses a real directory, groups matching photos, and keeps unrelated photos separate', async ({
  page,
}) => {
  await page.goto('/');
  const chooserEvent = page.waitForEvent('filechooser');
  await page.getByRole('button', { name: 'Choose folder', exact: true }).click();
  const chooser = await chooserEvent;
  await chooser.setFiles(photos);
  await expect(page.getByRole('button', { name: 'Change folder' })).toBeEnabled();
  await expect(page.getByText('Holiday photos', { exact: true })).toBeVisible();
  await expect(page.getByText('3 photos · Includes subfolders')).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Similar photos 1' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'forest.jpg' })).toBeVisible();
  await page.getByText('1 photo couldn’t be opened').click();
  await expect(page.getByText('Holiday photos/broken.heic', { exact: true })).toBeVisible();
  await page.getByRole('link', { name: 'Review this group' }).click();
  await expect(page.getByRole('button', { name: 'Keep 1 · Set aside 1' })).toBeVisible();
  await expect(page.getByText('Local pick', { exact: true })).toBeVisible();
  expect(
    await page.locator('.hero-photo img').evaluate((img: HTMLImageElement) => img.naturalWidth),
  ).toBeGreaterThan(0);
  await page.getByRole('button', { name: 'Preview photo 2.', exact: false }).click();
  await expect(page.locator('.hero-photo img')).toHaveAttribute('alt', /02-lake-copy.jpg/);
  await page.getByRole('button', { name: 'Keep this photo' }).click();
  await expect(page.getByRole('button', { name: 'Keep all 2 photos' })).toBeVisible();
  // Wait for the asynchronous IndexedDB write before tearing the page down.
  await expect
    .poll(() =>
      page.evaluate(
        () =>
          new Promise<number>((resolve, reject) => {
            const request = indexedDB.open('pixora-photos', 1);
            request.onerror = () => reject(request.error);
            request.onsuccess = () => {
              const db = request.result;
              const tx = db.transaction('library', 'readonly');
              const selection = tx.objectStore('library').get('selection');
              tx.oncomplete = () => {
                db.close();
                resolve(
                  Math.max(
                    0,
                    ...Object.values(selection.result.kept as Record<string, string[]>).map(
                      ids => ids.length,
                    ),
                  ),
                );
              };
              tx.onerror = () => {
                db.close();
                reject(tx.error);
              };
            };
          }),
      ),
    )
    .toBe(2);
  await page.reload();
  await expect(page.getByRole('button', { name: 'Keep all 2 photos' })).toBeVisible();
  await expect(page.locator('.hero-photo img')).toHaveJSProperty('complete', true);
  expect(
    await page.locator('.hero-photo img').evaluate((img: HTMLImageElement) => img.naturalWidth),
  ).toBeGreaterThan(0);
});

test('saves imported review results without changing files and supports single photos', async ({
  page,
}) => {
  await page.goto('/');
  await page.getByLabel('Choose a photo folder').setInputFiles(photos);
  await expect(page.getByRole('button', { name: 'Change folder' })).toBeEnabled();
  await page.getByRole('link', { name: 'Review this group' }).click();
  await page.getByRole('button', { name: 'Keep 1 · Set aside 1' }).click();
  await expect(page.getByRole('dialog')).toContainText(
    'Original files in your folder will not be deleted.',
  );
  await page.getByRole('button', { name: 'Set aside 1 photo', exact: true }).click();
  await expect(page.getByRole('heading', { name: 'forest.jpg' })).toBeVisible();
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Similar photos 1' })).toHaveCount(0);
  await expect(page).toHaveURL(/\/review\//);
  await expect(page.getByRole('heading', { name: 'forest.jpg', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Compare', exact: true })).toBeDisabled();
  await expect(page.getByText('One of a kind. Nothing to remove.')).toBeVisible();
  await page.getByRole('button', { name: 'Finish review' }).click();
  await expect(page.getByText('ALL CAUGHT UP')).toBeVisible();
  await page.getByRole('button', { name: 'Review this folder again' }).click();
  await expect(page.getByRole('heading', { name: 'Similar photos 1' })).toBeVisible();
  await page.getByRole('button', { name: 'Use demo photos instead' }).click();
  await expect(page.getByRole('heading', { name: 'By the lake', exact: true })).toBeVisible();
  await page.reload();
  await expect(page.getByRole('heading', { name: 'By the lake', exact: true })).toBeVisible();
});

test('retains the current library after a cancelled or unusable folder selection', async ({
  page,
}) => {
  await page.goto('/');
  await page.getByLabel('Choose a photo folder').dispatchEvent('cancel');
  await expect(page.getByRole('heading', { name: 'By the lake', exact: true })).toBeVisible();
  await page.getByLabel('Choose a photo folder').setInputFiles(invalid);
  await expect(page.getByRole('alert')).toContainText('No photos found.');
  await expect(page.getByRole('heading', { name: 'By the lake', exact: true })).toBeVisible();
  await page.getByLabel('Choose a photo folder').setInputFiles(unreadable);
  await expect(page.getByRole('alert')).toContainText('These photos couldn’t be opened.');
  await page.getByLabel('Choose a photo folder').setInputFiles(photos);
  await expect(page.getByText('Holiday photos', { exact: true })).toBeVisible();
  await page.getByLabel('Choose a photo folder').setInputFiles(invalid);
  await expect(page.getByRole('alert')).toContainText('No photos found.');
  await expect(page.getByText('Holiday photos', { exact: true })).toBeVisible();
});

test('cancels an import in progress without replacing the current library', async ({ page }) => {
  await page.addInitScript(() => {
    const decode = HTMLImageElement.prototype.decode;
    HTMLImageElement.prototype.decode = async function () {
      await new Promise(resolve => setTimeout(resolve, 200));
      return decode.call(this);
    };
  });
  await page.goto('/');
  await page.getByLabel('Choose a photo folder').setInputFiles(largeGroup);
  await page.getByRole('button', { name: 'Cancel', exact: true }).click();
  await expect(page.getByRole('region', { name: 'Folder import progress' })).toHaveCount(0);
  await expect(page.getByRole('heading', { name: 'By the lake', exact: true })).toBeVisible();
  await expect(page.getByRole('alert')).toHaveCount(0);
  await page.reload();
  await expect(page.getByRole('heading', { name: 'By the lake', exact: true })).toBeVisible();
});

test('wraps large groups on a narrow screen and replaces the previous folder', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 760 });
  await page.goto('/');
  await page.getByLabel('Choose a photo folder').setInputFiles(largeGroup);
  await expect(page.getByRole('button', { name: 'Change folder' })).toBeEnabled();
  await page.getByRole('link', { name: 'Review this group' }).click();
  await expect(page.locator('.thumbnail')).toHaveCount(7);
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.getByRole('button', { name: 'Preview photo 7.', exact: false }).click();
  await expect(page.locator('.hero-photo img')).toHaveAttribute('alt', /lake-6.jpg/);
  await page.getByRole('link', { name: 'Groups', exact: true }).click();
  await page.getByLabel('Choose a photo folder').setInputFiles(photos);
  await expect(page.getByText('Holiday photos', { exact: true })).toBeVisible();
  await page.reload();
  await expect(page.getByText('Holiday photos', { exact: true })).toBeVisible();
  await expect(page.getByText('Many similar photos', { exact: true })).toHaveCount(0);
});
