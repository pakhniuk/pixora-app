import { createServer as httpServer } from 'node:http';
import { createServer as httpsServer } from 'node:https';
import { randomBytes } from 'node:crypto';
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEnv } from 'vite';
import { createMobileMiddleware } from './mobile-api.ts';

// Secrets stay in the repository root's .env.local, shared with scripts/.
const env = {
  ...loadEnv('development', fileURLToPath(new URL('../..', import.meta.url)), ''),
  ...process.env,
};
const host = env.PIXORA_MOBILE_HOST || '127.0.0.1';
const port = Number(env.PIXORA_MOBILE_PORT || 5174);
const secure = Boolean(env.PIXORA_TLS_CERT && env.PIXORA_TLS_KEY);
if (!secure && !['127.0.0.1', 'localhost', '::1'].includes(host))
  throw new Error(
    'HTTPS certificate and key are required before binding the mobile AI server outside loopback.',
  );
const privateDirectory = join(process.cwd(), '.pixora-local');
await mkdir(privateDirectory, { recursive: true, mode: 0o700 });
const tokenFile = join(privateDirectory, 'mobile-access-token');
let token = env.PIXORA_CLIENT_TOKEN;
if (!token) {
  try {
    token = (await readFile(tokenFile, 'utf8')).trim();
  } catch (error) {
    if (!(error && typeof error === 'object' && 'code' in error && error.code === 'ENOENT'))
      throw error;
    token = randomBytes(32).toString('hex');
    await writeFile(tokenFile, token, { mode: 0o600, flag: 'wx' });
  }
}
const middleware = createMobileMiddleware({
  apiKey: env.OPENAI_API_KEY || '',
  model: env.OPENAI_VISION_MODEL || 'gpt-5.6-terra',
  accessToken: token,
});
const server = secure
  ? httpsServer(
      { cert: await readFile(env.PIXORA_TLS_CERT!), key: await readFile(env.PIXORA_TLS_KEY!) },
      middleware,
    )
  : httpServer(middleware);
server.listen(port, host, () => {
  console.log(`Pixora mobile AI: ${secure ? 'https' : 'http'}://${host}:${port}`);
  console.log(
    'Server token is stored privately in .pixora-local/mobile-access-token (or supplied via PIXORA_CLIENT_TOKEN). Never use your OpenAI key in the iPhone app.',
  );
});
