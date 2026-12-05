import { test, expect } from './fixtures';
import type { Page } from '@playwright/test';
import {
  copyFile,
  mkdir,
  mkdtemp,
  readFile,
  readdir,
  rename,
  rm,
  symlink,
  writeFile,
} from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, join } from 'node:path';
import { createServer } from 'node:http';
import { createHash } from 'node:crypto';
import { createFolderMiddleware } from '../server/folders';

type Fixture = Awaited<ReturnType<typeof setup>>;
async function setup(
  page: Page,
  options: {
    count?: number;
    failAfter?: number;
    delay?: number;
    cancel?: boolean;
    wrong?: boolean;
  } = {},
) {
  const temp = await mkdtemp(join(tmpdir(), 'pixora-delete-'));
  const folder = join(temp, 'My photos'),
    trash = join(temp, 'Trash'),
    wrong = join(temp, 'Other photos');
  await Promise.all([
    mkdir(join(folder, 'Burst'), { recursive: true }),
    mkdir(trash),
    mkdir(wrong),
  ]);
  for (let i = 1; i <= (options.count || 2); i++)
    await copyFile('public/photos/lake.jpg', join(folder, 'Burst', `${i}.jpg`));
  await copyFile('public/photos/forest.jpg', join(folder, 'other.jpg'));
  await writeFile(join(folder, 'notes.txt'), 'Never delete unrelated files');
  const original = await readFile(join(folder, 'Burst', '1.jpg'));
  let calls = 0,
    chooses = 0;
  const middleware = createFolderMiddleware({
    choose: async () => {
      chooses++;
      if (options.cancel) throw new Error('Cancelled');
      return options.wrong ? wrong : folder;
    },
    trash: async path => {
      if (options.delay) await new Promise(resolve => setTimeout(resolve, options.delay));
      if (options.failAfter !== undefined && calls >= options.failAfter)
        throw new Error('Permission denied');
      calls++;
      await rename(path, join(trash, basename(path)));
    },
  });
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
  const base = `http://127.0.0.1:${address.port}`;
  await page.route('**/api/folders/**', async route => {
    const request = route.request();
    const response = await fetch(base + new URL(request.url()).pathname, {
      method: request.method(),
      headers: { 'Content-Type': 'application/json' },
      body: request.postData() || undefined,
    });
    await route.fulfill({
      status: response.status,
      contentType: response.headers.get('content-type') || 'application/json',
      body: Buffer.from(await response.arrayBuffer()),
    });
  });
  await page.goto('/');
  await page.getByLabel('Choose a photo folder').setInputFiles(folder);
  await expect(page.getByRole('button', { name: 'Change folder' })).toBeEnabled();
  await page.getByRole('link', { name: 'Review this group' }).click();
  return {
    temp,
    folder,
    trash,
    original,
    base,
    calls: () => calls,
    chooses: () => chooses,
    close: async () => {
      await new Promise<void>(resolve => server.close(() => resolve()));
      await rm(temp, { recursive: true, force: true });
    },
  };
}
async function openConfirmation(page: Page, extras = 1) {
  await page.getByRole('button', { name: `Keep 1 · Delete ${extras}`, exact: true }).click();
  await expect(page.getByRole('dialog')).toContainText('macOS Trash');
}
async function connect(page: Page) {
  await page.getByRole('button', { name: 'Choose folder', exact: true }).click();
  await expect(
    page.getByRole('button', { name: /^Delete \d+ photos?$/, exact: true }),
  ).toBeVisible();
}
async function checkUnrelated(f: Fixture) {
  expect(await readFile(join(f.folder, 'Burst', '1.jpg'))).toEqual(f.original);
  expect(await readFile(join(f.folder, 'notes.txt'), 'utf8')).toBe('Never delete unrelated files');
  expect(await readFile(join(f.folder, 'other.jpg'))).toEqual(
    await readFile('public/photos/forest.jpg'),
  );
}

