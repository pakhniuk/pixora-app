import { test, expect } from './fixtures';
import { createServer, request as httpRequest } from 'node:http';
import type { AddressInfo } from 'node:net';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createAiMiddleware } from '../server/ai';

let fixture: string;
test.beforeAll(async ({ browser }) => {
  fixture = await mkdtemp(join(tmpdir(), 'pixora-ranking-'));
  const page = await browser.newPage();
  await page.goto('/');
  const images = await page.evaluate(async () => {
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
    const blurry = canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
    return { sharp, blurry };
  });
  await Promise.all([
    writeFile(join(fixture, '01-blurry.jpg'), Buffer.from(images.blurry, 'base64')),
    writeFile(join(fixture, '02-sharp.jpg'), Buffer.from(images.sharp, 'base64')),
    writeFile(join(fixture, '03-alternative.jpg'), Buffer.from(images.sharp, 'base64')),
  ]);
  await page.close();
});
test.afterAll(async () => {
  await rm(fixture, { recursive: true, force: true });
});

test('a sharp later frame is recommended without rearranging the original series', async ({
  page,
}) => {
  await page.goto('/');
  await page.getByLabel('Choose a photo folder').setInputFiles(fixture);
  await expect(page.getByRole('button', { name: 'Change folder' })).toBeEnabled();
  await page.getByRole('link', { name: 'Review this group' }).click();
  await expect(
    page.getByRole('button', { name: 'Preview photo 2, Best shot.', exact: false }),
  ).toHaveAttribute('aria-pressed', 'true');
  const names = await page
    .locator('.thumbnail img')
    .evaluateAll(images => images.map(image => image.getAttribute('alt')));
  expect(names).toEqual([
    '01-blurry.jpg — photo 1',
    '02-sharp.jpg — photo 2',
    '03-alternative.jpg — photo 3',
  ]);
  await expect(page.locator('.hero-photo img')).toHaveAttribute('alt', '02-sharp.jpg — photo 2');
  await page.getByRole('button', { name: 'Compare', exact: true }).click();
  await expect(page.locator('.comparison figure').first().locator('img')).toHaveAttribute(
    'alt',
    '02-sharp.jpg — photo 2',
  );
  await expect(page.locator('.comparison figure').last().locator('img')).toHaveAttribute(
    'alt',
    '01-blurry.jpg — photo 1',
  );
});

