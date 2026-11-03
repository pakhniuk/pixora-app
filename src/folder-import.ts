import { bestShot, freshLibrary, type LibraryState, type PhotoGroup, type Shot } from './library';

export type ImportProgress = {
  processed: number;
  total: number;
  stage: 'choosing' | 'reading' | 'grouping' | 'saving';
};
export type FolderInfo = {
  name: string;
  photoCount: number;
  skipped: string[];
  autoAnalyze?: boolean;
  aiError?: string;
  accessToken?: string;
};
export type StoredFolder = {
  version: 1;
  info: FolderInfo;
  groups: PhotoGroup[];
  previews: { id: string; blob: Blob }[];
};
export type OpenFolder = { info: FolderInfo; groups: PhotoGroup[]; urls: string[] };

type Analysis = {
  shot: Shot;
  hash: number[];
  colors: number[];
  aspect: number;
  score: number;
  modified: number;
};
const SOURCE_KEY = 'pixora-source-v1';
const yieldToBrowser = () => new Promise<void>(resolve => setTimeout(resolve, 0));

export function activeSource(): 'demo' | 'folder' {
  try {
    return localStorage.getItem(SOURCE_KEY) === 'folder' ? 'folder' : 'demo';
  } catch {
    return 'demo';
  }
}

export function setActiveSource(source: 'demo' | 'folder') {
  localStorage.setItem(SOURCE_KEY, source);
}

function openDatabase(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open('pixora-photos', 1);
    request.onupgradeneeded = () => request.result.createObjectStore('library');
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
    request.onblocked = () => reject(new Error('Browser photo storage is blocked.'));
  });
}

export async function saveFolder(folder: StoredFolder) {
  const db = await openDatabase();
  try {
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction('library', 'readwrite');
      tx.objectStore('library').put(folder, 'folder');
      tx.objectStore('library').put(freshLibrary(folder.groups), 'selection');
      tx.oncomplete = () => resolve();
      tx.onabort = () => reject(tx.error || new Error('Could not save the folder.'));
      tx.onerror = () => reject(tx.error);
    });
  } finally {
    db.close();
  }
}

export async function saveFolderSelection(selection: LibraryState, firstGroupId: string) {
  const db = await openDatabase();
  try {
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction('library', 'readwrite');
      const store = tx.objectStore('library');
      const request = store.get('folder');
      request.onsuccess = () => {
        const folder = request.result as StoredFolder | undefined;
        if (folder?.groups[0]?.id === firstGroupId) store.put(selection, 'selection');
      };
      tx.oncomplete = () => resolve();
      tx.onabort = () => reject(tx.error || new Error('Could not save your picks.'));
      tx.onerror = () => reject(tx.error);
    });
  } finally {
    db.close();
  }
}

export async function saveFolderAutoMode(firstGroupId: string, enabled: boolean, error?: string) {
  const db = await openDatabase();
  try {
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction('library', 'readwrite');
      const store = tx.objectStore('library');
      const request = store.get('folder');
      request.onsuccess = () => {
        const folder = request.result as StoredFolder | undefined;
        if (folder?.groups[0]?.id !== firstGroupId) return;
        folder.info.autoAnalyze = enabled;
        folder.info.aiError = error;
        store.put(folder, 'folder');
      };
      tx.oncomplete = () => resolve();
      tx.onabort = () => reject(tx.error || new Error('Could not save analysis progress.'));
      tx.onerror = () => reject(tx.error);
    });
  } finally {
    db.close();
  }
}

export async function saveAiReview(
  groupId: string,
  bestShotId: string,
  aiReview: NonNullable<PhotoGroup['aiReview']>,
  kept: string[],
) {
  const db = await openDatabase();
  try {
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction('library', 'readwrite');
      const store = tx.objectStore('library');
      const folderRequest = store.get('folder');
      const selectionRequest = store.get('selection');
      folderRequest.onsuccess = () => {
        const folder = folderRequest.result as StoredFolder | undefined;
        const group = folder?.groups.find(group => group.id === groupId);
        if (!folder || !group || !group.shots.some(shot => shot.id === bestShotId)) return;
        group.bestShotId = bestShotId;
        group.aiReview = aiReview;
        store.put(folder, 'folder');
        selectionRequest.onsuccess = () => {
          const selection = selectionRequest.result as LibraryState | undefined;
          if (selection?.kept && !selection.reviewed.includes(groupId))
            store.put({ ...selection, kept: { ...selection.kept, [groupId]: kept } }, 'selection');
        };
      };
      tx.oncomplete = () => resolve();
      tx.onabort = () => reject(tx.error || new Error('Could not save the AI result.'));
      tx.onerror = () => reject(tx.error);
    });
  } finally {
    db.close();
  }
}