test('confirmation moves only extras on disk, retains favorites and updates cached review after reset/reload', async ({
  page,
}) => {
  const f = await setup(page);
  try {
    await openConfirmation(page);
    await expect(page.getByRole('dialog')).toContainText('My photos/Burst/1.jpg');
    await expect(page.getByRole('dialog')).toContainText('My photos/Burst/2.jpg');
    await page.getByRole('button', { name: 'Back to your picks' }).click();
    expect(f.chooses()).toBe(0);
    expect(f.calls()).toBe(0);
    await openConfirmation(page);
    await connect(page);
    expect(f.calls()).toBe(0);
    await page.getByRole('button', { name: 'Delete 1 photo', exact: true }).click();
    await expect(page.getByRole('heading', { name: 'other.jpg', exact: true })).toBeVisible();
    await expect(page).toHaveURL(/\/review\//);
    await expect(page.getByRole('dialog')).toHaveCount(0);
    expect(await readdir(join(f.folder, 'Burst'))).toEqual(['1.jpg']);
    expect(await readFile(join(f.trash, '2.jpg'))).toEqual(f.original);
    await checkUnrelated(f);
    await page.reload();
    await expect(page.getByRole('heading', { name: 'other.jpg', exact: true })).toBeVisible();
    await page.getByRole('link', { name: 'Groups', exact: true }).click();
    await expect(page.getByText('2 photos · Includes subfolders')).toBeVisible();
    await page.getByRole('button', { name: 'Reset review', exact: true }).click();
    await page.getByRole('link', { name: 'Review this group' }).click();
    await expect(page.locator('.thumbnail')).toHaveCount(1);
    await expect(page.getByRole('button', { name: 'Finish review' })).toBeVisible();
  } finally {
    await f.close();
  }
});

test('cancelled access and a different folder cannot move any file', async ({ page }) => {
  for (const mode of ['cancel', 'wrong'] as const) {
    const f = await setup(page, { [mode]: true });
    try {
      await openConfirmation(page);
      await page.getByRole('button', { name: 'Choose folder', exact: true }).click();
      await expect(page.getByRole('alert')).toContainText(
        mode === 'cancel' ? 'cancelled or denied' : 'No photos found',
      );
      expect(f.calls()).toBe(0);
      await checkUnrelated(f);
      expect(await readdir(join(f.folder, 'Burst'))).toHaveLength(2);
    } finally {
      await f.close();
    }
    await page.evaluate(async () => {
      localStorage.clear();
      await new Promise<void>(resolve => {
        const r = indexedDB.deleteDatabase('pixora-photos');
        r.onsuccess = () => resolve();
      });
    });
  }
});

test('changing a favorite after connecting fails preflight before any extra moves', async ({
  page,
}) => {
  const f = await setup(page);
  try {
    await openConfirmation(page);
    await connect(page);
    await writeFile(join(f.folder, 'Burst', '1.jpg'), 'Replaced by another app');
    await page.getByRole('button', { name: 'Delete 1 photo', exact: true }).click();
    await expect(page.getByRole('alert')).toContainText('changed since import');
    expect(f.calls()).toBe(0);
    expect(await readdir(join(f.folder, 'Burst'))).toHaveLength(2);
    expect(await readdir(f.trash)).toHaveLength(0);
  } finally {
    await f.close();
  }
});

test('permission failure partway through reconciles real outcomes without resurrecting removed files', async ({
  page,
}) => {
  const f = await setup(page, { count: 3, failAfter: 1 });
  try {
    await openConfirmation(page, 2);
    await connect(page);
    await page.getByRole('button', { name: 'Delete 2 photos', exact: true }).click();
    await expect(page.getByText('Some extras moved to Trash.')).toBeVisible();
    expect(await readdir(join(f.folder, 'Burst'))).toEqual(['1.jpg', '3.jpg']);
    await checkUnrelated(f);
    await page.reload();
    await page.getByRole('link', { name: 'Review this group' }).click();
    await expect(page.locator('.thumbnail')).toHaveCount(2);
    await expect(
      page.getByRole('button', { name: 'Keep 1 · Delete 1', exact: true }),
    ).toBeVisible();
  } finally {
    await f.close();
  }
});

test('reload during a deletion recovers the operation and does not run deletion twice', async ({
  page,
}) => {
  const f = await setup(page, { delay: 800 });
  try {
    await openConfirmation(page);
    await connect(page);
    await page.getByRole('button', { name: 'Delete 1 photo', exact: true }).click();
    await expect(page.getByRole('button', { name: 'Delete 1 photo', exact: true })).toBeDisabled();
    await page.reload();
    await expect(page.getByRole('heading', { name: 'other.jpg', exact: true })).toBeVisible();
    expect(f.calls()).toBe(1);
    await checkUnrelated(f);
    expect(await readdir(join(f.folder, 'Burst'))).toEqual(['1.jpg']);
  } finally {
    await f.close();
  }
});

test('server rejects traversal, linked files, cross-origin requests and duplicate removal', async ({
  page,
}) => {
  const f = await setup(page);
  const hash = createHash('sha256').update(f.original).digest('hex');
  const a = { id: 'kept-file', relativePath: 'My photos/Burst/1.jpg', sha256: hash };
  const b = { id: 'extra-file', relativePath: 'My photos/Burst/2.jpg', sha256: hash };
  const post = async (path: string, body: unknown, headers = {}) =>
    fetch(f.base + '/api/folders/' + path, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', ...headers },
      body: JSON.stringify(body),
    });
  try {
    expect(
      (await post('connect', { photos: [a] }, { Origin: 'https://evil.example' })).status,
    ).toBe(403);
    expect(
      (await post('connect', { photos: [{ ...a, relativePath: 'My photos/../secret.jpg' }] }))
        .status,
    ).toBe(409);
    await symlink(join(f.folder, 'Burst', '1.jpg'), join(f.folder, 'linked.jpg'));
    expect(
      (await post('connect', { photos: [{ ...a, relativePath: 'My photos/linked.jpg' }] })).status,
    ).toBe(409);
    const { token } = await (await post('connect', { photos: [a, b] })).json();
    const body = { token, operationId: 'safe-test-operation-123', keep: [a], remove: [b] };
    const first = await (await post('trash', body)).json();
    const second = await (await post('trash', body)).json();
    expect(first.result.removed).toEqual([b.id]);
    expect(second.result).toEqual(first.result);
    expect(f.calls()).toBe(1);
    expect((await post('trash', { ...body, remove: [a] })).status).toBe(400);
    await checkUnrelated(f);
  } finally {
    await f.close();
  }
});

