import type { IncomingMessage, ServerResponse } from 'node:http';
import { timingSafeEqual } from 'node:crypto';
import { createAiMiddleware } from './ai.ts';

export function createMobileMiddleware(settings: {
  apiKey: string;
  model: string;
  accessToken: string;
  fetcher?: typeof fetch;
}) {
  if (settings.accessToken.length < 24)
    throw new Error('Use a server access token of at least 24 characters.');
  const expected = Buffer.from(`Bearer ${settings.accessToken}`);
  const ai = createAiMiddleware(settings, { allowRemoteHosts: true });
  return (request: IncomingMessage, response: ServerResponse) => {
    const supplied = Buffer.from(request.headers.authorization || '');
    response.setHeader('Cache-Control', 'no-store');
    if (supplied.length !== expected.length || !timingSafeEqual(supplied, expected)) {
      response.writeHead(401, { 'Content-Type': 'application/json', 'WWW-Authenticate': 'Bearer' });
      response.end(
        JSON.stringify({
          error: 'The server access token is missing or invalid. Check iPhone Settings in Pixora.',
        }),
      );
      return;
    }
    void ai(request, response, () => {
      response.writeHead(404, { 'Content-Type': 'application/json' });
      response.end(JSON.stringify({ error: 'Unknown API endpoint.' }));
    });
  };
}
