import { useEffect, useRef, useState, type CSSProperties } from 'react';
import {
  ArrowDown,
  ArrowLeft,
  ArrowRight,
  Check,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  Columns2,
  Heart,
  Image,
  ShieldCheck,
  Sparkles,
  Trash2,
} from 'lucide-react';
import { Link, Navigate, useNavigate, useParams } from 'react-router-dom';
import AiComparison from './AiComparison';
import type { AiRecommendation } from './ai-client';
import type { BatchState } from './auto-analysis';
import DeletePhotos from './DeletePhotos';
import {
  bestShot,
  formatSize,
  photoCount,
  removableSize,
  type LibraryState,
  type PhotoGroup,
  type Shot,
} from './library';
import Modal from './Modal';
import { BestShot, Photo } from './Photo';

export default function Review({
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
  // Runs on unmount only; the prop is a new function on every App render.
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => () => prepareDeletion(null), []);
  useEffect(() => {
    completedDestination.current = null;
  }, [groupId]);
  useEffect(() => {
    setPreview(group ? group.shots.findIndex(shot => shot.id === bestShot(group).id) : 0);
    setCompare(false);
    setConfirm(false);
    setReasonOpen(false);
    // Reset only when the group or its Best shot changes, not on other updates to the group.
    // eslint-disable-next-line react-hooks/exhaustive-deps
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