// Explicit opt-in only: this test runs the real system Trash command on a disposable file.
test(
  'native macOS adapter moves a disposable file out of its original directory',
  { tag: '@native' },
  async () => {
    test.skip(
      process.env.PIXORA_NATIVE_TRASH_TEST !== '1' || process.platform !== 'darwin',
      'Requires an intentional macOS run with PIXORA_NATIVE_TRASH_TEST=1.',
    );
    const { moveToMacTrash } = await import('../server/folders');
    const { homedir } = await import('node:os');
    const { randomUUID } = await import('node:crypto');
    const temp = await mkdtemp(join(tmpdir(), 'pixora-native-trash-'));
    const name = `pixora-disposable-test-${randomUUID()}.jpg`;
    const original = join(temp, name),
      trashed = join(homedir(), '.Trash', name);
    try {
      await copyFile('public/photos/lake.jpg', original);
      const bytes = await readFile(original);
      await moveToMacTrash(original);
      await expect(readFile(original)).rejects.toMatchObject({ code: 'ENOENT' });
      // Some macOS privacy profiles restrict direct reads of .Trash. The system
      // command's success and absent source still verify its actual move.
      try {
        expect(await readFile(trashed)).toEqual(bytes);
        await rename(trashed, original);
      } catch (error) {
        if (!(
          error &&
          typeof error === 'object' &&
          'code' in error &&
          (error.code === 'EPERM' || error.code === 'EACCES')
        ))
          throw error;
      }
    } finally {
      await rm(temp, { recursive: true, force: true });
    }
  },
);

