import { test, expect } from './fixtures';
import { copyFile, mkdir, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import type { Page, Route } from '@playwright/test';

let fixture: string;
test.beforeAll(async () => {
  fixture = await mkdtemp(join(tmpdir(), 'pixora-auto-'));
  await mkdir(join(fixture, 'nested'));
  await Promise.all([
    copyFile('public/photos/lake.jpg', join(fixture, '01-lake.jpg')),
    copyFile('public/photos/lake.jpg', join(fixture, '02-lake.jpg')),
    copyFile('public/photos/forest.jpg', join(fixture, '03-forest.jpg')),
    copyFile('public/photos/forest.jpg', join(fixture, 'nested', '04-forest.jpg')),
    copyFile('public/photos/mountain.jpg', join(fixture, '05-unique.jpg')),
  ]);
});
test.afterAll(async () => {
  await rm(fixture, { recursive: true, force: true });
});

type PhotoRequest = { photos: { id: string; image: string }[] };
const resultFor = (body: PhotoRequest, winner = 1) => ({
  bestShotId: body.photos[winner].id,
  reason: 'The selected frame has clearer detail and a more natural expression.',
  confidence: 'high',
  model: 'test-vision',
  analyzedAt: '2026-10-27T12:00:00Z',
});
const ready = (page: Page) =>
  page.route('**/api/ai/status', route => route.fulfill({ json: { configured: true } }));
async function selectFolder(page: Page) {
  await page.goto('/');
  await page.getByRole('checkbox', { name: 'Automatically analyze with AI' }).check();
  await page.getByLabel('Choose a photo folder').setInputFiles(fixture);
}
function gate() {
  let release!: () => void;
  const promise = new Promise<void>(resolve => {
    release = resolve;
  });
  return { promise, release };
}

test('automatically compares all similar groups sequentially, skips singletons, and reuses cached results', async ({
  page,
}) => {
  const calls: string[][] = [];
  let active = 0;
  let maximum = 0;
  await ready(page);
  await page.route('**/api/ai/best-shot', async route => {
    const body = route.request().postDataJSON() as PhotoRequest;
    calls.push(body.photos.map(photo => photo.id));
    active++;
    maximum = Math.max(maximum, active);
    await new Promise(resolve => setTimeout(resolve, 50));
    await route.fulfill({ json: resultFor(body) });
    active--;
  });
  await selectFolder(page);
  await expect(page.getByRole('heading', { name: 'Your AI picks are ready' })).toBeVisible();
  await expect(page.getByRole('region', { name: 'Folder AI analysis' })).toContainText(
    '2 of 2 groups compared',
  );
  expect(calls).toHaveLength(2);
  expect(maximum).toBe(1);
  expect(calls.every(ids => ids.length === 2)).toBe(true);
  await page.getByRole('link', { name: 'Review this group' }).click();
  await expect(page.getByText('AI pick', { exact: true })).toBeVisible();
  await expect(
    page.getByRole('button', { name: 'Preview photo 2, Best shot.', exact: false }),
  ).toHaveAttribute('aria-pressed', 'true');
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Your AI picks are ready' })).toBeVisible();
  expect(calls).toHaveLength(2);
});

test('pauses immediately, stays paused after reload, and resumes only unfinished groups', async ({
  page,
}) => {
  const calls: string[][] = [];
  const secondStarted = gate();
  const holdSecond = gate();
  await ready(page);
  await page.route('**/api/ai/best-shot', async route => {
    const body = route.request().postDataJSON() as PhotoRequest;
    calls.push(body.photos.map(photo => photo.id));
    if (calls.length === 2) {
      secondStarted.release();
      await holdSecond.promise;
    }
    await route.fulfill({ json: resultFor(body) }).catch(() => {});
  });
  await selectFolder(page);
  await secondStarted.promise;
  await page.getByRole('button', { name: 'Pause AI analysis' }).click();
  await expect(page.getByRole('heading', { name: 'AI analysis paused' })).toBeVisible();
  await page.reload();
  await expect(page.getByRole('heading', { name: 'AI analysis paused' })).toBeVisible();
  expect(calls).toHaveLength(2);
  holdSecond.release();
  await page.getByRole('button', { name: 'Resume AI analysis' }).click();
  await expect(page.getByRole('heading', { name: 'Your AI picks are ready' })).toBeVisible();
  expect(calls).toHaveLength(3);
  expect(calls[2]).toEqual(calls[1]);
});

test('resumes an interrupted automatic run on reload without comparing successful groups again', async ({
  page,
}) => {
  const calls: string[][] = [];
  const secondStarted = gate(),
    holdSecond = gate();
  await ready(page);
  await page.route('**/api/ai/best-shot', async route => {
    const body = route.request().postDataJSON() as PhotoRequest;
    calls.push(body.photos.map(photo => photo.id));
    if (calls.length === 2) {
      secondStarted.release();
      await holdSecond.promise;
    }
    await route.fulfill({ json: resultFor(body) }).catch(() => {});
  });
  await selectFolder(page);
  await secondStarted.promise;
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Your AI picks are ready' })).toBeVisible();
  holdSecond.release();
  expect(calls).toHaveLength(3);
  expect(calls[2]).toEqual(calls[1]);
});

test('replacing the folder cancels the old queue and ignores its late results', async ({
  page,
}) => {
  const firstStarted = gate(),
    holdOld = gate();
  const calls: string[][] = [];
  await ready(page);
  await page.route('**/api/ai/best-shot', async route => {
    const body = route.request().postDataJSON() as PhotoRequest;
    calls.push(body.photos.map(photo => photo.id));
    if (calls.length === 1) {
      firstStarted.release();
      await holdOld.promise;
    }
    await route.fulfill({ json: resultFor(body) }).catch(() => {});
  });
  await selectFolder(page);
  await firstStarted.promise;
  await page.getByLabel('Choose a photo folder').setInputFiles(fixture);
  await expect(page.getByRole('heading', { name: 'Your AI picks are ready' })).toBeVisible();
  holdOld.release();
  expect(calls).toHaveLength(3);
  expect(calls[1].some(id => calls[0].includes(id))).toBe(false);
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Your AI picks are ready' })).toBeVisible();
  expect(calls).toHaveLength(3);
});

test('continues across navigation without overwriting a manually chosen favorite', async ({
  page,
}) => {
  const firstStarted = gate(),
    holdFirst = gate(),
    secondStarted = gate(),
    holdSecond = gate();
  let calls = 0;
  await ready(page);
  await page.route('**/api/ai/best-shot', async route => {
    const body = route.request().postDataJSON() as PhotoRequest;
    calls++;
    if (calls === 1) {
      firstStarted.release();
      await holdFirst.promise;
    } else {
      secondStarted.release();
      await holdSecond.promise;
    }
    await route.fulfill({ json: resultFor(body, 0) });
  });
  await selectFolder(page);
  await firstStarted.promise;
  await page.getByRole('link', { name: 'Review this group' }).click();
  await expect(page.getByRole('heading', { name: 'AI is comparing this group' })).toBeVisible();
  await page.getByRole('button', { name: 'Preview photo 2.', exact: false }).click();
  await page.getByRole('button', { name: 'Keep this photo' }).click();
  await page.getByRole('button', { name: 'Preview photo 1, Best shot.', exact: false }).click();
  await page.getByRole('button', { name: 'Keep this photo' }).click();
  holdFirst.release();
  await secondStarted.promise;
  await page.getByRole('button', { name: 'Preview photo 2.', exact: false }).click();
  await expect(page.getByRole('button', { name: 'Keep this photo' })).toHaveAttribute(
    'aria-pressed',
    'true',
  );
  await page.getByRole('button', { name: 'Preview photo 1, Best shot.', exact: false }).click();
  await expect(page.getByRole('button', { name: 'Keep this photo' })).toHaveAttribute(
    'aria-pressed',
    'false',
  );
  await page.getByRole('link', { name: 'Groups', exact: true }).click();
  holdSecond.release();
  await expect(page.getByRole('heading', { name: 'Your AI picks are ready' })).toBeVisible();
  expect(calls).toBe(2);
  await page.reload();
  await page.getByRole('link', { name: 'Review this group' }).click();
  await page.getByRole('button', { name: 'Preview photo 2.', exact: false }).click();
  await expect(page.getByRole('button', { name: 'Keep this photo' })).toHaveAttribute(
    'aria-pressed',
    'true',
  );
});

test('continues after one group fails and retries only the failed group', async ({ page }) => {
  const calls: string[][] = [];
  await ready(page);
  await page.route('**/api/ai/best-shot', async route => {
    const body = route.request().postDataJSON() as PhotoRequest;
    calls.push(body.photos.map(photo => photo.id));
    if (calls.length === 1)
      await route.fulfill({ status: 502, json: { error: 'This group could not be compared.' } });
    else await route.fulfill({ json: resultFor(body) });
  });
  await selectFolder(page);
  await expect(page.getByRole('heading', { name: 'Some groups need another try' })).toBeVisible();
  await expect(page.getByRole('region', { name: 'Folder AI analysis' })).toContainText(
    '1 of 2 groups compared',
  );
  expect(calls).toHaveLength(2);
  await page.getByRole('button', { name: 'Resume AI analysis' }).click();
  await expect(page.getByRole('heading', { name: 'Your AI picks are ready' })).toBeVisible();
  expect(calls).toHaveLength(3);
  expect(calls[2]).toEqual(calls[0]);
});

test('stops the entire queue on quota errors and does not retry on reload', async ({ page }) => {
  let calls = 0;
  let quotaBlocked = true;
  await ready(page);
  await page.route('**/api/ai/best-shot', async route => {
    calls++;
    if (quotaBlocked)
      await route.fulfill({
        status: 429,
        json: { error: 'AI quota is exhausted. Check API billing.' },
      });
    else await route.fulfill({ json: resultFor(route.request().postDataJSON()) });
  });
  await selectFolder(page);
  await expect(page.getByRole('heading', { name: 'AI analysis needs attention' })).toBeVisible();
  expect(calls).toBe(1);
  await page.reload();
  await expect(page.getByRole('heading', { name: 'AI analysis paused' })).toBeVisible();
  expect(calls).toBe(1);
  quotaBlocked = false;
  await page.getByRole('button', { name: 'Resume AI analysis' }).click();
  await expect(page.getByRole('heading', { name: 'Your AI picks are ready' })).toBeVisible();
  expect(calls).toBe(3);
});

test('preserves an opted-out local import and can start the folder queue later', async ({
  page,
}) => {
  let calls = 0;
  await ready(page);
  await page.route('**/api/ai/best-shot', async (route: Route) => {
    calls++;
    await route.fulfill({ json: resultFor(route.request().postDataJSON()) });
  });
  await page.goto('/');
  await expect(
    page.getByRole('checkbox', { name: 'Automatically analyze with AI' }),
  ).not.toBeChecked();
  await page.getByLabel('Choose a photo folder').setInputFiles(fixture);
  await expect(page.getByRole('button', { name: 'Change folder' })).toBeEnabled();
  expect(calls).toBe(0);
  await page.getByRole('button', { name: 'Resume AI analysis' }).click();
  await expect(page.getByRole('heading', { name: 'Your AI picks are ready' })).toBeVisible();
  expect(calls).toBe(2);
});
