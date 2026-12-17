import { useEffect, useRef, useState } from 'react';

import {
  SPOKEN_QUERY_MAX,
  type SpeakStats,
  type SpokenEntry,
} from 'offlane-core/shared/launcher/speakHistory';
import type {
  LauncherSettingsPatch,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import {
  BARS_HEIGHT,
  BARS_WIDTH,
  dayBars,
  entryNote,
  HISTORY_OFF_NOTE,
  nextBefore,
  statsNote,
  wordsText,
} from '../../shared/launcher/speakHistory';
import { speakDetail } from '../../shared/launcher/speakSettings';
import { SPEAK_TO_TYPE_SEARCH } from '../settings/launcher/group';
import { useAreaOffers } from '../toolkit/engines';
import { SpeakToTypeRows } from './LauncherSpeakSettings';
import { SureButtons } from './LauncherWorkSessions';
import { Row, Section, softButton, Switch } from './settingsParts';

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

/** "7 Dec": a day as the core keeps it, the UTC midnight that starts it
 *  where the person is, so it is written in UTC. */
const dayText = (day: number) =>
  new Date(day).toLocaleDateString(undefined, {
    day: 'numeric',
    month: 'short',
    timeZone: 'UTC',
  });

/** How long the search waits for typing to pause before it asks. */
const SEARCH_WAIT_MS = 200;

/**
 * Settings › Launcher › Speak to Type: whether it listens, and while it
 * does, its key, microphone and engine; whether a sound plays as it starts
 * and stops listening, whether what was said is kept, how many words were
 * spoken, and what was said, searched and page by page. One thing said can
 * be deleted; the whole history, turning it off (which deletes it) and
 * forgetting how much was spoken are each asked about first. Shown only
 * where `window.speakHistory` exists.
 */
export function LauncherSpeakHistory({
  state,
  save,
}: {
  state: LauncherSettingsState;
  /** `failed` is told why a change couldn't be saved, in place of the
   *  foot of the page. */
  save: (
    patch: LauncherSettingsPatch,
    failed?: (failure: unknown) => void,
  ) => void;
}) {
  const api = window.speakHistory;
  const keeping = state.speakToTypeHistory;
  const speechEngines = useAreaOffers('speech');
  const [stats, setStats] = useState<SpeakStats | null>(null);
  const [entries, setEntries] = useState<SpokenEntry[]>([]);
  const [more, setMore] = useState(false);
  const [query, setQuery] = useState('');
  /** What the person is being asked to be sure of. */
  const [asking, setAsking] = useState<'off' | 'history' | 'stats' | null>(
    null,
  );
  const [error, setError] = useState('');
  /** Counts each ask for the first page, so an answer to an older search
   *  that arrives late is not drawn over a newer one. */
  const asked = useRef(0);

  useEffect(() => {
    if (!api) return;
    let gone = false;
    const load = () => {
      api.stats().then(
        (fresh) => {
          if (!gone) setStats(fresh);
        },
        (failure: unknown) => {
          if (!gone) setError(errorText(failure));
        },
      );
    };
    load();
    // Things are said in other apps meanwhile.
    window.addEventListener('focus', load);
    return () => {
      gone = true;
      window.removeEventListener('focus', load);
    };
  }, [api]);

  useEffect(() => {
    if (!api) return;
    const ask = ++asked.current;
    const load = () => {
      api.history(undefined, query).then(
        (page) => {
          if (ask !== asked.current) return;
          setEntries(page.entries);
          setMore(page.more);
        },
        (failure: unknown) => {
          if (ask === asked.current) setError(errorText(failure));
        },
      );
    };
    // The first page at once; a search once typing pauses.
    const timer = setTimeout(load, query === '' ? 0 : SEARCH_WAIT_MS);
    // Things are said in other apps meanwhile.
    window.addEventListener('focus', load);
    return () => {
      clearTimeout(timer);
      window.removeEventListener('focus', load);
    };
    // Turned back on, the history starts empty, so it is asked for again.
  }, [api, query, keeping]);

  // Drawn before the words spoken are known, and if they can't be read:
  // the switch that turns Speak to Type on is here, and so is the error.
  if (!api) return null;

  const failed = (failure: unknown) => setError(errorText(failure));

  const showMore = () => {
    const before = nextBefore(entries);
    if (before === undefined) return;
    const ask = asked.current;
    api.history(before, query).then((page) => {
      // A new search started meanwhile; its own first page is coming.
      if (ask !== asked.current) return;
      setEntries((shown) => [...shown, ...page.entries]);
      setMore(page.more);
    }, failed);
  };

  const remove = (id: number) => {
    setError('');
    api.remove(id).then(() => {
      setEntries((shown) => shown.filter((entry) => entry.id !== id));
    }, failed);
  };

  const turnOff = () => {
    setAsking(null);
    setEntries([]);
    setMore(false);
    save({ speakToTypeHistory: false });
  };

  const clearHistory = () => {
    setAsking(null);
    setError('');
    api.clearHistory().then(() => {
      setEntries([]);
      setMore(false);
    }, failed);
  };

  const clearStats = () => {
    setAsking(null);
    setError('');
    api.clearStats().then(setStats, failed);
  };

  const bars = stats ? dayBars(stats.days) : [];
  const first = stats?.days[0];
  const last = stats?.days.at(-1);
  return (
    <div>
      {/* Found by a search in Settings, it is brought into view: it is far
          down Launcher. */}
      <Section
        title={SPEAK_TO_TYPE_SEARCH.name}
        anchor={SPEAK_TO_TYPE_SEARCH.id}
        detail={speakDetail(
          state.speakToType,
          state.speakToTypeStatus,
          state.enabled,
        )}
      >
        <SpeakToTypeRows
          state={state}
          save={save}
          offers={speechEngines}
          onError={failed}
        />
        <Row
          label="Play Sounds"
          note="A short sound as it starts listening, and another as it stops."
        >
          <Switch
            label="Play sounds"
            checked={state.speakToTypeSounds}
            onChange={(speakToTypeSounds) => save({ speakToTypeSounds })}
          />
        </Row>
        <Row
          label="Keep History"
          note={
            asking === 'off'
              ? HISTORY_OFF_NOTE
              : 'Keeps what you said on this Mac only, to read and search again.'
          }
        >
          {asking === 'off' ? (
            <SureButtons
              action="Turn Off"
              what="Turn off history and delete it"
              onYes={turnOff}
              onNo={() => setAsking(null)}
            />
          ) : (
            <Switch
              label="Keep history"
              checked={keeping}
              onChange={(on) => {
                if (on) save({ speakToTypeHistory: true });
                else setAsking('off');
              }}
            />
          )}
        </Row>
        {stats && (
          <div className="flex flex-col gap-2">
            <Row label="Words Spoken" note={statsNote(stats)}>
              {stats.all.goes > 0 &&
                (asking === 'stats' ? (
                  <SureButtons
                    action="Clear"
                    what="Clear words spoken"
                    onYes={clearStats}
                    onNo={() => setAsking(null)}
                  />
                ) : (
                  <button
                    type="button"
                    onClick={() => setAsking('stats')}
                    className={softButton}
                  >
                    Clear…
                  </button>
                ))}
            </Row>
            {stats.all.goes > 0 && first && last && (
              <figure className="flex flex-col gap-1">
                <svg
                  viewBox={`0 0 ${BARS_WIDTH} ${BARS_HEIGHT}`}
                  preserveAspectRatio="none"
                  role="img"
                  aria-label={`Words spoken each day, the last ${stats.days.length} days. Today: ${wordsText(last.words)}.`}
                  className="h-14 w-full rounded-md bg-well"
                >
                  {bars.map((bar) => (
                    <rect
                      key={bar.day}
                      x={bar.x}
                      y={bar.y}
                      width={bar.width}
                      height={bar.height}
                      className="fill-accent"
                    >
                      <title>{`${dayText(bar.day)}: ${wordsText(bar.words)}`}</title>
                    </rect>
                  ))}
                </svg>
                <figcaption className="flex justify-between text-[11px] text-ink-faint">
                  <span>{dayText(first.day)}</span>
                  <span>Today</span>
                </figcaption>
              </figure>
            )}
          </div>
        )}
        {!keeping ? (
          <Row label="History" note="Off. Nothing you say is kept." />
        ) : (
          <>
            <Row label="History" note="Kept on this Mac only.">
              <input
                type="search"
                value={query}
                maxLength={SPOKEN_QUERY_MAX}
                placeholder="Search"
                aria-label="Search what you said"
                onChange={(event) => setQuery(event.target.value)}
                className="h-7 w-44 rounded-lg bg-group px-2.5 text-[13px] outline-none select-text placeholder:text-ink-faint focus:ring-3 focus:ring-accent/50"
              />
            </Row>
            {entries.length === 0 ? (
              <Row
                label={query.trim() === '' ? 'Nothing Said Yet' : 'No Matches'}
                note={
                  query.trim() === ''
                    ? 'What you say with Speak to Type is listed here.'
                    : 'Nothing you said has those words.'
                }
              />
            ) : (
              entries.map((entry) => (
                <Row
                  key={entry.id}
                  label={entry.text}
                  note={`${when(entry.at)}, ${entryNote(entry)}.`}
                >
                  <button
                    type="button"
                    aria-label={`Delete what you said at ${when(entry.at)}`}
                    onClick={() => remove(entry.id)}
                    className={softButton}
                  >
                    Delete
                  </button>
                </Row>
              ))
            )}
            {(more || (entries.length > 0 && query.trim() === '')) && (
              <Row label="">
                {more && (
                  <button
                    type="button"
                    onClick={showMore}
                    className={softButton}
                  >
                    Show More
                  </button>
                )}
                {query.trim() === '' &&
                  entries.length > 0 &&
                  (asking === 'history' ? (
                    <SureButtons
                      action="Clear"
                      what="Clear history"
                      onYes={clearHistory}
                      onNo={() => setAsking(null)}
                    />
                  ) : (
                    <button
                      type="button"
                      onClick={() => setAsking('history')}
                      className={softButton}
                    >
                      Clear History…
                    </button>
                  ))}
              </Row>
            )}
          </>
        )}
        {error && (
          <p role="alert" className="text-xs text-red-600">
            {error}
          </p>
        )}
      </Section>
    </div>
  );
}