export async function loadFolder(): Promise<{
  folder: StoredFolder;
  selection: LibraryState;
} | null> {
  const db = await openDatabase();
  try {
    return await new Promise((resolve, reject) => {
      const tx = db.transaction('library', 'readonly');
      const folderRequest = tx.objectStore('library').get('folder');
      const selectionRequest = tx.objectStore('library').get('selection');
      tx.oncomplete = () => {
        const folder = folderRequest.result as StoredFolder | undefined;
        if (
          !folder ||
          folder.version !== 1 ||
          !Array.isArray(folder.groups) ||
          !folder.groups.length ||
          !Array.isArray(folder.previews)
        ) {
          resolve(null);
          return;
        }
        const saved = selectionRequest.result as LibraryState | undefined;
        const defaults = freshLibrary(folder.groups);
        const kept = Object.fromEntries(
          folder.groups.map(group => {
            const ids = saved?.kept?.[group.id];
            return [
              group.id,
              Array.isArray(ids)
                ? [...new Set(ids.filter(id => group.shots.some(shot => shot.id === id)))]
                : defaults.kept[group.id],
            ];
          }),
        );
        resolve({
          folder,
          selection: {
            version: 1,
            kept,
            reviewed: Array.isArray(saved?.reviewed)
              ? saved.reviewed.filter(
                  id => folder.groups.some(group => group.id === id) && kept[id].length > 0,
                )
              : [],
            manuallyEdited: Array.isArray(saved?.manuallyEdited)
              ? saved.manuallyEdited.filter(id => folder.groups.some(group => group.id === id))
              : [],
          },
        });
      };
      tx.onerror = () => reject(tx.error);
      tx.onabort = () => reject(tx.error || new Error('Could not restore the folder.'));
    });
  } finally {
    db.close();
  }
}

export function openFolder(folder: StoredFolder): OpenFolder {
  const urls: string[] = [];
  try {
    const images = new Map(
      folder.previews.map(({ id, blob }) => {
        const url = URL.createObjectURL(blob);
        urls.push(url);
        return [id, url];
      }),
    );
    const groups = folder.groups
      .map(group => ({
        ...group,
        // Older caches put the recommendation first. Preserve that recommendation
        // while restoring filename order without losing any of the user's picks.
        bestShotId: bestShot(group).id,
        shots: [...group.shots]
          .sort((a, b) =>
            (a.relativePath || a.fileName || '').localeCompare(
              b.relativePath || b.fileName || '',
              undefined,
              { numeric: true },
            ),
          )
          .map(shot => {
            const image = images.get(shot.id);
            if (!image) throw new Error('A saved photo preview is missing.');
            return { ...shot, image };
          }),
      }))
      .map(group => ({ ...group, image: bestShot(group).image! }));
    return { info: folder.info, groups, urls };
  } catch (error) {
    urls.forEach(url => URL.revokeObjectURL(url));
    throw error;
  }
}

function canvasBlob(canvas: HTMLCanvasElement): Promise<Blob> {
  return new Promise((resolve, reject) =>
    canvas.toBlob(
      blob => (blob ? resolve(blob) : reject(new Error('Could not create a preview.'))),
      'image/jpeg',
      0.88,
    ),
  );
}

async function photoPreview(image: HTMLImageElement): Promise<Blob> {
  const canvas = document.createElement('canvas');
  const scale = Math.min(1, 1600 / Math.max(image.naturalWidth, image.naturalHeight));
  canvas.width = Math.max(1, Math.round(image.naturalWidth * scale));
  canvas.height = Math.max(1, Math.round(image.naturalHeight * scale));
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  if (!ctx) throw new Error('Could not verify the saved preview.');
  ctx.fillStyle = '#fff';
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  ctx.drawImage(image, 0, 0, canvas.width, canvas.height);
  return canvasBlob(canvas);
}
async function sha256(blob: Blob) {
  return [...new Uint8Array(await crypto.subtle.digest('SHA-256', await blob.arrayBuffer()))]
    .map(byte => byte.toString(16).padStart(2, '0'))
    .join('');
}