test('keeps multiple manually selected later frames and removes the original suggestion', async ({
  page,
}) => {
  const f = await setup(page, { count: 3 });
  try {
    await page.getByRole('button', { name: 'Keep this photo', exact: true }).click();
    await page.getByRole('button', { name: /^Preview photo 2\./ }).click();
    await page.getByRole('button', { name: 'Keep this photo', exact: true }).click();
    await page.getByRole('button', { name: /^Preview photo 3\./ }).click();
    await page.getByRole('button', { name: 'Keep this photo', exact: true }).click();
    await page.getByRole('button', { name: 'Keep 2 · Delete 1', exact: true }).click();
    await connect(page);
    await page.getByRole('button', { name: 'Delete 1 photo', exact: true }).click();
    await expect(page.getByRole('heading', { name: 'other.jpg', exact: true })).toBeVisible();
    await expect(page).toHaveURL(/\/review\//);
    await expect(page.getByRole('dialog')).toHaveCount(0);
    expect(await readdir(join(f.folder, 'Burst'))).toEqual(['2.jpg', '3.jpg']);
    expect(await readFile(join(f.folder, 'Burst', '2.jpg'))).toEqual(f.original);
    expect(await readFile(join(f.folder, 'Burst', '3.jpg'))).toEqual(f.original);
    expect(await readFile(join(f.trash, '1.jpg'))).toEqual(f.original);
    await page.getByRole('link', { name: 'Groups', exact: true }).click();
    await page.getByRole('button', { name: 'Reset review', exact: true }).click();
    await page.getByRole('link', { name: 'Review this group' }).click();
    await expect(page.locator('.thumbnail')).toHaveCount(2);
    await expect(page.locator('.hero-photo img')).toHaveAttribute('alt', /2.jpg/);
  } finally {
    await f.close();
  }
});

async function legacyImport(page: Page) {
  await page.evaluate(
    () =>
      new Promise<void>((resolve, reject) => {
        const request = indexedDB.open('pixora-photos', 1);
        request.onerror = () => reject(request.error);
        request.onsuccess = () => {
          const db = request.result,
            tx = db.transaction('library', 'readwrite'),
            store = tx.objectStore('library');
          const folder = store.get('folder'),
            selection = store.get('selection');
          selection.onsuccess = () => {
            const saved = folder.result;
            for (const group of saved.groups) for (const shot of group.shots) delete shot.sha256;
            const group = saved.groups[0];
            group.bestShotId = group.shots[2].id;
            group.aiReview = {
              model: 'cached-test-model',
              reason: 'Saved portrait comparison.',
              confidence: 'high',
              analyzedAt: '2026-10-01T00:00:00Z',
            };
            selection.result.kept[group.id] = [group.shots[1].id, group.shots[2].id];
            selection.result.manuallyEdited = [group.id];
            store.put(saved, 'folder');
            store.put(selection.result, 'selection');
          };
          tx.oncomplete = () => {
            db.close();
            resolve();
          };
          tx.onerror = () => {
            db.close();
            reject(tx.error);
          };
        };
      }),
  );
  await page.reload();
  await expect(page.getByRole('button', { name: 'Keep 2 · Delete 1', exact: true })).toBeVisible();
}

test('reconnects an older cached folder without losing AI results, manual picks or IDs and enables real deletion', async ({
  page,
}) => {
  const f = await setup(page, { count: 3 });
  let aiCalls = 0;
  await page.route('**/api/ai/best-shot', async route => {
    aiCalls++;
    await route.abort();
  });
  try {
    await legacyImport(page);
    const originalRoute = page.url();
    await page.getByRole('button', { name: 'Keep 2 · Delete 1', exact: true }).click();
    await expect(page.getByRole('button', { name: 'Choose folder', exact: true })).toBeVisible();
    await expect(page.getByRole('dialog')).toContainText(
      'Your AI picks and review progress stay saved',
    );
    await connect(page);
    expect(aiCalls).toBe(0);
    expect(f.calls()).toBe(0);
    expect(f.chooses()).toBe(1);
    await page.getByRole('button', { name: 'Back to your picks' }).click();
    await page.reload();
    expect(page.url()).toBe(originalRoute);
    await expect(
      page.getByRole('button', { name: 'Keep 2 · Delete 1', exact: true }),
    ).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Compared by AI', exact: true })).toBeVisible();
    await expect(page.locator('.hero-photo img')).toHaveAttribute('alt', /3.jpg/);
    await page.getByRole('button', { name: 'Keep 2 · Delete 1', exact: true }).click();
    await expect(page.getByRole('button', { name: 'Choose folder', exact: true })).toHaveCount(0);
    await page.getByRole('button', { name: 'Delete 1 photo', exact: true }).click();
    await expect(page.getByRole('heading', { name: 'other.jpg', exact: true })).toBeVisible();
    expect(await readdir(join(f.folder, 'Burst'))).toEqual(['2.jpg', '3.jpg']);
    expect(aiCalls).toBe(0);
  } finally {
    await f.close();
  }
});

test('legacy reconnection rejects changed originals without replacing cached picks or granting deletion', async ({
  page,
}) => {
  const f = await setup(page, { count: 3 });
  try {
    await legacyImport(page);
    await page.getByRole('button', { name: 'Keep 2 · Delete 1', exact: true }).click();
    // Keep the exact original size to exercise preview matching, not just size validation.
    const changed = Buffer.from(f.original);
    changed.fill(0, Math.floor(changed.length / 2));
    await writeFile(join(f.folder, 'Burst', '1.jpg'), changed);
    await page.getByRole('button', { name: 'Choose folder', exact: true }).click();
    await expect(page.getByRole('alert')).toBeVisible();
    await expect(page.getByRole('button', { name: 'Choose folder', exact: true })).toBeEnabled();
    expect(f.calls()).toBe(0);
    expect(f.chooses()).toBe(1);
    await page.getByRole('button', { name: 'Back to your picks' }).click();
    await page.reload();
    await expect(
      page.getByRole('button', { name: 'Keep 2 · Delete 1', exact: true }),
    ).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Compared by AI', exact: true })).toBeVisible();
    expect(await readdir(join(f.folder, 'Burst'))).toHaveLength(3);
  } finally {
    await f.close();
  }
});

test('chooses a folder once for import, reload and deletion with no extra connection steps', async ({
  page,
}) => {
  const f = await setup(page);
  try {
    await page.getByRole('link', { name: 'Groups', exact: true }).click();
    await page.getByRole('button', { name: 'Change folder', exact: true }).click();
    await expect(page.getByRole('button', { name: 'Change folder', exact: true })).toBeEnabled();
    expect(f.chooses()).toBe(1);
    await page.getByRole('link', { name: 'Review this group' }).click();
    await page.reload();
    await openConfirmation(page);
    await expect(page.getByRole('button', { name: 'Choose folder', exact: true })).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Connect folder', exact: true })).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Reconnect folder', exact: true })).toHaveCount(
      0,
    );
    await page.getByRole('button', { name: 'Delete 1 photo', exact: true }).click();
    await expect(page.getByRole('heading', { name: 'other.jpg', exact: true })).toBeVisible();
    expect(f.chooses()).toBe(1);
    expect(f.calls()).toBe(1);
    await checkUnrelated(f);
  } finally {
    await f.close();
  }
});

