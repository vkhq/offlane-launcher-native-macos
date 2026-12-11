// What Electron's preload gives the launcher page (`window.launcher`) and
// the main window's Settings (`window.launcherSettings`), played back from a
// fixture instead of main. Main's answers are made the way main makes them,
// with the reference's own shared code where it is the same code (matching
// apps to what is typed, the actions an item has), so the page draws what
// it would draw for that data. The capture drives the page through
// `window.__harness`.
import { describeActions, checkItemId } from '../../offlane-app/src/shared/launcher/commands';
import { normalize } from '../../offlane-app/src/shared/launcher/normalize';
import { parseScope } from '../../offlane-app/src/shared/launcher/query';
import { rankScored } from '../../offlane-app/src/shared/launcher/rank';
import type {
  ActionDescriptor,
  LauncherContext,
  LauncherItem,
  LauncherSettingsState,
  LauncherState,
  ResultsChunk,
  RunResult,
  ScoredItem,
  SearchRequest,
  SearchResponse,
} from '../../offlane-app/src/shared/launcher/types';
import type { HeldState } from '../../offlane-app/src/shared/launcher/held';
import type {
  FileAccessAnswer,
  FileAccessChoice,
  FileAccessView,
} from '../../offlane-app/offlane-core/shared/launcher/fileAccess';
import { SETTING_ROWS } from '../../offlane-app/src/shared/launcher/filesView';
import type { QuickJob } from '../../offlane-app/offlane-core/shared/launcher/quickJobs';
import {
  filterSections,
  type FormResult,
  type LauncherView,
} from '../../offlane-app/src/shared/launcher/views';

/** A fixture: one state of the launcher, as the data main would send for
 *  it and the keys that lead to it. See fixtures/README.md. */
export interface Fixture {
  name: string;
  page?: 'launcher' | 'settings';
  /** Over the defaults below. */
  state?: Partial<LauncherState>;
  /** The apps main knows: what is typed is matched against them. */
  apps?: LauncherItem[];
  /** With nothing typed: the apps main suggests, with their scores. */
  suggested?: { id: string; score: number }[];
  /** The files the files view ("f ") finds, matched by name; the main
   *  results never list files. */
  files?: LauncherItem[];
  /** The files view with nothing typed: the index's newest files. */
  recentFiles?: LauncherItem[];
  /** The files view's one line, as the core says it (how far the index's
   *  first look is, lost access, too many matches, or why none). */
  filesNote?: string;
  /** The view that asks for access to files, shown in place of the files
   *  view until one of its buttons is chosen. */
  fileAccess?: FileAccessView;
  /** What each of its buttons answers; by default Not Now goes back and
   *  the others show the files view. */
  fileAccessAnswers?: Partial<Record<FileAccessChoice, FileAccessAnswer>>;
  /** Options in System Settings' panes the core finds for what is typed
   *  (their own section in the main results, the first few). */
  settingOptions?: LauncherItem[];
  clips?: LauncherItem[];
  outputs?: LauncherItem[];
  /** Icons by key, as data: URLs; any other key gets a plain tile. */
  icons?: Record<string, string>;
  context?: LauncherContext;
  keptOpen?: boolean;
  /** ⌘K's actions by item id, where main's own list isn't wanted. */
  actions?: Record<string, ActionDescriptor[]>;
  /** What a run does, by "itemId action" or "itemId"; a list is used in
   *  order, its last answer then repeated. Otherwise it is done and hides. */
  run?: Record<string, RunResult | RunResult[]>;
  /** A view main pushes as the panel shows. */
  pushView?: { viewId: string; view: LauncherView };
  /** What main holds as the panel shows (Finder's selection, say), with
   *  the rows the core's own rules give for it. */
  held?: HeldState;
  /** The runs started from the launcher, as main sends them (`onJobs`). */
  jobs?: QuickJob[];
  /** What sending a form answers. */
  submit?: FormResult;
  /** Settings › Launcher's state. */
  settings?: LauncherSettingsState;
  /** The walkthrough's step after each one, by the step it comes from. */
  walkNext?: Record<string, LauncherState['walkthrough']>;
  /** The colour scheme in use, as main would give it. */
  scheme?: unknown;
  /** Every row the list draws dimmed for this reason, as the native launcher
   *  dims them while the core is away. */
  dimAll?: string;
}

