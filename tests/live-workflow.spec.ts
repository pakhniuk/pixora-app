import { test, expect } from './fixtures';
import { createServer } from 'node:http';
import { copyFile, mkdir, readFile, readdir, rename, rm, writeFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { randomUUID, createHash } from 'node:crypto';
import { createFolderMiddleware, chooseMacFolder, moveToMacTrash } from '../server/folders';

// Explicit opt-in only: this test opens the REAL native macOS picker, spends
// two vision API requests, and trashes only its own disposable fixture photos.
test(
  'live: one native folder selection → real AI → confirmed Trash → next group',
  { tag: '@native' },
  async ({ page }) => {
    test.skip(
      process.env.PIXORA_LIVE_WORKFLOW !== '1' || process.platform !== 'darwin',
      'Requires an intentional live macOS verification run.',
    );
    test.setTimeout(480_000);
    const runId = process.env.PIXORA_LIVE_RUN_ID || randomUUID();
    if (!/^[a-f0-9-]{36}$/.test(runId)) throw new Error('Invalid disposable fixture ID.');
    const reuseSelection = process.env.PIXORA_LIVE_REUSE_SELECTION === '1';
    const reportDir = join(process.cwd(), 'test-results', 'live-workflow');
    const folder = join(reportDir, `fixture-${runId}`);
    await mkdir(folder, { recursive: true });
    const names = {
      blurry: `01-blurry-${runId}.jpg`,
      sharp: `02-sharp-${runId}.jpg`,
      forest: `03-forest-${runId}.jpg`,
      forestCopy: `04-forest-copy-${runId}.jpg`,
      single: `05-mountain-${runId}.jpg`,
    };
    const originals = new Map<string, Buffer>();
    const middleware = createFolderMiddleware({
      choose: () => (reuseSelection ? Promise.resolve(folder) : chooseMacFolder(folder)),
      trash: moveToMacTrash,
    }); // Real native picker, starting inside the disposable fixture.
    const server = createServer(
      (req, res) =>
        void middleware(req, res, () => {
          res.writeHead(404);
          res.end();
        }),
    );
    await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
    const address = server.address();
    if (!address || typeof address === 'string') throw new Error('No test server');
    const bridge = `http://127.0.0.1:${address.port}`;
    let pickerRequests = 0;
    const ai: { bestShotId: string; model: string; reason: string; confidence: string }[] = [];
    await page.unroute('**/api/ai/status');
    await page.unroute('**/api/ai/best-shot');
    await page.route('**/api/folders/**', async route => {
      const req = route.request();
      if (new URL(req.url()).pathname === '/api/folders/open') pickerRequests++;
      const response = await fetch(bridge + new URL(req.url()).pathname, {
        method: req.method(),
        headers: { 'Content-Type': 'application/json' },
        body: req.postData() || undefined,
      });
      const bytes = Buffer.from(await response.arrayBuffer());
      if (new URL(req.url()).pathname === '/api/folders/open' && response.ok) {
        const selected = JSON.parse(bytes.toString());
        if (
          selected.name !== `fixture-${runId}` ||
          selected.files.length !== 5 ||
          selected.files.some((file: { name: string }) => !Object.values(names).includes(file.name))
        ) {
          await route.fulfill({
            status: 409,
            json: {
              error:
                'Live test accepts only its five disposable fixture images. Personal photos were not imported or analyzed.',
            },
          });
          return;
        }
      }
      await route.fulfill({
        status: response.status,
        contentType: response.headers.get('content-type') || 'application/json',
        body: bytes,
      });
    });
    page.on('response', async response => {
      if (response.url().endsWith('/api/ai/best-shot') && response.ok())
        ai.push(await response.json());
    });
    try {
      await page.goto('/');
      const status = await page.request.get('/api/ai/status');
      expect((await status.json()).configured).toBe(true);
      const variants = await page.evaluate(async () => {
        const image = new Image();
        image.src = '/photos/lake.jpg';
        await image.decode();
        const canvas = document.createElement('canvas');
        canvas.width = image.naturalWidth;
        canvas.height = image.naturalHeight;
        const ctx = canvas.getContext('2d')!;
        ctx.drawImage(image, 0, 0);
        const sharp = canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
        ctx.filter = 'blur(10px)';
        ctx.drawImage(image, 0, 0);
        return { sharp, blurry: canvas.toDataURL('image/jpeg', 0.95).split(',')[1] };
      });
      await Promise.all([
        writeFile(join(folder, names.blurry), Buffer.from(variants.blurry, 'base64')),
        writeFile(join(folder, names.sharp), Buffer.from(variants.sharp, 'base64')),
        copyFile('public/photos/forest.jpg', join(folder, names.forest)),
        copyFile('public/photos/forest.jpg', join(folder, names.forestCopy)),
        copyFile('public/photos/mountain.jpg', join(folder, names.single)),
        writeFile(join(folder, 'notes.txt'), 'Unrelated file: keep untouched.'),
      ]);
      for (const name of Object.values(names))
        originals.set(name, await readFile(join(folder, name)));
      await page.getByLabel('Automatically analyze with AI').check();
      await writeFile(
        join(reportDir, 'progress.json'),
        JSON.stringify({ stage: 'awaiting-native-picker', folder }, null, 2),
      );
      console.log(`Choose this disposable fixture in the native picker: ${folder}`);
      await page.getByRole('button', { name: 'Choose folder', exact: true }).click();
      await expect(page.getByRole('button', { name: 'Change folder', exact: true })).toBeEnabled({
        timeout: 300_000,
      });
      await writeFile(
        join(reportDir, 'progress.json'),
        JSON.stringify({ stage: 'waiting-for-real-ai', pickerRequests }, null, 2),
      );
      await expect(
        page.getByRole('heading', { name: 'Your AI picks are ready', exact: true }),
      ).toBeVisible({ timeout: 180_000 });
      expect(ai).toHaveLength(2);
      expect(pickerRequests).toBe(1);
      await page.getByRole('link', { name: 'Review this group' }).click();
      const firstRoute = page.url();
      await expect(page.locator('.hero-photo img')).toHaveAttribute(
        'alt',
        `${names.sharp} — photo 2`,
      );
      await expect(page.getByText('AI pick', { exact: true })).toBeVisible();
      await expect(
        page.getByRole('button', { name: 'Keep this photo', exact: true }),
      ).toHaveAttribute('aria-pressed', 'true');
      await page.screenshot({ path: join(reportDir, '01-ai-best-shot.png') });
      await page.reload();
      await expect(page.locator('.hero-photo img')).toHaveAttribute(
        'alt',
        `${names.sharp} — photo 2`,
      );
      expect(ai).toHaveLength(2);
      await page.getByRole('button', { name: 'Keep 1 · Delete 1', exact: true }).click();
      await expect(page.getByRole('button', { name: 'Choose folder', exact: true })).toHaveCount(0);
      for (const [name, bytes] of originals)
        expect(await readFile(join(folder, name))).toEqual(bytes);
      await page.getByRole('button', { name: 'Back to your picks', exact: true }).click();
      expect(await readFile(join(folder, names.blurry))).toEqual(originals.get(names.blurry));
      await page.getByRole('button', { name: 'Keep 1 · Delete 1', exact: true }).click();
      await page.screenshot({ path: join(reportDir, '02-confirmation.png') });
      await page.getByRole('button', { name: 'Delete 1 photo', exact: true }).click();
      await expect(
        page.getByRole('heading', { name: 'Similar photos 2', exact: true }),
      ).toBeVisible();
      expect(page.url()).not.toBe(firstRoute);
      expect(new URL(page.url()).pathname).toMatch(/^\/review\//);
      await expect(readFile(join(folder, names.blurry))).rejects.toMatchObject({ code: 'ENOENT' });
      expect(await readFile(join(homedir(), '.Trash', names.blurry))).toEqual(
        originals.get(names.blurry),
      );
      for (const name of [names.sharp, names.forest, names.forestCopy, names.single])
        expect(await readFile(join(folder, name))).toEqual(originals.get(name));
      expect(await readFile(join(folder, 'notes.txt'), 'utf8')).toBe(
        'Unrelated file: keep untouched.',
      );
      expect(pickerRequests).toBe(1);
      expect(ai).toHaveLength(2);
      await page.screenshot({ path: join(reportDir, '03-next-group.png') });
      const report = {
        passed: true,
        checkedAt: new Date().toISOString(),
        nativePickerRequests: pickerRequests,
        pickerMode: reuseSelection
          ? 'reuse-human-confirmed-disposable-folder'
          : 'real-native-dialog',
        actualAiRequests: ai.length,
        models: [...new Set(ai.map(result => result.model))],
        sharpLaterFrameChosen: true,
        unchangedBeforeConfirmation: true,
        cancellationPreservedFiles: true,
        actualMacTrashVerified: true,
        keptOriginalSha256: createHash('sha256').update(originals.get(names.sharp)!).digest('hex'),
        nextGroupOpened: true,
        reloadPreservedAiAndAccess: true,
        remainingPhotoCount: (await readdir(folder)).filter(name => name.endsWith('.jpg')).length,
        ai,
      };
      await writeFile(join(reportDir, 'report.json'), JSON.stringify(report, null, 2));
      await writeFile(join(reportDir, 'progress.json'), JSON.stringify({ stage: 'passed' }));
      console.log(
        'Live workflow verified: one folder-open request, two REAL vision requests, confirmed REAL macOS Trash, next group.',
      );
    } finally {
      // Restore only this uniquely named disposable test file before removing fixtures.
      try {
        await rename(join(homedir(), '.Trash', names.blurry), join(folder, names.blurry));
      } catch {
        /* It may not have moved if the test stopped earlier. */
      }
      await new Promise<void>(resolve => server.close(() => resolve()));
      await rm(folder, { recursive: true, force: true });
    }
  },
);
