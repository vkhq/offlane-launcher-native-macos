import { type KeyboardEvent, useEffect, useRef, useState } from 'react';

import type { EngineOffer } from 'offlane-core/shared/engines';
import { acceleratorFromKey } from 'offlane-core/shared/launcher/hotkey';
import type {
  LauncherSettingsPatch,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import {
  engineChoices,
  engineSetting,
  keyErrorText,
  keyNote,
  microphoneChoices,
  microphoneSetting,
  type SpeakMicrophone,
  speakKeyLabel,
  speakKeyOf,
  speakNote,
  type SpeakNoteTone,
} from '../../shared/launcher/speakSettings';
import { manageEngines } from '../toolkit/engines';
import { Select } from './LauncherSettings';
import { Row, softButton, Switch } from './settingsParts';

/** The colour of the switch's note for each tone: the row's own grey for a
 *  note, the app's warning amber for a state that is fine but waiting, and
 *  red only for what needs mending. */
const NOTE_COLOURS: Record<Exclude<SpeakNoteTone, 'note'>, string> = {
  warning: 'text-amber-700',
  error: 'text-red-600',
};

/**
 * Settings › Launcher › Speak to Type's first rows: the switch that turns
 * it on, with how it stands under it, and while it is on, the key it
 * listens for, the microphone it hears and the engine that writes the
 * words. The core checks each as it saves it, and asks macOS for what it
 * needs as it is turned on. Its own part so it can be drawn before the
 * history below has loaded.
 */
export function SpeakToTypeRows({
  state,
  save,
  offers,
  onError,
}: {
  state: LauncherSettingsState;
  /** `failed` is told why a change couldn't be saved, in place of the
   *  foot of the page. */
  save: (
    patch: LauncherSettingsPatch,
    failed?: (failure: unknown) => void,
  ) => void;
  /** Every speech engine, ready or not; null while they aren't known. */
  offers: readonly EngineOffer[] | null;
  onError: (failure: unknown) => void;
}) {
  const on = state.speakToType;
  const status = state.speakToTypeStatus;
  // Null until the core has listed them, so the one chosen isn't said to
  // be missing meanwhile.
  const [microphones, setMicrophones] = useState<SpeakMicrophone[] | null>(
    null,
  );
  /** Whether a new key is being pressed for it. */
  const [recording, setRecording] = useState(false);
  /** Why the last key chosen wasn't kept, said in the Key row, where the
   *  person is looking, and not at the foot of the page. */
  const [keyError, setKeyError] = useState('');
  const keyButton = useRef<HTMLButtonElement>(null);
  // Recording holds every hotkey off; this makes sure it ends if the
  // window closes mid-recording.
  const recordingRef = useRef(false);
  // The latest, for the effect below, which runs once.
  const failedRef = useRef(onError);
  failedRef.current = onError;

  useEffect(() => {
    const listing = window.speakToType;
    if (!on || !listing) return;
    let gone = false;
    const load = () => {
      listing.microphones().then(
        (found) => {
          if (!gone) setMicrophones(found);
        },
        (failure: unknown) => {
          if (!gone) failedRef.current(failure);
        },
      );
    };
    load();
    // One may have been plugged in or out meanwhile.
    window.addEventListener('focus', load);
    return () => {
      gone = true;
      window.removeEventListener('focus', load);
    };
  }, [on]);

  useEffect(
    () => () => {
      if (recordingRef.current) {
        window.launcherSettings?.stopRecording().catch(() => {});
      }
    },
    [],
  );

  /** Saves a key, or the default for null; why it couldn't be is said in
   *  the Key row. */
  const saveKey = (speakToTypeKey: string | null) => {
    setKeyError('');
    save({ speakToTypeKey }, (failure) => setKeyError(keyErrorText(failure)));
  };

  const startRecording = () => {
    setKeyError('');
    recordingRef.current = true;
    setRecording(true);
    window.launcherSettings?.startRecording().catch(onError);
  };

  const stopRecording = async () => {
    if (!recordingRef.current) return;
    recordingRef.current = false;
    setRecording(false);
    await window.launcherSettings?.stopRecording();
  };

  const pressed = (event: KeyboardEvent) => {
    if (!recording) return;
    event.preventDefault();
    event.stopPropagation();
    const plain =
      !event.metaKey && !event.ctrlKey && !event.altKey && !event.shiftKey;
    if (event.key === 'Escape' && plain) {
      stopRecording().catch(onError);
      return;
    }
    const accelerator = acceleratorFromKey(event);
    if (!accelerator) return; // still holding modifiers
    const key = speakKeyOf(accelerator);
    stopRecording().then(() => {
      if (key) saveKey(key);
      else setKeyError(keyErrorText('Speak to Type can’t listen for that key'));
    }, onError);
  };

  const note = speakNote(on, status, state.enabled);
  const keyLine = keyNote(recording, keyError);
  return (
    <>
      <Row
        label="Enable Speak to Type"
        note={
          note.tone === 'note' ? (
            note.text
          ) : (
            <span className={NOTE_COLOURS[note.tone]}>{note.text}</span>
          )
        }
      >
        {note.engines && (
          <button type="button" onClick={manageEngines} className={softButton}>
            Open Engines
          </button>
        )}
        <Switch
          label="Enable Speak to Type"
          checked={on}
          onChange={(speakToType) => {
            if (!speakToType) stopRecording().catch(onError);
            save({ speakToType });
          }}
        />
      </Row>
      {on && (
        <>
          <Row
            label="Key"
            note={
              keyLine.warning ? (
                <span role="alert" className="text-red-600">
                  {keyLine.text}
                </span>
              ) : (
                keyLine.text
              )
            }
          >
            {!recording && state.speakToTypeKey !== null && (
              <button
                type="button"
                onClick={() => {
                  // This button goes once the default is back: focus moves
                  // to the key it names, not to the top of the window.
                  keyButton.current?.focus();
                  saveKey(null);
                }}
                className={softButton}
              >
                Use Default
              </button>
            )}
            <button
              ref={keyButton}
              type="button"
              aria-label={speakKeyLabel(status)}
              onClick={() =>
                recording ? stopRecording().catch(onError) : startRecording()
              }
              onBlur={() => stopRecording().catch(onError)}
              onKeyDown={pressed}
              className={`min-w-28 rounded-lg px-3 py-1 text-center font-sans text-[13px] font-medium ${
                recording
                  ? 'bg-canvas text-ink-soft ring-2 ring-accent'
                  : 'bg-group text-ink'
              }`}
            >
              {recording ? 'Press keys…' : status.keyLabel}
            </button>
          </Row>
          <Row label="Microphone" note="The microphone it listens with.">
            <Select
              label="Speak to Type microphone"
              value={state.speakToTypeMicrophone ?? ''}
              options={microphoneChoices(
                microphones,
                state.speakToTypeMicrophone,
              )}
              onChange={(value) =>
                save({ speakToTypeMicrophone: microphoneSetting(value) })
              }
            />
          </Row>
          <Row
            label="Engine"
            note={
              // A long line, kept clear of the menu beside it.
              <span className="block pr-8">
                What writes the words. Automatic uses macOS’s where this Mac has
                it, else the quickest Whisper downloaded.
              </span>
            }
          >
            <Select
              label="Speak to Type engine"
              value={state.speakToTypeEngine ?? ''}
              options={engineChoices(offers, state.speakToTypeEngine)}
              onChange={(value) =>
                save({ speakToTypeEngine: engineSetting(value) })
              }
            />
          </Row>
        </>
      )}
    </>
  );
}
