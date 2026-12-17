import { useEffect, useRef, useState } from 'react';

import {
  isRetention,
  RETENTION_DAYS,
  type RetentionDays,
} from 'offlane-core/shared/launcher/clipboard';
import {
  PERMISSION_TEXT,
  type PermissionRow,
} from 'offlane-core/shared/launcher/permissions';
import {
  acceleratorFromKey,
  FALLBACK_HOTKEY,
  formatAccelerator,
} from 'offlane-core/shared/launcher/hotkey';
import { isShowOn } from 'offlane-core/shared/launcher/panel';
import type {
  LauncherSettingsPatch,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import type { LauncherKind, LauncherKindView } from '../../shared/launcherKind';
import {
  launcherKindChange,
  launcherSettingChanges,
  settingsChanged,
} from '../usage/track';
import { KEYS_GROUP } from '../settings/keys/group';
import { ColourSchemes } from '../settings/schemes/ColourSchemes';
import { setSettingsGroup } from '../settingsModal';
import { ChevronRight } from './icons';
import { LauncherAgenda } from './LauncherAgenda';
import { LauncherBreaks } from './LauncherBreaks';
import { LauncherProjects } from './LauncherProjects';
import { LauncherCaptures } from './LauncherCaptures';
import { LauncherChoices } from './LauncherChoices';
import { LauncherFileSearch } from './LauncherFileSearch';
import { LauncherMacSwitches } from './LauncherMacSwitches';
import { LauncherGauges } from './LauncherGauges';
import { LauncherPanel } from './LauncherPanel';
import { LauncherMoveKeys } from './LauncherMoveKeys';
import { LauncherNotesFolder } from './LauncherNotesFolder';
import { LauncherPins } from './LauncherPins';
import { LauncherRecordingSearch } from './LauncherRecordingSearch';
import { LauncherSpeakHistory } from './LauncherSpeakHistory';
import { LauncherWindows } from './LauncherWindows';
import { LauncherWorkSessions } from './LauncherWorkSessions';
import { Row, Section, softButton, Switch } from './settingsParts';
import {
  LAUNCHER_ALIASES,
  LAUNCHER_CLIPBOARD,
  LAUNCHER_DISK_TIDY,
  LAUNCHER_FINDER,
  LAUNCHER_LEARNING,
  LAUNCHER_MAIN,
  LAUNCHER_PERMISSIONS,
  LAUNCHER_SCRIPTS,
} from '../settings/launcher/group';

const errorText = (error: unknown) =>
  error instanceof Error ? error.message : String(error);

/**
 * Settings › Launcher: turn the launcher on or off, change its hotkey, and
 * forget what it learnt about which items you use. macOS only, as the
 * launcher is; the Settings window shows this group only where
 * `window.launcherSettings` exists.
 */
export function LauncherSettings() {
  const api = window.launcherSettings;
  const [state, setState] = useState<LauncherSettingsState | null>(null);
  const [recording, setRecording] = useState(false);
  const [error, setError] = useState('');
  const [note, setNote] = useState('');
  // Recording suspends every hotkey; this makes sure it ends if the window
  // closes mid-recording.
  const recordingRef = useRef(false);

  useEffect(() => {
    const load = () =>
      void api?.get().then(setState, (failure) => setError(errorText(failure)));
    load();
    // Back from System Settings, where Login Items may have changed.
    window.addEventListener('focus', load);
    // The core changed them, as the file index went on with a look, say.
    const stopFollowing = window.fileSearch?.onChanged(load);
    return () => {
      window.removeEventListener('focus', load);
      stopFollowing?.();
      if (recordingRef.current) void api?.stopRecording();
    };
  }, [api]);

  if (!api || !state) return null;

  /** Saves a change. Why it couldn't be is said at the foot of the page,
   *  or by `failed`, for a part that says it beside what was changed. */
  const save = async (
    patch: LauncherSettingsPatch,
    failed?: (failure: unknown) => void,
  ) => {
    setError('');
    setNote('');
    try {
      const next = await api.set(patch);
      setState(next);
      // Counted for anonymous usage data, for the settings on its list; a
      // hotkey that couldn't be had changed nothing.
      if (!next.rejected) settingsChanged(launcherSettingChanges(patch));
      if (next.rejected) {
        setError(
          `${formatAccelerator(next.rejected)} couldn't be set: an item in the launcher or another app is using it, or macOS refused it. ${formatAccelerator(next.hotkey)} still works.`,
        );
      }
    } catch (failure) {
      if (failed) failed(failure);
      else setError(errorText(failure));
    }
  };

  const startRecording = async () => {
    setError('');
    setNote('');
    recordingRef.current = true;
    setRecording(true);
    await api.startRecording();
  };

  const stopRecording = async () => {
    if (!recordingRef.current) return;
    recordingRef.current = false;
    setRecording(false);
    await api.stopRecording();
  };

  const hotkey = formatAccelerator(state.hotkey);
  const blocked = state.enabled && !state.hotkeyOk;

  return (
    <>
      <Section title={LAUNCHER_MAIN.name} anchor={LAUNCHER_MAIN.id}>
        <LauncherKindRow />
        <Row
          label="Enable Launcher"
          note="Search apps, files and Offlane's tools from any app. It keeps running when Offlane's window is closed; Quit Offlane in the menu bar icon's menu quits both."
        >
          <Switch
            label="Enable launcher"
            checked={state.enabled}
            onChange={(enabled) => save({ enabled })}
          />
        </Row>
        <Row
          label="Hotkey"
          note={
            recording
              ? 'Press the new shortcut, with ⌘, ⌃ or ⌥. Esc cancels.'
              : 'Opens the launcher from any app. Click to change it.'
          }
        >
          <button
            type="button"
            aria-label={`Launcher hotkey: ${hotkey}`}
            disabled={!state.enabled}
            onClick={() => (recording ? stopRecording() : startRecording())}
            onBlur={() => void stopRecording()}
            onKeyDown={(event) => {
              if (!recording) return;
              event.preventDefault();
              event.stopPropagation();
              const plain =
                !event.metaKey &&
                !event.ctrlKey &&
                !event.altKey &&
                !event.shiftKey;
              if (event.key === 'Escape' && plain) {
                void stopRecording();
                return;
              }
              const accelerator = acceleratorFromKey(event);
              if (!accelerator) return; // still holding modifiers
              void stopRecording().then(() => save({ hotkey: accelerator }));
            }}
            className={`min-w-28 rounded-lg px-3 py-1 text-center font-sans text-[13px] font-medium disabled:opacity-40 ${
              recording
                ? 'bg-canvas text-ink-soft ring-2 ring-accent'
                : 'bg-group text-ink'
            }`}
          >
            {recording ? 'Press keys…' : hotkey}
          </button>
        </Row>
        {blocked && (
          <Row
            label={
              <span className="text-red-600">
                {hotkey} is in use by another app
              </span>
            }
            note="Pick another shortcut, or use the suggested one."
          >
            {state.hotkey !== FALLBACK_HOTKEY && (
              <button
                type="button"
                onClick={() => save({ hotkey: FALLBACK_HOTKEY })}
                className={softButton}
              >
                Use {formatAccelerator(FALLBACK_HOTKEY)}
              </button>
            )}
          </Row>
        )}
        <Row
          label="Show On"
          note="Which display the launcher opens on, if you have several."
        >
          <Select
            label="Show launcher on"
            value={state.showOn}
            options={[
              { value: 'cursor', label: 'Display with the Pointer' },
              { value: 'main', label: 'Main Display' },
              { value: 'key-window', label: 'Display with the Front Window' },
            ]}
            onChange={(value) => {
              if (isShowOn(value)) void save({ showOn: value });
            }}
          />
        </Row>
        <Row
          label="Show in Menu Bar"
          note="An icon that opens the launcher, and lists what Offlane made lately and the downloads under way."
        >
          <Switch
            label="Show in menu bar"
            checked={state.showInMenuBar}
            onChange={(showInMenuBar) => save({ showInMenuBar })}
          />
        </Row>
        <Row
          label="Notify When Done"
          note="A notification when something run from the launcher ends while the launcher is closed, with what it made to show or copy."
        >
          <Switch
            label="Notify when done"
            checked={state.notifyRuns}
            onChange={(notifyRuns) => save({ notifyRuns })}
          />
        </Row>
        <Row
          label="Open at Login"
          note={
            state.openAtLogin === null ? (
              'Only in the installed app, not in development.'
            ) : state.openAtLogin === 'needs-approval' ? (
              <span className="text-red-600">
                macOS has it turned off. Turn Offlane on in System Settings ›
                General › Login Items.
              </span>
            ) : (
              'Starts Offlane with your Mac, with the launcher ready and no window.'
            )
          }
        >
          {state.openAtLogin === 'needs-approval' && (
            <button
              type="button"
              onClick={() =>
                api
                  .openLoginItems()
                  .catch((failure) => setError(errorText(failure)))
              }
              className={softButton}
            >
              Open Login Items
            </button>
          )}
          {state.openAtLogin !== null && (
            <Switch
              label="Open at login"
              checked={state.openAtLogin === 'on'}
              onChange={(openAtLogin) => save({ openAtLogin })}
            />
          )}
        </Row>
      </Section>
      <ColourSchemes />
      <Section title={LAUNCHER_ALIASES.name} anchor={LAUNCHER_ALIASES.id}>
        <Row
          label="Keys and Names"
          note="Every alias and hotkey you gave something in the launcher, to change or remove, with any that clash with macOS or each other."
        >
          <button
            type="button"
            onClick={() => setSettingsGroup(KEYS_GROUP)}
            className={softButton}
          >
            Open
          </button>
        </Row>
      </Section>
      <LauncherPins
        api={api}
        state={state}
        onState={setState}
        onError={(failure) => setError(errorText(failure))}
      />
      <LauncherPanel state={state} save={(patch) => void save(patch)} />
      <LauncherChoices state={state} save={(patch) => void save(patch)} />
      <LauncherCaptures />
      <LauncherMoveKeys state={state} save={(patch) => void save(patch)} />
      <LauncherGauges state={state} save={(patch) => void save(patch)} />
      <LauncherWindows state={state} save={(patch) => void save(patch)} />
      <Section title={LAUNCHER_FINDER.name} anchor={LAUNCHER_FINDER.id}>
        <Row
          label="Use Finder Selection"
          note="Opened from Finder, the launcher starts with the files you have selected there and lists the tools that take them. macOS will ask if Offlane may control Finder: that is how it learns what is selected, and it does nothing else there."
        >
          <Switch
            label="Use Finder selection"
            checked={state.useFinderSelection}
            onChange={(useFinderSelection) => save({ useFinderSelection })}
          />
        </Row>
        <Row
          label="Install Apps from Disk Images"
          note="When a disk image you open holds one app, a notification offers to copy it to Applications, then eject the image and move it to the Trash. Offlane asks before replacing an older copy. Images with a licence agreement, and installer packages, are left to macOS."
        >
          <Switch
            label="Install apps from disk images"
            checked={state.installFromDiskImages}
            onChange={(installFromDiskImages) =>
              save({ installFromDiskImages })
            }
          />
        </Row>
      </Section>
      <LauncherFileSearch
        state={state}
        onState={setState}
        onError={(failure) => setError(errorText(failure))}
      />
      <LauncherMacSwitches
        api={api}
        state={state}
        save={(patch) => void save(patch)}
        onState={setState}
        onError={(failure) => setError(errorText(failure))}
      />
      <LauncherWorkSessions />
      <LauncherBreaks />
      <LauncherAgenda />
      <LauncherProjects />
      <LauncherNotesFolder />
      <LauncherRecordingSearch />
      {window.diskTidy && (
        <Section
          title={LAUNCHER_DISK_TIDY.name}
          anchor={LAUNCHER_DISK_TIDY.id}
          detail="Space you can win back, in a window of its own."
        >
          <Row
            label="Open Disk Tidy"
            note="Caches, old downloads, copies, unused apps, what removed apps left behind and what starts at login. Nothing goes until you tick it, and everything goes to the Trash."
          >
            <button
              type="button"
              onClick={() => void window.diskTidy?.open().catch(() => {})}
              className={softButton}
            >
              Open
            </button>
          </Row>
        </Section>
      )}
      <LauncherSpeakHistory
        state={state}
        save={(patch, failed) => void save(patch, failed)}
      />
      <Section title={LAUNCHER_CLIPBOARD.name} anchor={LAUNCHER_CLIPBOARD.id}>
        <Row
          label="Keep Clipboard History"
          note="Keeps the text, links, colours and pictures you copy, for the time below, on this Mac only. They are encrypted with a key kept in your Keychain. Copies that password managers mark as secret or temporary are skipped, and nothing is read from the clipboard while this is off. In the launcher, type c and a space to search them."
        >
          <Switch
            label="Keep clipboard history"
            checked={state.clipboardHistory.enabled}
            onChange={(enabled) => save({ clipboardHistory: { enabled } })}
          />
        </Row>
        <Row
          label="Keep Items For"
          note="Older copies are deleted every hour. Pinned items are kept until you delete them."
        >
          <Select
            label="Keep items for"
            value={String(state.clipboardHistory.retentionDays)}
            options={RETENTION_DAYS.map((days) => ({
              value: String(days),
              label: retentionLabel(days),
            }))}
            onChange={(value) => {
              const retentionDays = Number(value);
              if (isRetention(retentionDays)) {
                void save({ clipboardHistory: { retentionDays } });
              }
            }}
          />
        </Row>
        <Row
          label="Excluded Apps"
          note={
            state.clipboardHistory.excludedApps.length === 0
              ? 'Copies made in apps added here are never read.'
              : `Copies made in these are never read: ${state.clipboardHistory.excludedApps.map(({ name }) => name).join(', ')}.`
          }
        >
          {state.clipboardHistory.excludedApps.length > 0 && (
            <Select
              label="Remove an excluded app"
              value=""
              placeholder="Remove"
              options={state.clipboardHistory.excludedApps.map(
                ({ bundleId, name }) => ({ value: bundleId, label: name }),
              )}
              onChange={(bundleId) =>
                api
                  .removeExcludedApp(bundleId)
                  .then(setState, (failure) => setError(errorText(failure)))
              }
            />
          )}
          <button
            type="button"
            onClick={() =>
              api
                .addExcludedApp()
                .then(setState, (failure) => setError(errorText(failure)))
            }
            className={softButton}
          >
            Add App…
          </button>
        </Row>
      </Section>
      <Section title={LAUNCHER_SCRIPTS.name} anchor={LAUNCHER_SCRIPTS.id}>
        <Row
          label="Scripts Folder"
          note={
            state.scriptsFolder === null
              ? 'Off. Your own scripts in one folder become launcher commands. Open Folder makes one in Offlane’s own folder; or choose one.'
              : `${state.scriptsFolder}: ${
                  state.scripts.count === 1
                    ? '1 script'
                    : `${state.scripts.count} scripts`
                } listed. Only files in the folder itself are listed: executable, yours, and changeable by you alone. Each is asked about before it first runs, and again when it changes. Turning this off forgets which you approved.`
          }
        >
          <button
            type="button"
            onClick={() =>
              api
                .openScriptsFolder()
                .then(setState, (failure) => setError(errorText(failure)))
            }
            className={softButton}
          >
            Open Folder
          </button>
          <button
            type="button"
            onClick={() =>
              api
                .chooseScriptsFolder()
                .then(setState, (failure) => setError(errorText(failure)))
            }
            className={softButton}
          >
            Choose…
          </button>
          {state.scriptsFolder !== null && (
            <button
              type="button"
              onClick={() =>
                api
                  .turnOffScripts()
                  .then(setState, (failure) => setError(errorText(failure)))
              }
              className={softButton}
            >
              Turn Off
            </button>
          )}
        </Row>
        {state.scripts.problem && (
          <Row
            label={
              <span className="text-red-600">Scripts can’t be listed</span>
            }
            note={state.scripts.problem}
          />
        )}
      </Section>
      {state.databaseProblem && (
        <Section title="Encrypted Data">
          <Row
            label={
              <span className="text-red-600">
                {state.databaseProblem.resets === 'all'
                  ? 'The launcher’s encrypted data can’t be read'
                  : 'Clipboard history can’t be read'}
              </span>
            }
            note={`${state.databaseProblem.message} ${
              state.databaseProblem.resets === 'all'
                ? 'Resetting deletes everything kept in it, your snippets and clipboard history, and starts afresh.'
                : 'Resetting deletes clipboard history and starts it afresh.'
            }`}
          >
            <button
              type="button"
              onClick={() =>
                api
                  .resetDatabase()
                  .then(setState, (failure) => setError(errorText(failure)))
              }
              className={softButton}
            >
              Reset
            </button>
          </Row>
        </Section>
      )}
      <Section
        title={LAUNCHER_PERMISSIONS.name}
        anchor={LAUNCHER_PERMISSIONS.id}
      >
        {state.permissions.map(({ name, state: allowed }) => (
          <Row
            key={name}
            label={PERMISSION_TEXT[name].label}
            note={PERMISSION_TEXT[name].note}
          >
            <span
              className={`shrink-0 text-xs ${allowed === 'denied' ? 'text-red-600' : 'text-ink-soft'}`}
            >
              {permissionLabel[allowed]}
            </span>
            {allowed !== 'granted' && (
              <button
                type="button"
                onClick={() =>
                  api
                    .requestPermission(name)
                    .catch((failure) => setError(errorText(failure)))
                }
                className={softButton}
              >
                {allowed === 'unasked' && name === 'finder'
                  ? 'Allow…'
                  : 'Open System Settings'}
              </button>
            )}
          </Row>
        ))}
      </Section>
      <Section title={LAUNCHER_LEARNING.name} anchor={LAUNCHER_LEARNING.id}>
        <Row
          label="Reset Learning"
          note={
            note ||
            'Forget which tools and commands you use most, what you type to find them, and Calculator History. Results go back to their plain order.'
          }
        >
          <button
            type="button"
            onClick={() =>
              api.resetLearning().then(
                () =>
                  setNote('Forgotten. Results are back to their plain order.'),
                (failure) => setError(errorText(failure)),
              )
            }
            className={softButton}
          >
            Reset
          </button>
        </Row>
      </Section>
      {error && (
        <p role="alert" className="px-1 text-xs text-red-600">
          {error}
        </p>
      )}
    </>
  );
}

const LAUNCHER_KINDS: readonly { value: LauncherKind; label: string }[] = [
  { value: 'classic', label: 'Classic' },
  { value: 'native', label: 'Native' },
];

/**
 * Which launcher draws the launcher: Classic, the panel built into Offlane,
 * or Native, the Mac app that comes inside it. Shown only where this copy
 * of Offlane has the native one. Both show the same items and settings.
 */
function LauncherKindRow() {
  const api = window.launcherKind;
  const [view, setView] = useState<LauncherKindView | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    void api?.get().then(setView, (failure) => setError(errorText(failure)));
  }, [api]);

  if (!api || !view?.offered) return null;

  const choose = async (value: string) => {
    if (value !== 'classic' && value !== 'native') return;
    setError('');
    setBusy(true);
    try {
      setView(await api.set(value));
      settingsChanged(launcherKindChange(value));
    } catch (failure) {
      setError(errorText(failure));
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      <Row
        label="Launcher"
        note={
          busy
            ? 'Switching…'
            : 'Classic is built into Offlane. Native is a separate Mac app that comes with it.'
        }
      >
        <Select
          label="Launcher"
          value={view.kind}
          options={LAUNCHER_KINDS}
          onChange={(value) => void choose(value)}
        />
      </Row>
      {error && (
        <p role="alert" className="px-1 text-xs text-red-600">
          {error}
        </p>
      )}
    </>
  );
}

