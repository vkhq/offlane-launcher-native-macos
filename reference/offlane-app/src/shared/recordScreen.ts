// SPDX-License-Identifier: GPL-3.0-or-later
// Recording the screen, as the app shows it: the Record Screen page in the
// main window and the small bar that floats over every app while a
// recording runs. The core records, pauses, stops and keeps (its
// `capture.record.*` methods); main follows how a recording stands on the
// core's recording topic and tells both pages what they may see of it: never
// a capture's id or path, only the state, the time and the words to show.
//
// Pure: no Electron, Node or React here.
import {
  isRecordTarget,
  RECORD_WORDS,
  type RecordingEnd,
  RECORDING_ENDS,
  type RecordOptions,
  type RecordTarget,
} from 'offlane-core/shared/capture/recording';
import { olderThan } from 'offlane-core/shared/helper/reasons';

export const RECORD_SCREEN_IPC = {
  /** main page → main: how a recording stands, the sound chosen, and
   *  whether this Mac can record at all. */
  state: 'record-screen:state',
  /** main page → main: the sound chosen, changed. */
  setOptions: 'record-screen:set-options',
  /** main page → main: start recording an area, a window or the screen. */
  start: 'record-screen:start',
  /** main page → main: give up a start under way (the person is still
   *  picking an area or a window). */
  cancel: 'record-screen:cancel',
  /** main page → main: pause, resume or stop the recording. */
  pause: 'record-screen:pause',
  resume: 'record-screen:resume',
  stop: 'record-screen:stop',
  /** main → main page: how a recording stands, whenever that changes. */
  changed: 'record-screen:changed',
  /** the bar's page → main, one way: Pause, Resume or Stop pressed. */
  barAct: 'record-screen:bar-act',
  /** main → the bar's page: what the bar shows. */
  barView: 'record-screen:bar-view',
} as const;

/** What can be done to a recording under way, from the page or the bar. */
export type RecordAct = 'pause' | 'resume' | 'stop';

export const isRecordAct = (value: unknown): value is RecordAct =>
  value === 'pause' || value === 'resume' || value === 'stop';

/**
 * A recording as a page draws it: none, one being started, one recording
 * or paused (`elapsed` ms as of `at`, ms since 1970, going on from there
 * while recording), or one being saved. `low` says the disk is nearly
 * full. `note` is said once, as a recording ends by itself or with nothing
 * kept; `kept` says whether it was kept.
 */
export type RecordingView =
  | { state: 'idle'; note?: string; kept?: boolean }
  | { state: 'starting' }
  | { state: 'saving' }
  | {
      state: 'recording' | 'paused';
      elapsed: number;
      at: number;
      low: boolean;
      /** Shortcuts were chosen, and macOS won't let them be noted. */
      keysRefused?: true;
      /** Said for a moment on the bar: why Pause or Stop didn't work. */
      note?: string;
    };

export const IDLE: RecordingView = { state: 'idle' };

/** What the Record Screen page is told as it opens. */
export interface RecordScreenState {
  recording: RecordingView;
  sound: RecordOptions;
  /** Why this Mac can't record the screen, in words; null where it can. */
  unable: string | null;
}

const isObject = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

const isTime = (value: unknown): value is number =>
  typeof value === 'number' && Number.isFinite(value) && value >= 0;

const isRecordingEnd = (value: unknown): value is RecordingEnd =>
  (RECORDING_ENDS as readonly unknown[]).includes(value);

/**
 * How a recording stands, from what the core told: its recording topic, or
 * the `state` of one of its answers. Anything that doesn't fit is null, and
 * the page and the bar keep what they had. The capture's id stays here.
 */
export function recordingViewOf(raw: unknown): RecordingView | null {
  if (!isObject(raw)) return null;
  switch (raw.state) {
    case 'idle': {
      const ended = raw.ended;
      if (!isObject(ended) || !isRecordingEnd(ended.why)) return IDLE;
      const kept = typeof ended.capture === 'string';
      // A recording the person stopped and that was kept needs no words:
      // it is already showing where it went.
      if (ended.why === 'asked' && kept) return { state: 'idle', kept };
      const note = kept ? RECORD_WORDS.ended[ended.why] : RECORD_WORDS.nothing;
      return { state: 'idle', note, kept };
    }
    case 'starting':
    case 'saving':
      return { state: raw.state };
    case 'recording':
    case 'paused':
      if (!isTime(raw.elapsed) || !isTime(raw.at)) return null;
      return {
        state: raw.state,
        elapsed: raw.elapsed,
        at: raw.at,
        low: raw.low === true,
        ...(raw.keys === 'refused' && { keysRefused: true }),
      };
    default:
      return null;
  }
}

/** Whether a recording is under way: the bar shows, and another can't be
 *  started. */
export const underWay = (view: RecordingView) =>
  view.state === 'recording' ||
  view.state === 'paused' ||
  view.state === 'saving';

/** The sound chosen, from what the core answered; null for an answer that
 *  doesn't hold every choice. */