async function analyze(
  file: File,
  signal: AbortSignal,
): Promise<{ analysis: Analysis; blob: Blob }> {
  const url = URL.createObjectURL(file);
  try {
    const image = new Image();
    image.src = url;
    await image.decode();
    signal.throwIfAborted();
    const canvas = document.createElement('canvas');
    canvas.width = 128;
    canvas.height = 128;
    const ctx = canvas.getContext('2d', { willReadFrequently: true });
    if (!ctx || !image.naturalWidth || !image.naturalHeight)
      throw new Error('Could not read this image.');
    ctx.fillStyle = '#fff';
    ctx.fillRect(0, 0, 128, 128);
    ctx.drawImage(image, 0, 0, 128, 128);
    const pixels = ctx.getImageData(0, 0, 128, 128).data;
    const luminance = (x: number, y: number) => {
      const offset = (y * 128 + x) * 4;
      return pixels[offset] * 0.299 + pixels[offset + 1] * 0.587 + pixels[offset + 2] * 0.114;
    };
    let edges = 0,
      exposure = 0;
    for (let y = 1; y < 127; y++)
      for (let x = 1; x < 127; x++) {
        const light = luminance(x, y);
        edges += Math.abs(
          4 * light -
            luminance(x - 1, y) -
            luminance(x + 1, y) -
            luminance(x, y - 1) -
            luminance(x, y + 1),
        );
        if (light < 12 || light > 243) exposure++;
      }
    canvas.width = 9;
    canvas.height = 8;
    ctx.drawImage(image, 0, 0, 9, 8);
    const tiny = ctx.getImageData(0, 0, 9, 8).data;
    const hash: number[] = [];
    for (let y = 0; y < 8; y++)
      for (let x = 0; x < 8; x++) {
        const a = (y * 9 + x) * 4,
          b = a + 4;
        hash.push(
          tiny[a] + tiny[a + 1] + tiny[a + 2] > tiny[b] + tiny[b + 1] + tiny[b + 2] ? 1 : 0,
        );
      }
    canvas.width = 8;
    canvas.height = 8;
    ctx.drawImage(image, 0, 0, 8, 8);
    const colorPixels = ctx.getImageData(0, 0, 8, 8).data;
    const colors = [...colorPixels].filter((_, index) => index % 4 !== 3);
    const blob = await photoPreview(image);
    signal.throwIfAborted();
    return {
      analysis: {
        shot: {
          id: crypto.randomUUID(),
          position: '50% 50%',
          zoom: 1,
          brightness: 1,
          size: file.size / 1024 / 1024,
          fileName: file.name,
          relativePath: file.webkitRelativePath || file.name,
          sha256: await sha256(file),
        },
        hash,
        colors,
        aspect: image.naturalWidth / image.naturalHeight,
        score: edges / (126 * 126) - (exposure / (126 * 126)) * 12,
        modified: file.lastModified,
      },
      blob,
    };
  } finally {
    URL.revokeObjectURL(url);
  }
}

function similar(a: Analysis, b: Analysis): boolean {
  if (Math.abs(Math.log(a.aspect / b.aspect)) > 0.12) return false;
  let distance = 0;
  for (let i = 0; i < 64; i++) {
    distance += a.hash[i] !== b.hash[i] ? 1 : 0;
    if (distance > 9) return false;
  }
  let colorDifference = 0;
  for (let i = 0; i < a.colors.length; i++) colorDifference += Math.abs(a.colors[i] - b.colors[i]);
  return colorDifference / a.colors.length < 22;
}

