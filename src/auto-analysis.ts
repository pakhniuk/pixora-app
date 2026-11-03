import { AiRequestError, requestAiRecommendation, type AiRecommendation } from './ai-client';
import type { PhotoGroup } from './library';

export const AUTO_AI_KEY = 'pixora-auto-ai-v1';
const FOLDER_MODE_KEY = 'pixora-folder-ai-mode-v1';
export function rememberedFolderMode(id: string): boolean | undefined {
  try {
    const mode = JSON.parse(localStorage.getItem(FOLDER_MODE_KEY) || 'null');
    return mode?.id === id && typeof mode.enabled === 'boolean' ? mode.enabled : undefined;
  } catch {
    return undefined;
  }
}
export function rememberFolderMode(id: string, enabled: boolean) {
  localStorage.setItem(FOLDER_MODE_KEY, JSON.stringify({ id, enabled }));
}
export function autoAiPreference() {
  try {
    return localStorage.getItem(AUTO_AI_KEY) !== 'off';
  } catch {
    return true;
  }
}

export type BatchState = {
  phase: 'idle' | 'running' | 'paused' | 'complete' | 'blocked';
  total: number;
  compared: number;
  processed: number;
  skipped: number;
  failed: Record<string, string>;
  currentGroupId?: string;
  message?: string;
};

export const emptyBatch = (): BatchState => ({
  phase: 'idle',
  total: 0,
  compared: 0,
  processed: 0,
  skipped: 0,
  failed: {},
});

export async function analyzeFolderGroups(options: {
  groups: PhotoGroup[];
  signal: AbortSignal;
  getGroup: (id: string) => PhotoGroup | undefined;
  isReviewed: (id: string) => boolean;
  applyResult: (groupId: string, result: AiRecommendation) => Promise<void>;
  onProgress: (state: BatchState) => void;
}): Promise<BatchState> {
  const { signal, getGroup, isReviewed, onProgress, applyResult } = options;
  const candidates = options.groups.filter(
    group => group.shots.length > 1 && !isReviewed(group.id),
  );
  const cached = candidates.filter(group => group.aiReview).length;
  const state: BatchState = {
    ...emptyBatch(),
    phase: 'running',
    total: candidates.length,
    compared: cached,
    processed: cached,
  };
  const publish = () => {
    if (!signal.aborted) onProgress({ ...state, failed: { ...state.failed } });
  };
  publish();
  if (cached === candidates.length) return { ...state, phase: 'complete' };
  try {
    const response = await fetch('/api/ai/status', { signal });
    if (!response.ok)
      throw new Error('The AI server is unavailable. Your current picks are unchanged.');
    const status = (await response.json()) as { configured?: boolean };
    if (!status.configured)
      return {
        ...state,
        phase: 'blocked',
        message: 'AI isn’t connected yet. Add the server API key, then resume analysis.',
      };
  } catch (error) {
    signal.throwIfAborted();
    return {
      ...state,
      phase: 'blocked',
      message:
        error instanceof Error
          ? error.message
          : 'Couldn’t connect to AI. Resume when the connection is available.',
    };
  }
  for (const candidate of candidates) {
    signal.throwIfAborted();
    const group = getGroup(candidate.id);
    if (!group) break;
    if (group.aiReview) continue;
    if (isReviewed(group.id)) {
      state.processed++;
      state.skipped++;
      publish();
      continue;
    }
    state.currentGroupId = group.id;
    publish();
    try {
      const result = await requestAiRecommendation(group, signal);
      signal.throwIfAborted();
      await applyResult(group.id, result);
      signal.throwIfAborted();
      state.compared++;
    } catch (error) {
      signal.throwIfAborted();
      const message =
        error instanceof Error
          ? error.message
          : 'This group could not be compared. Your picks are unchanged.';
      state.failed[group.id] = message;
      if (error instanceof AiRequestError && [429, 503].includes(error.status)) {
        return { ...state, phase: 'blocked', currentGroupId: undefined, message };
      }
    }
    state.processed++;
    state.currentGroupId = undefined;
    publish();
  }
  return {
    ...state,
    phase: 'complete',
    currentGroupId: undefined,
    message: Object.keys(state.failed).length
      ? 'Some groups need another try. Successful AI picks have been saved.'
      : undefined,
  };
}
