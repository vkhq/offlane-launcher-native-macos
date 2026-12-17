import { useEffect, useState } from 'react';

import type {
  PastSession,
  WorkSessionsState,
} from 'offlane-core/shared/launcher/workSessions';
import {
  listNote,
  nextBefore,
  pastNote,
  totalText,
} from '../../shared/launcher/workSessions';
import { Row, Section, softButton } from './settingsParts';
import { LAUNCHER_WORK } from '../settings/launcher/group';

const errorText = (error: unknown) =>
  error instanceof Error ? error.message : String(error);

/** "Mon 7 Dec, 15:42", as the Mac writes it. */
const when = (at: number) =>
  new Date(at).toLocaleString(undefined, {
    weekday: 'short',
    day: 'numeric',
    month: 'short',
    hour: 'numeric',
    minute: '2-digit',
  });

/** "15:42", as the Mac writes it. */
const clock = (at: number) =>
  new Date(at).toLocaleTimeString(undefined, {
    hour: 'numeric',
    minute: '2-digit',
  });

/**
 * Settings › Launcher › Work Sessions: the session under way, the time
 * kept, the lists saved and the sessions that ended. Sessions are started,
 * paused and ended, and lists made, in the launcher; here a list can be
 * deleted and the history forgotten, each asked about first. Shown only
 * where `window.workSessions` exists.
 */
export function LauncherWorkSessions() {
  const api = window.workSessions;
  const [state, setState] = useState<WorkSessionsState | null>(null);
  const [history, setHistory] = useState<PastSession[]>([]);
  const [more, setMore] = useState(false);
  /** What the person is being asked to be sure of: a list by its name, or
   *  the whole history. */
  const [asking, setAsking] = useState<
    { list: string } | { history: true } | null
  >(null);
  const [error, setError] = useState('');

  useEffect(() => {
    if (!api) return;
    let gone = false;
    const load = () => {
      Promise.all([api.state(), api.history()]).then(
        ([fresh, page]) => {
          if (gone) return;
          setState(fresh);
          setHistory(page.sessions);
          setMore(page.more);
        },
        (failure: unknown) => {
          if (!gone) setError(errorText(failure));
        },
      );
    };
    load();
    // Sessions start and end in the launcher meanwhile.
    window.addEventListener('focus', load);
    return () => {
      gone = true;
      window.removeEventListener('focus', load);
    };
  }, [api]);

  if (!api || !state) return null;

  const failed = (failure: unknown) => setError(errorText(failure));

  const showMore = () => {
    const before = nextBefore(history);
    if (before === undefined) return;
    api.history(before).then((page) => {
      setHistory((shown) => [...shown, ...page.sessions]);
      setMore(page.more);
    }, failed);
  };

  const deleteList = (name: string) => {
    setAsking(null);
    setError('');
    api.deleteList(name).then(setState, failed);
  };

  const clearHistory = () => {
    setAsking(null);
    setError('');
    api.clearHistory().then((fresh) => {
      setState(fresh);
      setHistory([]);
      setMore(false);
    }, failed);
  };

  const { running, lists, totals } = state;
  return (
    <Section
      title={LAUNCHER_WORK.name}
      anchor={LAUNCHER_WORK.id}
      detail="Start one in the launcher with Start Work Session"
    >
      {running && (
        <Row
          label={running.goal}
          note={
            running.onBreak
              ? `On a break until ${clock(running.until)}. The session ends at ${clock(running.endsAt)}.`
              : `Running until ${clock(running.endsAt)}${running.list ? `, keeping away ${running.list}` : ''}.`
          }
        />
      )}
      <Row
        label="Time Kept"
        note={`Today: ${totalText(totals.today)}. Last 7 days: ${totalText(totals.week)}. In all: ${totalText(totals.all)}.`}
      />
      {lists.length === 0 ? (
        <Row
          label="No Lists Yet"
          note="In the launcher, New Work Session List saves the apps and sites a session keeps away."
        />
      ) : (
        lists.map((list) => {
          const sure =
            asking !== null && 'list' in asking && asking.list === list.name;
          return (
            <Row key={list.name} label={list.name} note={listNote(list)}>
              {sure ? (
                <SureButtons
                  action="Delete"
                  what={`Delete ${list.name}`}
                  onYes={() => deleteList(list.name)}
                  onNo={() => setAsking(null)}
                />
              ) : (
                <button
                  type="button"
                  aria-label={`Delete ${list.name}`}
                  onClick={() => setAsking({ list: list.name })}
                  className={softButton}
                >
                  Delete…
                </button>
              )}
            </Row>
          );
        })
      )}
      {history.length === 0 ? (
        <Row label="History" note="No work session has ended yet." />
      ) : (
        <>
          {history.map((past) => (
            <Row
              key={past.id}
              label={past.goal}
              note={`${when(past.startedAt)}. ${pastNote(past)}.`}
            />
          ))}
          <Row label="History" note="Kept on this Mac only.">
            {more && (
              <button type="button" onClick={showMore} className={softButton}>
                Show More
              </button>
            )}
            {asking !== null && 'history' in asking ? (
              <SureButtons
                action="Clear"
                what="Clear history"
                onYes={clearHistory}
                onNo={() => setAsking(null)}
              />
            ) : (
              <button
                type="button"
                onClick={() => setAsking({ history: true })}
                className={softButton}
              >
                Clear History…
              </button>
            )}
          </Row>
        </>
      )}
      {error && (
        <p role="alert" className="text-xs text-red-600">
          {error}
        </p>
      )}
    </Section>
  );
}

/** What is asked before something is lost: do it, or keep it. Speak to
 *  Type's part asks the same way. */
export function SureButtons({
  action,
  what,
  onYes,
  onNo,
}: {
  /** The button's word. */
  action: string;
  /** What it does, in full, for VoiceOver. */
  what: string;
  onYes: () => void;
  onNo: () => void;
}) {
  return (
    <div className="flex shrink-0 items-center gap-1">
      <button
        type="button"
        onClick={onYes}
        aria-label={what}
        className={`${softButton} text-red-600`}
      >
        {action}
      </button>
      <button type="button" onClick={onNo} className={softButton}>
        Cancel
      </button>
    </div>
  );
}
