import { Check, LoaderCircle, Pause, Play, Sparkles } from 'lucide-react';
import type { BatchState } from './auto-analysis';
import type { PhotoGroup } from './library';

export default function BatchAnalysis({
  state,
  groups,
  pause,
  resume,
  disabled,
}: {
  state: BatchState;
  groups: PhotoGroup[];
  pause: () => void;
  resume: () => void;
  disabled: boolean;
}) {
  const running = state.phase === 'running';
  const failed = Object.keys(state.failed).length;
  const complete = state.phase === 'complete' && !failed;
  const current = groups.find(group => group.id === state.currentGroupId);
  return (
    <section
      className={`batch-analysis ${complete ? 'batch-complete' : ''}`}
      aria-label="Folder AI analysis"
    >
      <div className="batch-top">
        <span className="batch-icon">
          {running ? (
            <LoaderCircle size={17} className="spinner" />
          ) : complete ? (
            <Check size={17} />
          ) : (
            <Sparkles size={17} />
          )}
        </span>
        <div>
          <h2>
            {running
              ? 'AI is finding your Best shots'
              : complete
                ? state.total
                  ? 'Your AI picks are ready'
                  : 'No similar groups to compare'
                : state.phase === 'blocked'
                  ? 'AI analysis needs attention'
                  : failed
                    ? 'Some groups need another try'
                    : 'AI analysis paused'}
          </h2>
          <p role="status">
            {state.compared} of {state.total} groups compared
            {state.skipped > 0 ? ` · ${state.skipped} reviewed manually` : ''}
          </p>
        </div>
        {running ? (
          <button className="icon-button" aria-label="Pause AI analysis" onClick={pause}>
            <Pause size={17} />
          </button>
        ) : (
          !complete && (
            <button
              className="icon-button"
              aria-label="Resume AI analysis"
              disabled={disabled}
              onClick={resume}
            >
              <Play size={17} />
            </button>
          )
        )}
      </div>
      {running && (
        <>
          <progress max={Math.max(1, state.total)} value={state.processed} />
          <p className="batch-detail">
            {current
              ? `Comparing ${current.shots.length} photos in ${current.title}`
              : 'Preparing the next group…'}{' '}
            · You can keep reviewing.
          </p>
        </>
      )}
      {state.message && <p className="batch-message">{state.message}</p>}
      {failed > 0 && (
        <details className="batch-failures">
          <summary>
            {failed} {failed === 1 ? 'group needs' : 'groups need'} a retry
          </summary>
          <ul>
            {Object.entries(state.failed).map(([id, error]) => (
              <li key={id}>
                <strong>{groups.find(group => group.id === id)?.title || 'Photo group'}:</strong>{' '}
                {error}
              </li>
            ))}
          </ul>
        </details>
      )}
    </section>
  );
}
