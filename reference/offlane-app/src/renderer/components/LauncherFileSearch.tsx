import { useEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';

import type { LauncherSettingsState } from 'offlane-core/shared/launcher/types';
import {
  addedFolders,
  DELETE_INDEX_ASK,
  fileIndexLine,
  fileSearchButtons,
  fullDiskLine,
} from '../../shared/launcher/fileSearch';
import { Row, Section, softButton } from './settingsParts';
import { LAUNCHER_FILE_SEARCH } from '../settings/launcher/group';

/**
 * Settings › Launcher › File Search: how Offlane's own file index stands,
 * whether it has Full Disk Access, the folders it looks in, and Look Again
 * and Delete Index. Everything shown is as the core says it stands; the
 * page decides nothing but which buttons can be pressed. Until the index is
 * first asked for, in the launcher, only the status shows, as nothing has
 * been made or read yet.
 */
export function LauncherFileSearch({
  state,
  onState,
  onError,
}: {
  state: LauncherSettingsState;
  onState: (state: LauncherSettingsState) => void;
  onError: (failure: unknown) => void;
}) {
  const api = window.fileSearch;
  const [asking, setAsking] = useState(false);
  if (!api) return null;

  const status = state.fileIndexStatus;
  const buttons = fileSearchButtons(status);
  const access = fullDiskLine(status);
  const added = addedFolders(status);
  const home = status.folders[0];

  const deleteIndex = () => {
    setAsking(false);
    api.deleteIndex().then(onState, onError);
  };

  return (
    <Section
      title={LAUNCHER_FILE_SEARCH.name}
      anchor={LAUNCHER_FILE_SEARCH.id}
      detail="Offlane’s own list of your files’ names, on this Mac only, which Search in Files looks through."
    >
      <Row label="File Index" note={fileIndexLine(status)}>
        <button
          type="button"
          disabled={!buttons.lookAgain}
          onClick={() => api.lookAgain().then(onState, onError)}
          className={softButton}
        >
          Look Again
        </button>
        {status.asked && (
          <button
            type="button"
            disabled={!buttons.deleteIndex}
            onClick={() => setAsking(true)}
            className={softButton}
          >
            Delete Index…
          </button>
        )}
      </Row>
      {status.asked && (
        <>
          <Row
            label="Full Disk Access"
            note={
              access.wrong ? (
                <span className="text-red-600">{access.text}</span>
              ) : (
                access.text
              )
            }
          >
            {access.open && (
              <button
                type="button"
                onClick={() => api.openFullDisk().catch(onError)}
                className={softButton}
              >
                Open Privacy Settings
              </button>
            )}
          </Row>
          {home !== undefined && (
            <Row
              label="Home Folder"
              note={`${home}. Always looked in, but for its Library.`}
            />
          )}
          {added.map((folder) => (
            <Row key={folder} label={folderName(folder)} note={folder}>
              <button
                type="button"
                aria-label={`Remove ${folder}`}
                onClick={() => api.removeFolder(folder).then(onState, onError)}
                className={softButton}
              >
                Remove
              </button>
            </Row>
          ))}
          <Row
            label="Other Folders"
            note="Folders outside your home folder to list too, such as another disk."
          >
            <button
              type="button"
              disabled={!buttons.addFolder}
              onClick={() => api.addFolder().then(onState, onError)}
              className={softButton}
            >
              Add Folder…
            </button>
          </Row>
        </>
      )}
      {asking && (
        <DeleteIndexDialog
          onConfirm={deleteIndex}
          onCancel={() => setAsking(false)}
        />
      )}
    </Section>
  );
}

/** A folder's own name, the last part of its path. */
const folderName = (folder: string) =>
  folder.slice(folder.lastIndexOf('/') + 1) || folder;

/**
 * Asks before the file index is deleted, drawn as the app's other questions
 * are. Cancel is the default, so ↵ deletes nothing; Escape or a press
 * outside cancels too.
 */
function DeleteIndexDialog({
  onConfirm,
  onCancel,
}: {
  onConfirm: () => void;
  onCancel: () => void;
}) {
  const cancel = useRef<HTMLButtonElement>(null);
  // The settings are asked for again whenever the index says how it is
  // getting on, which draws this again: kept in a ref, so that focus isn't
  // moved back to Cancel each time.
  const cancelled = useRef(onCancel);
  cancelled.current = onCancel;
  useEffect(() => {
    cancel.current?.focus();
    // Caught before Settings sees it, so Escape closes only this.
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.preventDefault();
        event.stopPropagation();
        cancelled.current();
      }
    };
    window.addEventListener('keydown', onKey, true);
    return () => window.removeEventListener('keydown', onKey, true);
  }, []);

  return createPortal(
    <div
      className="fixed inset-0 z-40 grid place-items-center bg-ink/15 px-6"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) onCancel();
      }}
    >
      <div
        role="alertdialog"
        aria-modal
        aria-labelledby="delete-index-title"
        aria-describedby="delete-index-body"
        className="w-full max-w-90 rounded-2xl bg-canvas/95 p-5 shadow-popup backdrop-blur-2xl backdrop-saturate-150"
      >
        <h2 id="delete-index-title" className="text-[15px] font-semibold">
          {DELETE_INDEX_ASK.title}
        </h2>
        <p
          id="delete-index-body"
          className="pt-1.5 text-[13px] leading-snug text-ink-soft"
        >
          {DELETE_INDEX_ASK.body}
        </p>
        <div className="flex justify-end gap-2 pt-5">
          <button
            ref={cancel}
            type="button"
            onClick={onCancel}
            className="h-8 rounded-lg bg-group px-3.5 text-[13px] font-medium outline-none focus-visible:ring-3 focus-visible:ring-brand/25"
          >
            Cancel
          </button>
          <button
            type="button"
            onClick={onConfirm}
            className="h-8 rounded-lg bg-brand px-3.5 text-[13px] font-medium text-white outline-none focus-visible:ring-3 focus-visible:ring-brand/25"
          >
            {DELETE_INDEX_ASK.confirm}
          </button>
        </div>
      </div>
    </div>,
    document.body,
  );
}