const retentionLabel = (days: RetentionDays) =>
  days === 1 ? '1 Day' : `${days} Days`;

/** How a permission stands, in a word or two. */
const permissionLabel: Record<PermissionRow['state'], string> = {
  granted: 'Allowed',
  denied: 'Not Allowed',
  unasked: 'Not Asked Yet',
  unknown: 'Unknown',
};

/** A choice, shown as its text with a small arrow. */
export function Select({
  label,
  value,
  options,
  placeholder,
  onChange,
}: {
  label: string;
  value: string;
  options: readonly { value: string; label: string }[];
  /** Shown while nothing is chosen, as for a list to act on. */
  placeholder?: string;
  onChange: (value: string) => void;
}) {
  const chosen = options.find((option) => option.value === value);
  return (
    <label className="relative flex shrink-0 items-center gap-1.5 pr-1 text-[13px] text-ink">
      <span className="truncate">{chosen?.label ?? placeholder}</span>
      <ChevronRight size={13} className="shrink-0 rotate-90 text-ink-soft" />
      <select
        aria-label={label}
        value={value}
        onChange={(event) => onChange(event.target.value)}
        className="absolute inset-0 opacity-0"
      >
        {placeholder && <option value="">{placeholder}</option>}
        {options.map((option) => (
          <option key={option.value} value={option.value}>
            {option.label}
          </option>
        ))}
      </select>
    </label>
  );
}