test('remembers native folder access after a server restart without reopening the picker', async ({
  page,
}) => {
  const f = await setup(page);
  const grantFile = join(f.temp, 'private', 'folders.json');
  let chooses = 0;
  const launch = async () => {
    const middleware = createFolderMiddleware(
      {
        choose: async () => {
          chooses++;
          return f.folder;
        },
        trash: async path => rename(path, join(f.trash, basename(path))),
      },
      grantFile,
    );
    const server = createServer(
      (req, res) =>
        void middleware(req, res, () => {
          res.writeHead(404);
          res.end();
        }),
    );
    await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
    const address = server.address();
    if (!address || typeof address === 'string') throw new Error('No server');
    return {
      base: `http://127.0.0.1:${address.port}`,
      close: () => new Promise<void>(resolve => server.close(() => resolve())),
    };
  };
  let bridge = await launch();
  try {
    const response = await fetch(bridge.base + '/api/folders/open', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: '{}',
    });
    const selected = await response.json();
    expect(selected.files).toHaveLength(3);
    expect(chooses).toBe(1);
    const { stat } = await import('node:fs/promises');
    expect((await stat(grantFile)).mode & 0o077).toBe(0);
    await bridge.close();
    bridge = await launch();
    const entry = selected.files.find((file: { name: string }) => file.name === '2.jpg');
    const photo = await fetch(`${bridge.base}/api/folders/file/${selected.token}/${entry.id}`);
    expect(Buffer.from(await photo.arrayBuffer())).toEqual(f.original);
    const hash = createHash('sha256').update(f.original).digest('hex');
    const outcome = await fetch(bridge.base + '/api/folders/trash', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        token: selected.token,
        operationId: 'persistent-folder-test',
        keep: [{ id: 'keep-one', relativePath: 'My photos/Burst/1.jpg', sha256: hash }],
        remove: [{ id: 'remove-two', relativePath: 'My photos/Burst/2.jpg', sha256: hash }],
      }),
    });
    expect((await outcome.json()).result.removed).toEqual(['remove-two']);
    expect(chooses).toBe(1);
    await checkUnrelated(f);
  } finally {
    await bridge.close();
    await f.close();
  }
});