const fixture: Fixture = (window as unknown as { __fixture: Fixture }).__fixture;

const DEFAULT_STATE: LauncherState = {
  enabledExternal: [],
  ready: [],
  cantRun: {},
  frecency: {},
  affinity: {},
  aliases: {},
  quicklinks: [],
  locale: 'en-US',
  numbers: { decimal: '.', group: ',' },
  clipboardHistory: true,
  pins: { pinned: [], hidden: [] },
  returnOnFile: 'open',
  confirmMs: 2000,
  moveKeys: { ctrlNP: true, ctrlJK: false },
  escapeKey: 'clear-first',
  interfaceSize: 'default',
  slimStart: false,
  matchStrictness: 'forgiving',
  noMatchRows: { order: [], hidden: [] },
  past: [],
  hints: [],
  walkthrough: null,
  comboKey: null,
};
const state: LauncherState = { ...DEFAULT_STATE, ...fixture.state };

// ---------------------------------------------------------------------------
// Events from main.

type Listener = (payload: unknown) => void;
const listeners = new Map<string, Set<Listener>>();
const on = (event: string) => (cb: Listener) => {
  if (!listeners.has(event)) listeners.set(event, new Set());
  listeners.get(event)!.add(cb);
  return () => void listeners.get(event)?.delete(cb);
};
const emit = (event: string, payload?: unknown) =>
  listeners.get(event)?.forEach((cb) => cb(payload));

/** What the page called, in order, for the capture to wait on and record. */
const calls: { name: string; args: unknown[] }[] = [];
const called = (name: string, ...args: unknown[]) => calls.push({ name, args });

// ---------------------------------------------------------------------------
// Searching, as main does.

/** Main ranks its own apps with the same rule as the page. */
const learnt = () => ({
  frecency: state.frecency,
  affinity: state.affinity,
  aliases: state.aliases,
  now: Date.now(),
});

function search(request: SearchRequest): SearchResponse {
  const { requestId, query } = request;
  const { scope, text } = parseScope(query, {
    clipboard: state.clipboardHistory,
  });
  const apps = fixture.apps ?? [];
  let items: ScoredItem[] = [];
  if (!query.trim()) {
    items = (fixture.suggested ?? []).flatMap(({ id, score }) => {
      const item = apps.find((app) => app.id === id);
      return item ? [{ item, score }] : [];
    });
  } else if (!scope || scope === 'apps') {
    items = rankScored(text, apps, learnt(), 60);
  }
  const needle = normalize(text);
  const named = (list: LauncherItem[] = []) =>
    list.filter(({ title }) => !needle || normalize(title).includes(needle));
  // Files only in the files view, and later, as main's file search
  // answers; until access is answered, the view that asks in their place.
  // Elsewhere main says at once that there are none.
  if (query.trim()) {
    let chunk: ResultsChunk;
    if (scope === 'files' && accessView) {
      chunk = { requestId, source: 'file', items: [], done: true, access: accessView };
    } else if (scope === 'files') {
      const found = !text.trim()
        ? (fixture.recentFiles ?? [])
        : text.trim().length < 2
          ? []
          : named(fixture.files);
      chunk = {
        requestId,
        source: 'file',
        items: found.map((item, place) => ({ item, score: 1 - place / 100 })),
        done: true,
        ...(fixture.filesNote && { note: fixture.filesNote }),
      };
    } else {
      chunk = { requestId, source: 'file', items: [], done: true };
    }
    setTimeout(() => emit('results', chunk), 0);
  }
  return {
    requestId,
    items,
    ...(scope === 'outputs' || !query.trim() ? { outputs: named(fixture.outputs) } : {}),
    ...(scope === 'clipboard' && { clips: named(fixture.clips) }),
    // The core finds them by their words and the pane's, not only the
    // title: the fixture's are what it found.
    ...(!scope &&
      text.trim() && { settings: (fixture.settingOptions ?? []).slice(0, SETTING_ROWS) }),
  };
}