export function soundOf(raw: unknown): RecordOptions | null {
  if (!isObject(raw)) return null;
  const { systemAudio, microphone, camera, shortcuts } = raw;
  if (
    typeof systemAudio !== 'boolean' ||
    typeof microphone !== 'boolean' ||
    typeof camera !== 'boolean' ||
    typeof shortcuts !== 'boolean'
  ) {
    return null;
  }
  return { systemAudio, microphone, camera, shortcuts };
}

const SOUND_KEYS: readonly (keyof RecordOptions)[] = [
  'systemAudio',
  'microphone',
  'camera',
  'shortcuts',
];

/**
 * A change to the sound chosen, as the page sent it: only the
 * choices there are, each true or false, and at least one. Anything else is refused,
 * as the page is never trusted.
 */
export function soundChangeOf(raw: unknown): Partial<RecordOptions> {
  if (!isObject(raw)) throw new Error('Invalid request');
  const keys = Object.keys(raw);
  if (keys.length === 0 || keys.length > SOUND_KEYS.length) {
    throw new Error('Invalid request');
  }
  const change: Partial<RecordOptions> = {};
  for (const key of keys) {
    const value = raw[key];
    if (!SOUND_KEYS.includes(key as keyof RecordOptions)) {
      throw new Error('Invalid request');
    }
    if (typeof value !== 'boolean') throw new Error('Invalid request');
    change[key as keyof RecordOptions] = value;
  }
  return change;
}

/** A start, as the page asked for it: what to record, and the sound. */
export function startOf(
  target: unknown,
  sound: unknown,
): { target: RecordTarget } & RecordOptions {
  const options = soundOf(sound);
  if (!isRecordTarget(target) || !options) throw new Error('Invalid request');
  return { target, ...options };
}

/** The first macOS whose own recorder Offlane records with. */
export const FIRST_RECORDING_MACOS = '15';

/** Why a Mac on `version` can't record the screen, or null where it can.
 *  A version that can't be read is left to the core, which says so itself
 *  when asked. */
export const unableOn = (version: string): string | null =>
  olderThan(version, FIRST_RECORDING_MACOS) === true
    ? RECORD_WORDS.tooOld
    : null;

/** How long a recording has run at `now`, in whole seconds. */
export function secondsAt(view: RecordingView, now: number): number {
  if (view.state !== 'recording' && view.state !== 'paused') return 0;
  const ms =
    view.state === 'paused'
      ? view.elapsed
      : view.elapsed + Math.max(0, now - view.at);
  return Math.floor(ms / 1000);
}

// ---- The bar

/** What the bar shows: how the recording stands, or, a moment after it
 *  ended by itself, why. */
export type BarView = RecordingView;

/** How long the bar stays to say why a recording ended, before it goes. */
export const BAR_NOTE_MS = 5000;

/** What the bar does with a state: shows it, says why it ended for a
 *  moment, or goes. Starting is the person picking an area or a window,
 *  which the bar mustn't cover. */
export function barShows(view: RecordingView): 'show' | 'note' | 'hide' {
  if (underWay(view)) return 'show';
  if (view.state === 'idle' && view.note) return 'note';
  return 'hide';
}

export interface Rect {
  x: number;
  y: number;
  width: number;
  height: number;
}

/** The space left between the bar and the top of the screen's free area. */
export const BAR_MARGIN = 12;

/** Where the bar goes on a display: centred, just under the menu bar, in
 *  whole points. */
export function barPlace(
  workArea: Rect,
  size: { width: number; height: number },
): Rect {
  return {
    x: Math.round(workArea.x + (workArea.width - size.width) / 2),
    y: Math.round(workArea.y + BAR_MARGIN),
    width: size.width,
    height: size.height,
  };
}

/**
 * Whether a place the person moved the bar to is still on a display: kept
 * where its middle is inside one's free area, so a display unplugged or
 * rearranged never leaves the bar where it can't be reached.
 */
export function stillOnScreen(place: Rect, workAreas: readonly Rect[]) {
  const middle = {
    x: place.x + place.width / 2,
    y: place.y + place.height / 2,
  };
  return workAreas.some(
    (area) =>
      middle.x >= area.x &&
      middle.x < area.x + area.width &&
      middle.y >= area.y &&
      middle.y < area.y + area.height,
  );
}

/** What the main window's page finds on `window.recordScreen`. */
export interface RecordScreenApi {
  state(): Promise<RecordScreenState>;
  /** Changes the sound chosen; the choices as they then are. */
  setSound(change: Partial<RecordOptions>): Promise<RecordOptions>;
  /** Starts recording; how it then stands (idle where the person pressed
   *  Esc while picking). */
  start(target: RecordTarget, sound: RecordOptions): Promise<RecordingView>;
  cancel(): Promise<void>;
  act(act: RecordAct): Promise<RecordingView>;
  /** How a recording stands, whenever that changes; returns a function
   *  that stops listening. */
  onChanged(cb: (view: RecordingView) => void): () => void;
}
