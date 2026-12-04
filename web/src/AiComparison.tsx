import { useEffect, useRef, useState } from 'react';
import { Cloud, LoaderCircle, Sparkles, X } from 'lucide-react';
import { requestAiRecommendation, type AiRecommendation } from './ai-client';
import type { PhotoGroup } from './library';
import type { BatchState } from './auto-analysis';

export default function AiComparison({
  group,
  onResult,
  batch,
}: {
  batch: BatchState;
  group: PhotoGroup;
  onResult: (groupId: string, result: AiRecommendation) => Promise<void>;
}) {
  const [connection, setConnection] = useState<'loading' | 'ready' | 'missing' | 'offline'>(
    'loading',
  );
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [setup, setSetup] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const activeRequest = useRef<AbortController | null>(null);
  const queued = batch.phase === 'running' && !group.aiReview;
  const automaticRunning = queued && batch.currentGroupId === group.id;
  useEffect(() => {
    const controller = new AbortController();
    fetch('/api/ai/status', { signal: controller.signal })
      .then(async response => {
        if (!response.ok) throw new Error();
        return response.json() as Promise<{ configured: boolean }>;
      })
      .then(status => setConnection(status.configured ? 'ready' : 'missing'))
      .catch(() => {
        if (!controller.signal.aborted) setConnection('offline');
      });
    return () => {
      controller.abort();
      activeRequest.current?.abort();
    };
  }, [attempt]);
  async function analyze() {
    if (busy) return;
    const controller = new AbortController();
    activeRequest.current = controller;
    setBusy(true);
    setError(null);
    try {
      const result = await requestAiRecommendation(group, controller.signal);
      controller.signal.throwIfAborted();
      await onResult(group.id, result);
    } catch (error) {
      if (!controller.signal.aborted)
        setError(
          error instanceof Error
            ? error.message
            : 'AI comparison failed. Your current picks have not changed.',
        );
    } finally {
      if (activeRequest.current === controller) {
        activeRequest.current = null;
        setBusy(false);
      }
    }
  }
  return (
    <section className="ai-comparison" aria-label="AI photo comparison">
      <div className="ai-comparison-title">
        <Sparkles size={17} />
        <div>
          <h2>
            {group.aiReview
              ? 'Compared by AI'
              : automaticRunning
                ? 'AI is comparing this group'
                : queued
                  ? 'Queued for AI comparison'
                  : 'Find your best shot with AI'}
          </h2>
          <p>
            {group.aiReview
              ? `${group.aiReview.confidence === 'low' ? 'Similar quality · AI is unsure' : `${group.aiReview.confidence === 'high' ? 'High' : 'Medium'} confidence`} · OpenAI`
              : 'Compare focus, expressions, eyes, and composition.'}
          </p>
        </div>
      </div>
      <div className="ai-action-row">
        <button
          className="button primary ai-analyze"
          disabled={
            busy || batch.phase === 'running' || connection === 'loading' || group.shots.length > 60
          }
          onClick={() =>
            connection === 'ready'
              ? void analyze()
              : connection === 'offline'
                ? setAttempt(value => value + 1)
                : setSetup(!setup)
          }
        >
          {queued ? (
            <>
              {automaticRunning && <LoaderCircle className="spinner" size={16} />}
              {automaticRunning
                ? `Comparing all ${group.shots.length} photos…`
                : 'Waiting for its turn…'}
            </>
          ) : busy ? (
            <>
              <LoaderCircle className="spinner" size={16} />
              Comparing all {group.shots.length} photos…
            </>
          ) : connection === 'loading' ? (
            'Checking AI connection…'
          ) : connection === 'missing' ? (
            'Connect AI'
          ) : connection === 'offline' ? (
            'Reconnect AI'
          ) : group.aiReview ? (
            'Analyze again'
          ) : (
            'Analyze with AI'
          )}
          {!busy && !queued && connection === 'ready' && <Sparkles size={15} />}
        </button>
        {busy && (
          <button
            className="icon-button"
            aria-label="Cancel AI comparison"
            onClick={() => activeRequest.current?.abort()}
          >
            <X size={19} />
          </button>
        )}
      </div>
      {connection === 'missing' && (
        <p className="ai-connection-note">AI isn’t connected yet. A server API key is required.</p>
      )}
      {connection === 'offline' && (
        <p className="ai-connection-note">
          The AI server is unavailable. Restart the app and reconnect.
        </p>
      )}
      {group.shots.length > 60 && (
        <p className="ai-connection-note">
          AI supports up to 60 photos in one group. You can still review these manually.
        </p>
      )}
      {setup && (
        <div className="ai-setup">
          <p>In the project folder:</p>
          <code>cp .env.example .env.local</code>
          <p>
            Add your OpenAI key as <code>OPENAI_API_KEY</code> in <code>.env.local</code>, then
            restart <code>npm run dev</code>. Keep the key on the server; never use a{' '}
            <code>VITE_</code> prefix.
          </p>
        </div>
      )}
      {error && (
        <p className="ai-error" role="alert">
          {error}
        </p>
      )}
      {batch.failed[group.id] && (
        <p className="ai-error" role="alert">
          {batch.failed[group.id]}
        </p>
      )}
      <p className="ai-transfer-note">
        <Cloud size={12} />
        {queued
          ? 'Analysis continues while you review other groups.'
          : busy
            ? 'Keep this screen open. Your current picks stay in place.'
            : 'Analyze sends this group’s resized photos to OpenAI.'}
      </p>
    </section>
  );
}