export async function importFolder(
  files: File[],
  onProgress: (progress: ImportProgress) => void,
  signal: AbortSignal,
  readOriginal?: (file: File, signal: AbortSignal) => Promise<File>,
): Promise<StoredFolder> {
  const candidates = files.filter(
    file =>
      /\.(jpe?g|png|webp|avif|gif|bmp|heic|heif|tiff?|dng|raw|cr2|cr3|nef|arw|raf|orf|rw2)$/i.test(
        file.name,
      ) ||
      (file.type.startsWith('image/') && file.type !== 'image/svg+xml'),
  );
  if (!candidates.length)
    throw new Error(
      'No photos found. Choose a folder with JPG, PNG, WebP, or other browser-readable images.',
    );
  const name = files[0]?.webkitRelativePath.split('/')[0] || 'Selected photos';
  const analyzed: Analysis[] = [],
    previews: StoredFolder['previews'] = [],
    skipped: string[] = [];
  for (let i = 0; i < candidates.length; i++) {
    signal.throwIfAborted();
    onProgress({ processed: i, total: candidates.length, stage: 'reading' });
    try {
      const file = readOriginal ? await readOriginal(candidates[i], signal) : candidates[i];
      const result = await analyze(file, signal);
      analyzed.push(result.analysis);
      previews.push({ id: result.analysis.shot.id, blob: result.blob });
    } catch (error) {
      if (signal.aborted) throw error;
      skipped.push(candidates[i].webkitRelativePath || candidates[i].name);
    }
    await yieldToBrowser();
  }
  if (!analyzed.length)
    throw new Error(
      'These photos couldn’t be opened. Try JPG, PNG, or WebP. HEIC and RAW files may need converting first.',
    );
  analyzed.sort((a, b) =>
    (a.shot.relativePath || '').localeCompare(b.shot.relativePath || '', undefined, {
      numeric: true,
    }),
  );
  const clusters: Analysis[][] = [];
  for (let i = 0; i < analyzed.length; i++) {
    signal.throwIfAborted();
    const item = analyzed[i];
    // Match every member, not just the previous image, to avoid chains of increasingly different photos.
    const match = clusters.find(
      cluster => similar(cluster[0], item) && cluster.every(other => similar(other, item)),
    );
    if (match) match.push(item);
    else clusters.push([item]);
    if (i % 20 === 0) {
      onProgress({ processed: i, total: analyzed.length, stage: 'grouping' });
      await yieldToBrowser();
    }
  }
  const groups: PhotoGroup[] = clusters
    .sort((a, b) => b.length - a.length)
    .map((cluster, index) => {
      const best = cluster.reduce((winner, candidate) =>
        candidate.score > winner.score ? candidate : winner,
      );
      const date = new Date(best.modified);
      return {
        id: `folder-${crypto.randomUUID()}`,
        title: cluster.length > 1 ? `Similar photos ${index + 1}` : best.shot.fileName!,
        date: date.toLocaleString('en-US', {
          month: 'short',
          day: 'numeric',
          hour: 'numeric',
          minute: '2-digit',
        }),
        shortDate: date.toLocaleDateString('en-US', { month: 'short', day: 'numeric' }),
        location: name,
        image: '',
        imageDescription: best.shot.fileName!,
        source: 'folder',
        bestShotId: best.shot.id,
        reason:
          cluster.length === 1
            ? 'This photo has no close match in the folder. Nothing is suggested for removal.'
            : 'Suggested using a basic local check of image sharpness and exposure. This does not assess faces, expressions, or sentimental value.',
        shots: cluster.map(item => item.shot),
      };
    });
  return { version: 1, info: { name, photoCount: analyzed.length, skipped }, groups, previews };
}