/** The view that asks for access, until one of its buttons is chosen. */
let accessView: FileAccessView | null = fixture.fileAccess ?? null;

// The view as main last sent it, for the capture to record when the page
// draws it.
(window as unknown as { __accessView: () => FileAccessView | null }).__accessView = () => accessView;

function chooseAccess(choice: FileAccessChoice): FileAccessAnswer {
  const answer =
    fixture.fileAccessAnswers?.[choice] ??
    (choice === 'notNow' ? { next: 'back' as const } : { next: 'files' as const });
  if (answer.next === 'view') accessView = answer.view;
  else if (answer.next === 'files') accessView = null;
  return answer;
}

const runs = new Map<string, number>();
function run(itemId: string, action: string): RunResult {
  const key = fixture.run?.[`${itemId} ${action}`] ? `${itemId} ${action}` : itemId;
  const answer = fixture.run?.[key];
  if (!answer) return { kind: 'done', hide: true };
  if (!Array.isArray(answer)) return answer;
  const turn = runs.get(key) ?? 0;
  runs.set(key, turn + 1);
  return answer[Math.min(turn, answer.length - 1)];
}

/** Every item the page may ask about is known: the fixture is main. */
const everything = { has: () => true };

function actions(itemId: string): ActionDescriptor[] {
  const given = fixture.actions?.[itemId];
  if (given) return given;
  const checked = checkItemId(itemId, new Set(), everything);
  return checked ? describeActions(checked) : [];
}

/** A plain rounded tile with a letter, standing in for an app's icon (the
 *  native side draws real ones, and they are left out of the pixel diff). */
