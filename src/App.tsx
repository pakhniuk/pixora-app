import { useEffect, useRef, useState, type CSSProperties, type ReactNode } from 'react';
import {
  ArrowDown,
  ArrowLeft,
  ArrowRight,
  Check,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  CircleHelp,
  Columns2,
  FolderOpen,
  LoaderCircle,
  Heart,
  Image,
  Leaf,
  RotateCcw,
  ShieldCheck,
  Sparkles,
  Trash2,
} from 'lucide-react';
import {
  Link,
  Navigate,
  Route,
  Routes,
  useLocation,
  useNavigate,
  useParams,
} from 'react-router-dom';
import {
  bestShot,
  formatSize,
  freshLibrary,
  groups as demoGroups,
  loadLibrary,
  photoCount,
  removableSize,
  STORAGE_KEY,
  type LibraryState,
  type PhotoGroup,
  type Shot,
} from './library';

import {
  activeSource,
  importFolder,
  reconnectOriginals,
  saveReconnectedHashes,
  loadFolder,
  openFolder,
  saveFolder,
  saveFolderSelection,
  saveAiReview,
  saveFolderAutoMode,
  setActiveSource,
  type FolderInfo,
  type ImportProgress,
} from './folder-import';

import AiComparison from './AiComparison';
import type { AiRecommendation } from './ai-client';
import {
  analyzeFolderGroups,
  autoAiPreference,
  AUTO_AI_KEY,
  emptyBatch,
  rememberedFolderMode,
  rememberFolderMode,
  type BatchState,
} from './auto-analysis';
import BatchAnalysis from './BatchAnalysis';
import Modal from './Modal';
import DeletePhotos from './DeletePhotos';
import {
  clearPendingDeletion,
  deletionAvailable,
  moveExtras,
  pendingDeletion,
  persistDeletion,
  reconcileDeletion,
  waitForDeletion,
  type PendingDeletion,
  type TrashResult,
  chooseNativeFolder,
  nativeFiles,
  nativeReader,
  type NativeFolder,
} from './folder-delete';

type Notice = { title: string; detail: string };

function Photo({
  group,
  shot = bestShot(group),
  className = '',
  children,
}: {
  group: PhotoGroup;
  shot?: Shot;
  className?: string;
  children?: ReactNode;
}) {
  return (
    <div className={`photo ${group.source === 'folder' ? 'local-photo' : ''} ${className}`}>
      <img
        src={shot.image || group.image}
        alt={`${shot.fileName || group.imageDescription} — photo ${group.shots.indexOf(shot) + 1}`}
        style={{
          objectPosition: shot.position,
          transform: `scale(${shot.zoom})`,
          filter: `brightness(${shot.brightness})`,
        }}
        draggable={false}
      />
      {children}
    </div>
  );
}

function BestShot({
  small = false,
  local = false,
  demo = false,
}: {
  small?: boolean;
  local?: boolean;
  demo?: boolean;
}) {
  return (
    <span className={`best-shot${small ? ' small' : ''}`}>
      <Sparkles size={small ? 12 : 14} aria-hidden="true" />
      {local ? 'Suggested' : 'Best shot'}
      {!small && (
        <span className="ai-label">{demo ? 'Demo pick' : local ? 'Local pick' : 'AI pick'}</span>
      )}
    </span>
  );
}

