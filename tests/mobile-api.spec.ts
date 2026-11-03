import { test, expect } from './fixtures';
import { createServer, get } from 'node:http';
import { createMobileMiddleware } from '../server/mobile-api';

test('mobile API requires its separate access token and never returns the OpenAI key', async () => {
  const accessToken = 'disposable-test-access-token-123456';
  const upstreamKey = 'disposable-upstream-test-key';
  const server = createServer(
    createMobileMiddleware({ apiKey: upstreamKey, model: 'test-model', accessToken }),
  );
  await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
  const address = server.address();
  if (!address || typeof address === 'string') throw new Error('No test address');
  const url = `http://127.0.0.1:${address.port}/api/ai/status`;
  try {
    expect((await fetch(url)).status).toBe(401);
    expect((await fetch(url, { headers: { Authorization: 'Bearer wrong-token' } })).status).toBe(
      401,
    );
    const response = await fetch(url, { headers: { Authorization: `Bearer ${accessToken}` } });
    expect(response.status).toBe(200);
    const body = await response.text();
    expect(JSON.parse(body)).toMatchObject({ configured: true, model: 'test-model' });
    expect(body).not.toContain(upstreamKey);
    expect(body).not.toContain(accessToken);
    const folders = await fetch(url.replace('/api/ai/status', '/api/folders/open'), {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    expect(folders.status).toBe(404);
    // The phone reaches this service by its network name, so token auth, not loopback, protects it.
    const remoteStatus = (authorization: string) =>
      new Promise<number>((resolve, reject) => {
        get(
          {
            host: '127.0.0.1',
            port: address.port,
            path: '/api/ai/status',
            headers: { Host: 'pixora.example', Authorization: authorization },
          },
          incoming => {
            incoming.resume();
            resolve(incoming.statusCode!);
          },
        ).on('error', reject);
      });
    expect(await remoteStatus(`Bearer ${accessToken}`)).toBe(200);
    expect(await remoteStatus('Bearer wrong-token')).toBe(401);
  } finally {
    await new Promise<void>(resolve => server.close(() => resolve()));
  }
});
