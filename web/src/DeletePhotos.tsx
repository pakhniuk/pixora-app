import { useEffect, useRef, useState } from 'react';
import { Check, FolderOpen, LoaderCircle, Trash2 } from 'lucide-react';
import { photoCount, type PhotoGroup } from './library';
import Modal from './Modal';

export default function DeletePhotos({
  group: savedGroup,
  kept,
  token,
  onToken,
  onClose,
  onDelete,
  onReconnect,
}: {
  group: PhotoGroup;
  kept: string[];
  token: string | null;
  onToken: (token: string | null) => void;
  onClose: () => void;
  onDelete: (group: PhotoGroup, kept: string[], token: string) => Promise<void>;
  onReconnect: (
    groupId: string,
    signal: AbortSignal,
    onProgress: (processed: number, total: number) => void,
  ) => Promise<{ group: PhotoGroup; token: string }>;
}) {
  const [verifiedGroup, setVerifiedGroup] = useState<PhotoGroup | null>(null);
  const group = verifiedGroup || savedGroup;
  const needsChoice = !token || group.shots.some(shot => !shot.sha256);
  const reconnectController = useRef<AbortController | null>(null);
  const [verification, setVerification] = useState<{ processed: number; total: number } | null>(
    null,
  );
  const [busy, setBusy] = useState(false);
  useEffect(() => () => reconnectController.current?.abort(), []);
  const [error, setError] = useState('');
  const acting = useRef(false);
  const extras = group.shots.filter(s => !kept.includes(s.id));
  useEffect(() => {
    if (!busy) return;
    const preventLeave = (event: BeforeUnloadEvent) => {
      event.preventDefault();
    };
    window.addEventListener('beforeunload', preventLeave);
    return () => window.removeEventListener('beforeunload', preventLeave);
  }, [busy]);
  async function reconnect() {
    if (acting.current) return;
    const controller = new AbortController();
    reconnectController.current = controller;
    acting.current = true;
    setBusy(true);
    setError('');
    try {
      const verified = await onReconnect(group.id, controller.signal, (processed, total) =>
        setVerification({ processed, total }),
      );
      controller.signal.throwIfAborted();
      setVerifiedGroup(verified.group);
      onToken(verified.token);
    } catch (error) {
      if (!controller.signal.aborted)
        setError(error instanceof Error ? error.message : 'Could not verify the original photos.');
    } finally {
      acting.current = false;
      setBusy(false);
      setVerification(null);
      reconnectController.current = null;
    }
  }
  async function remove() {
    if (!token || acting.current) return;
    acting.current = true;
    setBusy(true);
    setError('');
    try {
      await onDelete(group, kept, token);
    } catch (error) {
      onToken(null);
      setError(error instanceof Error ? error.message : 'Could not finish deleting photos.');
    } finally {
      acting.current = false;
      setBusy(false);
    }
  }
  return (
    <Modal title={`Delete ${photoCount(extras.length)}?`} onClose={onClose} locked={busy}>
      <p className="modal-description">
        Your selected photos stay in <strong>{group.shots[0].relativePath?.split('/')[0]}</strong>.
        Only the extras below will move to macOS Trash.
      </p>
      <div className="deletion-files">
        <details open>
          <summary>
            <Check size={16} />
            Keep {photoCount(kept.length)}
          </summary>
          <ul>
            {group.shots
              .filter(s => kept.includes(s.id))
              .map(s => (
                <li key={s.id}>{s.relativePath}</li>
              ))}
          </ul>
        </details>
        <details open>
          <summary>
            <Trash2 size={16} />
            Move {photoCount(extras.length)} to Trash
          </summary>
          <ul>
            {extras.map(s => (
              <li key={s.id}>{s.relativePath}</li>
            ))}
          </ul>
        </details>
      </div>
      <p className="modal-note">
        You can restore moved files from Trash in Finder. Storage is freed when you empty Trash.
        Other groups and skipped files stay in place.
      </p>
      {needsChoice && (
        <p className="modal-note">
          Choose the original folder once. We’ll verify the files and remember access. Your AI picks
          and review progress stay saved. Choosing a folder does not delete anything.
        </p>
      )}
      {error && (
        <p className="import-error" role="alert">
          {error}
        </p>
      )}
      {busy && (
        <p role="status">
          {verification
            ? `Verifying originals… ${verification.processed} of ${verification.total}`
            : token
              ? 'Verifying files and moving extras to Trash…'
              : 'Choose your photo folder in the system dialog…'}
        </p>
      )}
      {needsChoice ? (
        <button className="button primary" disabled={busy} onClick={() => void reconnect()}>
          <FolderOpen size={16} />
          Choose folder
        </button>
      ) : (
        <button className="button destructive" disabled={busy} onClick={() => void remove()}>
          {busy ? <LoaderCircle className="spinner" size={16} /> : <Trash2 size={16} />}Delete{' '}
          {photoCount(extras.length)}
        </button>
      )}
      {verification && (
        <button className="button secondary" onClick={() => reconnectController.current?.abort()}>
          Cancel verification
        </button>
      )}
      <button className="button secondary" data-initial-focus disabled={busy} onClick={onClose}>
        Back to your picks
      </button>
    </Modal>
  );
}