function Home({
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

function Review({
  library,
  toggleKeep,
  complete,
  groups,
  applyAiReview,
  batch,
  canDelete,
  deletionToken,
  setDeletionToken,
  prepareDeletion,
  deletePhotos,
  reconnectFolder,
}: {
  reconnectFolder: (
    groupId: string,
    signal: AbortSignal,
    onProgress: (processed: number, total: number) => void,
  ) => Promise<{ group: PhotoGroup; token: string }>;
  canDelete: boolean;
  deletionToken: string | null;
  setDeletionToken: (token: string | null) => void;
  prepareDeletion: (groupId: string | null) => void;
  deletePhotos: (group: PhotoGroup, kept: string[], token: string) => Promise<boolean>;
  batch: BatchState;
  applyAiReview: (groupId: string, result: AiRecommendation) => Promise<void>;
  groups: PhotoGroup[];
  library: LibraryState;
  toggleKeep: (group: PhotoGroup, shot: Shot) => void;
  complete: (group: PhotoGroup) => void;
}) {
  const { groupId } = useParams();
  const navigate = useNavigate();
  const group = groups.find(item => item.id === groupId);
  const [preview, setPreview] = useState(() =>
    group ? group.shots.findIndex(shot => shot.id === bestShot(group).id) : 0,
  );
  const [compare, setCompare] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [deletion, setDeletion] = useState<{ group: PhotoGroup; kept: string[] } | null>(null);
  const [reasonOpen, setReasonOpen] = useState(false);
  const completedDestination = useRef<string | null>(null);
  useEffect(() => () => prepareDeletion(null), []);
  useEffect(() => {
    completedDestination.current = null;
  }, [groupId]);
  useEffect(() => {
    setPreview(group ? group.shots.findIndex(shot => shot.id === bestShot(group).id) : 0);
    setCompare(false);
    setConfirm(false);
    setReasonOpen(false);
  }, [groupId, group?.bestShotId]);
  if (!group || (library.reviewed.includes(group.id) && !deletion))
    return <Navigate to={completedDestination.current || '/'} replace />;
  const recommended = bestShot(group);
  const recommendedIndex = group.shots.findIndex(shot => shot.id === recommended.id);
  const index = Math.max(0, Math.min(preview, group.shots.length - 1));
  const shot = group.shots[index];
  const kept = library.kept[group.id];
  const selected = kept.includes(shot.id);
  const removeCount = group.shots.length - kept.length;
  const size = removableSize(group, kept);
  const next = groups
    .slice(groups.indexOf(group) + 1)
    .find(item => !library.reviewed.includes(item.id));
  const nextPending =
    next || groups.find(item => item.id !== group.id && !library.reviewed.includes(item.id));
  function advance() {
    completedDestination.current = nextPending ? `/review/${nextPending.id}` : '/';
    navigate(completedDestination.current, { replace: true });
  }
  function changePreview(index: number) {
    setPreview(index);
    if (index === recommendedIndex) setCompare(false);
  }
  function toggleCompare() {
    if (group!.shots.length < 2) return;
    if (!compare && preview === recommendedIndex) setPreview(recommendedIndex === 0 ? 1 : 0);
    setCompare(!compare);
  }
  function closeDeletion() {
    setDeletion(null);
    prepareDeletion(null);
  }
  function confirmRemoval() {
    if (group?.source === 'folder' && canDelete) {
      prepareDeletion(group.id);
      setDeletion({ group, kept: [...kept] });
    } else setConfirm(true);
  }
  function finish(advanceAfterRemoval = false) {
    setConfirm(false);
    complete(group!);
    if (advanceAfterRemoval) advance();
    else navigate('/');
  }
  return (
    <main className="review-page page">
      <header className="review-header">
        <Link to="/" className="back-link">
          <ArrowLeft size={17} />
          Groups
        </Link>
        <span>
          Group {groups.indexOf(group) + 1} of {groups.length}
        </span>
        <button className="text-button" onClick={() => navigate(next ? `/review/${next.id}` : '/')}>
          Skip
        </button>
      </header>
      <div className="review-progress" aria-hidden="true">
        {groups.map(item => (
          <span
            key={item.id}
            className={
              item.id === group.id ? 'current' : library.reviewed.includes(item.id) ? 'done' : ''
            }
          />
        ))}
      </div>
      <section className="review-heading">
        <span className="eyebrow">A MOMENT WORTH KEEPING</span>
        <h1>{group.title}</h1>
        <p>
          {group.date}
          <span className="meta-dot">·</span>
          {photoCount(group.shots.length)}
        </p>
      </section>
      {!deletion && group.source === 'folder' && group.shots.length > 1 && (
        <AiComparison key={group.id} group={group} onResult={applyAiReview} batch={batch} />
      )}
      <section aria-label="Photo preview" className="preview-section">
        {compare ? (
          <div className="comparison">
            <figure>
              <Photo group={group} className="compare-photo" />
              <figcaption>
                <Sparkles size={12} />
                {group.shots.length > 1 ? 'Best shot' : 'Your photo'}
              </figcaption>
            </figure>
            <figure>
              <Photo group={group} shot={shot} className="compare-photo" />
              <figcaption>
                Photo {index + 1}
                {selected && <Check size={12} />}
              </figcaption>
            </figure>
          </div>
        ) : (
          <Photo group={group} shot={shot} className="hero-photo">
            {shot.id === recommended.id && group.shots.length > 1 && (
              <BestShot local={group.source === 'folder' && !group.aiReview} demo={!group.source} />
            )}
            <span className="hero-photo-index">
              {index + 1}
              <span> / {group.shots.length}</span>
            </span>
            <div className="preview-arrows">
              <button
                className="photo-arrow"
                aria-label="Previous photo"
                disabled={index === 0}
                onClick={() => changePreview(index - 1)}
              >
                <ChevronLeft size={18} />
              </button>
              <button
                className="photo-arrow"
                aria-label="Next photo"
                disabled={index === group.shots.length - 1}
                onClick={() => changePreview(index + 1)}
              >
                <ChevronRight size={18} />
              </button>
            </div>
          </Photo>
        )}
        <div className="photo-controls">
          <button
            className={`keep-button ${selected ? 'is-kept' : ''}`}
            aria-pressed={selected}
            onClick={() => toggleKeep(group, shot)}
          >
            <span className="keep-check">{selected && <Check size={13} strokeWidth={2.6} />}</span>
            Keep this photo
          </button>
          <button
            className={`compare-button ${compare ? 'is-active' : ''}`}
            disabled={group.shots.length < 2}
            aria-pressed={compare}
            onClick={toggleCompare}
          >
            {compare ? <Image size={16} /> : <Columns2 size={16} />}
            {compare ? 'Single photo' : 'Compare'}
          </button>
        </div>
        <div
          className="filmstrip"
          style={{ '--shot-count': Math.max(3, Math.min(5, group.shots.length)) } as CSSProperties}
          aria-label="Photos in this group"
        >
          {group.shots.map((item, position) => (
            <button
              key={item.id}
              className={`thumbnail ${index === position ? 'is-previewed' : ''}`}
              onClick={() => changePreview(position)}
              aria-pressed={index === position}
              aria-label={`Preview photo ${position + 1}${item.id === recommended.id && group.shots.length > 1 ? ', Best shot' : ''}. ${kept.includes(item.id) ? 'Marked to keep' : 'Not marked to keep'}`}
            >
              <Photo group={group} shot={item} />
              {item.id === recommended.id && group.shots.length > 1 && (
                <span className="thumbnail-star">
                  <Sparkles size={10} />
                </span>
              )}
              <span className={`thumbnail-state ${kept.includes(item.id) ? 'checked' : ''}`}>
                {kept.includes(item.id) ? <Check size={11} strokeWidth={3} /> : position + 1}
              </span>
            </button>
          ))}
        </div>
        <p className="preview-file-name">{shot.fileName}</p>
        <p className="filmstrip-caption">
          Tap to preview<span>·</span>
          <Check size={11} />
          means keep
        </p>
      </section>
      <section className="ai-reason">
        <button
          aria-expanded={reasonOpen}
          aria-controls="best-shot-reason"
          onClick={() => setReasonOpen(!reasonOpen)}
        >
          <Sparkles size={16} />
          <span>{group.shots.length > 1 ? 'Why this Best shot?' : 'About this photo'}</span>
          <ChevronDown size={16} className={reasonOpen ? 'rotated' : ''} />
        </button>
        {reasonOpen && (
          <div id="best-shot-reason">
            <p>{group.aiReview?.reason || group.reason}</p>
            <p>
              {group.source === 'folder' && !group.aiReview
                ? 'Local sharpness and exposure check only. AI has not compared this group yet.'
                : group.aiReview?.confidence === 'low'
                  ? 'AI found little difference. Keep the photo you prefer.'
                  : 'Just a suggestion. Your favorite is always the right choice.'}
            </p>
          </div>
        )}
      </section>
      <p className="review-reassurance">
        <Heart size={13} />
        {group.shots.length > 1
          ? 'You can keep more than one favorite.'
          : 'One of a kind. Nothing to remove.'}
      </p>
      <footer className="review-footer">
        <div className="selection-summary" aria-live="polite" aria-atomic="true">
          <span>
            <span className="tiny-dot" />
            Keep <strong>{kept.length}</strong>
          </span>
          <span>
            Remove {removeCount}
            <span className="meta-dot">·</span>≈ {formatSize(size)}
          </span>
        </div>
        <button
          className="button primary"
          disabled={!kept.length}
          onClick={() => (removeCount === 0 ? finish() : confirmRemoval())}
        >
          {removeCount === 0
            ? group.shots.length === 1
              ? 'Finish review'
              : `Keep all ${photoCount(group.shots.length)}`
            : `Keep ${kept.length} · ${group.source === 'folder' && !canDelete ? 'Set aside' : 'Delete'} ${removeCount}`}
          {removeCount === 0 ? <Check size={17} /> : <ArrowRight size={17} />}
        </button>
        <p className={`confirmation-caption ${!kept.length ? 'needs-selection' : ''}`}>
          {!kept.length ? (
            'Choose at least one photo to keep.'
          ) : removeCount === 0 ? (
            'This group will be marked as reviewed.'
          ) : (
            <>
              <ShieldCheck size={12} />
              {group.source === 'folder' && !canDelete
                ? 'Saving picks only. File deletion needs the local macOS app.'
                : 'You’ll confirm before anything is deleted.'}
            </>
          )}
        </p>
      </footer>
      {deletion && (
        <DeletePhotos
          onReconnect={reconnectFolder}
          group={deletion.group}
          kept={deletion.kept}
          token={deletionToken}
          onToken={setDeletionToken}
          onClose={closeDeletion}
          onDelete={async (group, kept, token) => {
            const completed = await deletePhotos(group, kept, token);
            if (completed) advance();
            else navigate('/');
            closeDeletion();
          }}
        />
      )}
      {confirm && (
        <Modal
          title={`${group.source === 'folder' && !canDelete ? 'Set aside' : 'Delete'} ${photoCount(removeCount)}?`}
          onClose={() => setConfirm(false)}
        >
          <p className="modal-description">Just the extras. Your favorites stay.</p>
          <div className="confirmation-counts">
            <div>
              <span className="count-icon keep">
                <Check size={18} />
              </span>
              <span>Keep in your library</span>
              <strong>{photoCount(kept.length)}</strong>
            </div>
            <div>
              <span className="count-icon remove">
                <Trash2 size={17} />
              </span>
              <span>Remove from this group</span>
              <strong>{photoCount(removeCount)}</strong>
            </div>
          </div>
          <div className="confirmation-space">
            <ArrowDown size={15} />
            About {formatSize(size)} less clutter
          </div>
          <p className="modal-note">
            {group.source === 'folder'
              ? 'This saves your picks and removes this group from the review queue. Original files in your folder will not be deleted.'
              : 'Demo only: this removes the group from your review queue. No real photos will be deleted.'}
          </p>
          <button className="button destructive" onClick={() => finish(true)}>
            <Trash2 size={16} />
            {group.source === 'folder' && !canDelete ? 'Set aside' : 'Delete'}{' '}
            {photoCount(removeCount)}
          </button>
          <button className="button secondary" data-initial-focus onClick={() => setConfirm(false)}>
            Back to your picks
          </button>
        </Modal>
      )}
    </main>
  );
}

export default function App() {
  const [library, setLibrary] = useState(loadLibrary);
  const [collection, setCollection] = useState<{ groups: PhotoGroup[]; folder: FolderInfo | null }>(
    { groups: demoGroups, folder: null },
  );
  const libraryRef = useRef(library);
  const collectionRef = useRef(collection);
  libraryRef.current = library;
  collectionRef.current = collection;
  const [initialSource] = useState(activeSource);
  const [ready, setReady] = useState(initialSource !== 'folder');
  const [notice, setNotice] = useState<Notice | null>(null);
  const [storageError, setStorageError] = useState(false);
  const [progress, setProgress] = useState<ImportProgress | null>(null);
  const [importError, setImportError] = useState<string | null>(null);
  const folderInput = useRef<HTMLInputElement>(null);
  const photoInput = useRef<HTMLInputElement>(null);
  const importedUrls = useRef<string[]>([]);
  const importController = useRef<AbortController | null>(null);
  const batchController = useRef<AbortController | null>(null);
  const [autoAi, setAutoAi] = useState(autoAiPreference);
  const [batch, setBatch] = useState<BatchState>(emptyBatch);
  const [canDelete, setCanDelete] = useState(false);
  const [deletionToken, setDeletionToken] = useState<string | null>(null);
  const deletingGroup = useRef<string | null>(null);
  const deletionInFlight = useRef(false);
  const resumeAfterDeletion = useRef(false);
  const [deletionBlocked, setDeletionBlocked] = useState(false);
  useEffect(() => {
    void deletionAvailable().then(setCanDelete);
  }, []);
  const location = useLocation();
  const navigate = useNavigate();
  useEffect(() => {
    if (initialSource !== 'folder') return;
    let active = true;
    void (async () => {
      const pending = pendingDeletion();
      if (pending) {
        try {
          await persistDeletion(pending, await waitForDeletion(pending));
        } catch {
          if (active) {
            setDeletionBlocked(true);
            setImportError(
              'Could not recover the deletion result. Choose the folder again to refresh actual files before continuing.',
            );
          }
        }
      }
      return loadFolder();
    })()
      .then(saved => {
        if (!active) return;
        if (!saved) throw new Error('Saved folder not found.');
        const opened = openFolder(saved.folder);
        importedUrls.current = opened.urls;
        setCollection({ groups: opened.groups, folder: opened.info });
        setLibrary(saved.selection);
        setDeletionToken(opened.info.accessToken || null);
      })
      .catch(() => {
        if (!active) return;
        setImportError('Your saved folder couldn’t be restored. Please choose it again.');
        try {
          setActiveSource('demo');
        } catch {
          /* Continue with the in-memory demo. */
        }
      })
      .finally(() => {
        if (active) setReady(true);
      });
    return () => {
      active = false;
    };
  }, [initialSource]);
  useEffect(
    () => () => {
      importedUrls.current.forEach(url => URL.revokeObjectURL(url));
      importController.current?.abort();
      batchController.current?.abort();
    },
    [],
  );
  const firstGroupId = collection.groups[0]?.id;
  const autoEnabled = rememberedFolderMode(firstGroupId) ?? Boolean(collection.folder?.autoAnalyze);
  const importing = Boolean(progress);
  useEffect(() => {
    if (!ready || importing || !autoEnabled || !collection.folder) return;
    const controller = new AbortController();
    batchController.current = controller;
    const id = firstGroupId;
    void analyzeFolderGroups({
      groups: collectionRef.current.groups,
      signal: controller.signal,
      getGroup: groupId => collectionRef.current.groups.find(group => group.id === groupId),
      isReviewed: groupId => libraryRef.current.reviewed.includes(groupId),
      applyResult: (groupId, result) => applyAiReview(groupId, result, true),
      onProgress: state => {
        if (batchController.current === controller) setBatch(state);
      },
    })
      .then(result => {
        if (
          controller.signal.aborted ||
          batchController.current !== controller ||
          collectionRef.current.groups[0]?.id !== id
        )
          return;
        setBatch(result);
        setFolderAutomatic(false, result.message);
      })
      .catch(() => {
        if (batchController.current === controller && collectionRef.current.groups[0]?.id === id)
          setBatch(previous => ({ ...previous, phase: 'paused', currentGroupId: undefined }));
      })
      .finally(() => {
        if (batchController.current === controller) batchController.current = null;
      });
    return () => controller.abort();
  }, [ready, importing, autoEnabled, firstGroupId]);
  useEffect(() => {
    if (!ready) return;
    let active = true;
    if (collection.folder) {
      saveFolderSelection(library, collection.groups[0].id)
        .then(() => {
          if (active) setStorageError(false);
        })
        .catch(() => {
          if (active) setStorageError(true);
        });
    } else {
      try {
        localStorage.setItem(STORAGE_KEY, JSON.stringify(library));
        setStorageError(false);
      } catch {
        setStorageError(true);
      }
    }
    return () => {
      active = false;
    };
  }, [library, collection, ready]);
  useEffect(() => {
    window.scrollTo(0, 0);
    document.title = location.pathname.startsWith('/review/')
      ? 'Photo review — Pixora'
      : 'Pixora — Keep the best';
  }, [location.pathname]);
  function toggleKeep(group: PhotoGroup, shot: Shot) {
    setLibrary(previous => {
      const kept = previous.kept[group.id];
      return {
        ...previous,
        manuallyEdited: [...new Set([...(previous.manuallyEdited || []), group.id])],
        kept: {
          ...previous.kept,
          [group.id]: kept.includes(shot.id)
            ? kept.filter(id => id !== shot.id)
            : [...kept, shot.id],
        },
      };
    });
  }
  function complete(group: PhotoGroup) {
    const count = library.kept[group.id].length;
    setNotice({
      title:
        group.source === 'folder'
          ? 'Your picks are saved.'
          : 'One less group. A little more space.',
      detail:
        group.source === 'folder'
          ? `${count} kept, ${group.shots.length - count} set aside. Original files are unchanged.`
          : `Demo reviewed: ${count} kept, ${group.shots.length - count} removed from the queue.`,
    });
    setLibrary(previous => ({
      ...previous,
      reviewed: [...new Set([...previous.reviewed, group.id])],
    }));
  }
  function prepareDeletion(groupId: string | null) {
    if (!groupId && deletionInFlight.current) return;
    deletingGroup.current = groupId;
    if (groupId && batchController.current) {
      resumeAfterDeletion.current = true;
      pauseAnalysis();
    }
    if (!groupId && resumeAfterDeletion.current) {
      resumeAfterDeletion.current = false;
      if (!pendingDeletion()) resumeAnalysis();
    }
  }
  async function reconnectFolder(
    groupId: string,
    signal: AbortSignal,
    onProgress: (processed: number, total: number) => void,
  ) {
    const current = collectionRef.current;
    const folderId = current.groups[0]?.id;
    if (!current.folder || !folderId || pendingDeletion())
      throw new Error('Refresh the folder before reconnecting its originals.');
    const selected = await chooseNativeFolder();
    signal.throwIfAborted();
    const hashes = await reconnectOriginals(
      nativeFiles(selected),
      current.groups,
      signal,
      onProgress,
      nativeReader(selected),
    );
    signal.throwIfAborted();
    if (collectionRef.current.groups[0]?.id !== folderId)
      throw new Error('The active folder changed. Please try again.');
    await saveReconnectedHashes(folderId, hashes, selected.token);
    signal.throwIfAborted();
    const verified = collectionRef.current.groups.map(group => ({
      ...group,
      shots: group.shots.map(shot => ({ ...shot, sha256: hashes.get(shot.id) || shot.sha256 })),
    }));
    setCollection(previous =>
      previous.groups[0]?.id === folderId
        ? {
            ...previous,
            groups: verified,
            folder: previous.folder ? { ...previous.folder, accessToken: selected.token } : null,
          }
        : previous,
    );
    setDeletionToken(selected.token);
    const group = verified.find(group => group.id === groupId);
    if (!group) throw new Error('This group is no longer available.');
    return { group, token: selected.token };
  }
  async function applyDeletion(pending: PendingDeletion, result: TrashResult) {
    const current = collectionRef.current;
    if (!current.folder || current.groups[0]?.id !== pending.firstGroupId)
      throw new Error('The photo folder changed. Reopen it to refresh its files.');
    const updated = reconcileDeletion(
      current.groups,
      current.folder,
      libraryRef.current,
      pending,
      result,
    );
    const removed = new Set(result.removed);
    current.groups
      .find(g => g.id === pending.groupId)
      ?.shots.forEach(shot => {
        if (removed.has(shot.id) && shot.image) {
          URL.revokeObjectURL(shot.image);
          importedUrls.current = importedUrls.current.filter(url => url !== shot.image);
        }
      });
    setCollection({ groups: updated.groups, folder: updated.folder });
    setLibrary(updated.selection);
    try {
      await persistDeletion(pending, result);
    } catch {
      setDeletionBlocked(true);
      throw new Error(
        'Files were moved, but the result could not be saved. Choose the folder again to refresh it before continuing.',
      );
    }
    if (result.error) {
      if (!result.removed.length) throw new Error(result.error);
      setNotice({
        title: 'Some extras moved to Trash.',
        detail: `${result.removed.length} moved. ${result.error} Review this group again for the remaining files.`,
      });
      return false;
    }
    setNotice({
      title: 'Your favorites stayed. Extras moved to Trash.',
      detail: `${pending.kept.length} kept, ${result.removed.length} moved. You can restore them in Finder.`,
    });
    return true;
  }
  async function deletePhotos(group: PhotoGroup, kept: string[], token: string) {
    if (progress) throw new Error('Wait for the folder import to finish.');
    if (deletionBlocked)
      throw new Error(
        'Choose the folder again to refresh its files before deleting anything else.',
      );
    if (pendingDeletion())
      throw new Error(
        'A previous deletion needs recovery. Reload the app or choose the folder again.',
      );
    const firstId = collectionRef.current.groups[0].id;
    let outcome: { pending: PendingDeletion; result: TrashResult };
    deletionInFlight.current = true;
    try {
      try {
        outcome = await moveExtras(group, kept, token, firstId);
      } catch (error) {
        const pending = pendingDeletion();
        if (!pending) throw error;
        try {
          outcome = { pending, result: await waitForDeletion(pending) };
        } catch {
          setDeletionBlocked(true);
          throw new Error(
            'Deletion status could not be recovered. Choose the folder again to refresh actual files.',
          );
        }
      }
      return await applyDeletion(outcome.pending, outcome.result);
    } finally {
      deletionInFlight.current = false;
    }
  }
  async function applyAiReview(groupId: string, result: AiRecommendation, automatic = false) {
    const current = collectionRef.current.groups.find(group => group.id === groupId);
    if (
      !current ||
      !current.shots.some(shot => shot.id === result.bestShotId) ||
      deletingGroup.current === groupId ||
      libraryRef.current.reviewed.includes(groupId)
    )
      return;
    const oldBest = bestShot(current).id;
    const currentPicks = libraryRef.current.kept[groupId];
    // Replace an untouched automatic pick, while preserving manual multi-photo selections.
    const manuallyChosen = automatic && libraryRef.current.manuallyEdited?.includes(groupId);
    const kept = manuallyChosen
      ? currentPicks
      : currentPicks.length === 1 && currentPicks[0] === oldBest
        ? [result.bestShotId]
        : [...new Set([...currentPicks, result.bestShotId])];
    const { bestShotId, ...aiReview } = result;
    try {
      await saveAiReview(groupId, bestShotId, aiReview, kept);
    } catch {
      setStorageError(true);
    }
    if (
      deletingGroup.current === groupId ||
      !collectionRef.current.groups.some(
        group => group.id === groupId && group.shots.some(shot => shot.id === result.bestShotId),
      ) ||
      libraryRef.current.reviewed.includes(groupId)
    )
      return;
    setCollection(previous => ({
      ...previous,
      groups: previous.groups.map(group =>
        group.id === groupId ? { ...group, bestShotId, aiReview } : group,
      ),
    }));
    setLibrary(previous => ({
      ...previous,
      kept: {
        ...previous.kept,
        [groupId]:
          automatic && previous.manuallyEdited?.includes(groupId) ? previous.kept[groupId] : kept,
      },
    }));
  }
  function setFolderAutomatic(enabled: boolean, error?: string) {
    const id = collectionRef.current.groups[0]?.id;
    if (!collectionRef.current.folder || !id) return;
    try {
      rememberFolderMode(id, enabled);
    } catch {
      setStorageError(true);
    }
    setCollection(previous =>
      previous.groups[0]?.id === id
        ? {
            ...previous,
            folder: previous.folder
              ? { ...previous.folder, autoAnalyze: enabled, aiError: error }
              : null,
          }
        : previous,
    );
    void saveFolderAutoMode(id, enabled, error).catch(() => {
      if (collectionRef.current.groups[0]?.id === id) setStorageError(true);
    });
  }
  function pauseAnalysis() {
    batchController.current?.abort();
    setBatch(previous => ({ ...previous, phase: 'paused', currentGroupId: undefined }));
    setFolderAutomatic(false);
  }
  function resumeAnalysis() {
    setFolderAutomatic(true);
  }
  function changeAutoPreference(enabled: boolean) {
    setAutoAi(enabled);
    try {
      localStorage.setItem(AUTO_AI_KEY, enabled ? 'on' : 'off');
    } catch {
      setStorageError(true);
    }
    if (collectionRef.current.folder) {
      if (enabled) resumeAnalysis();
      else pauseAnalysis();
    }
  }
  function reset() {
    if (deletionInFlight.current) return;
    setLibrary(freshLibrary(collection.groups));
    setNotice(null);
  }
  function releasePhotos() {
    importedUrls.current.forEach(url => URL.revokeObjectURL(url));
    importedUrls.current = [];
  }
  async function chooseFolder() {
    if (progress || deletionInFlight.current) return;
    if (canDelete) {
      setImportError(null);
      setProgress({ stage: 'choosing', processed: 0, total: 0 });
      try {
        const selected = await chooseNativeFolder();
        await handleFiles(nativeFiles(selected), selected);
      } catch (error) {
        setImportError(
          error instanceof Error ? error.message : 'Could not open the selected folder.',
        );
        setProgress(null);
      }
      return;
    }
    const input = folderInput.current!;
    if ('webkitdirectory' in input) input.click();
    else photoInput.current?.click();
  }
  function useDemo() {
    if (deletionInFlight.current || pendingDeletion()) return;
    importController.current?.abort();
    pauseAnalysis();
    setBatch(emptyBatch());
    releasePhotos();
    setDeletionToken(null);
    setCollection({ groups: demoGroups, folder: null });
    setLibrary(loadLibrary());
    setNotice(null);
    setImportError(null);
    setProgress(null);
    try {
      setActiveSource('demo');
    } catch {
      setStorageError(true);
    }
    navigate('/');
  }
  async function handleFiles(files: File[], native?: NativeFolder) {
    if (!files.length || deletionInFlight.current) return;
    importController.current?.abort();
    if (collectionRef.current.folder) pauseAnalysis();
    else batchController.current?.abort();
    setBatch(emptyBatch());
    const controller = new AbortController();
    importController.current = controller;
    setImportError(null);
    setNotice(null);
    setProgress({ stage: 'reading', processed: 0, total: files.length });
    navigate('/');
    try {
      const stored = await importFolder(
        files,
        setProgress,
        controller.signal,
        native ? nativeReader(native) : undefined,
      );
      stored.info.autoAnalyze = autoAi;
      stored.info.accessToken = native?.token;
      controller.signal.throwIfAborted();
      setProgress({
        stage: 'saving',
        processed: stored.info.photoCount,
        total: stored.info.photoCount,
      });
      let persistent = true;
      try {
        await saveFolder(stored);
        setActiveSource('folder');
      } catch {
        persistent = false;
        try {
          setActiveSource('demo');
        } catch {
          /* The folder can still be used for this visit. */
        }
      }
      const opened = openFolder(stored);
      releasePhotos();
      importedUrls.current = opened.urls;
      clearPendingDeletion();
      setDeletionBlocked(false);
      setDeletionToken(native?.token || null);
      setCollection({ groups: opened.groups, folder: opened.info });
      setLibrary(freshLibrary(opened.groups));
      setStorageError(!persistent);
      if (!persistent)
        setImportError(
          'Your folder is ready for this visit, but this browser couldn’t cache it. Choose the folder again after reloading.',
        );
      navigate('/');
    } catch (error) {
      if (!controller.signal.aborted)
        setImportError(
          error instanceof Error
            ? error.message
            : 'Couldn’t open this folder. Please try another one.',
        );
    } finally {
      if (importController.current === controller) {
        importController.current = null;
        setProgress(null);
      }
    }
  }
  function cancelImport() {
    if (progress?.stage !== 'saving') importController.current?.abort();
  }
  const eligible = collection.groups.filter(
    group => group.shots.length > 1 && !library.reviewed.includes(group.id),
  );
  const compared = eligible.filter(group => group.aiReview).length;
  const visibleBatch: BatchState =
    batch.phase !== 'idle'
      ? batch
      : {
          ...emptyBatch(),
          phase: compared === eligible.length ? 'complete' : 'paused',
          total: eligible.length,
          compared,
          processed: compared,
          message: collection.folder?.aiError,
        };
  return (
    <div className="app-shell">
      <input
        ref={folderInput}
        type="file"
        aria-label="Choose a photo folder"
        className="file-input"
        multiple
        {...{ webkitdirectory: '', directory: '' }}
        onChange={event => {
          const files = Array.from(event.currentTarget.files || []);
          event.currentTarget.value = '';
          void handleFiles(files);
        }}
      />
      <input
        ref={photoInput}
        type="file"
        aria-label="Choose photos"
        className="file-input"
        multiple
        accept="image/*"
        onChange={event => {
          const files = Array.from(event.currentTarget.files || []);
          event.currentTarget.value = '';
          void handleFiles(files);
        }}
      />
      {storageError && (
        <div className="storage-warning" role="status">
          Your browser couldn’t save your picks. They’ll last for this visit.
        </div>
      )}
      {ready && collection.folder && !progress && (
        <BatchAnalysis
          state={visibleBatch}
          groups={collection.groups}
          pause={pauseAnalysis}
          resume={resumeAnalysis}
          disabled={Boolean(progress)}
        />
      )}
      {!ready ? (
        <main className="page restoring-library" role="status">
          <LoaderCircle className="spinner" size={25} />
          <p>Opening your saved folder…</p>
        </main>
      ) : (
        <Routes>
          <Route
            path="/"
            element={
              <Home
                autoAi={autoAi}
                setAutoAi={changeAutoPreference}
                library={library}
                groups={collection.groups}
                folder={collection.folder}
                chooseFolder={chooseFolder}
                useDemo={useDemo}
                progress={progress}
                cancelImport={cancelImport}
                importError={importError}
                notice={notice}
                reset={reset}
              />
            }
          />
          <Route
            path="/review/:groupId"
            element={
              progress ? (
                <Navigate to="/" replace />
              ) : (
                <Review
                  reconnectFolder={reconnectFolder}
                  canDelete={canDelete}
                  deletionToken={deletionToken}
                  setDeletionToken={token => {
                    if (collectionRef.current.groups[0]?.id === firstGroupId)
                      setDeletionToken(token);
                  }}
                  prepareDeletion={prepareDeletion}
                  deletePhotos={deletePhotos}
                  batch={visibleBatch}
                  applyAiReview={applyAiReview}
                  groups={collection.groups}
                  library={library}
                  toggleKeep={toggleKeep}
                  complete={complete}
                />
              )
            }
          />
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      )}
    </div>
  );
}
