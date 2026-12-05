import type { PhotoGroup } from './library';

export type AiRecommendation = NonNullable<PhotoGroup['aiReview']> & { bestShotId: string };

export class AiRequestError extends Error {
  constructor(
    message: string,
    public status: number,
  ) {
    super(message);
  }
}

function imageDataUrl(url: string, signal: AbortSignal): Promise<string> {
  return new Promise((resolve, reject) => {
    const image = new Image();
    const abort = () => {
      image.src = '';
      reject(new DOMException('Cancelled', 'AbortError'));
    };
    signal.addEventListener('abort', abort, { once: true });
    image.onload = () => {
      signal.removeEventListener('abort', abort);
      try {
        signal.throwIfAborted();
        const scale = Math.min(1, 1024 / Math.max(image.naturalWidth, image.naturalHeight));
        const canvas = document.createElement('canvas');
        canvas.width = Math.max(1, Math.round(image.naturalWidth * scale));
        canvas.height = Math.max(1, Math.round(image.naturalHeight * scale));
        const context = canvas.getContext('2d');
        if (!context) throw new Error('Couldn’t prepare this photo for AI.');
        context.fillStyle = '#fff';
        context.fillRect(0, 0, canvas.width, canvas.height);
        context.drawImage(image, 0, 0, canvas.width, canvas.height);
        resolve(canvas.toDataURL('image/jpeg', 0.85));
      } catch (error) {
        reject(error);
      }
    };
    image.onerror = () => {
      signal.removeEventListener('abort', abort);
      reject(new Error('A photo couldn’t be opened. Your current picks have not changed.'));
    };
    if (signal.aborted) abort();
    else image.src = url;
  });
}

export async function requestAiRecommendation(
  group: PhotoGroup,
  signal: AbortSignal,
): Promise<AiRecommendation> {
  if (group.shots.length > 60)
    throw new Error(
      'AI comparison supports up to 60 photos per group. Your current picks have not changed.',
    );
  const photos = [];
  for (const shot of group.shots) {
    signal.throwIfAborted();
    photos.push({ id: shot.id, image: await imageDataUrl(shot.image || group.image, signal) });
  }
  const response = await fetch('/api/ai/best-shot', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ photos }),
    signal,
  });
  const result = (await response.json().catch(() => null)) as
    (Partial<AiRecommendation> & { error?: string }) | null;
  if (!response.ok)
    throw new AiRequestError(
      result?.error || 'AI is unavailable. Your current picks have not changed.',
      response.status,
    );
  if (
    !result ||
    !group.shots.some(shot => shot.id === result.bestShotId) ||
    typeof result.reason !== 'string' ||
    !result.reason.trim() ||
    !['high', 'medium', 'low'].includes(String(result.confidence)) ||
    typeof result.model !== 'string' ||
    typeof result.analyzedAt !== 'string'
  )
    throw new Error('AI returned an invalid recommendation. Your current picks have not changed.');
  return result as AiRecommendation;
}
