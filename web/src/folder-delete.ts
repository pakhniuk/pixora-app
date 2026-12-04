import type { LibraryState, PhotoGroup, Shot } from './library';
import { saveDeletionResult, type FolderInfo } from './folder-import';

type Proof = { id: string; relativePath: string; sha256: string };
export type TrashResult = { removed: string[]; error?: string };
export type PendingDeletion = {
  operationId: string;
  firstGroupId: string;
  groupId: string;
  kept: string[];
  requested: string[];
};
const PENDING_KEY = 'pixora-pending-deletion-v1';
async function request<T>(path: string, body?: unknown): Promise<T> {
  const response = await fetch(
    `/api/folders/${path}`,
    body
      ? {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(body),
        }
      : undefined,
  );
  const data = await response.json();
  if (!response.ok) {
    const error = new Error(data.error || 'Could not access this folder. Please try again.');
    Object.assign(error, { status: response.status });
    throw error;
  }
  return data as T;
}
export async function deletionAvailable() {
  try {
    return (await request<{ available: boolean }>('status')).available;
  } catch {
    return false;
  }
}
function proof(shot: Shot): Proof {
  if (!shot.sha256 || !shot.relativePath?.includes('/'))
    throw new Error(
      'Choose this folder again to enable safe file deletion. Older previews do not include file verification.',
    );
  return { id: shot.id, relativePath: shot.relativePath, sha256: shot.sha256 };
}
export function pendingDeletion(): PendingDeletion | null {
  const value = localStorage.getItem(PENDING_KEY);
  return value ? JSON.parse(value) : null;
}
export function clearPendingDeletion() {
  localStorage.removeItem(PENDING_KEY);
}
export async function moveExtras(
  group: PhotoGroup,
  kept: string[],
  token: string,
  firstGroupId: string,
): Promise<{ pending: PendingDeletion; result: TrashResult }> {
  const keep = group.shots.filter(s => kept.includes(s.id)).map(proof);
  const remove = group.shots.filter(s => !kept.includes(s.id)).map(proof);
  if (!keep.length || !remove.length) throw new Error('Choose at least one photo to keep.');
  const pending: PendingDeletion = {
    operationId: crypto.randomUUID(),
    firstGroupId,
    groupId: group.id,
    kept,
    requested: remove.map(s => s.id),
  };
  // A refresh or lost response must not lose a filesystem operation's outcome.
  localStorage.setItem(PENDING_KEY, JSON.stringify(pending));
  try {
    const operation = await request<{ state: string; result: TrashResult }>('trash', {
      token,
      keep,
      remove,
      operationId: pending.operationId,
    });
    return {
      pending,
      result: operation.state === 'done' ? operation.result : await waitForDeletion(pending),
    };
  } catch (error) {
    // A rejected request has not started. Lost responses need recovery instead.
    if (
      error instanceof Error &&
      'status' in error &&
      Number(error.status) >= 400 &&
      Number(error.status) < 500
    )
      clearPendingDeletion();
    throw error;
  }
}
export async function waitForDeletion(pending: PendingDeletion): Promise<TrashResult> {
  for (;;) {
    const operation = await request<{ state: string; result: TrashResult }>(
      `operations/${pending.operationId}`,
    );
    if (operation.state === 'done') return operation.result;
    await new Promise(resolve => setTimeout(resolve, 500));
  }
}
export function reconcileDeletion(
  groups: PhotoGroup[],
  folder: FolderInfo,
  library: LibraryState,
  pending: PendingDeletion,
  result: TrashResult,
) {
  const allowed = new Set(pending.requested.filter(id => !pending.kept.includes(id)));
  const removed = new Set(result.removed.filter(id => allowed.has(id)));
  const complete = !result.error && pending.requested.every(id => removed.has(id));
  const updated = groups.map(group => {
    if (group.id !== pending.groupId) return group;
    const shots = group.shots.filter(shot => !removed.has(shot.id));
    const bestShotId = shots.some(s => s.id === group.bestShotId) ? group.bestShotId : shots[0].id;
    return {
      ...group,
      shots,
      bestShotId,
      aiReview: bestShotId === group.bestShotId ? group.aiReview : undefined,
      image: shots.find(s => s.id === bestShotId)?.image || group.image,
    };
  });
  const selection = {
    ...library,
    kept: { ...library.kept, [pending.groupId]: [...pending.kept] },
    reviewed: complete
      ? [...new Set([...library.reviewed, pending.groupId])]
      : library.reviewed.filter(id => id !== pending.groupId),
  };
  return {
    groups: updated,
    folder: { ...folder, photoCount: updated.reduce((sum, g) => sum + g.shots.length, 0) },
    selection,
  };
}
export async function persistDeletion(pending: PendingDeletion, result: TrashResult) {
  await saveDeletionResult(pending, result);
  clearPendingDeletion();
}

export type NativeFolder = {
  token: string;
  name: string;
  files: { id: string; name: string; relativePath: string; size: number; modified: number }[];
};
export async function chooseNativeFolder() {
  return request<NativeFolder>('open', {});
}
export function nativeFiles(folder: NativeFolder) {
  return folder.files.map(entry => {
    const file = new File([], entry.name, { lastModified: entry.modified });
    Object.defineProperties(file, {
      webkitRelativePath: { value: entry.relativePath },
      size: { value: entry.size },
    });
    return file;
  });
}
export function nativeReader(folder: NativeFolder) {
  const entries = new Map(folder.files.map(entry => [entry.relativePath, entry]));
  return async (descriptor: File, signal: AbortSignal) => {
    const entry = entries.get(descriptor.webkitRelativePath);
    if (!entry) throw new Error('A selected photo is missing.');
    const response = await fetch(`/api/folders/file/${folder.token}/${entry.id}`, { signal });
    if (!response.ok)
      throw new Error('Could not read the original photo. Choose the folder again.');
    const file = new File([await response.blob()], entry.name, { lastModified: entry.modified });
    Object.defineProperty(file, 'webkitRelativePath', { value: entry.relativePath });
    return file;
  };
}
