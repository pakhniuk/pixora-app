import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { createHash, randomUUID } from 'node:crypto';
import { createReadStream, existsSync } from 'node:fs';
import { lstat, realpath, readdir, readFile, mkdir, writeFile, rename } from 'node:fs/promises';
import { basename, dirname, join, sep } from 'node:path';
import type { IncomingMessage, ServerResponse } from 'node:http';
import type { Plugin } from 'vite';
import { isLocalAppRequest } from './local-request.ts';

const execute = promisify(execFile);
export type FileProof = { id: string; relativePath: string; sha256: string };
export type DeleteResult = { removed: string[]; error?: string };
type Platform = { choose: () => Promise<string>; trash: (path: string) => Promise<void> };
export async function moveToMacTrash(path: string) {
  await execute('/usr/bin/trash', ['-s', path], { timeout: 30_000 });
}
export async function chooseMacFolder(defaultLocation?: string) {
  const script =
    'on run argv\n' +
    'set promptText to "Choose a photo folder for Pixora. Files move to Trash only after your confirmation."\n' +
    'if (count of argv) > 0 then\n' +
    'return POSIX path of (choose folder with prompt promptText default location ((POSIX file (item 1 of argv)) as alias))\n' +
    'else\nreturn POSIX path of (choose folder with prompt promptText)\nend if\nend run';
  return (
    await execute(
      '/usr/bin/osascript',
      ['-e', script, ...(defaultLocation ? [defaultLocation] : [])],
      { timeout: 300_000 },
    )
  ).stdout
    .trimEnd()
    .replace(/\/$/, '');
}
const macOS: Platform = { choose: () => chooseMacFolder(), trash: moveToMacTrash };
class FolderError extends Error {
  constructor(
    public status: number,
    message: string,
  ) {
    super(message);
  }
}
const fail = (message: string): never => {
  throw new FolderError(409, message);
};
async function digest(path: string) {
  const hash = createHash('sha256');
  for await (const chunk of createReadStream(path)) hash.update(chunk);
  return hash.digest('hex');
}
async function exists(path: string) {
  try {
    await lstat(path);
    return true;
  } catch (error) {
    if (error && typeof error === 'object' && 'code' in error && error.code === 'ENOENT')
      return false;
    throw error;
  }
}
async function safeFile(root: string, relativePath: string): Promise<string> {
  const parts = relativePath.split('/');
  if (
    parts.shift() !== basename(root) ||
    !parts.length ||
    parts.some(p => !p || p === '.' || p === '..' || p.includes('\\') || p.includes('\0'))
  )
    fail('Choose the same folder you imported. No files were moved.');
  let path = root;
  for (let i = 0; i < parts.length; i++) {
    path = join(path, parts[i]);
    const stat = await lstat(path).catch(() =>
      fail('A photo is missing or unavailable. Choose the folder again to refresh it.'),
    );
    if (stat.isSymbolicLink() || (i < parts.length - 1 ? !stat.isDirectory() : !stat.isFile()))
      fail('Linked or changed files cannot be removed. Choose the folder again.');
  }
  const resolved = await realpath(path);
  if (!resolved.startsWith(root + sep)) fail('The file is outside the selected folder.');
  return path;
}
async function verifiedPath(root: string, proof: FileProof) {
  const path = await safeFile(root, proof.relativePath);
  if ((await digest(path)) !== proof.sha256)
    fail('A photo has changed since import. Choose the folder again before deleting anything.');
  return path;
}
type NativeFile = {
  id: string;
  name: string;
  relativePath: string;
  size: number;
  modified: number;
};
type Grant = { root: string; expires: number; files?: NativeFile[] };
async function listPhotos(root: string): Promise<NativeFile[]> {
  const files: NativeFile[] = [];
  async function walk(directory: string, prefix: string) {
    for (const entry of await readdir(directory, { withFileTypes: true })) {
      if (entry.isSymbolicLink()) continue;
      const path = join(directory, entry.name),
        relativePath = `${prefix}/${entry.name}`;
      if (entry.isDirectory()) await walk(path, relativePath);
      else if (
        entry.isFile() &&
        /\.(jpe?g|png|webp|avif|gif|bmp|heic|heif|tiff?|dng|raw|cr2|cr3|nef|arw|raf|orf|rw2)$/i.test(
          entry.name,
        )
      ) {
        const stat = await lstat(path);
        files.push({
          id: randomUUID(),
          name: entry.name,
          relativePath,
          size: stat.size,
          modified: stat.mtimeMs,
        });
      }
    }
  }
  await walk(root, basename(root));
  return files;
}
function proofs(value: unknown): FileProof[] {
  if (!Array.isArray(value) || !value.length || value.length > 5000)
    throw new FolderError(400, 'Invalid photo list.');
  return value.map(item => {
    if (
      !item ||
      typeof item.id !== 'string' ||
      !/^[\w-]{1,100}$/.test(item.id) ||
      typeof item.relativePath !== 'string' ||
      item.relativePath.length > 4096 ||
      !/^[a-f0-9]{64}$/.test(item.sha256)
    )
      throw new FolderError(400, 'Choose the folder again to enable safe file deletion.');
    return { id: item.id, relativePath: item.relativePath, sha256: item.sha256 };
  });
}
async function readBody(request: IncomingMessage) {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > 2 * 1024 * 1024) throw new FolderError(413, 'This deletion request is too large.');
    chunks.push(chunk);
  }
  try {
    return JSON.parse(Buffer.concat(chunks).toString()) as Record<string, unknown>;
  } catch {
    throw new FolderError(400, 'Invalid request.');
  }
}
export function createFolderMiddleware(
  platform: Platform | null = process.platform === 'darwin' && existsSync('/usr/bin/trash')
    ? macOS
    : null,
  grantFile?: string,
) {
  const grants = new Map<string, Grant>();
  let loadFailed = false;
  const loaded = grantFile
    ? readFile(grantFile, 'utf8')
        .then(value => {
          for (const [token, grant] of Object.entries(JSON.parse(value) as Record<string, Grant>))
            grants.set(token, grant);
        })
        .catch(error => {
          if (error.code !== 'ENOENT') loadFailed = true;
        })
    : Promise.resolve();
  async function persistGrants() {
    if (!grantFile) return;
    await mkdir(dirname(grantFile), { recursive: true, mode: 0o700 });
    const temporary = `${grantFile}.${randomUUID()}.tmp`;
    await writeFile(temporary, JSON.stringify(Object.fromEntries(grants)), { mode: 0o600 });
    await rename(temporary, grantFile);
  }
  const operations = new Map<
    string,
    { signature: string; state: 'running' | 'done'; result: DeleteResult }
  >();
  let busy = false;
  return async (request: IncomingMessage, response: ServerResponse, next: () => void) => {
    const path = request.url?.split('?')[0] || '';
    if (!path.startsWith('/api/folders/')) {
      next();
      return;
    }
    const send = (status: number, body: unknown) => {
      response.writeHead(status, {
        'Content-Type': 'application/json',
        'Cache-Control': 'no-store',
      });
      response.end(JSON.stringify(body));
    };
    try {
      // This bridge only runs on the user's loopback server, never a remote deployment.
      if (!isLocalAppRequest(request))
        throw new FolderError(403, 'Only the local Pixora app can access folders.');
      if (path === '/api/folders/status' && request.method === 'GET') {
        send(200, { available: Boolean(platform), destination: 'Trash' });
        return;
      }
      await loaded;
      if (loadFailed)
        throw new FolderError(
          500,
          'Saved folder access could not be read. Check local app storage permissions.',
        );
      if (!platform)
        throw new FolderError(
          501,
          'Moving originals to Trash is available in the local macOS app.',
        );
      if (path.startsWith('/api/folders/operations/') && request.method === 'GET') {
        const op = operations.get(path.slice('/api/folders/operations/'.length));
        if (!op)
          throw new FolderError(
            404,
            'Deletion status is unavailable. Reimport the folder to refresh its files before continuing.',
          );
        send(200, op);
        return;
      }
      if (path.startsWith('/api/folders/file/') && request.method === 'GET') {
        const [token, id] = path.slice('/api/folders/file/'.length).split('/');
        const grant = grants.get(token),
          file = grant?.files?.find(file => file.id === id);
        if (!grant || grant.expires < Date.now() || !file)
          throw new FolderError(404, 'Folder access is unavailable. Choose the folder again.');
        const original = await safeFile(grant.root, file.relativePath);
        const bytes = await readFile(original);
        response.writeHead(200, {
          'Content-Type': 'application/octet-stream',
          'Cache-Control': 'no-store',
        });
        response.end(bytes);
        return;
      }
      if (
        request.method !== 'POST' ||
        !request.headers['content-type']?.startsWith('application/json')
      )
        throw new FolderError(405, 'Expected an app JSON request.');
      const body = await readBody(request);
      if (path === '/api/folders/open') {
        if (busy)
          throw new FolderError(409, 'Another folder operation is in progress. Please wait.');
        busy = true;
        try {
          let chosen: string;
          try {
            chosen = await platform.choose();
          } catch {
            throw new FolderError(
              400,
              'Folder access was cancelled or denied. No files were moved.',
            );
          }
          if ((await lstat(chosen)).isSymbolicLink())
            fail('Choose the original folder, not a link.');
          const root = await realpath(chosen),
            files = await listPhotos(root);
          if (!files.length) throw new FolderError(400, 'No photos found in this folder.');
          const token = randomUUID();
          grants.set(token, { root, expires: Number.MAX_SAFE_INTEGER, files });
          try {
            await persistGrants();
          } catch {
            grants.delete(token);
            throw new FolderError(
              500,
              'Could not remember folder access. Check local app storage permissions.',
            );
          }
          send(200, { token, name: basename(root), files });
        } finally {
          busy = false;
        }
        return;
      }
      if (path === '/api/folders/connect') {
        if (busy)
          throw new FolderError(409, 'Another folder operation is in progress. Please wait.');
        busy = true;
        try {
          let chosen: string;
          try {
            chosen = await platform.choose();
          } catch {
            throw new FolderError(
              400,
              'Folder access was cancelled or denied. No files were moved.',
            );
          }
          if ((await lstat(chosen)).isSymbolicLink())
            fail('Choose the original folder, not a link.');
          const root = await realpath(chosen);
          for (const proof of proofs(body.photos)) await verifiedPath(root, proof);
          const token = randomUUID();
          grants.set(token, { root, expires: Date.now() + 60 * 60_000 });
          send(200, { token });
        } finally {
          busy = false;
        }
        return;
      }
      if (path !== '/api/folders/trash') throw new FolderError(404, 'Unknown folder operation.');
      const keep = proofs(body.keep),
        remove = proofs(body.remove);
      const all = [...keep, ...remove];
      if (
        new Set(all.map(p => p.id)).size !== all.length ||
        new Set(all.map(p => p.relativePath)).size !== all.length ||
        typeof body.operationId !== 'string' ||
        !/^[\w-]{10,100}$/.test(body.operationId)
      )
        throw new FolderError(400, 'Invalid deletion selection.');
      const signature = JSON.stringify({ token: body.token, keep, remove });
      const previous = operations.get(body.operationId);
      if (previous) {
        if (previous.signature !== signature)
          throw new FolderError(409, 'This operation already has a different selection.');
        send(200, previous);
        return;
      }
      const grant = grants.get(String(body.token));
      if (!grant || grant.expires < Date.now())
        throw new FolderError(410, 'Folder access is unavailable. Choose the folder again.');
      if (busy) throw new FolderError(409, 'Another folder operation is in progress. Please wait.');
      busy = true;
      const op = {
        signature,
        state: 'running' as 'running' | 'done',
        result: { removed: [] } as DeleteResult,
      };
      operations.set(body.operationId, op);
      try {
        // Validate the entire frozen selection before the first filesystem mutation.
        for (const proof of all) await verifiedPath(grant.root, proof);
        for (const proof of remove) {
          const original = await verifiedPath(grant.root, proof);
          try {
            await platform.trash(original);
          } catch (error) {
            // A system command can finish moving a file just before timing out.
            if (!(await exists(original))) op.result.removed.push(proof.id);
            throw error;
          }
          // Count only confirmed removals; the client reconciles partial outcomes too.
          if (await exists(original))
            fail('The file is still in its original folder. Please try again.');
          op.result.removed.push(proof.id);
        }
      } catch (error) {
        op.result.error =
          error instanceof FolderError
            ? error.message
            : 'Could not move every extra photo to Trash. Check folder permissions and try again. Selected photos were not moved.';
      } finally {
        op.state = 'done';
        busy = false;
      }
      send(200, op);
    } catch (error) {
      send(error instanceof FolderError ? error.status : 500, {
        error:
          error instanceof FolderError
            ? error.message
            : 'Could not access this folder. No further files were moved.',
      });
    }
  };
}
export function folderPlugin(): Plugin {
  const middleware = createFolderMiddleware(
    undefined,
    join(process.cwd(), '.pixora-local', 'folders.json'),
  );
  return {
    name: 'pixora-local-folders',
    configureServer(server) {
      server.middlewares.use(middleware);
    },
    configurePreviewServer(server) {
      server.middlewares.use(middleware);
    },
  };
}
