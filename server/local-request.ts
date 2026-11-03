import type { IncomingMessage } from 'node:http';

// True only for a same-origin request addressed to this machine's loopback server.
// A browser cannot forge Host or Origin, so this stops other sites and DNS rebinding.
export function isLocalAppRequest(request: IncomingMessage) {
  const host = request.headers.host || '';
  if (!/^(127\.0\.0\.1|localhost|\[::1\])(:\d+)?$/.test(host)) return false;
  if (request.headers['sec-fetch-site'] === 'cross-site') return false;
  const origin = request.headers.origin;
  if (!origin) return true;
  try {
    return new URL(origin).host === host;
  } catch {
    return false;
  }
}
