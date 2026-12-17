// SPDX-License-Identifier: GPL-3.0-or-later
// Search Recordings, as the app draws it: its switches in Settings ›
// Launcher, a recording left out of it and put back from the Recordings
// page, and the moment a passage found in the launcher opens at. What is
// searched, how words are kept and found, and the launcher's rows are the
// core's (offlane-core/shared/recordings/said.ts and its
// `recordingSearch.*` methods); here are only the page's messages, what
// main checks of what the page and the core send, and the words.
//
// No Electron, Node or React here: main, the preload, the page and the
// unit tests load it.
import {
  type SaidMoment,
  type SaidSource,
  saidTitle,
} from 'offlane-core/shared/recordings/said';

/** The main window's messages for Search Recordings. */
export const RECORDING_SEARCH_IPC = {
  /** Whether it is on, whether recordings with no transcript are heard
   *  for it, and how many are searched and left out. */
  state: 'recording-search:state',
  /** Turns it, or hearing recordings for it, on or off. */
  set: 'recording-search:set',
  /** Leaves a recording of the Recordings Library out, by its id. */
  leaveOut: 'recording-search:leave-out',
  /** The recordings left out. */
  leftOut: 'recording-search:left-out',
  /** Puts one back, by the id the list of those left out gave. */
  putBack: 'recording-search:put-back',
} as const;

/** How Search Recordings stands, as the core answers. */
export interface SaidState {
  on: boolean;
  /** Recordings with no transcript are transcribed for it. */
  transcribe: boolean;
  /** How many recordings are searched, and how many left out. */
  recordings: number;
  leftOut: number;
  /** Why it can't search now, in the core's words; null when it can. */
  problem: string | null;
}

/** A recording left out of the search, as the core lists it. */
export interface LeftOutRecording {
  id: string;
  title: string;
  source: SaidSource;
}

export type SaidChange = { on?: boolean; transcribe?: boolean };

/** What the main window's preload exposes as `window.recordingSearch`. */
export interface RecordingSearchApi {
  state(): Promise<SaidState>;
  set(change: SaidChange): Promise<SaidState>;
  /** Whether it was searched until now. */
  leaveOut(recording: string): Promise<{ leftOut: boolean }>;
  leftOut(): Promise<{ leftOut: LeftOutRecording[] }>;
  /** Whether it was left out until now. */
  putBack(id: string): Promise<{ putBack: boolean }>;
}

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

const invalid = () => new Error('Invalid request');

/** A run's or a recording's id, as the core makes them. */
const ID = /^[0-9a-f-]{36}$/i;

/** The id the core lists a recording left out by. */
const LEFT_OUT_ID = /^[0-9a-f]{64}$/;

/** The latest moment a passage may start at, in seconds, as the core
 *  keeps it. */
const MAX_AT = 1e7;

/** A change the page sent, checked: one or both switches, nothing else. */
export function saidChangeParam(raw: unknown): SaidChange {
  if (!isRecord(raw)) throw invalid();
  const keys = Object.keys(raw);
  if (
    keys.length === 0 ||
    keys.some((key) => key !== 'on' && key !== 'transcribe')
  ) {
    throw invalid();
  }
  const change: SaidChange = {};
  for (const key of ['on', 'transcribe'] as const) {
    if (raw[key] === undefined) continue;
    if (typeof raw[key] !== 'boolean') throw invalid();
    change[key] = raw[key];
  }
  return change;
}

/** A recording of the Recordings Library to leave out, by the id the page
 *  was given for it. */
export function leaveOutParam(raw: unknown): { recording: string } {
  if (typeof raw !== 'string' || !ID.test(raw)) throw invalid();
  return { recording: raw };
}

/** One left out to put back, by the id the core listed it by. */
export function putBackParam(raw: unknown): { id: string } {
  if (typeof raw !== 'string' || !LEFT_OUT_ID.test(raw)) throw invalid();
  return { id: raw };
}

/** "12 recordings are searched, and 2 are left out." */
export function searchedWords(state: SaidState): string {
  const count = (n: number) => (n === 1 ? '1 recording' : `${n} recordings`);
  const searched =
    state.recordings === 1
      ? '1 recording is searched'
      : `${count(state.recordings)} are searched`;
  if (state.leftOut === 0) return `${searched}.`;
  return `${searched}, and ${state.leftOut} ${state.leftOut === 1 ? 'is' : 'are'} left out.`;
}

/**
 * Which recording left out is this one of the Recordings Library, by its
 * title as the core keeps it: its id to put it back by, or null where none
 * is, or where more than one has that title, which only Settings can tell
 * apart.
 */
export function leftOutIdFor(
  leftOut: readonly LeftOutRecording[],
  title: string,
): string | null {
  const kept = saidTitle(title);
  const same = leftOut.filter(
    (one) => one.source === 'library' && one.title === kept,
  );
  return same.length === 1 ? same[0].id : null;
}

/**
 * The moment a request to open a page names, checked, or null if it isn't
 * one: a recording of the Recordings Library or a run in History, by an id
 * as the core makes them, and a time from the start in seconds.
 */
export function momentOf(raw: unknown): SaidMoment | null {
  if (!isRecord(raw)) return null;
  const keys = Object.keys(raw);
  if (keys.length !== 2 || !keys.includes('at')) return null;
  const { at } = raw;
  if (typeof at !== 'number' || !Number.isFinite(at) || at < 0 || at > MAX_AT) {
    return null;
  }
  if (typeof raw.recording === 'string' && ID.test(raw.recording)) {
    return { recording: raw.recording, at };
  }
  if (typeof raw.job === 'string' && ID.test(raw.job)) {
    return { job: raw.job, at };
  }
  return null;
}

/** Where a moment opens: the Recordings Library's page for a recording,
 *  and History for a run. */
export const momentPath = (moment: SaidMoment) =>
  'recording' in moment ? '/recordings' : '/history';
