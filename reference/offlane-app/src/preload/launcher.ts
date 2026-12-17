// The launcher panel's preload, kept apart from the main window's so the
// panel's page gets only the few functions it needs. As there, it never gets
// ipcRenderer itself, which could call any channel.
import { contextBridge, ipcRenderer, webUtils } from 'electron';

import type { IpcResult } from 'offlane-core/shared/ipc';
import type {
  FormOption,
  FormResult,
  FormToolResult,
  FormValues,
  GridSection,
  LauncherView,
  ViewPatch,
  ViewSection,
} from 'offlane-core/shared/launcher/views';
import type { HeldState } from 'offlane-core/shared/launcher/held';
import type {
  TypedAnswer,
  TypedRequest,
} from 'offlane-core/shared/launcher/params';
import type {
  QuickJob,
  QuickJobAction,
} from 'offlane-core/shared/launcher/quickJobs';
import {
  type ActionDescriptor,
  LAUNCHER_IPC,
  type LauncherContext,
  type LauncherItem,
  type LauncherState,
  type PasteAnswer,
  type ResultsChunk,
  type RunRequest,
  type RunResult,
  type SearchRequest,
  type SearchResponse,
} from 'offlane-core/shared/launcher/types';
import type { PillView } from 'offlane-core/shared/launcher/pill';
import type {
  FileAccessAnswer,
  FileAccessChoice,
} from 'offlane-core/shared/launcher/fileAccess';
import { FILE_ACCESS_IPC } from '../shared/launcher/filesView';
import { PREPARING_IPC } from '../shared/launcher/preparing';
import type { GridInput } from 'offlane-core/shared/windows/grid';
import {
  type PageReport,
  type ShowReport,
  TRACE_IPC,
  traceOn,
} from '../shared/launcher/trace';
import type {
  WalkStep,
  Walkthrough,
} from 'offlane-core/shared/launcher/walkthrough';
import type { SchemeInUse } from 'offlane-core/shared/launcher/schemeList';
import { SCHEMES_IPC } from '../shared/launcher/schemeList';
import { GRID_IPC } from '../shared/launcher/gridView';
import {
  EDGE_TRAY_IPC,
  type EdgeTrayAct,
  type EdgeTrayView,
} from '../shared/launcher/edgeTray';
import {
  type BarView,
  isRecordAct,
  RECORD_SCREEN_IPC,
  type RecordAct,
} from '../shared/recordScreen';
import { OVERLAY_IPC, type OverlayView } from '../shared/launcher/overlay';
import {
  CAPTURE_SCREEN_IPC,
  type CardsView,
  type PinView,
  type PreviewView,
  type ScreenAct,
} from '../shared/capture/cardScreen';
import { PANEL_IPC, type PanelShown } from '../shared/launcher/size';
import {
  type HotkeyAnswer,
  WALKTHROUGH_IPC,
} from '../shared/launcher/walkthrough';
import { CORE_STATE_IPC, type CoreAway } from '../shared/coreState';

// Whether Offlane's core is away, as main last said; kept here, as it may
// say so before the page listens.
let coreAway: CoreAway = null;
const coreAwayListeners = new Set<(away: CoreAway) => void>();
ipcRenderer.on(CORE_STATE_IPC.launcher, (_event, away: unknown) => {
  coreAway = typeof away === 'string' ? away : null;
  for (const listener of coreAwayListeners) listener(coreAway);
});

/** Where files are, of those that are anywhere: only the preload can ask. */
const pathsOf = (files: File[]) =>
  [...files].map((file) => webUtils.getPathForFile(file)).filter(Boolean);

