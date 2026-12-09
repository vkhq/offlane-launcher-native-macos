// SPDX-License-Identifier: GPL-3.0-or-later
// Speak to Type's history and statistics, as Settings › Launcher draws
// them. What is kept, for how long, and how words are counted are the
// core's (see offlane-core/shared/launcher/speakHistory.ts); here are only
// the page's messages, what main checks of what the page sends, the words
// drawn and the bars of the words spoken each day. No Electron, Node or
// React imports, so main, the preload, the page and the unit tests load it.
import {
  isSpokenId,
  type SpeakStats,
  type SpeakTotal,
  type SpokenEntry,
  type SpokenPage,
  SPOKEN_QUERY_MAX,
} from 'offlane-core/shared/launcher/speakHistory';

/** The main window's messages for Settings › Launcher › Speak to Type,
 *  each answered by the core. */
export const SPEAK_HISTORY_IPC = {
  /** A page of what was said, the newest first, found by a search. */
  history: 'launcher-speak-history:history',
  /** Deletes one thing said, by its id. */
  remove: 'launcher-speak-history:remove',
  /** Deletes all that was said, once the page has asked. */
  clearHistory: 'launcher-speak-history:clear-history',
  /** How many words were spoken today, this week, in all, and each day. */
  stats: 'launcher-speak-history:stats',
  /** Forgets how much was spoken, once the page has asked. */
  clearStats: 'launcher-speak-history:clear-stats',
} as const;

/** What the main window's preload exposes as `window.speakHistory`. */
export interface SpeakHistoryApi {
  /** Those said before the one with id `before`, if given, that have
   *  `query` in them, if given. */
  history(before?: number, query?: string): Promise<SpokenPage>;
  remove(id: number): Promise<{ removed: boolean }>;
  clearHistory(): Promise<void>;
  stats(): Promise<SpeakStats>;
  clearStats(): Promise<SpeakStats>;
}

/**
 * The params of a page of the history, from what the page sent: no
 * `before`, or an entry's id; no query, or text no longer than the
 * longest search. A query of only spaces searches for nothing, so is left
 * out. Anything else is refused before the core sees it.
 */
export function historyRequest(
  before: unknown,
  query: unknown,
): { before?: number; query?: string } {
  const params: { before?: number; query?: string } = {};
  if (before !== undefined && before !== null) {
    if (!isSpokenId(before)) throw new Error('Invalid request');
    params.before = before;
  }
  if (query !== undefined && query !== null) {
    if (typeof query !== 'string' || query.length > SPOKEN_QUERY_MAX) {
      throw new Error('Invalid request');
    }
    const trimmed = query.trim();
    if (trimmed !== '') params.query = trimmed;
  }
  return params;
}

/** The params of one thing said to delete, from what the page sent: an
 *  entry's id, and nothing else. */
export function removeRequest(id: unknown): { id: number } {
  if (!isSpokenId(id)) throw new Error('Invalid request');
  return { id };
}

/** Where the next page of the history starts: before the oldest shown. */
export const nextBefore = (
  entries: readonly SpokenEntry[],
): number | undefined => entries.at(-1)?.id;

// ---- Words

const count = (n: number, one: string, many: string) =>
  `${n.toLocaleString('en-GB')} ${n === 1 ? one : many}`;

/** "1 word", "1,204 words". */
export const wordsText = (words: number): string =>
  count(words, 'word', 'words');

/** How long someone spoke: "8 s", "4 min", "2 h 5 min". */
export function spokenFor(ms: number): string {
  const seconds = Math.round(Math.max(0, ms) / 1000);
  if (seconds < 60) return `${seconds} s`;
  const minutes = Math.round(seconds / 60);
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  if (hours === 0) return `${minutes} min`;
  return rest === 0 ? `${hours} h` : `${hours} h ${rest} min`;
}

/** "120 words, 6 times, 2 min", or "Nothing yet". */
export function totalText({ words, goes, ms }: SpeakTotal): string {
  if (goes === 0) return 'Nothing yet';
  const times = goes === 1 ? 'once' : `${goes.toLocaleString('en-GB')} times`;
  return `${wordsText(words)}, ${times}, ${spokenFor(ms)}`;
}

/** The statistics' line: today, the last 7 days, in all, and the pace. */
export function statsNote(stats: SpeakStats): string {
  const parts = [
    `Today: ${totalText(stats.today)}.`,
    `Last 7 days: ${totalText(stats.week)}.`,
    `In all: ${totalText(stats.all)}.`,
  ];
  if (stats.perMinute !== null) {
    parts.push(`${wordsText(stats.perMinute)} a minute.`);
  }
  return parts.join(' ');
}

/** What one thing said says under its text, after when it was said: the
 *  app it went into, how many words, and which engine wrote it. */
export function entryNote(entry: SpokenEntry): string {
  return [
    entry.app && `in ${entry.app.name}`,
    wordsText(entry.words),
    spokenFor(entry.ms),
    entry.engine,
  ]
    .filter(Boolean)
    .join(', ');
}

/** What the person is told before turning the history off, which deletes
 *  it, as the core does at once. */
export const HISTORY_OFF_NOTE =
  'Turning this off deletes everything kept of what you said. How many words you spoke stays.';

// ---- The bars

/** The words-a-day graph's own size; it is drawn stretched to its box. */
export const BARS_WIDTH = 300;
export const BARS_HEIGHT = 60;
/** The room between two bars. */
const BAR_GAP = 2;
/** A day with any words shows at least this high, so it is seen. */
const BAR_LEAST = 2;

/** One day's bar, in the graph's own units, with its day and words. */
export interface DayBar {
  day: number;
  words: number;
  x: number;
  y: number;
  width: number;
  height: number;
}

/**
 * A bar for each day, the oldest on the left, each as high as its words
 * are of the most spoken on one day. A day with none has no height; with
 * any, never less than BAR_LEAST. Nothing spoken at all leaves them all
 * flat.
 */
export function dayBars(
  days: readonly { day: number; words: number }[],
): DayBar[] {
  if (days.length === 0) return [];
  const most = Math.max(0, ...days.map(({ words }) => words));
  const step = BARS_WIDTH / days.length;
  const width = Math.max(1, step - BAR_GAP);
  return days.map(({ day, words }, at) => {
    const height =
      most === 0 || words <= 0
        ? 0
        : Math.max(BAR_LEAST, (words / most) * BARS_HEIGHT);
    return {
      day,
      words,
      x: at * step,
      y: BARS_HEIGHT - height,
      width,
      height,
    };
  });
}