test('AI selects a different frame, explains it, and persists its recommendation', async ({
  page,
}) => {
  await page.route('**/api/ai/status', route =>
    route.fulfill({ json: { configured: true, provider: 'OpenAI', model: 'test-vision' } }),
  );
  await page.route('**/api/ai/best-shot', async route => {
    const body = route.request().postDataJSON() as { photos: { id: string; image: string }[] };
    expect(body.photos).toHaveLength(3);
    expect(body.photos.every(photo => photo.image.startsWith('data:image/jpeg;base64,'))).toBe(
      true,
    );
    expect(Object.keys(body.photos[0]).sort()).toEqual(['id', 'image']);
    await route.fulfill({
      json: {
        bestShotId: body.photos[2].id,
        reason: 'The third frame has the strongest composition.',
        confidence: 'medium',
        model: 'test-vision',
        analyzedAt: '2026-10-27T12:00:00Z',
      },
    });
  });
  await page.goto('/');
  await page.getByLabel('Choose a photo folder').setInputFiles(fixture);
  await expect(page.getByRole('button', { name: 'Change folder' })).toBeEnabled();
  await page.getByRole('link', { name: 'Review this group' }).click();
  await page.getByRole('button', { name: 'Analyze with AI' }).click();
  await expect(page.getByRole('heading', { name: 'Compared by AI' })).toBeVisible();
  await expect(
    page.getByRole('button', { name: 'Preview photo 3, Best shot.', exact: false }),
  ).toHaveAttribute('aria-pressed', 'true');
  await expect(page.getByRole('button', { name: 'Keep 1 · Set aside 2' })).toBeVisible();
  await expect(page.getByText('AI pick', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Why this Best shot?' }).click();
  await expect(page.getByText('The third frame has the strongest composition.')).toBeVisible();
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Compared by AI' })).toBeVisible();
  await expect(page.locator('.hero-photo img')).toHaveAttribute(
    'alt',
    '03-alternative.jpg — photo 3',
  );
  await expect(page.getByRole('button', { name: 'Keep this photo' })).toHaveAttribute(
    'aria-pressed',
    'true',
  );
});

test('API failure leaves manual picks unchanged; low confidence is explicit', async ({ page }) => {
  let attempt = 0;
  await page.route('**/api/ai/status', route => route.fulfill({ json: { configured: true } }));
  await page.route('**/api/ai/best-shot', async route => {
    attempt++;
    if (attempt === 1) {
      await route.fulfill({ status: 429, json: { error: 'AI quota is exhausted.' } });
      return;
    }
    const body = route.request().postDataJSON() as { photos: { id: string }[] };
    await route.fulfill({
      json: {
        bestShotId: body.photos[2].id,
        reason: 'These frames are nearly identical; choose your favorite.',
        confidence: 'low',
        model: 'test-vision',
        analyzedAt: '2026-10-27T12:00:00Z',
      },
    });
  });
  await page.goto('/');
  await page.getByLabel('Choose a photo folder').setInputFiles(fixture);
  await expect(page.getByRole('button', { name: 'Change folder' })).toBeEnabled();
  await page.getByRole('link', { name: 'Review this group' }).click();
  await page.getByRole('button', { name: 'Preview photo 1.', exact: false }).click();
  await page.getByRole('button', { name: 'Keep this photo' }).click();
  await page.getByRole('button', { name: 'Analyze with AI' }).click();
  await expect(page.getByRole('alert')).toContainText('quota');
  await expect(page.getByRole('button', { name: 'Keep 2 · Set aside 1' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Compared by AI' })).toHaveCount(0);
  await page.getByRole('button', { name: 'Analyze with AI' }).click();
  await expect(page.getByText('Similar quality · AI is unsure · OpenAI')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Keep all 3 photos' })).toBeVisible();
});

test('cancelling AI comparison preserves the previous suggestion and selections', async ({
  page,
}) => {
  await page.route('**/api/ai/status', route => route.fulfill({ json: { configured: true } }));
  await page.route('**/api/ai/best-shot', async route => {
    await new Promise(resolve => setTimeout(resolve, 500));
    await route.abort().catch(() => {});
  });
  await page.goto('/');
  await page.getByLabel('Choose a photo folder').setInputFiles(fixture);
  await expect(page.getByRole('button', { name: 'Change folder' })).toBeEnabled();
  await page.getByRole('link', { name: 'Review this group' }).click();
  await page.getByRole('button', { name: 'Analyze with AI' }).click();
  await page.getByRole('button', { name: 'Cancel AI comparison' }).click();
  await expect(page.getByRole('button', { name: 'Analyze with AI' })).toBeEnabled();
  await expect(page.getByRole('heading', { name: 'Compared by AI' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Keep 1 · Set aside 2' })).toBeVisible();
  await expect(
    page.getByRole('button', { name: 'Preview photo 2, Best shot.', exact: false }),
  ).toHaveAttribute('aria-pressed', 'true');
  await expect(page.getByRole('alert')).toHaveCount(0);
});

test('does not upload photos when AI is not configured', async ({ page }) => {
  let uploads = 0;
  await page.route('**/api/ai/status', route => route.fulfill({ json: { configured: false } }));
  await page.route('**/api/ai/best-shot', route => {
    uploads++;
    return route.abort();
  });
  await page.goto('/');
  await page.getByLabel('Choose a photo folder').setInputFiles(fixture);
  await expect(page.getByRole('button', { name: 'Change folder' })).toBeEnabled();
  await page.getByRole('link', { name: 'Review this group' }).click();
  await page.getByRole('button', { name: 'Connect AI' }).click();
  await expect(page.getByText('cp .env.example .env.local', { exact: true })).toBeVisible();
  expect(uploads).toBe(0);
});

test('server sends vision inputs with a private key, validates model IDs, and covers large groups', async ({
  request,
}) => {
  const seen = new Set<string>();
  let mode: 'valid' | 'invalid' | 'refusal' = 'valid';
  let calls = 0;
  const fetcher: typeof fetch = async (_url, init) => {
    calls++;
    expect(new Headers(init?.headers).get('Authorization')).toBe('Bearer server-test-key');
    const body = JSON.parse(String(init?.body));
    expect(body.store).toBe(false);
    expect(body.text.format.strict).toBe(true);
    expect(
      body.input[0].content.filter((part: { type: string }) => part.type === 'input_image').length,
    ).toBeGreaterThan(1);
    const ids = body.text.format.schema.properties.bestShotId.enum as string[];
    ids.forEach(id => seen.add(id));
    return new Response(
      JSON.stringify({
        status: 'completed',
        output: [
          {
            type: 'message',
            content:
              mode === 'refusal'
                ? [{ type: 'refusal', refusal: 'Cannot compare' }]
                : [
                    {
                      type: 'output_text',
                      text: JSON.stringify({
                        bestShotId: mode === 'invalid' ? 'unknown-photo' : ids.at(-1),
                        confidence: 'high',
                        reason: 'The selected image has clearer visible detail.',
                      }),
                    },
                  ],
          },
        ],
      }),
      { status: 200, headers: { 'Content-Type': 'application/json' } },
    );
  };
  const middleware = createAiMiddleware({
    apiKey: 'server-test-key',
    model: 'test-model',
    fetcher,
  });
  const server = createServer((req, res) => {
    void middleware(req, res, () => {
      res.writeHead(404);
      res.end();
    });
  });
  await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
  const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const photos = Array.from({ length: 13 }, (_, i) => ({
    id: `photo-${i}`,
    image: 'data:image/jpeg;base64,YQ==',
  }));
  try {
    const status = await request.get(`${url}/api/ai/status`);
    expect(await status.text()).not.toContain('server-test-key');
    const result = await request.post(`${url}/api/ai/best-shot`, { data: { photos } });
    expect(result.status()).toBe(200);
    expect((await result.json()).bestShotId).toBe('photo-12');
    expect(seen.size).toBe(13);
    expect(calls).toBe(2);
    mode = 'invalid';
    expect(
      (
        await request.post(`${url}/api/ai/best-shot`, { data: { photos: photos.slice(0, 2) } })
      ).status(),
    ).toBe(502);
    mode = 'refusal';
    expect(
      (
        await request.post(`${url}/api/ai/best-shot`, { data: { photos: photos.slice(0, 2) } })
      ).status(),
    ).toBe(502);
    const before = calls;
    expect(
      (
        await request.post(`${url}/api/ai/best-shot`, { data: { photos: [photos[0], photos[0]] } })
      ).status(),
    ).toBe(400);
    expect(
      (
        await request.post(`${url}/api/ai/best-shot`, {
          data: { photos: [{ id: 'url', image: 'https://example.com/photo.jpg' }, photos[0]] },
        })
      ).status(),
    ).toBe(400);
    expect(
      (
        await request.post(`${url}/api/ai/best-shot`, {
          headers: { Origin: 'https://another-site.example' },
          data: { photos: photos.slice(0, 2) },
        })
      ).status(),
    ).toBe(403);
    expect(calls).toBe(before);
  } finally {
    await new Promise<void>(resolve => server.close(() => resolve()));
  }
});

test('AI route accepts only same-origin requests addressed to the loopback server', async () => {
  let calls = 0;
  const fetcher: typeof fetch = async () => {
    calls++;
    return new Response('{}', { status: 500 });
  };
  const middleware = createAiMiddleware({
    apiKey: 'server-test-key',
    model: 'test-model',
    fetcher,
  });
  const server = createServer((req, res) => {
    void middleware(req, res, () => {
      res.writeHead(404);
      res.end();
    });
  });
  await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
  const port = (server.address() as AddressInfo).port;
  const local = `127.0.0.1:${port}`;
  const send = (method: string, path: string, headers: Record<string, string>) =>
    new Promise<number>((resolve, reject) => {
      const outgoing = httpRequest({ host: '127.0.0.1', port, method, path, headers }, incoming => {
        incoming.resume();
        resolve(incoming.statusCode!);
      });
      outgoing.on('error', reject);
      outgoing.end(method === 'POST' ? JSON.stringify({ photos: [] }) : undefined);
    });
  const post = (headers: Record<string, string>) =>
    send('POST', '/api/ai/best-shot', { 'Content-Type': 'application/json', ...headers });
  try {
    expect(await send('GET', '/api/ai/status', { Host: local })).toBe(200);
    expect(await send('GET', '/api/ai/status', { Host: `localhost:${port}` })).toBe(200);
    expect(await send('GET', '/api/ai/status', { Host: local, Origin: `http://${local}` })).toBe(
      200,
    );
    expect(await send('GET', '/api/ai/status', { Host: 'photos.example' })).toBe(403);
    expect(await send('GET', '/api/ai/status', { Host: `192.168.1.20:${port}` })).toBe(403);
    expect(await post({ Host: 'attacker.example', Origin: 'http://attacker.example' })).toBe(403);
    expect(await post({ Host: local, Origin: 'https://attacker.example' })).toBe(403);
    expect(await post({ Host: local, Origin: 'null' })).toBe(403);
    expect(await post({ Host: local, 'Sec-Fetch-Site': 'cross-site' })).toBe(403);
    expect(await post({ Host: local })).toBe(400);
    expect(calls).toBe(0);
  } finally {
    await new Promise<void>(resolve => server.close(() => resolve()));
  }
});
