import { useEffect, useState } from 'react';
import {
  ArrowRight,
  Check,
  ChevronRight,
  CircleHelp,
  FolderOpen,
  Image,
  Leaf,
  LoaderCircle,
  RotateCcw,
  ShieldCheck,
  Sparkles,
} from 'lucide-react';
import { Link } from 'react-router-dom';
import type { FolderInfo, ImportProgress } from './folder-import';
import {
  formatSize,
  photoCount,
  removableSize,
  type LibraryState,
  type PhotoGroup,
} from './library';
import Modal from './Modal';
import { BestShot, Photo } from './Photo';

export type Notice = { title: string; detail: string };

export default function Home({
  library,
  notice,
  reset,
  groups,
  folder,
  chooseFolder,
  useDemo,
  progress,
  cancelImport,
  importError,
  autoAi,
  setAutoAi,
}: {
  autoAi: boolean;
  setAutoAi: (enabled: boolean) => void;
  library: LibraryState;
  notice: Notice | null;
  reset: () => void;
  groups: PhotoGroup[];
  folder: FolderInfo | null;
  chooseFolder: () => void;
  useDemo: () => void;
  progress: ImportProgress | null;
  cancelImport: () => void;
  importError: string | null;
}) {
  const [help, setHelp] = useState(false);
  const [queueLimit, setQueueLimit] = useState(20);
  useEffect(() => setQueueLimit(20), [groups[0]?.id]);
  const pending = groups.filter(group => !library.reviewed.includes(group.id));
  const next = pending[0];
  const total = pending.reduce(
    (sum, group) => sum + removableSize(group, library.kept[group.id]),
    0,
  );
  return (
    <main className="home-page page">
      <header className="brand-header">
        <Link to="/" className="brand" aria-label="Pixora home">
          pixora<span className="brand-star">✦</span>
        </Link>
        <button
          className="icon-button help-button"
          aria-label="How Pixora works"
          onClick={() => setHelp(true)}
        >
          <CircleHelp size={21} />
        </button>
      </header>
      <div className="home-workspace">
        <aside className="source-sidebar">
          <section className="folder-source" aria-label="Photo source">
            <div className="folder-source-heading">
              <span className="folder-icon">
                <FolderOpen size={19} />
              </span>
              <div>
                <strong>{folder ? folder.name : 'Your photos, your space'}</strong>
                <p>
                  {folder
                    ? `${photoCount(folder.photoCount)} · Includes subfolders`
                    : 'Choose a folder to start sorting your photos.'}
                </p>
              </div>
            </div>
            <button
              className="button secondary"
              onClick={chooseFolder}
              disabled={Boolean(progress)}
            >
              <FolderOpen size={16} />
              {folder ? 'Change folder' : 'Choose folder'}
            </button>
            {folder && (
              <button
                className="text-button demo-switch"
                onClick={useDemo}
                disabled={Boolean(progress)}
              >
                Use demo photos instead
              </button>
            )}
            <label className="auto-ai-option">
              <input
                type="checkbox"
                checked={autoAi}
                disabled={Boolean(progress)}
                onChange={event => setAutoAi(event.target.checked)}
              />
              <span>Automatically analyze with AI</span>
            </label>
            <p className="folder-support">
              {autoAi
                ? 'After selection, similar groups are sent to OpenAI for Best shot analysis. API usage may incur charges.'
                : 'Local sorting only. You can analyze groups with AI later.'}
            </p>
          </section>
          {progress && (
            <section className="import-progress" aria-label="Folder import progress">
              <div className="folder-progress-title">
                <LoaderCircle className="spinner" size={17} />
                <strong>
                  {progress.stage === 'choosing'
                    ? 'Choose a folder in the system dialog…'
                    : progress.stage === 'reading'
                      ? 'Opening your photos…'
                      : progress.stage === 'grouping'
                        ? 'Finding similar photos…'
                        : 'Saving local previews…'}
                </strong>
              </div>
              <progress max={Math.max(1, progress.total)} value={progress.processed} />
              <div className="folder-progress-bottom">
                <span role="status">
                  {progress.processed} of {progress.total} photos
                </span>
                <button
                  className="text-button"
                  onClick={cancelImport}
                  disabled={progress.stage === 'saving' || progress.stage === 'choosing'}
                >
                  Cancel
                </button>
              </div>
            </section>
          )}
          {importError && (
            <div className="import-error" role="alert">
              {importError}
            </div>
          )}
          {folder && folder.skipped.length > 0 && (
            <details className="skipped-files">
              <summary>
                {folder.skipped.length}{' '}
                {folder.skipped.length === 1 ? 'photo couldn’t' : 'photos couldn’t'} be opened
              </summary>
              <p>
                Unsupported or damaged images were skipped. HEIC and RAW files may need converting
                to JPG first.
              </p>
              <ul>
                {folder.skipped.slice(0, 10).map((name, index) => (
                  <li key={index}>{name}</li>
                ))}
              </ul>
              {folder.skipped.length > 10 && <p>And {folder.skipped.length - 10} more.</p>}
            </details>
          )}
        </aside>
        <div className="review-queue-panel">
          {notice && (
            <div className="notice" role="status">
              <span className="notice-check">
                <Check size={16} />
              </span>
              <div>
                <strong>{notice.title}</strong>
                <p>{notice.detail}</p>
              </div>
            </div>
          )}
          {next ? (
            <>
              <section className="home-intro">
                <div className="eyebrow">
                  <span className="live-dot" /> A LITTLE SPACE FOR SOMETHING NEW
                </div>
                <h1>
                  Keep the best.
                  <br />
                  <span>Let the rest go.</span>
                </h1>
                <p>
                  {pending.length} {pending.length === 1 ? 'photo group is' : 'photo groups are'}{' '}
                  ready for you.
                </p>
              </section>
              <section
                className="space-summary"
                aria-label={folder ? 'Size of unselected photos' : 'Potential storage savings'}
              >
                <span className="summary-icon">
                  <Leaf size={22} strokeWidth={1.6} />
                </span>
                <div>
                  <p>{folder ? 'Size of extra photos' : 'Space you could free up'}</p>
                  <strong>≈ {formatSize(total)}</strong>
                </div>
                <span className="summary-caption">
                  {folder ? (
                    <>
                      After your review
                      <br />
                      and confirmation
                    </>
                  ) : (
                    <>
                      After your review
                      <br />
                      and confirmation
                    </>
                  )}
                </span>
              </section>
              <section className="next-section" aria-labelledby="up-next">
                <div className="section-heading">
                  <h2 id="up-next">UP NEXT</h2>
                  <span>{photoCount(next.shots.length)}</span>
                </div>
                <article className="featured-group">
                  <Link
                    to={`/review/${next.id}`}
                    className="featured-image-link"
                    aria-label={`Preview ${next.title}`}
                  >
                    <Photo group={next} className="featured-photo">
                      {next.shots.length > 1 && (
                        <BestShot
                          small
                          local={next.source === 'folder' && !next.aiReview}
                          demo={!next.source}
                        />
                      )}
                      <span className="photo-count">
                        <Image size={13} />
                        {next.shots.length}
                      </span>
                    </Photo>
                  </Link>
                  <div className="featured-details">
                    <div className="group-title-row">
                      <h3>{next.title}</h3>
                      <span>{next.shortDate}</span>
                    </div>
                    <p>
                      {next.shots.length > 1 ? (
                        <>
                          One moment. A few similar shots.
                          <br />
                          {next.source === 'folder' && !next.aiReview
                            ? 'A local suggestion is ready for review.'
                            : 'Your best shot is already picked.'}
                        </>
                      ) : (
                        <>
                          No close match found.
                          <br />
                          Keep this photo and move on.
                        </>
                      )}
                    </p>
                    <Link className="button primary" to={`/review/${next.id}`}>
                      Review this group
                      <ArrowRight size={18} />
                    </Link>
                  </div>
                </article>
              </section>
              {pending.length > 1 && (
                <section className="queue" aria-labelledby="coming-up">
                  <div className="section-heading">
                    <h2 id="coming-up">COMING UP</h2>
                    <span>{pending.length - 1} more</span>
                  </div>
                  {pending.slice(1, queueLimit + 1).map(group => (
                    <Link to={`/review/${group.id}`} className="queue-item" key={group.id}>
                      <Photo group={group} className="queue-photo" />
                      <div>
                        <h3>{group.title}</h3>
                        <p>
                          {photoCount(group.shots.length)}
                          <span className="meta-dot">·</span>≈{' '}
                          {formatSize(removableSize(group, library.kept[group.id]))}
                        </p>
                      </div>
                      <ChevronRight size={18} className="queue-arrow" />
                    </Link>
                  ))}
                  {pending.length > queueLimit + 1 && (
                    <button
                      className="button secondary show-more"
                      onClick={() => setQueueLimit(limit => limit + 20)}
                    >
                      Show more groups
                    </button>
                  )}
                </section>
              )}
            </>
          ) : (
            <section className="empty-state">
              <span className="empty-icon">
                <Sparkles size={34} strokeWidth={1.4} />
              </span>
              <span className="eyebrow">ALL CAUGHT UP</span>
              <h1>
                Less clutter.
                <br />
                <span>More room.</span>
              </h1>
              <p>
                You’ve reviewed every group.
                <br />
                Go make some new memories.
              </p>
              <button className="button primary" onClick={reset}>
                <RotateCcw size={17} />
                {folder ? 'Review this folder again' : 'Try the demo again'}
              </button>
            </section>
          )}
        </div>
      </div>
      <footer className="home-footer">
        <ShieldCheck size={15} />
        <span>You’re always in control of what stays.</span>
        <p>
          {folder
            ? 'Local folder · Delete only after confirmation'
            : 'Demo library · Your photos stay untouched'}
        </p>
        {library.reviewed.length > 0 && next && (
          <button className="text-button reset-button" onClick={reset}>
            {folder ? 'Reset review' : 'Reset demo'}
          </button>
        )}
      </footer>
      {help && (
        <Modal title="A little less clutter" onClose={() => setHelp(false)}>
          <div className="help-steps">
            <p>
              <span>1</span>Review a group of similar photos.
            </p>
            <p>
              <span>2</span>Keep the Best shot or pick your favorites.
            </p>
            <p>
              <span>3</span>Confirm before removing the rest.
            </p>
          </div>
          <p className="modal-note">
            {folder
              ? 'Photos are grouped on your device. With automatic AI enabled, resized photos in similar groups are sent to OpenAI to find your Best shots. You can pause analysis and change any pick. File deletion requires your confirmation and access to the original folder.'
              : 'Try the demo or choose a folder. Photos are grouped locally; automatic AI sends resized photos in similar groups to OpenAI. File deletion requires your confirmation and access to the original folder.'}
          </p>
          <button className="button primary" onClick={() => setHelp(false)}>
            Got it
            <Check size={17} />
          </button>
        </Modal>
      )}
    </main>
  );
}