function placeholderIcon(key: string): string {
  const letter = (key.split('/').pop() ?? key).replace(/\W/g, '').charAt(0).toUpperCase() || '?';
  const hue = [...key].reduce((sum, c) => sum + c.charCodeAt(0), 0) % 360;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><rect x="4" y="4" width="56" height="56" rx="13" fill="hsl(${hue} 55% 50%)"/><text x="32" y="43" font-family="Arial" font-size="30" fill="white" text-anchor="middle">${letter}</text></svg>`;
  return `data:image/svg+xml;base64,${btoa(svg)}`;
}

const later = <T,>(value: T) => new Promise<T>((resolve) => setTimeout(() => resolve(value), 0));

// ---------------------------------------------------------------------------
// window.launcher

const launcher = {
  hide: async () => called('hide'),
  ready: () => called('ready'),
  painted: () => called('painted'),
  run: async (request: { itemId: string; action: string }) => {
    called('run', request);
    return later(run(request.itemId, request.action));
  },
  actions: async (itemId: string) => {
    called('actions', itemId);
    return later(actions(itemId));
  },
  search: async (request: SearchRequest) => {
    called('search', request);
    return later(search(request));
  },
  onResults: on('results'),
  fileAccess: async (choice: FileAccessChoice) => {
    called('fileAccess', choice);
    return later(chooseAccess(choice));
  },
  onFileAccess: on('fileAccess'),
  traceOn: false,
  trace: () => undefined,
  onViewPatch: on('viewPatch'),
  onPushView: on('pushView'),
  menuHeight: (height: number) => {
    called('menuHeight', height);
    emit('menuHeight', height);
  },
  menuReady: () => called('menuReady'),
  recordHotkey: (recording: boolean) => called('recordHotkey', recording),
  onJobs: on('jobs'),
  typed: async () => {
    throw new Error('Nothing is held in the harness');
  },
  undo: async () => '',
  onFinished: on('finished'),
  jobAction: async () => ({}),
  viewSearch: async (viewId: string, query: string) => {
    called('viewSearch', viewId, query);
    const view = fixture.pushView?.view;
    return later(view?.type === 'list' ? filterSections(view.sections, query) : []);
  },
  resolveForm: async () => ({}),
  formTool: async () => null,
  submitForm: async (viewId: string, values: unknown) => {
    called('submitForm', viewId, values);
    return later(fixture.submit ?? ({ kind: 'done', hide: true } as FormResult));
  },
  holdItems: async () => null,
  filesHere: () => 0,
  holdFiles: async () => null,
  holdLink: async () => undefined,
  paste: async () => ({ held: false as const }),
  choose: async () => undefined,
  dragOut: (id: string) => called('dragOut', id),
  keepOpen: (on: boolean) => {
    called('keepOpen', on);
    emit('keptOpen', on);
  },
  onKeptOpen: on('keptOpen'),
  release: async () => undefined,
  cancel: () => called('cancel'),
  icons: async (keys: string[]) =>
    later(Object.fromEntries(keys.map((key) => [key, fixture.icons?.[key] ?? placeholderIcon(key)]))),
  state: async () => later(state),
  walkthroughNext: async (from: string) => {
    called('walkthroughNext', from);
    state.walkthrough = fixture.walkNext?.[from] ?? null;
    return later(state.walkthrough);
  },
  walkthroughSkip: async () => {
    called('walkthroughSkip');
    state.walkthrough = null;
  },
  walkthroughHotkey: async (accelerator: string) => {
    called('walkthroughHotkey', accelerator);
    return { set: true as const };
  },
  walkthroughAllow: async () => called('walkthroughAllow'),
  slim: (on: boolean) => {
    called('slim', on);
    (window as unknown as { __slim: boolean }).__slim = on;
  },
  onForget: on('forget'),
  onCoreAway: on('coreAway'),
  scheme: async () => later(fixture.scheme ?? { mode: 'dark', colours: null }),
  onScheme: on('scheme'),
  onShown: on('shown'),
  onContext: on('context'),
  onHeld: on('held'),
  onWillHide: on('willHide'),
  searched: (text: string) => called('searched', text),
  onPill: on('pill'),
};

// ---------------------------------------------------------------------------
// window.launcherSettings: Settings › Launcher, answered from the fixture.

const settings = fixture.settings;
const launcherSettings = settings && {
  get: async () => later(settings),
  set: async (patch: object) => later({ ...settings, ...patch } as LauncherSettingsState),
  startRecording: async () => undefined,
  stopRecording: async () => undefined,
  removeBinding: async () => settings,
  openLoginItems: async () => undefined,
  resetLearning: async () => undefined,
  resetDatabase: async () => settings,
  addExcludedApp: async () => settings,
  removeExcludedApp: async () => settings,
  requestPermission: async () => undefined,
  openScriptsFolder: async () => settings,
  chooseScriptsFolder: async () => settings,
  turnOffScripts: async () => settings,
  removePin: async () => settings,
};

// ---------------------------------------------------------------------------
// What the capture uses.

const harness = {
  calls,
  /** The panel shows: as main sends it, then what it noticed. */
  show() {
    emit('shown', {
      kept: false,
      interfaceSize: state.interfaceSize,
      slimStart: state.slimStart,
    });
    if (fixture.context) emit('context', fixture.context);
    if (fixture.keptOpen) emit('keptOpen', true);
    if (fixture.pushView) emit('pushView', fixture.pushView);
    if (fixture.held) emit('held', fixture.held);
    if (fixture.jobs) emit('jobs', fixture.jobs);
  },
  emit,
};

Object.assign(window, { launcher, launcherSettings, __harness: harness });
