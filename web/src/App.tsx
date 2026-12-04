import { useEffect, useRef, useState } from 'react';
import { LoaderCircle } from 'lucide-react';
import { Navigate, Route, Routes, useLocation, useNavigate } from 'react-router-dom';
import {
  bestShot,
  freshLibrary,
  groups as demoGroups,
  loadLibrary,
  STORAGE_KEY,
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
import Home, { type Notice } from './Home';
import Review from './Review';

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
    // Restart only when the folder or mode changes, not on each collection update the run makes.
    // eslint-disable-next-line react-hooks/exhaustive-deps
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
  function switchToDemo() {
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
                switchToDemo={switchToDemo}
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
