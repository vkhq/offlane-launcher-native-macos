import { useEffect, useId, useState } from 'react';

import { NOTES_LIMITS } from 'offlane-core/shared/notes/notes';
import { type NotesFolderView, patternExample } from '../../shared/notesFolder';
import { Row, Section, softButton } from './settingsParts';
import { LAUNCHER_NOTES } from '../settings/launcher/group';

const errorText = (error: unknown) =>
  error instanceof Error ? error.message : String(error);

/** The pattern's field, as Settings draws a short text field. */
const field =
  'h-7 w-40 rounded-lg bg-group px-2.5 text-right text-[13px] outline-none select-text placeholder:text-ink-faint focus:ring-3 focus:ring-accent/50 disabled:opacity-40';

/**
 * Settings › Launcher › Notes Folder: the folder of Markdown files that
 * Quick Add's notes, transcripts and other text are added to, chosen in
 * macOS's own dialog; the name of the day's note, with today's as it is
 * typed; and Turn Off, which leaves every note where it is. Off until a
 * folder is chosen. Shown only where `window.notesFolder` exists.
 */
export function LauncherNotesFolder() {
  const api = window.notesFolder;
  const [view, setView] = useState<NotesFolderView | null>(null);
  /** The pattern as typed, until it is kept. */
  const [typed, setTyped] = useState<string | null>(null);
  const [error, setError] = useState('');
  const exampleId = useId();

  useEffect(() => {
    if (!api) return;
    let gone = false;
    const load = () =>
      api.state().then(
        (fresh) => {
          if (!gone) setView(fresh);
        },
        (failure: unknown) => {
          if (!gone) setError(errorText(failure));
        },
      );
    void load();
    // Back from Finder, where the folder may have moved.
    window.addEventListener('focus', load);
    return () => {
      gone = true;
      window.removeEventListener('focus', load);
    };
  }, [api]);

  if (!api || !view) return null;

  const failed = (failure: unknown) => setError(errorText(failure));

  const choose = () => {
    setError('');
    api.choose().then((chosen) => {
      if (chosen) setView(chosen);
    }, failed);
  };

  const turnOff = () => {
    setError('');
    setTyped(null);
    api.turnOff().then(setView, failed);
  };

  const pattern = typed ?? view.pattern;
  const example = patternExample(pattern, new Date());
  const usable = view.folder !== null && view.problem === null;

  const keepPattern = () => {
    if (typed === null || typed === view.pattern) {
      setTyped(null);
      return;
    }
    if (example.problem !== null) return;
    setError('');
    api.setPattern(typed).then((fresh) => {
      setView(fresh);
      setTyped(null);
    }, failed);
  };

  return (
    <Section
      title={LAUNCHER_NOTES.name}
      anchor={LAUNCHER_NOTES.id}
      detail="Where Add to Today’s Note puts what you add"
    >
      <Row
        label="Folder"
        note={
          view.folder === null
            ? 'Off. Choose a folder of Markdown files, such as one your notes app uses. Notes from Quick Add, transcripts and other text are added to the day’s note there, each as a line with its time.'
            : `${view.folder}. Offlane only adds to the end of the day’s note, and never changes what is already in it. Turn Off leaves every note where it is.`
        }
      >
        <button type="button" onClick={choose} className={softButton}>
          {view.folder === null ? 'Choose…' : 'Change…'}
        </button>
        {view.folder !== null && (
          <button type="button" onClick={turnOff} className={softButton}>
            Turn Off
          </button>
        )}
      </Row>
      {view.problem !== null && (
        <Row
          label={
            <span className="text-red-600">The notes folder can’t be used</span>
          }
          note={view.problem}
        >
          <button type="button" onClick={choose} className={softButton}>
            Choose Again…
          </button>
        </Row>
      )}
      <Row
        label="Name of the Day’s Note"
        note={
          <span id={exampleId} aria-live="polite">
            {example.problem !== null ? (
              <span className="text-red-600">{example.problem}</span>
            ) : (
              `Today’s is ${example.name}. YYYY, YY, MM and DD stand for the day.`
            )}
          </span>
        }
      >
        <input
          type="text"
          aria-label="Name of the day’s note"
          aria-describedby={exampleId}
          aria-invalid={example.problem !== null}
          value={pattern}
          maxLength={NOTES_LIMITS.pattern}
          spellCheck={false}
          disabled={!usable}
          onChange={(event) => setTyped(event.target.value)}
          onBlur={keepPattern}
          onKeyDown={(event) => {
            if (event.key === 'Enter') keepPattern();
            if (event.key === 'Escape' && typed !== null) {
              // Esc puts back the name in use, and leaves Settings open.
              event.preventDefault();
              event.stopPropagation();
              setTyped(null);
            }
          }}
          className={field}
        />
      </Row>
      {error && (
        <p role="alert" className="text-xs text-red-600">
          {error}
        </p>
      )}
    </Section>
  );
}