const launcher = {
  /** Asks main to hide the panel (it first sends will-hide). */
  hide: async (): Promise<void> => {
    await ipcRenderer.invoke(LAUNCHER_IPC.hide);
  },
  /** After will-hide: the page has cleared itself, and that is drawn. */
  ready: (): void => ipcRenderer.send(LAUNCHER_IPC.ready),
  /** After shown: the show with this number is drawn, its rows with it. */
  painted: (seq: number): void => ipcRenderer.send(LAUNCHER_IPC.painted, seq),
  /** Whether each query's times are traced, as the app was started. */
  traceOn: traceOn(process.env),
  /** A query's times, for main to write with its own. */
  trace: (report: PageReport): void =>
    ipcRenderer.send(TRACE_IPC.report, report),
  /** A show's times in the page, for main to write with its own. */
  showTrace: (report: ShowReport): void =>
    ipcRenderer.send(TRACE_IPC.show, report),
  /** Does something to an item (opens a tool, runs a command), named by
   *  its id; main checks it and does the rest. */
  run: async (request: RunRequest): Promise<RunResult> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.run,
      request,
    )) as IpcResult<RunResult>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** Every action for an item, for the ⌘K panel, which draws sub-menus:
   *  some come folded into one row. */
  actions: async (itemId: string): Promise<ActionDescriptor[]> => {
    const answer = (await ipcRenderer.invoke(LAUNCHER_IPC.actions, {
      itemId,
      submenus: true,
    })) as IpcResult<ActionDescriptor[]>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** The apps main finds for a query (an empty one: those used most),
   *  scored to merge with the page's own results. */
  search: async (request: SearchRequest): Promise<SearchResponse> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.search,
      request,
    )) as IpcResult<SearchResponse>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** Files for a search, as main finds them; returns a function that stops
   *  listening. */
  onResults: (cb: (chunk: ResultsChunk) => void): (() => void) => {
    const listener = (_event: unknown, chunk: ResultsChunk) => cb(chunk);
    ipcRenderer.on(LAUNCHER_IPC.results, listener);
    return () => ipcRenderer.removeListener(LAUNCHER_IPC.results, listener);
  },
  /** One of the buttons of the view that asks for access to files: what
   *  to show next. Main carries out what it needs first (opening System
   *  Settings, keeping the panel). */
  fileAccess: async (choice: FileAccessChoice): Promise<FileAccessAnswer> => {
    const answer = (await ipcRenderer.invoke(
      FILE_ACCESS_IPC.choose,
      choice,
    )) as IpcResult<FileAccessAnswer>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** The wait for Full Disk Access ended by itself: access was given, or
   *  time ran out. Returns a function that stops listening. */
  onFileAccess: (cb: (answer: FileAccessAnswer) => void): (() => void) => {
    const listener = (_event: unknown, answer: FileAccessAnswer) => cb(answer);
    ipcRenderer.on(FILE_ACCESS_IPC.answer, listener);
    return () => ipcRenderer.removeListener(FILE_ACCESS_IPC.answer, listener);
  },
  /** The launcher's settings changed, the file index's progress among
   *  them: the main results may be searched again, for "Preparing
   *  Offlane…". Nothing comes with it. Returns a function that stops
   *  listening. */
  onPreparingChanged: (cb: () => void): (() => void) => {
    const listener = () => cb();
    ipcRenderer.on(PREPARING_IPC.changed, listener);
    return () => ipcRenderer.removeListener(PREPARING_IPC.changed, listener);
  },
  /** Changes to an open view; returns a function that stops listening. */
  onViewPatch: (cb: (patch: ViewPatch) => void): (() => void) => {
    const listener = (_event: unknown, patch: ViewPatch) => cb(patch);
    ipcRenderer.on(LAUNCHER_IPC.viewPatch, listener);
    return () => ipcRenderer.removeListener(LAUNCHER_IPC.viewPatch, listener);
  },
  /** A view to show at once, for an item whose hotkey was pressed. */
  onPushView: (
    cb: (pushed: { viewId: string; view: LauncherView }) => void,
  ): (() => void) => {
    const listener = (
      _event: unknown,
      pushed: { viewId: string; view: LauncherView },
    ) => cb(pushed);
    ipcRenderer.on(LAUNCHER_IPC.pushView, listener);
    return () => ipcRenderer.removeListener(LAUNCHER_IPC.pushView, listener);
  },
  /** How tall the menu's window is to be. */
  menuHeight: (height: number): void =>
    ipcRenderer.send(LAUNCHER_IPC.menuHeight, height),
  /** A menu's window has been opened and drawn in: show it. */
  menuReady: (): void => ipcRenderer.send(LAUNCHER_IPC.menuReady),
  /** While a new hotkey is pressed, none fires. */
  recordHotkey: (recording: boolean): void =>
    ipcRenderer.send(LAUNCHER_IPC.recordHotkey, recording),
  /** The quick conversions to show; returns a function that stops
   *  listening. */
  onJobs: (cb: (jobs: QuickJob[]) => void): (() => void) => {
    const listener = (_event: unknown, jobs: QuickJob[]) => cb(jobs);
    ipcRenderer.on(LAUNCHER_IPC.jobs, listener);
    return () => ipcRenderer.removeListener(LAUNCHER_IPC.jobs, listener);
  },
  /** What is typed, read as settings for what is held: rows for them. */
  typed: async (request: TypedRequest): Promise<TypedAnswer> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.typed,
      request,
    )) as IpcResult<TypedAnswer>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** Undoes the newest run, if it has just ended: what it made goes to the
   *  Trash. What was done, to say. */
  undo: async (): Promise<string> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.undo,
    )) as IpcResult<string>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** The rows of runs that ended lately; returns a function that stops
   *  listening. */
  onFinished: (cb: (rows: LauncherItem[]) => void): (() => void) => {
    const listener = (_event: unknown, rows: LauncherItem[]) => cb(rows);
    ipcRenderer.on(LAUNCHER_IPC.finished, listener);
    return () => ipcRenderer.removeListener(LAUNCHER_IPC.finished, listener);
  },
  /** A button of one's card, or ⌘. on it; what to ask, if it is asked
   *  again to be sure. */
  jobAction: async (
    id: string,
    action: QuickJobAction,
  ): Promise<{ ask?: string; job?: string }> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.jobAction,
      id,
      action,
    )) as IpcResult<{ ask?: string; job?: string }>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** Rows for a view that main searches, by what is typed and its filter. */
  viewSearch: async (
    viewId: string,
    query: string,
    filter?: string,
  ): Promise<ViewSection[]> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.viewSearch,
      viewId,
      query,
      filter,
    )) as IpcResult<ViewSection[]>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** Cells for a grid that main searches, by what is typed and its
   *  filter. */
  gridSearch: async (
    viewId: string,
    query: string,
    filter?: string,
  ): Promise<GridSection[]> => {
    const answer = (await ipcRenderer.invoke(
      GRID_IPC.search,
      viewId,
      query,
      filter,
    )) as IpcResult<GridSection[]>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** The choices that follow from some text, for an open form, by field. */
  resolveForm: async (
    viewId: string,
    text: string,
  ): Promise<Record<string, FormOption>> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.formResolve,
      viewId,
      text,
    )) as IpcResult<Record<string, FormOption>>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** One of an open form's buttons. */
  formTool: async (viewId: string, tool: string): Promise<FormToolResult> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.formTool,
      viewId,
      tool,
    )) as IpcResult<FormToolResult>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** Sends a form that was filled in. */
  submitForm: async (
    viewId: string,
    values: FormValues,
  ): Promise<FormResult> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.formSubmit,
      viewId,
      values,
    )) as IpcResult<FormResult>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** Holds the files of these rows (files and outputs main listed), or
   *  adds them to what is held; what is held then. */
  holdItems: async (ids: string[], add = false): Promise<HeldState | null> => {
    const answer = (await ipcRenderer.invoke(LAUNCHER_IPC.holdItems, {
      ids,
      ...(add && { add: true }),
    })) as IpcResult<HeldState | null>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** How many of these dropped files are on this Mac. */
  filesHere: (files: File[]): number => pathsOf(files).length,
  /** Holds dropped files, or adds them; what is held then. Where they are is
   *  only for main. */
  holdFiles: async (files: File[], add = false): Promise<HeldState | null> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.holdFiles,
      pathsOf(files),
      add,
    )) as IpcResult<HeldState | null>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** Holds a dropped link. */
  holdLink: async (url: string): Promise<void> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.holdLink,
      url,
    )) as IpcResult<void>;
    if (!answer.ok) throw new Error(answer.error.message);
  },
  /** Holds the files, picture or link on the clipboard, if it has any. */
  paste: async (): Promise<PasteAnswer> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.paste,
    )) as IpcResult<PasteAnswer>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** Has the person choose files to hold, or to add. */
  choose: async (): Promise<void> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.choose,
    )) as IpcResult<void>;
    if (!answer.ok) throw new Error(answer.error.message);
  },
  /** Drags a row's files out of the panel, or (by the hold's id) what is
   *  held: which they are is only for main. */
  dragOut: (id: string): void => ipcRenderer.send(LAUNCHER_IPC.dragOut, id),
  /** Keeps the panel open whatever else is clicked, or no longer. */
  keepOpen: (on: boolean): void => ipcRenderer.send(LAUNCHER_IPC.keepOpen, on),
  /** Whether it is kept open now; returns a function that stops
   *  listening. */
  onKeptOpen: (cb: (on: boolean) => void): (() => void) => {
    const listener = (_event: unknown, kept: boolean) => cb(kept);
    ipcRenderer.on(LAUNCHER_IPC.keptOpen, listener);
    return () => ipcRenderer.removeListener(LAUNCHER_IPC.keptOpen, listener);
  },
  /** Lets go of what is held, or (`last`) of the file added last. */
  release: async (last = false): Promise<void> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.release,
      last ? { last: true } : {},
    )) as IpcResult<void>;
    if (!answer.ok) throw new Error(answer.error.message);
  },
  /** Stops the file search under way. */
  cancel: (): void => ipcRenderer.send(LAUNCHER_IPC.cancel),
  /** Icons by key (at most 30), as data: URLs; a key with no icon is
   *  left out. */
  icons: async (keys: string[]): Promise<Record<string, string>> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.icons,
      keys,
    )) as IpcResult<Record<string, string>>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** What to list now: which hidden-until-enabled tools are on. */
  state: async (): Promise<LauncherState> => {
    const answer = (await ipcRenderer.invoke(
      LAUNCHER_IPC.state,
    )) as IpcResult<LauncherState>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** The button of the first-run walkthrough's step `from` was pressed:
   *  the step to show next, or null after the last. */
  walkthroughNext: async (from: WalkStep): Promise<Walkthrough | null> => {
    const answer = (await ipcRenderer.invoke(
      WALKTHROUGH_IPC.next,
      from,
    )) as IpcResult<Walkthrough | null>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** The walkthrough was skipped: it isn't shown again. */
  walkthroughSkip: async (): Promise<void> => {
    const answer = (await ipcRenderer.invoke(
      WALKTHROUGH_IPC.skip,
    )) as IpcResult<void>;
    if (!answer.ok) throw new Error(answer.error.message);
  },
  /** Tries a new hotkey for the launcher, pressed in the walkthrough:
   *  whether it was set, or why not. */
  walkthroughHotkey: async (accelerator: string): Promise<HotkeyAnswer> => {
    const answer = (await ipcRenderer.invoke(
      WALKTHROUGH_IPC.hotkey,
      accelerator,
    )) as IpcResult<HotkeyAnswer>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** Asks macOS for Accessibility, from the walkthrough. */
  walkthroughAllow: async (): Promise<void> => {
    const answer = (await ipcRenderer.invoke(
      WALKTHROUGH_IPC.allow,
    )) as IpcResult<void>;
    if (!answer.ok) throw new Error(answer.error.message);
  },
  /** The panel is about to show: whether with what it had as it hid, and
   *  the settings it is drawn by. */
  onShown: (cb: (shown: PanelShown) => void): (() => void) => {
    const listener = (_event: unknown, shown: PanelShown) => cb(shown);
    ipcRenderer.on(LAUNCHER_IPC.shown, listener);
    return () => ipcRenderer.removeListener(LAUNCHER_IPC.shown, listener);
  },
  /** Only the search field shows now, or no longer: main makes the panel
   *  as tall as that. */
  slim: (on: boolean): void => ipcRenderer.send(PANEL_IPC.slim, on),
  /** Just after it: what main noticed, if anything (a copied link). */
  onContext: (cb: (context: LauncherContext) => void): (() => void) => {
    const listener = (_event: unknown, context: LauncherContext) => cb(context);
    ipcRenderer.on(LAUNCHER_IPC.context, listener);
    return () => ipcRenderer.removeListener(LAUNCHER_IPC.context, listener);
  },
  /** What is held now, or null once it is let go; returns a function that
   *  stops listening. */
  onHeld: (cb: (state: HeldState | null) => void): (() => void) => {
    const listener = (_event: unknown, state: HeldState | null) => cb(state);
    ipcRenderer.on(LAUNCHER_IPC.held, listener);
    return () => ipcRenderer.removeListener(LAUNCHER_IPC.held, listener);
  },
  /** The panel is about to hide: clear the page, then call ready(). With
   *  `keep`, what is typed and the view it is in stay, until the next
   *  show says whether they still may. */
  onWillHide: (cb: (keep: boolean) => void): (() => void) => {
    const listener = (_event: unknown, keep: unknown) => cb(keep === true);
    ipcRenderer.on(LAUNCHER_IPC.willHide, listener);
    return () => ipcRenderer.removeListener(LAUNCHER_IPC.willHide, listener);
  },
  /** Hidden with its place kept, and the time it is kept for is up: what
   *  was typed and the views are to go now. */
  onForget: (cb: () => void): (() => void) => {
    const listener = () => cb();
    ipcRenderer.on(PANEL_IPC.forget, listener);
    return () => ipcRenderer.removeListener(PANEL_IPC.forget, listener);
  },
  /** Something typed was searched and used, for ↑ later. */
  searched: (text: string): void =>
    ipcRenderer.send(LAUNCHER_IPC.searched, text),
  /** For the pill a hotkey's run shows: how it goes, or null. */
  onPill: (cb: (view: PillView | null) => void): (() => void) => {
    const listener = (_event: unknown, view: PillView | null) => cb(view);
    ipcRenderer.on(LAUNCHER_IPC.pill, listener);
    return () => ipcRenderer.removeListener(LAUNCHER_IPC.pill, listener);
  },
  /** For an overlay's own window: what it shows, or null for nothing. */
  onOverlay: (cb: (view: OverlayView | null) => void): (() => void) => {
    const listener = (_event: unknown, view: OverlayView | null) => cb(view);
    ipcRenderer.on(OVERLAY_IPC.view, listener);
    return () => ipcRenderer.removeListener(OVERLAY_IPC.view, listener);
  },
  /** The overlay was pressed: on a row of its list, by the row's id, or
   *  anywhere else (null). */
  overlayPress: (itemId: string | null): void =>
    ipcRenderer.send(OVERLAY_IPC.press, itemId),
  /** A key or a drag on a grid overlay, the drag's point from the grid's
   *  own top left. */
  overlayInput: (input: GridInput): void =>
    ipcRenderer.send(OVERLAY_IPC.input, input),
  /** For the Top-Edge Tray's own window: what it shows, or null once it
   *  has closed. */
  onEdgeTray: (cb: (view: EdgeTrayView | null) => void): (() => void) => {
    const listener = (_event: unknown, view: EdgeTrayView | null) => cb(view);
    ipcRenderer.on(EDGE_TRAY_IPC.view, listener);
    return () => ipcRenderer.removeListener(EDGE_TRAY_IPC.view, listener);
  },
  /** Files let go of on the tray. Where they are is only for main. */
  edgeTrayDrop: (files: File[]): void => {
    const paths = pathsOf(files);
    if (paths.length > 0) ipcRenderer.send(EDGE_TRAY_IPC.drop, paths);
  },
  /** Something done to the tray's rows, by their ids. */
  edgeTrayAct: (act: EdgeTrayAct): void =>
    ipcRenderer.send(EDGE_TRAY_IPC.act, act),
  /** For the capture cards' own window: what it shows, or null for
   *  nothing. */
  onCaptureCards: (cb: (view: CardsView | null) => void): (() => void) => {
    const listener = (_event: unknown, view: CardsView | null) => cb(view);
    ipcRenderer.on(CAPTURE_SCREEN_IPC.cards, listener);
    return () => ipcRenderer.removeListener(CAPTURE_SCREEN_IPC.cards, listener);
  },
  /** For a pinned picture's own window: what it shows. */
  onCapturePin: (cb: (view: PinView | null) => void): (() => void) => {
    const listener = (_event: unknown, view: PinView | null) => cb(view);
    ipcRenderer.on(CAPTURE_SCREEN_IPC.pin, listener);
    return () => ipcRenderer.removeListener(CAPTURE_SCREEN_IPC.pin, listener);
  },
  /** For a scrolling capture's preview: what it shows, or null for
   *  nothing. */
  onCapturePreview: (cb: (view: PreviewView | null) => void): (() => void) => {
    const listener = (_event: unknown, view: PreviewView | null) => cb(view);
    ipcRenderer.on(CAPTURE_SCREEN_IPC.preview, listener);
    return () =>
      ipcRenderer.removeListener(CAPTURE_SCREEN_IPC.preview, listener);
  },
  /** Something done to a capture's card or pinned picture, by its id. */
  captureAct: (act: ScreenAct): void =>
    ipcRenderer.send(CAPTURE_SCREEN_IPC.act, act),
  /** For a recording's bar: how the recording stands; returns a function
   *  that stops listening. */
  onRecordingBar: (cb: (view: BarView | null) => void): (() => void) => {
    const listener = (_event: unknown, view: BarView | null) => cb(view);
    ipcRenderer.on(RECORD_SCREEN_IPC.barView, listener);
    return () =>
      ipcRenderer.removeListener(RECORD_SCREEN_IPC.barView, listener);
  },
  /** Pause, Resume or Stop pressed on the bar. */
  recordingBarAct: (act: RecordAct): void => {
    if (isRecordAct(act)) ipcRenderer.send(RECORD_SCREEN_IPC.barAct, act);
  },
  /** The words to show while Offlane's core is away, or null: now, and on
   *  every change. Returns a function that stops listening. */
  onCoreAway: (cb: (away: CoreAway) => void): (() => void) => {
    coreAwayListeners.add(cb);
    cb(coreAway);
    return () => coreAwayListeners.delete(cb);
  },
  /** The colours the page is drawn by, as they stand now. */
  scheme: async (): Promise<SchemeInUse> => {
    const answer = (await ipcRenderer.invoke(
      SCHEMES_IPC.inUse,
    )) as IpcResult<SchemeInUse>;
    if (!answer.ok) throw new Error(answer.error.message);
    return answer.value;
  },
  /** Those colours, whenever they change; returns a function that stops
   *  listening. */
  onScheme: (cb: (scheme: SchemeInUse) => void): (() => void) => {
    const listener = (_event: unknown, scheme: SchemeInUse) => cb(scheme);
    ipcRenderer.on(SCHEMES_IPC.inUseChanged, listener);
    return () => ipcRenderer.removeListener(SCHEMES_IPC.inUseChanged, listener);
  },
};

/** What the launcher page finds on `window.launcher`. */
export type LauncherApi = typeof launcher;

contextBridge.exposeInMainWorld('launcher', launcher);
