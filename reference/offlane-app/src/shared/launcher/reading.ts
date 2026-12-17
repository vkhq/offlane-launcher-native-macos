// Read Aloud, as the app draws it: the menu bar's line while something is
// read, the links its menu runs, and the main window's message that reads
// a tool's text result aloud. Which voice reads, how fast and from where
// are the core's (see offlane-core/shared/launcher/readAloud.ts). No
// Electron, Node or React imports, so main, the preload, the page and the
// unit tests load it.
import { deepLinkFor } from 'offlane-core/shared/launcher/deepLink';
import {
  PAUSE_READING_COMMAND,
  READ_FASTER_COMMAND,
  READ_SLOWER_COMMAND,
  READING_SPEEDS,
  type ReadingLine,
  readableText,
  STOP_READING_COMMAND,
  speedText,
} from 'offlane-core/shared/launcher/readAloud';
import {
  isTimed,
  type OutputText,
  parseCues,
  wordsOf,
} from 'offlane-core/shared/textResult';

// ---- The menu bar

/** The links that run Read Aloud's commands from the menu bar, as any
 *  link to an item is run. */
export const READING_LINKS = {
  pause: deepLinkFor(PAUSE_READING_COMMAND.id),
  stop: deepLinkFor(STOP_READING_COMMAND.id),
  faster: deepLinkFor(READ_FASTER_COMMAND.id),
  slower: deepLinkFor(READ_SLOWER_COMMAND.id),
} as const;

/** What the menu bar's menu runs of what is read. */
export type ReadingCommand = keyof typeof READING_LINKS;

/** The longest title kept, as every line the core says is cut. */
const MAX_TITLE = 200;

const SLOWEST = READING_SPEEDS[0];
const FASTEST = READING_SPEEDS[READING_SPEEDS.length - 1];

/**
 * What is read, as the core said it in the menu, if it is one the menu bar
 * can draw: a title, whether it is paused, and a speed within those it
 * reads at. The speed is written here, not taken as said. Anything else is
 * left out, and the rest of the menu drawn without it.
 */
export function readingLineOf(raw: unknown): ReadingLine | null {
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) {
    return null;
  }
  const { title, paused, speed } = raw as Record<string, unknown>;
  if (typeof title !== 'string' || typeof paused !== 'boolean') return null;
  if (typeof speed !== 'number' || !(speed >= SLOWEST && speed <= FASTEST)) {
    return null;
  }
  return {
    title: title.slice(0, MAX_TITLE),
    paused,
    speed,
    speedText: speedText(speed),
  };
}

/** Whether it can read faster, or slower, than it does now. */
export const canReadFaster = (line: ReadingLine) => line.speed < FASTEST;
export const canReadSlower = (line: ReadingLine) => line.speed > SLOWEST;

// ---- A tool's text result

/** The main window's message that reads one of a run's text results
 *  aloud, by the run's id and the result's place. */
export const READ_ALOUD_IPC = {
  result: 'read-aloud:result',
} as const;

/** What the main window's preload exposes as `window.readAloud`. */
export interface ReadAloudApi {
  /** Reads the run's text result aloud, in place of anything read before.
   *  Its note is for the person ("Reading the first part"), or null. */
  result(jobId: string, index?: number): Promise<{ note: string | null }>;
}

/** Said when only the first part of a long text is read. */
export const FIRST_PART = 'Reading the first part';

/**
 * The words of a text result to read: a transcript's without their times,
 * as Copy gives them, and no more than is read at once, cut at a word.
 * Whether it was cut, so the person can be told.
 */
export function wordsToRead(output: OutputText): {
  text: string;
  cut: boolean;
} {
  const words = isTimed(output.kind)
    ? wordsOf(parseCues(output.text))
    : output.text;
  return readableText(words);
}