// Prune originals and cached previews in one transaction. Resetting review can
// then only offer surviving photos, including after a partial filesystem failure.
export async function saveDeletionResult(
  pending: import('./folder-delete').PendingDeletion,
  result: import('./folder-delete').TrashResult,
) {
  const db = await openDatabase();
  try {
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction('library', 'readwrite');
      const store = tx.objectStore('library');
      const folderRequest = store.get('folder');
      const selectionRequest = store.get('selection');
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
      tx.onabort = () => reject(tx.error || new Error('Could not save deletion results.'));
      selectionRequest.onsuccess = () => {
        const folder = folderRequest.result as StoredFolder | undefined;
        if (!folder || folder.groups[0]?.id !== pending.firstGroupId) return;
        const selection = selectionRequest.result as LibraryState;
        const removed = new Set(
          result.removed.filter(id => pending.requested.includes(id) && !pending.kept.includes(id)),
        );
        folder.groups = folder.groups.map(group => {
          if (group.id !== pending.groupId) return group;
          const shots = group.shots.filter(s => !removed.has(s.id));
          const bestShotId = shots.some(s => s.id === group.bestShotId)
            ? group.bestShotId
            : shots[0].id;
          return {
            ...group,
            shots,
            bestShotId,
            aiReview: bestShotId === group.bestShotId ? group.aiReview : undefined,
          };
        });
        folder.previews = folder.previews.filter(p => !removed.has(p.id));
        folder.info.photoCount = folder.groups.reduce((sum, g) => sum + g.shots.length, 0);
        selection.kept[pending.groupId] = pending.kept;
        if (!result.error && pending.requested.every(id => removed.has(id)))
          selection.reviewed = [...new Set([...selection.reviewed, pending.groupId])];
        else selection.reviewed = selection.reviewed.filter(id => id !== pending.groupId);
        store.put(folder, 'folder');
        store.put(selection, 'selection');
      };
    });
  } finally {
    db.close();
  }
}

// Upgrade legacy imports without regrouping, replacing picks, or paying for AI
// again. A fresh user-selected original must match its saved visual preview.
export async function reconnectOriginals(
  files: File[],
  groups: PhotoGroup[],
  signal: AbortSignal,
  onProgress: (processed: number, total: number) => void,
  readOriginal?: (file: File, signal: AbortSignal) => Promise<File>,
): Promise<Map<string, string>> {
  const byPath = new Map(files.map(file => [file.webkitRelativePath, file]));
  const shots = groups.flatMap(group => group.shots);
  const hashes = new Map<string, string>();
  onProgress(0, shots.length);
  for (const [index, shot] of shots.entries()) {
    signal.throwIfAborted();
    const descriptor = shot.relativePath ? byPath.get(shot.relativePath) : undefined;
    const file = descriptor && (readOriginal ? await readOriginal(descriptor, signal) : descriptor);
    if (!file || file.size !== Math.round(shot.size * 1024 * 1024))
      throw new Error(
        'Choose the same folder with all its original photos. No files or AI picks were changed.',
      );
    const fingerprint = await sha256(file);
    if (shot.sha256) {
      if (fingerprint !== shot.sha256)
        throw new Error(
          'An original photo changed since import. Reconnection was stopped; no files or picks were changed.',
        );
    } else {
      if (!shot.image)
        throw new Error('A saved preview is missing. No files or picks were changed.');
      const url = URL.createObjectURL(file);
      try {
        const image = new Image();
        image.src = url;
        await image.decode();
        signal.throwIfAborted();
        const cached = await fetch(shot.image, { signal });
        if (
          !cached.ok ||
          (await sha256(await cached.blob())) !== (await sha256(await photoPreview(image)))
        )
          throw new Error(
            'An original does not match its saved preview. No files or AI picks were changed.',
          );
      } finally {
        URL.revokeObjectURL(url);
      }
    }
    hashes.set(shot.id, fingerprint);
    onProgress(index + 1, shots.length);
    await yieldToBrowser();
  }
  signal.throwIfAborted();
  return hashes;
}

export async function saveReconnectedHashes(
  firstGroupId: string,
  hashes: Map<string, string>,
  accessToken?: string,
) {
  const db = await openDatabase();
  try {
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction('library', 'readwrite');
      const store = tx.objectStore('library');
      const request = store.get('folder');
      request.onsuccess = () => {
        const folder = request.result as StoredFolder | undefined;
        if (!folder || folder.groups[0]?.id !== firstGroupId) {
          tx.abort();
          return;
        }
        folder.groups = folder.groups.map(group => ({
          ...group,
          shots: group.shots.map(shot => ({ ...shot, sha256: hashes.get(shot.id) || shot.sha256 })),
        }));
        if (accessToken) folder.info.accessToken = accessToken;
        store.put(folder, 'folder');
      };
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
      tx.onabort = () =>
        reject(
          tx.error || new Error('Could not save the verified originals. Your picks are unchanged.'),
        );
    });
  } finally {
    db.close();
  }
}
