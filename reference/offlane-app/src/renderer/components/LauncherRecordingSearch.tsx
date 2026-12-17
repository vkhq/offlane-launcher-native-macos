import { useCallback, useEffect, useState } from 'react';

import {
  type LeftOutRecording,
  type SaidChange,
  type SaidState,
  searchedWords,
} from '../../shared/recordingSearch';
import { Row, Section, softButton, Switch } from './settingsParts';
import { LAUNCHER_RECORDINGS } from '../settings/launcher/group';

const errorText = (error: unknown) =>
  error instanceof Error ? error.message : String(error);

/**
 * Settings › Launcher › Search Recordings: whether the launcher's Search
 * Recordings finds what was said in recordings, meetings and transcribed
 * files; the separate choice to transcribe recordings that have no
 * transcript, for it alone; how many are searched; and those left out,
 * each with Put Back. Off until turned on. Opening Settings only reads how
 * it stands, and asks macOS for nothing. Shown only where
 * `window.recordingSearch` exists.
 */
export function LauncherRecordingSearch() {
  const api = window.recordingSearch;
  const [state, setState] = useState<SaidState | null>(null);
  const [leftOut, setLeftOut] = useState<LeftOutRecording[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    if (!api) return;
    const fresh = await api.state();
    setState(fresh);
    setLeftOut(fresh.on ? (await api.leftOut()).leftOut : []);
  }, [api]);

  useEffect(() => {
    let gone = false;
    const reload = () =>
      void load().catch((failure: unknown) => {
        if (!gone) setError(errorText(failure));
      });
    reload();
    // Recordings are left out from the Recordings page meanwhile.
    window.addEventListener('focus', reload);
    return () => {
      gone = true;
      window.removeEventListener('focus', reload);
    };
  }, [load]);

  if (!api || !state) return null;

  const failed = (failure: unknown) => setError(errorText(failure));

  const save = (change: SaidChange) => {
    setError('');
    setBusy(true);
    api
      .set(change)
      .then(async (fresh) => {
        setState(fresh);
        setLeftOut(fresh.on ? (await api.leftOut()).leftOut : []);
      })
      .catch(failed)
      .finally(() => setBusy(false));
  };

  const putBack = (id: string) => {
    setError('');
    api
      .putBack(id)
      .then(() => load())
      .catch(failed);
  };

  return (
    <Section
      title={LAUNCHER_RECORDINGS.name}
      anchor={LAUNCHER_RECORDINGS.id}
      detail="Find what was said, in the launcher"
    >
      <Row
        label="Search What Was Said"
        note={
          state.on
            ? `${searchedWords(state)} Their words are kept on this Mac only, and deleted when you turn this off. In the launcher, Search Recordings finds them, and ↵ plays from that moment.`
            : 'Off. In the launcher, Search Recordings finds a word said in the Recordings Library, a meeting or a file transcribed in Offlane, and ↵ plays it from that moment. Their words are kept on this Mac only.'
        }
      >
        <Switch
          label="Search what was said"
          checked={state.on}
          disabled={busy}
          onChange={(on) => save({ on })}
        />
      </Row>
      <Row
        label="Also Transcribe Recordings with No Transcript"
        note="Offlane writes down recordings that have no transcript yet, on this Mac, so they can be searched too. This takes time and uses power while it runs. Turning it off deletes the words only it heard."
      >
        <Switch
          label="Also transcribe recordings with no transcript"
          checked={state.transcribe}
          disabled={busy || !state.on}
          onChange={(transcribe) => save({ transcribe })}
        />
      </Row>
      {state.problem !== null && (
        <Row
          label={
            <span className="text-red-600">Recordings can’t be searched</span>
          }
          note={state.problem}
        />
      )}
      {leftOut.map((one) => (
        <Row
          key={one.id}
          label={one.title}
          note={
            one.source === 'library'
              ? 'A recording left out of the search.'
              : 'A transcript left out of the search.'
          }
        >
          <button
            type="button"
            aria-label={`Put back ${one.title}`}
            onClick={() => putBack(one.id)}
            className={softButton}
          >
            Put Back
          </button>
        </Row>
      ))}
      {error && (
        <p role="alert" className="text-xs text-red-600">
          {error}
        </p>
      )}
    </Section>
  );
}
