import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { flushSync } from 'react-dom';

import type { ExternalToolId } from 'offlane-core/shared/externalTools';
import {
  arrangeFallbacks,
  DEFAULT_NO_MATCH,
  fallbackItems,
  filesViewQuery,
  type NoMatchRows,
  SEARCH_FILES_ID,
} from 'offlane-core/shared/launcher/fallbacks';
import type {
  FileAccessAnswer,
  FileAccessChoice,
} from 'offlane-core/shared/launcher/fileAccess';
import {
  type EscapeKey,
  type InterfaceSize,
  showsSlim,
} from 'offlane-core/shared/launcher/panel';
import { settingItems } from 'offlane-core/shared/launcher/settingsPanes';
import { separatorsOf } from 'offlane-core/shared/launcher/calc/nl';
import type { NumberStyle } from 'offlane-core/shared/launcher/calc/numbers';
import type { Rates } from 'offlane-core/shared/launcher/calc/rates';
import { CALC_ANSWER_ID } from 'offlane-core/shared/launcher/calc/types';
import {
  dialFace,
  dialKey,
  type DialHold,
  footerCommand,
  runStop,
} from '../../shared/launcher/dialRow';
import {
  orderActions,
  secondaryOf,
} from 'offlane-core/shared/launcher/commands';
import { firstSelected } from 'offlane-core/shared/launcher/finished';
import {
  confirmTime,
  setConfirmTime,
} from 'offlane-core/shared/launcher/confirm';
import { enterHolds, SHOW_ACTIONS } from '../../shared/launcher/returnOnFile';
import {
  type Dropped,
  fieldText,
  PROMISE_NOTE,
} from '../../shared/launcher/dropped';
import type { FinderContext } from 'offlane-core/shared/launcher/finder';
import {
  backspaceStep,
  escapeStep,
  holdsFile,
  tabStep,
  textAfterLetGo,
} from '../../shared/launcher/escape';
import {
  heldAnnouncement,
  heldInsideOf,
  heldItem,
  repeatHint,
  repeatRow,
  withTyped,
  heldSections,
  type HeldState,
  nothingMatches,
  takesHeld,
} from 'offlane-core/shared/launcher/held';
import {
  matchAlias,
  quicklinkIdOf,
  quicklinkItem,
  type QuicklinkSummary,
} from 'offlane-core/shared/launcher/quicklinks';
import type {
  ActionDescriptor,
  ActionId,
  CopiedThing,
  LauncherItem,
  LauncherSettings,
  RunResult,
} from 'offlane-core/shared/launcher/types';
import type { ComboShown } from 'offlane-core/shared/tweaks/comboKey';
import { isAlias, type Strictness } from 'offlane-core/shared/launcher/rank';
import {
  DEFAULT_MOVE_KEYS,
  type MoveKeys,
} from 'offlane-core/shared/launcher/moveKeys';
import {
  type QuickJob,
  type QuickJobAction,
  runningSummary,
} from 'offlane-core/shared/launcher/quickJobs';
import { CommandHold, rowOfKey } from '../../shared/launcher/commandHold';
import { hideDelay, LaterHide } from '../../shared/launcher/laterHide';
import {
  type HeldPlace,
  holdAfterRerank,
  holdsPlace,
  keptScroll,
} from '../../shared/launcher/rerankHold';
import type { FormAnswer } from '../../shared/launcher/formRules';
import {
  extendTicks,
  NO_TICKS,
  type Ticks,
  tickable,
  tickedInOrder,
  toggleTick,
} from '../../shared/launcher/multiSelect';
import { arrangePins, type PinState } from 'offlane-core/shared/launcher/pins';
import {
  type HintId,
  hintItems,
  showsHints,
} from 'offlane-core/shared/launcher/hints';
import { parseScope } from 'offlane-core/shared/launcher/query';
import {
  addSearch,
  type Recall,
  recallStep,
  startsRecall,
} from 'offlane-core/shared/launcher/pastSearches';
import type { TypedAnswer } from 'offlane-core/shared/launcher/params';
import { toolsToSuggest } from '../../shared/launcher/suggestions';
import {
  accessKeyChoice,
  afterFileAccess,
  emptyLine,
  fieldTakesKeys,
  filesHeading,
  type KeptOpenEvent,
  searchSections,
  waitKeptOpen,
} from '../../shared/launcher/filesView';
import { TAGGED_HEADING, taggedRows } from '../../shared/launcher/tagged';
import { undoKeyIsLaunchers } from '../../shared/launcher/undoKey';
import {
  firstChoice,
  type ToolFirst,
  toolFirstStep,
  toolFirstVerb,
} from 'offlane-core/shared/launcher/toolFirst';
import {
  PASTE_COPIED_ID,
  pasteCopiedItem,
} from 'offlane-core/shared/launcher/pasteRow';
import type { FormValues } from 'offlane-core/shared/launcher/views';
import { AUTOMATION_REFUSED_ID } from 'offlane-core/shared/launcher/systemCommands';
import { newTimerItem, readTimer } from 'offlane-core/shared/launcher/timers';
import { copiedLinkItem, offersLink } from 'offlane-core/shared/launcher/urls';
import type {
  WalkStep,
  Walkthrough,
} from 'offlane-core/shared/launcher/walkthrough';
import { walkPlace } from '../../shared/launcher/walkthrough';
import {
  type ListShowing,
  preparingRow,
  searchesOnChange,
} from '../../shared/launcher/preparing';
import { MapPin, Search } from '../components/icons';
import { useLauncherCoreAway } from '../coreState';
import { isProcessItemId } from 'offlane-core/shared/launcher/processRows';
import { ActionPanel } from './ActionPanel';
import { ConfirmDialog } from './ConfirmDialog';
import { DELETE_ALL_ID, keptRowOf } from '../../shared/capture/keptList';
import { FileAccess } from './FileAccess';
import { Footer } from './Footer';
import { HeldChip } from './HeldChip';
import { ListNotes } from './ListNotes';
import { PreparingRow } from './PreparingRow';
import { ToolChip } from './ToolChip';
import { useDrop } from './useDrop';
import { focusedJob, focusJobs, JobCards } from './JobCards';
import {
  KEYS_VIEW_ID,
  keyedAction,
  keysView,
  lineStep,
  moveFor,
  movedIndex,
  isKey,
  reloads,
} from './keys';
import { answerItem, useCalculator } from './providers/calculator';
import { commandItems, launcherSettingsItem } from './providers/commands';
import {
  type CantRunTools,
  featuredToolItems,
  finderItems,
  fitsToolFirst,
  listedToolItems,
  toolKindsOf,
  toolLaunches,
  toolsForDrag,
  toolWords,
} from './providers/tools';
import { ResultList, RESULTS_ID, resultId } from './ResultList';
import {
  type Learnt,
  MAX_RESULTS,
  type ShowAnswers,
  showPaints,
  useMainResults,
  useSearch,
  useSuggestions,
} from './useSearch';
import { eventAt, launcherTrace } from './trace';

import { DetailView } from './views/DetailView';
import { FormView } from './views/FormView';
import { GridView } from './views/GridView';
import { ListView } from './views/ListView';
import { useViewStack } from './views/useViewStack';
import { focusWalkCard, WalkCard, WalkPage } from './Walkthrough';

/** Whether some of the field's text is selected: ⌘C is then the field's. */
const textSelected = ({
  currentTarget: field,
}: React.KeyboardEvent<HTMLInputElement>) =>
  field.selectionStart !== field.selectionEnd;

/** Nothing pinned or hidden, until main says. */
const NO_PINS: PinState = { pinned: [], hidden: [] };

/** Runs `fn` after the next two animation frames: by then what React last
 *  rendered has been drawn. */
const afterPaint = (fn: () => void) =>
  requestAnimationFrame(() => requestAnimationFrame(fn));

/**
 * The launcher panel's page: the search row, styled as Quick Search's in the
 * main window so the two read as one app, and the matching tools under it.
 */
export function LauncherApp() {
  const [query, setQuery] = useState('');
  /** While Offlane's core is away: the words said in place of a note, the
   *  rows dimmed until it is back. */
  const coreAway = useLauncherCoreAway();
  /** The selected row's item; null, or one no longer listed, is the first. */
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [enabledExternal, setEnabledExternal] = useState<ExternalToolId[]>([]);
  /** The tools that can do their work: none are listed until main says
   *  which, as it does before the panel first shows. */
  const [readyTools, setReadyTools] = useState<ReadonlySet<string>>(
    () => new Set(),
  );
  /** Why this Mac can't run each tool it can't now: dimmed, saying so. */
  const [cantRunTools, setCantRunTools] = useState<CantRunTools>({});
  const [learnt, setLearnt] = useState<Learnt>({
    frecency: {},
    affinity: {},
    aliases: {},
  });
  /** The links the person saved. */
  const [quicklinks, setQuicklinks] = useState<QuicklinkSummary[]>([]);
  /** How macOS is set to write dates and times. */
  const [locale, setLocale] = useState<string>();
  /** How the calculator reads and writes numbers: the Region's way, or with
   *  the decimal sign chosen in Settings. */
  const [numberStyle, setNumberStyle] = useState<NumberStyle>();
  /** The day's exchange rates, which money is converted with; none until
   *  main has had some. */
  const [rates, setRates] = useState<Rates | null>(null);
  /** Whether Combo Key runs, and with ⇧: hotkeys made of its modifiers are
   *  written with ✦ while it does. */
  const [comboKey, setComboKey] = useState<ComboShown | null>(null);
  /** Whether clipboard history is on: its command and `c ` are there. */
  const [clipboardOn, setClipboardOn] = useState(false);
  /** What is pinned to the top of the empty launcher, and what is hidden. */
  const [pinState, setPinState] = useState<PinState>(NO_PINS);
  /** What was searched lately, the newest first, for ↑; and where ↑ and
   *  ↓ are among them while going through them. */
  const [past, setPast] = useState<string[]>([]);
  const recall = useRef<Recall>(null);
  /** The first-run hints still to show. */
  const [hints, setHints] = useState<HintId[]>([]);
  /** The step of the first-run walkthrough to show, until it is done. */
  const [walkthrough, setWalkthrough] = useState<Walkthrough | null>(null);
  /** The screenshot or download made just now, as main offered it. */
  const [justNow, setJustNow] = useState<LauncherItem | null>(null);
  /** The item selected as last drawn, for a row that comes late. */
  const selectedItem = useRef<string | null>(null);
  /** What ↵ does on a file found, as Settings › Launcher says. */
  const [returnOnFile, setReturnOnFile] =
    useState<LauncherSettings['returnOnFile']>('open');
  /** What Esc does with something typed, as Settings › Launcher says. */
  const [escapeKey, setEscapeKey] = useState<EscapeKey>('clear-first');
  /** How large the panel is drawn; main makes its window to match. */
  const [interfaceSize, setInterfaceSize] = useState<InterfaceSize>('default');
  /** Slim Start: only the search field shows until something is typed. */
  const [slimStart, setSlimStart] = useState(false);
  /** How strictly what is typed is matched. */
  const [strictness, setStrictness] = useState<Strictness>('default');
  /** Which rows are offered for whatever was typed, and in what order. */
  const [noMatchRows, setNoMatchRows] = useState<NoMatchRows>(DEFAULT_NO_MATCH);
  /** The sets of ⌃ keys that move the selection, as Settings › Launcher
   *  has them. */
  const [moveKeys, setMoveKeys] = useState<MoveKeys>(DEFAULT_MOVE_KEYS);
  const commands = useMemo(
    () =>
      clipboardOn
        ? commandItems
        : commandItems.filter(({ id }) => id !== 'command:clipboard-history'),
    [clipboardOn],
  );
  /** The site of a web link on the clipboard, noticed as it showed. */
  const [copiedHost, setCopiedHost] = useState<string | null>(null);
  /** The app it was opened over, by name. */
  const [frontApp, setFrontApp] = useState<string | null>(null);
  /** Whether macOS refused to let Offlane ask Finder what is selected. */
  const [finder, setFinder] = useState<FinderContext | null>(null);
  /** Files or a picture on the clipboard, to paste. */
  const [copied, setCopied] = useState<CopiedThing | null>(null);
  /** It stays open whatever else is clicked (⌘⇧L), until it hides. */
  const [keptOpen, setKeptOpen] = useState(false);
  /** What is held, attached to the search field: then only what can be
   *  done with it is searched. Backspace takes it off. */
  const [attached, setAttached] = useState<HeldState | null>(null);
  /** The same, as it is now, for what main says next. */
  const heldRef = useRef<HeldState | null>(null);
  const setHeld = (state: HeldState | null) => {
    heldRef.current = state;
    setAttached(state);
  };
  /** Let go of: Finder's selection, should main still say it is held this
   *  show, is ignored. */
  const detached = useRef(false);
  /** What was typed when ⇥ held a file: ⇧⇥ brings it back. */
  const searchBefore = useRef('');
  /** File rows chosen together (⇧↓, ⌘-click), for ⇥ to hold. */
  const [ticks, setTicks] = useState<Ticks>(NO_TICKS);
  /** Searching for files to add to what is held (+, ⌘O). */
  const [adding, setAdding] = useState(false);
  /** A tool picked first (⇥), whose file is being searched for. */
  const [toolFirst, setToolFirstState] = useState<ToolFirst | null>(null);
  /** The same, as it is now, for what main says next. */
  const toolFirstRef = useRef<ToolFirst | null>(null);
  const setToolFirst = (tool: ToolFirst | null) => {
    toolFirstRef.current = tool;
    setToolFirstState(tool);
  };
  /** The tool whose choices are listed to pick from, once its file is held. */
  const [choosing, setChoosing] = useState<string | null>(null);
  /** The run ⌘. was last pressed for, and when. */
  const lastCancel = useRef<{ id: string; at: number } | null>(null);
  /** When what is typed was last changed by typing: ⌘Z just after that,
   *  in an empty field, is the field's own (to bring the text back). */
  const lastEdit = useRef(0);
  /** When a row was last hidden or disabled from the ⌘K menu this show:
   *  ⌘Z just after brings it back, whatever is typed. */
  const lastHide = useRef<number | null>(null);
  /** A key was pressed this show: a run's row that comes after that
   *  doesn't take the selection from under it. */
  const pressed = useRef(false);
  /** A file is being held for the tool picked first: no second one is. */
  const picking = useRef(false);
  /** What main read of what is typed as settings, for what is held. */
  const [typedAnswer, setTypedAnswer] = useState<TypedAnswer | null>(null);
  const typedLatest = useRef(0);
  /** ↵ pressed before that answer came for the text typed: done once it
   *  comes, on what is then selected, unless the text changes first. */
  const waitingEnter = useRef<{ query: string; meta: boolean } | null>(null);
  /** The ⌘K panel, while open: for which item, and its actions. */
  const [actionPanel, setActionPanel] = useState<{
    item: LauncherItem;
    actions: ActionDescriptor[];
  } | null>(null);
  /** What macOS wouldn't let Offlane do, as a row that leads to where that
   *  can be changed. */
  const [refused, setRefused] = useState<string | null>(null);
  /** Quick conversions, and the one just started, which takes the keys. */
  const [jobs, setJobs] = useState<QuickJob[]>([]);
  /** Runs that ended lately, their cards gone: rows for a while. */
  const [finished, setFinished] = useState<LauncherItem[]>([]);
  const [focusJob, setFocusJob] = useState<string | null>(null);
  /** The destructive action awaiting its second ↵ in the ⌘K panel. */
  const [confirming, setConfirming] = useState<ActionId | null>(null);
  /** What a row of the list of captures asks in a dialog before it is
   *  done: the row, the action and the question main sent. */
  const [asking, setAsking] = useState<{
    item: LauncherItem;
    action: ActionId;
    question: string;
  } | null>(null);
  /** A short note of what an action did, shown in the footer for a moment. */
  const [toast, setToast] = useState<string | null>(null);
  // The stop a row's dial was moved to, kept while the same text is typed.
  const [dialHold, setDialHold] = useState<DialHold | null>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const listRef = useRef<HTMLDivElement>(null);
  /** After Reset Ranking, Pin, Unpin or Hide: the place the selection keeps
   *  in the re-ranked list, until the next key or click. */
  const [place, setPlace] = useState<HeldPlace | null>(null);
  /** The list's scroll while it keeps its place, as the person left it. */
  const heldTop = useRef(0);
  /** The selected row's place as last drawn, for an answer that comes
   *  after the person has moved on. */
  const selectedPlace = useRef(0);
  /** The buttons of the view that asks for access to files, when shown. */
  const accessButtons = useRef<HTMLDivElement>(null);
  /** Hides the panel once a note has been seen; called off by a key or
   *  the pointer, and if it hides meanwhile, so a show soon after isn't cut
   *  short. */
  const [hideLater] = useState(
    () => new LaterHide(() => void window.launcher.hide()),
  );
  /** ⌘ held alone a moment: the first nine rows show their ⌘1…⌘9. */
  const [numbers, setNumbers] = useState(false);
  const [commandHold] = useState(() => new CommandHold(setNumbers));
  /** Screens open over the search, which stays as it was beneath them. */
  const views = useViewStack();
  const { top: view, clear: clearViews } = views;

  const items = useMemo(
    () => [
      // A tool that isn't ready only while its alias is typed whole.
      ...listedToolItems(
        enabledExternal,
        readyTools,
        (id) => isAlias(query, learnt.aliases[id]),
        cantRunTools,
      ),
      ...commands,
      ...settingItems,
      ...quicklinks.map((link) => quicklinkItem(link)),
    ],
    [
      enabledExternal,
      readyTools,
      cantRunTools,
      query,
      learnt.aliases,
      quicklinks,
      commands,
    ],
  );
  /** Rises to search again for the same query: the file index has just
   *  started, the view that asks for access to files has changed, or the
   *  core says the index's count has. */
  const [searchAgain, setSearchAgain] = useState(0);
  /** The show under way, by main's number for it: each searches afresh. */
  const [showSeq, setShowSeq] = useState(0);
  /** What the show waits for before its first frame is reported. */
  const paints = useRef(showPaints()).current;
  /** The show whose state and rows are both in, for its frame. */
  const [drawnShow, setDrawnShow] = useState<number | null>(null);
  const showAnswers = useMemo<ShowAnswers>(
    () => ({
      current: () => paints.current(),
      answered: (seq) => {
        if (paints.got(seq, 'answer')) setDrawnShow(seq);
      },
    }),
    [paints],
  );
  // Apps, which only main knows, ranked there and merged in by score, and
  // System Settings' options that match; in the files view, the files,
  // which the main results never list.
  const {
    apps: fromMain,
    files,
    outputs,
    clips,
    fallbacks: scriptFallbacks,
    settings: settingOptions,
    phrase,
    preparing,
    // Nothing is searched for while something is held: only what can be
    // done with it is listed.
  } = useMainResults(
    !attached ? query : adding && query.trim() ? `f ${query}` : '',
    learnt,
    clipboardOn,
    // For a tool picked first, only the files it takes.
    !attached ? toolFirst?.kinds : undefined,
    searchAgain,
    showSeq,
    showAnswers,
  );
  // "o gif" searches only outputs for "gif"; and so on.
  const { scope, text } = parseScope(query, { clipboard: clipboardOn });
  // Until the person has said whether Offlane may list their files, the
  // files view (or the search for files to add to what is held) shows the
  // core's view that asks, in place of any rows.
  const accessView =
    !view &&
    !toolFirst &&
    (attached ? adding && query.trim() !== '' : scope === 'files')
      ? (files.access ?? null)
      : null;
  // Not of only one kind of thing, nor with files attached.
  // "#work": the quicklinks tagged work, and nothing else, if there are any.
  const tagged = useMemo(
    () =>
      scope || attached || toolFirst
        ? null
        : taggedRows(
            query,
            quicklinks,
            { ...learnt, now: Date.now() },
            MAX_RESULTS,
          ),
    [scope, attached, toolFirst, query, quicklinks, learnt],
  );
  // "yt cats": the quicklink that goes by yt, first, filled with cats.
  const alias = useMemo(
    () =>
      scope || attached || toolFirst || tagged
        ? null
        : matchAlias(query, quicklinks),
    [scope, attached, toolFirst, tagged, query, quicklinks],
  );
  const calc = useCalculator(
    scope || attached || alias || toolFirst || tagged ? null : query,
    locale,
    numberStyle,
    rates,
  );
  // "timer 25m": the row that starts it, first.
  const timer = useMemo(
    () =>
      scope || attached || alias || toolFirst || tagged
        ? null
        : readTimer(query, locale),
    [scope, attached, alias, toolFirst, tagged, query, locale],
  );
  const results = useSearch(
    { scope, text },
    items,
    learnt,
    fromMain,
    strictness,
  );
  // Files held and something typed: main reads it as settings, if it can.
  const asksTyped =
    attached?.what === 'files' && !adding && query.trim() !== '';
  useEffect(() => {
    if (!asksTyped || !attached) return;
    const requestId = ++typedLatest.current;
    const hold = attached.id;
    window.launcher
      .typed({ requestId, text: query })
      .then((answer) => {
        if (answer.requestId === typedLatest.current) setTypedAnswer(answer);
      })
      .catch((error) => {
        console.error('[launcher] reading settings failed:', error);
        // Nothing to wait for: what was typed is only a filter.
        if (requestId === typedLatest.current) {
          setTypedAnswer({ requestId, holdId: hold, text: query, rows: [] });
        }
      });
    // Asked again as facts arrive, which a length may need.
  }, [asksTyped, attached?.id, attached?.details, query]);
  // Only the answer for this hold and exactly this text.
  const typedNow =
    asksTyped &&
    typedAnswer?.holdId === attached?.id &&
    typedAnswer?.text === query
      ? typedAnswer
      : null;
  const typedPending = asksTyped && typedNow === null;
  // Where main's apps don't fill the list: the pinned tools, then Settings.
  const defaults = useMemo(
    () => [
      ...featuredToolItems(enabledExternal, readyTools, cantRunTools),
      ...commandItems.filter((item) => item.id === 'command:settings'),
    ],
    [enabledExternal, readyTools, cantRunTools],
  );
  // Tools that can run, kept a place among the suggestions.
  const suggestedTools = useMemo(
    () =>
      toolsToSuggest(
        featuredToolItems(enabledExternal, readyTools, cantRunTools),
        listedToolItems(enabledExternal, readyTools, undefined, cantRunTools),
      ),
    [enabledExternal, readyTools, cantRunTools],
  );
  const suggestions = useSuggestions(
    items,
    learnt,
    suggestedTools,
    defaults,
    fromMain,
  );
  // Before anything is typed, the suggestions; then what matches.
  const searching = query.trim() !== '';
  // Files, a link or text dragged onto it from elsewhere.
  const { dragging, stop: stopDrag } = useDrop({
    listRef,
    refuses: view?.view.type === 'form',
    onDrop: (dropped, given, { itemId, add }) =>
      void takeDrop(dropped, given, itemId, add),
  });
  // What they can be dropped on, where that is known before they are.
  const dragKinds = view ? null : (dragging?.kinds ?? null);
  const dragNames = dragging?.names ?? null;
  const dropItems = useMemo(
    () =>
      dragKinds
        ? toolsForDrag(dragKinds, dragNames, enabledExternal, readyTools)
        : [],
    [dragKinds, dragNames, enabledExternal, readyTools],
  );
  // While the file index looks, "Preparing Offlane…" first, above the main
  // results only: outside the rows, so it is never chosen.
  const showing: ListShowing = {
    scope,
    held: attached !== null,
    toolFirst: toolFirst !== null,
    view: !!view,
    dropping: dropItems.length > 0,
  };
  const preparingNow = preparingRow(preparing, showing);
  const showingNow = useRef(showing);
  showingNow.current = showing;
  // The line above the files view, when it is drawn: while the first look
  // runs, how far it is, which the files view follows as main results do.
  const filesNote = files.note && (!attached || adding) ? files.note : null;
  const filesNoteNow = useRef(filesNote);
  filesNoteNow.current = filesNote;
  // Whether the panel shows, so that a hidden one isn't searched again.
  const panelShown = useRef(false);
  // The core says the settings changed, the index's count among them: the
  // main results are searched again, for the line's count, or for it to go;
  // and so is the files view while it says how far the first look is.
  useEffect(() => {
    const stopShown = window.launcher.onShown(() => {
      panelShown.current = true;
    });
    const stopHiding = window.launcher.onWillHide(() => {
      panelShown.current = false;
      // A dial's stop was chosen for this show only.
      setDialHold(null);
    });
    const stopChanged = window.launcher.onPreparingChanged(() => {
      if (
        searchesOnChange(
          panelShown.current,
          showingNow.current,
          filesNoteNow.current ?? undefined,
        )
      ) {
        setSearchAgain((count) => count + 1);
      }
    });
    return () => {
      stopShown();
      stopHiding();
      stopChanged();
    };
  }, []);
  // With files attached, the tools that take them. Otherwise a copied link
  // goes before the suggestions.
  const listed = useMemo(() => {
    const item = copiedHost === null ? null : copiedLinkItem(copiedHost);
    const link = item && offersLink(query, item) ? [item] : [];
    const list = searching ? results : suggestions;
    // Files to add to what is held: those found, or the recent outputs.
    if (attached && adding) {
      return query.trim()
        ? [{ heading: 'Files', items: files.items }]
        : [{ heading: 'Recent Outputs', items: outputs }];
    }
    if (attached) {
      return withTyped(
        heldSections(attached, query, toolWords),
        typedNow?.rows ?? [],
      );
    }
    // For a tool picked first: what Offlane made lately, then files found,
    // only those it takes.
    if (toolFirst) {
      const fits = (item: LauncherItem) =>
        fitsToolFirst(item, toolFirst.toolId, toolFirst.kinds);
      return [
        { heading: 'Recent Outputs', items: outputs.filter(fits) },
        { heading: 'Files', items: files.items.filter(fits) },
      ];
    }
    if (scope === 'outputs') {
      return [{ heading: 'Recent Outputs', items: outputs }];
    }
    if (scope === 'files') {
      return [
        { heading: filesHeading(query, clipboardOn), items: files.items },
      ];
    }
    if (scope === 'apps') return [{ heading: 'Apps', items: results }];
    if (scope === 'clipboard') {
      return [{ heading: 'Clipboard History', items: clips }];
    }
    if (tagged) return [{ heading: TAGGED_HEADING, items: tagged }];
    // What goes by just what is typed comes before even a copied link.
    // Looked for in the whole list: with the apps on top, it needn't be first.
    const aliased = searching
      ? [...list, ...settingOptions].find((item) =>
          isAlias(query, learnt.aliases[item.id] ?? item.alias),
        )
      : undefined;
    const exact = aliased ? [aliased] : [];
    const named = alias ? [quicklinkItem(alias.link, alias.text)] : exact;
    const allow: LauncherItem[] = refused
      ? [
          {
            id: AUTOMATION_REFUSED_ID,
            source: 'context',
            title: refused,
            actions: ['open'],
          },
        ]
      : [];
    const hits = [
      ...named,
      ...link,
      ...list.filter(({ id }) => id !== named[0]?.id),
    ];
    const suggested = new Set(list.map(({ id }) => id));
    // No files among them, and nothing waits for any: whatever was typed
    // can be used some other way from the first answer, Search in Files
    // first. The person's scripts that take what is typed come last, unless
    // Settings › Launcher orders the rows another way; rows hidden there
    // are left out.
    return searching
      ? searchSections({
          allow,
          // A quicklink's alias typed whole is what was meant, as in the
          // core: no phrase rows above it.
          phrase: alias ? null : phrase,
          timer: timer ? newTimerItem(timer) : null,
          calc: calc
            ? answerItem(calc, numberStyle ?? separatorsOf(locale))
            : null,
          hits,
          settings: settingOptions,
          fallbacks: arrangeFallbacks(
            [...fallbackItems, ...scriptFallbacks],
            noMatchRows,
          ),
          text,
          keep: named[0]?.id,
        })
      : [
          // What was just made, first: the newest is selected, until seen.
          { heading: 'Just Finished', items: finished },
          { heading: 'Permission Needed', items: allow },
          {
            heading: 'Clipboard',
            items: [...link, ...(copied ? [pasteCopiedItem(copied)] : [])],
          },
          { heading: 'Finder Selection', items: finderItems(finder, query) },
          { heading: 'Suggestions', items: list },
          {
            heading: 'Commands',
            items: [
              ...commands,
              ...listedToolItems(
                enabledExternal,
                readyTools,
                undefined,
                cantRunTools,
              ),
            ].filter(({ id }) => !suggested.has(id)),
          },
        ];
  }, [
    searching,
    results,
    suggestions,
    timer,
    calc,
    locale,
    numberStyle,
    tagged,
    alias,
    refused,
    learnt.aliases,
    copiedHost,
    copied,
    finder,
    attached,
    adding,
    toolFirst,
    typedNow,
    query,
    scope,
    outputs,
    clips,
    commands,
    text,
    enabledExternal,
    readyTools,
    cantRunTools,
    files.items,
    finished,
    scriptFallbacks,
    settingOptions,
    phrase,
    clipboardOn,
    noMatchRows,
  ]);
  // Slim Start: only the search field shows, and there are no rows, until
  // something is typed, unless there is something that has to be seen. The
  // core decides (showsSlim), as it does for every launcher.
  const slim = showsSlim(slimStart, {
    query,
    held: attached !== null || toolFirst !== null || dragging !== null,
    views: view ? 1 : 0,
    walkthrough: walkthrough !== null,
    runs: finished.length > 0 || jobs.length > 0,
    note:
      refused !== null ||
      finder !== null ||
      toast !== null ||
      coreAway !== null,
  });
  // Main makes the panel as tall as what shows.
  useLayoutEffect(() => window.launcher.slim(slim), [slim]);
  // The size everything is drawn at: a token of the launcher's CSS, by name.
  useLayoutEffect(() => {
    document.documentElement.dataset.launcherSize = interfaceSize;
  }, [interfaceSize]);
  // What was pinned, at the top of the empty launcher; what was hidden,
  // nowhere; and the first-run hints, after everything else.
  const sections = useMemo(() => {
    if (slim) return [];
    const arranged = arrangePins(
      listed,
      pinState,
      [...items, ...fromMain.map(({ item }) => item)],
      !searching && !attached && !toolFirst,
    );
    const teach =
      hints.length > 0 &&
      showsHints({
        searching,
        busy: !!attached || !!toolFirst || !!view,
        runs: finished.length > 0 || jobs.length > 0,
      });
    // The file made just now, before what was pinned and the suggestions.
    const now =
      justNow && !searching && !attached && !toolFirst
        ? arranged.findIndex(
            ({ heading }) => heading === 'Pinned' || heading === 'Suggestions',
          )
        : -1;
    const withNow =
      now === -1 || !justNow
        ? arranged
        : [
            ...arranged.slice(0, now),
            { heading: 'Just Now', items: [justNow] },
            ...arranged.slice(now),
          ];
    return teach
      ? [...withNow, { heading: 'Getting Started', items: hintItems(hints) }]
      : withNow;
  }, [
    justNow,
    listed,
    pinState,
    items,
    fromMain,
    searching,
    attached,
    toolFirst,
    hints,
    view,
    finished.length,
    jobs.length,
    slim,
  ]);
  const rows = useMemo(
    () => sections.flatMap((section) => section.items),
    [sections],
  );
  // By item, not by place: rows that arrive late (apps, files) never move
  // the selection to another item.
  // With none chosen, the first; but a run that ended a while ago, already
  // seen, doesn't take it.
  // After a re-rank in place, by place instead: the row now where the
  // selected one was, so nothing the person was looking at moves.
  const holding = place && !view && place.query === query ? place : null;
  const chosenRow = holding
    ? holdAfterRerank(holding.index, rows)
    : choosing && selectedId === null
      ? firstChoice(rows, choosing)
      : rows.findIndex((item) => item.id === selectedId);
  const selected =
    chosenRow === -1
      ? firstSelected(
          pressed.current
            ? rows.map((item) =>
                item.source === 'run' ? { ...item, fresh: undefined } : item,
              )
            : rows,
        )
      : chosenRow;
  const select = (index: number) => {
    setPlace(null);
    setSelectedId(rows[index]?.id ?? null);
  };
  selectedItem.current = rows[selected]?.id ?? null;
  selectedPlace.current = selected;
  /** Ends the place kept after a re-rank: from here the selection follows
   *  its item again, starting from the row it is on now. */
  const keepPlaceNoMore = () => {
    if (!holding) return;
    setPlace(null);
    setSelectedId(selectedItem.current);
  };
  /** Keeps the list where it is while the re-ranked answer comes: where
   *  it is now, not where it was when the action was asked for. A place
   *  kept for the text then lapses if something else has been typed. */
  const holdPlace = () => {
    heldTop.current = listRef.current?.scrollTop ?? 0;
    setPlace({ index: selectedPlace.current, query });
  };

  // While the list keeps its place, every new answer leaves the scroll as
  // the person left it, only shortened to fit, before it is drawn.
  useLayoutEffect(() => {
    const list = listRef.current;
    if (!holding || !list) return;
    list.scrollTop = keptScroll(
      heldTop.current,
      list.scrollHeight,
      list.clientHeight,
    );
  }, [holding, rows]);

  // ↵ pressed while what was typed was being read: done now, on what is
  // selected, if the text is as it was.
  useEffect(() => {
    const waiting = waitingEnter.current;
    if (!waiting || !typedNow || typedNow.text !== waiting.query) return;
    waitingEnter.current = null;
    const item = rows[selected];
    if (!item) return;
    const action = waiting.meta ? secondaryOf(item) : item.actions[0];
    if (action) run(item, action);
    // Only when the answer comes: what it runs is what is shown then.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [typedNow]);

  // At the first row, the list shows its heading too.
  // Not while the list keeps its place after a re-rank.
  useEffect(() => {
    if (selected === 0 && !holding) listRef.current?.scrollTo({ top: 0 });
    // Only as the selection or the text changes, as before.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [selected, query]);

  /** What comes of something done: a view, or a note of it. */
  const settle = (result: RunResult) => {
    setConfirming(null);
    if (result.kind === 'push') {
      setActionPanel(null);
      views.push(result.viewId, result.view);
      return;
    }
    if (result.hide) return;
    const delay = hideDelay(result);
    if (delay !== null) {
      setActionPanel(null);
      setToast(result.toast ?? null);
      hideLater.arm(delay);
      return;
    }
    if (result.refused) {
      // First, and so selected.
      setRefused(result.refused);
      setSelectedId(null);
    }
    if (result.pop) views.pop();
    setActionPanel(null);
    if (result.job) {
      setFocusJob(result.job);
      return;
    }
    inputRef.current?.focus();
    if (!result.toast) return;
    setToast(result.toast);
    void refreshState();
  };

  /** What ↵ does to a row: what it does first, or, on a file found, what
   *  Settings › Launcher says (shows what can be done with it, as ⇥). */
  const enter = (item: LauncherItem | undefined) => {
    if (item && enterHolds(item, returnOnFile)) holdRows([item]);
    else run(item);
  };

  /** Sends a form; answers with what is wrong with it, by field, and
   *  whether main asks for it again before it does it. */
  const submitForm = async (
    viewId: string,
    values: FormValues,
  ): Promise<FormAnswer> => {
    try {
      const result = await window.launcher.submitForm(viewId, values);
      if (result.kind === 'errors') return { errors: result.errors };
      settle(result);
      return {
        errors: {},
        again: result.kind === 'done' && result.confirm === true,
      };
    } catch (error) {
      console.error('[launcher] form failed:', error);
      setToast(error instanceof Error ? error.message : String(error));
    }
    return { errors: {} };
  };

  /** Asks main to do `action` (by default what ↵ does) to an item. Most
   *  actions hide the panel; one that doesn't (Reset Ranking) leaves a note,
   *  and the list re-ranks with what main now knows. A destructive one is
   *  asked for again first, the ⌘K panel staying open for it. */
  const run = (
    item: LauncherItem | undefined,
    action?: ActionId,
    toolId?: string,
    /** What it was searched by: not the scope. */
    typed = view ? view.query : text,
    /** For a quick run: which of the tool's choices. */
    choice?: string,
    /** For one of a run's files: which. */
    index?: number,
  ) => {
    const chosen = action ?? item?.actions[0];
    if (!item || !chosen) return;
    // What follows from an answer: just that tool, opened.
    if (item.id === CALC_ANSWER_ID && chosen === 'open-in-tool') {
      const tool = items.find(({ id }) => id === `tool:${toolId}`);
      if (tool) run(tool, 'open', undefined, '');
      return;
    }
    // Done here: as ⌘V does.
    if (item.id === PASTE_COPIED_ID) {
      void pasteThings('');
      return;
    }
    // Done here: the files view, with what was typed carried over.
    if (item.id === SEARCH_FILES_ID) {
      setQuery(filesViewQuery(text));
      setSelectedId(null);
      return;
    }
    // Filled with what follows its alias; only the alias is learnt from.
    const fromAlias =
      !view && alias && quicklinkIdOf(item.id) === alias.link.id ? alias : null;
    // Asked for twice: the ⌘K panel stays for the second ↵. Anything done to
    // a process may be, so it stays until what came of it is known.
    const stays = ASKS_TWICE.includes(chosen) || isProcessItemId(item.id);
    if (!stays) setActionPanel(null);
    // What was typed to find it, for ↑ another time.
    if (!view && !attached && typed.trim() && query.trim()) {
      window.launcher.searched(query);
      setPast((before) => addSearch(before, query));
    }
    window.launcher
      .run({
        itemId: item.id,
        action: chosen,
        query: fromAlias?.link.alias ?? typed,
        ...(fromAlias && { args: fromAlias.args }),
        ...((chosen === 'open-in-tool' || chosen === 'quick-run') && {
          toolId,
        }),
        // A capture's Run Recipe names its recipe the same way.
        ...((chosen === 'quick-run' || keptRowOf(item.id) !== null) &&
          choice && { choice }),
        ...(index !== undefined && { index }),
        ...(item.id === CALC_ANSWER_ID && calc && { calc }),
        // A dial's row runs at the stop it shows.
        ...(item.dial && { stop: runStop(item, dialHold, query) }),
      })
      .then((result) => {
        // A run of what was held has let it go: what was typed to find the
        // row is done with too, and the run's card takes the keys. So with
        // a folder's row, which holds what is inside it instead, and a
        // run's files held again to choose from.
        if (
          result.kind === 'done' &&
          ((item.source === 'held' &&
            (result.job || (heldInsideOf(item.id) && !result.toast))) ||
            (item.source === 'run' && chosen === 'repeat' && !result.toast))
        ) {
          setQuery('');
          setSelectedId(null);
        }
        // Done, with a note that ⌘Z undoes it: so it does, for a while,
        // though what found the row is still typed.
        if (chosen === 'hide-item' && result.kind === 'done' && result.toast) {
          lastHide.current = Date.now();
        }
        // Re-ranked with the panel open: the list stays where it is.
        if (!view && holdsPlace(chosen, result)) holdPlace();
        // A capture kept is asked about once, in a dialog, rather than by
        // ↵ again: the second ask is the dialog's button.
        if (
          result.kind === 'done' &&
          result.confirm &&
          chosen === 'delete' &&
          keptRowOf(item.id) !== null
        ) {
          setActionPanel(null);
          setConfirming(null);
          setAsking({ item, action: chosen, question: result.toast ?? '' });
          return;
        }
        if (result.kind === 'done' && result.confirm) {
          setConfirming(chosen);
          // From its row: said in the footer.
          if (result.toast) setToast(result.toast);
          // Where the second ↵ goes, with ⌘K closed.
          if (
            !(stays && actionPanel) &&
            (chosen === 'run' || chosen === 'run-script' || chosen === 'do')
          )
            inputRef.current?.focus();
        } else settle(result);
      })
      .catch((error) => {
        console.error('[launcher] run failed:', error);
        setActionPanel(null);
        setConfirming(null);
        setToast(error instanceof Error ? error.message : String(error));
        inputRef.current?.focus();
      });
  };

  /** Does what was asked of a run: a button of its card, ⌘. or ↵ on its
   *  title. One that has run a while asks again first. */
  const jobAction = (id: string, action: QuickJobAction) =>
    window.launcher
      .jobAction(id, action)
      .then(({ ask, job }) => {
        if (ask) setToast(ask);
        // Tried again: its new card takes the keys.
        if (job) setFocusJob(job);
      })
      .catch((error) => {
        console.error('[launcher] job action failed:', error);
        setToast(error instanceof Error ? error.message : String(error));
      });

  /** ⌘Z: what was just hidden or disabled is brought back, or else the run
   *  that just ended is undone, and what was done is said. */
  const undoLatest = () => {
    lastHide.current = null;
    void window.launcher
      .undo()
      .then((said) => {
        setToast(said);
        // What came back is listed again, with the list where it is.
        if (!view) holdPlace();
        void refreshState();
      })
      .catch((error) => {
        console.error('[launcher] undo failed:', error);
        setToast(error instanceof Error ? error.message : String(error));
      });
  };

  /** ⌘.: cancels the run whose card has the keys, or else the newest under
   *  way; one that has ended is left as it is. */
  const cancelRun = () => {
    const focused = focusedJob();
    const job = focused
      ? jobs.find(({ id }) => id === focused)
      : jobs.find(({ state }) => state === 'running');
    if (job?.state !== 'running') return;
    // A second ⌘. soon after is for the same run (asked twice), never the
    // next one, once the first has gone.
    const last = lastCancel.current;
    if (last && last.id !== job.id && Date.now() - last.at < confirmTime()) {
      return;
    }
    lastCancel.current = { id: job.id, at: Date.now() };
    void jobAction(job.id, 'cancel');
  };

  /** Lets go of what is held, or of the file added last. */
  const letGo = (last = false) => {
    if (!last || (heldRef.current?.count ?? 0) <= 1) {
      detached.current = true;
      searchBefore.current = '';
      setHeld(null);
      setSelectedId(null);
      setAdding(false);
    }
    window.launcher.release(last).catch((error) => {
      console.error('[launcher] letting go failed:', error);
      setToast(error instanceof Error ? error.message : String(error));
    });
  };

  /** Holds the files of these rows, the search kept for ⇧⇥. Main may
   *  refuse (a folder), and then the search is as it was. */
  const holdRows = (chosen: LauncherItem[]) => {
    const before = query;
    // Added to what is held, the search it was held from stays.
    const add = adding && attached !== null;
    if (!add) searchBefore.current = before;
    setQuery('');
    setSelectedId(null);
    setTicks(NO_TICKS);
    setAdding(false);
    window.launcher
      .holdItems(
        chosen.map(({ id }) => id),
        add,
      )
      .catch((error) => {
        if (!add) searchBefore.current = '';
        setQuery(before);
        setAdding(add);
        setToast(error instanceof Error ? error.message : String(error));
      });
  };

  const failed = (what: string) => (error: unknown) => {
    console.error(`[launcher] ${what} failed:`, error);
    setToast(error instanceof Error ? error.message : String(error));
  };

  /** Puts text in the search field where the cursor is, as typing would. */
  const typeText = (words: string) => {
    if (!words) return;
    inputRef.current?.focus();
    document.execCommand('insertText', false, words);
  };

  /** Holds what is on the clipboard, or else types `words`, the text that
   *  came with it. */
  const pasteThings = async (words: string) => {
    try {
      const answer = await window.launcher.paste();
      if (answer.held) {
        setCopied(null);
        setQuery('');
        setSelectedId(null);
        setTicks(NO_TICKS);
        setAdding(false);
      } else if (answer.note) setToast(answer.note);
      else typeText(words);
    } catch (error) {
      failed('paste')(error);
    }
  };

  /** Whether Kept Open is on only because Allow Full Disk Access turned it
   *  on for the wait, and so is turned off again as the wait ends. */
  const keptByWait = useRef(false);
  const keptForWait = useRef((event: KeptOpenEvent) => {
    const next = waitKeptOpen(keptByWait.current, event);
    keptByWait.current = next.byWait;
    if (next.turnOff) window.launcher.keepOpen(false);
  }).current;
  // Turned off by the person, or as the panel hid: no longer the wait's.
  useEffect(() => {
    keptForWait({ kind: 'keptOpen', on: keptOpen });
  }, [keptOpen, keptForWait]);
  const keptOpenNow = useRef(keptOpen);
  keptOpenNow.current = keptOpen;
  // The view that asks for access closed, by an answer or by the person
  // leaving it: the keys go back to the search field, from a button that
  // may be gone, and Kept Open goes if the wait turned it on.
  const accessShown = accessView !== null;
  const accessShownBefore = useRef(accessShown);
  useEffect(() => {
    const before = accessShownBefore.current;
    accessShownBefore.current = accessShown;
    if (before && !accessShown) keptForWait({ kind: 'closed' });
    if (fieldTakesKeys({ before, now: accessShown }, false)) {
      inputRef.current?.focus();
    }
  }, [accessShown, keptForWait]);

  /** What a choice in the access view, or the end of the core's wait for
   *  access, leads to: the files view searched again, or back to the main
   *  results (from adding files to what is held, back to what is held).
   *  Either way the keys are the search field's again. */
  const accessAnswered = useRef<
    (
      answer: FileAccessAnswer,
      chose?: { choice: FileAccessChoice; keptBefore: boolean },
    ) => void
  >(() => {});
  accessAnswered.current = (answer, chose) => {
    keptForWait({
      kind: 'answer',
      choice: chose?.choice ?? null,
      keptBefore: chose?.keptBefore ?? keptOpenNow.current,
      answer,
    });
    // Answered: the keys go back to the search field, whatever comes next.
    if (fieldTakesKeys({ before: accessShown, now: accessShown }, true)) {
      inputRef.current?.focus();
    }
    const next = afterFileAccess(answer, query, clipboardOn);
    if (next.kind === 'search') {
      setSearchAgain((count) => count + 1);
      return;
    }
    if (attached && adding) toggleAdding();
    else setQuery(next.query);
    setSelectedId(null);
  };
  const chooseAccess = (choice: FileAccessChoice) => {
    // Whether the person had Kept Open on before Allow turns it on.
    const keptBefore = keptOpenNow.current;
    return window.launcher
      .fileAccess(choice)
      .then((answer) => accessAnswered.current(answer, { choice, keptBefore }))
      .catch(failed('answering the access view'));
  };
  // The core's wait for Full Disk Access ended by itself.
  useEffect(
    () =>
      window.launcher.onFileAccess((answer) => accessAnswered.current(answer)),
    [],
  );

  const chooseFiles = () =>
    window.launcher.choose().catch(failed('choosing files'));

  /** Takes what was dropped: files and a link are held, text goes in the
   *  field. On a tool's row, that tool then opens with the files, once main
   *  has said it takes them. */
  const takeDrop = async (
    dropped: Dropped,
    given: File[],
    itemId: string | null,
    add: boolean,
  ) => {
    if (dropped.kind === 'nothing') return;
    // Over a view or ⌘K, which close for it.
    setActionPanel(null);
    setConfirming(null);
    clearViews();
    if (dropped.kind === 'promise') return setToast(PROMISE_NOTE);
    if (dropped.kind === 'text') {
      setQuery(dropped.text);
      setSelectedId(null);
      inputRef.current?.focus();
      return;
    }
    if (!attached) searchBefore.current = query;
    setQuery('');
    setSelectedId(null);
    setTicks(NO_TICKS);
    setAdding(false);
    inputRef.current?.focus();
    try {
      if (dropped.kind === 'link') {
        await window.launcher.holdLink(dropped.url);
        return;
      }
      const held = await window.launcher.holdFiles(given, add);
      // Only on the row that was highlighted.
      const tool = dropItems.find(({ id }) => id === itemId);
      if (!tool) return;
      // Its own row, not one of its choices: dropped on a tool, the tool
      // opens with the files, and nothing runs.
      const rows = held?.rows.filter(
        ({ toolId }) => tool.id === `tool:${toolId}`,
      );
      const row = rows?.find(({ choice }) => !choice) ?? rows?.[0];
      if (row) run(heldItem(row), 'adjust');
      else setToast(`${tool.title} doesn’t take that`);
    } catch (error) {
      failed('drop')(error);
    }
  };

  /** Starts or stops searching for files to add to what is held. */
  const toggleAdding = () => {
    setAdding((now) => !now);
    setQuery('');
    setSelectedId(null);
    setTicks(NO_TICKS);
    inputRef.current?.focus();
  };

  /** ⇥ on a tool that takes files: which file? The search it was found by
   *  is kept, for going back. */
  const pickTool = (item: LauncherItem) => {
    const toolId = item.id.replace(/^tool:/, '');
    setToolFirst({ item, toolId, kinds: toolKindsOf(toolId), before: query });
    setQuery('');
    setSelectedId(null);
    setTicks(NO_TICKS);
  };

  /** Back from a tool picked first: the search it was found by, with it
   *  selected. */
  const leaveTool = () => {
    const tool = toolFirstRef.current;
    if (!tool) return;
    setToolFirst(null);
    setQuery(tool.before);
    setSelectedId(tool.item.id);
    setTicks(NO_TICKS);
  };

  /**
   * Holds the files picked for the tool picked first, then does its own
   * row as main offers it for them (↵), or opens it to adjust (⌘↵), or, for
   * a tool of choices or with ⇥, lists what it offers. Once at a time.
   */
  const pickForTool = (
    chosen: readonly LauncherItem[],
    how: 'do' | 'adjust' | 'show',
  ) => {
    const tool = toolFirstRef.current;
    if (!tool || picking.current) return;
    const these = chosen.filter((item) =>
      fitsToolFirst(item, tool.toolId, tool.kinds),
    );
    if (these.length === 0) return;
    picking.current = true;
    const typed = query;
    setQuery('');
    setSelectedId(null);
    setTicks(NO_TICKS);
    window.launcher
      .holdItems(these.map(({ id }) => id))
      .then((state) => {
        // ⇧⇥ lets go, and the tool's search comes back.
        searchBefore.current = tool.before;
        setToolFirst(null);
        const step = toolFirstStep(
          state,
          tool.toolId,
          tool.item.title,
          how === 'adjust',
        );
        if (step.step === 'refused') {
          setToast(`${tool.item.title} doesn’t take that`);
        } else if (how === 'show' || step.step === 'choose') {
          setQuery(tool.item.title);
          if (step.step === 'choose') {
            setSelectedId(null);
            setChoosing(tool.toolId);
          }
        } else {
          // Selected, so a second ↵ (a heavy run asks for one) is for it.
          setSelectedId(step.row.id);
          run(heldItem(step.row), step.step);
        }
      })
      .catch((error) => {
        setQuery(typed);
        setToast(error instanceof Error ? error.message : String(error));
      })
      .finally(() => {
        picking.current = false;
      });
  };

  /** ⇧⇥: lets go, and the search it was held from comes back. */
  const letGoBack = () => {
    const before = searchBefore.current;
    letGo();
    setQuery((typed) => textAfterLetGo(typed, before));
  };

  /** Quick Look on what is held (the first file), or closes it. */
  const previewAttached = () => {
    const row = attached?.rows.find(({ file }) => file === 'quick-look');
    if (!row) return;
    window.launcher
      .run({ itemId: row.id, action: 'do', query })
      .catch((error) =>
        setToast(error instanceof Error ? error.message : String(error)),
      );
  };

  /** Opens the ⌘K panel for the selected item, or closes it. */
  const toggleActionPanel = (item = rows[selected]) => {
    if (actionPanel) {
      setActionPanel(null);
      inputRef.current?.focus();
      return;
    }
    if (!item || item.actions.length === 0) return;
    if (item.id === SEARCH_FILES_ID || item.id === PASTE_COPIED_ID) return;
    window.launcher
      .actions(item.id)
      .then((all) => {
        // In a list of them to change, only what it offers.
        const actions =
          view && item.source === 'quicklink' ? offered(item, all) : all;
        // For an answer, the tool that does something about it.
        const follow =
          item.id === CALC_ANSWER_ID && calc?.tool
            ? items.find(({ id }) => id === `tool:${calc.tool}`)
            : undefined;
        setActionPanel({
          item,
          actions: follow
            ? [
                ...actions,
                {
                  id: 'open-in-tool',
                  title: `Open ${follow.title}`,
                  group: 'tools',
                  toolId: calc?.tool,
                },
              ]
            : actions,
        });
      })
      .catch((error) => console.error('[launcher] actions failed:', error));
  };

  // As long as main waits for the second ↵.
  useEffect(() => {
    if (!confirming) return;
    const timer = setTimeout(() => setConfirming(null), confirmTime());
    return () => clearTimeout(timer);
  }, [confirming]);

  // A note fades after two seconds.
  useEffect(() => {
    if (!toast) return;
    const timer = setTimeout(() => setToast(null), 2000);
    return () => clearTimeout(timer);
  }, [toast]);

  /** What main knows now: which hidden-until-enabled tools are on, and
   *  what use has taught it, for ranking. */
  const refreshState = () =>
    window.launcher
      .state()
      .then((state) => {
        setEnabledExternal(state.enabledExternal);
        // The same each time: kept as it is, so nothing re-renders for it.
        setReadyTools((known) =>
          known.size === state.ready.length &&
          state.ready.every((id) => known.has(id))
            ? known
            : new Set(state.ready),
        );
        // Kept as it is while it says the same, as the ready tools are.
        setCantRunTools((known) =>
          JSON.stringify(known) === JSON.stringify(state.cantRun)
            ? known
            : state.cantRun,
        );
        setLocale(state.locale);
        // The same each time: kept as it is, so nothing is worked out again.
        setNumberStyle((known) =>
          JSON.stringify(known) === JSON.stringify(state.numbers)
            ? known
            : state.numbers,
        );
        // Kept as they are while they say the same, as the number style is;
        // gone when main has none, so that no answer is given by old ones.
        setRates((known) =>
          JSON.stringify(known) === JSON.stringify(state.rates ?? null)
            ? known
            : (state.rates ?? null),
        );
        // Kept as it is while it says the same, as the number style is.
        setComboKey((known) =>
          known?.shift === state.comboKey?.shift ? known : state.comboKey,
        );
        setClipboardOn(state.clipboardHistory);
        setQuicklinks(state.quicklinks);
        setPinState(state.pins);
        setReturnOnFile(state.returnOnFile);
        setEscapeKey(state.escapeKey);
        setInterfaceSize(state.interfaceSize);
        setSlimStart(state.slimStart);
        setStrictness(state.matchStrictness);
        setNoMatchRows(state.noMatchRows);
        setMoveKeys(state.moveKeys);
        setPast(state.past);
        setHints(state.hints);
        setWalkthrough(state.walkthrough);
        setConfirmTime(state.confirmMs);
        // Kept as it is while it says the same: a new one would search
        // again, after the show's own search.
        setLearnt((known) => {
          const next = {
            frecency: state.frecency,
            affinity: state.affinity,
            aliases: state.aliases,
          };
          return JSON.stringify(known) === JSON.stringify(next) ? known : next;
        });
      })
      .catch((error) => console.error('[launcher] state failed:', error));

  /** Where the walkthrough is drawn now, if it is. */
  const walkAt = walkPlace({
    walkthrough,
    view: !!view,
    held: attached !== null,
  });
  const walkFailed = (error: unknown) =>
    setToast(error instanceof Error ? error.message : String(error));
  /** The button of the walkthrough's step `from`: the next step, or none
   *  after the last, as main keeps count. */
  const walkNext = (from: WalkStep) =>
    void window.launcher
      .walkthroughNext(from)
      .then((next) => {
        setWalkthrough(next);
        // The card's buttons go with it: the keys, to the search field.
        inputRef.current?.focus();
      })
      .catch(walkFailed);
  /** Ends the walkthrough at once: it isn't shown again. */
  const walkSkip = () =>
    void window.launcher
      .walkthroughSkip()
      .then(() => {
        setWalkthrough(null);
        inputRef.current?.focus();
      })
      .catch(walkFailed);

  // Which hidden-until-enabled tools to list: asked at start and on every
  // show, as they may have been turned on in Settings since.
  // On start and on every show (refreshState only calls stable setters, so
  // the first render's will do).
  useEffect(() => {
    const refresh = refreshState;
    void refresh();
    return window.launcher.onShown((shown) => {
      // The show's first rows are timed from here, when the trace is on.
      launcherTrace().shown();
      // What it is revealed with: what main knows now, and the rows found
      // for it, asked for side by side from here.
      paints.shown(shown.seq);
      // Drawn as main has sized the panel, from the first frame. And with
      // what it had as it hid only if the core kept its place: otherwise
      // what was typed and the views go now, before anything is seen.
      flushSync(() => {
        setInterfaceSize(shown.interfaceSize);
        setSlimStart(shown.slimStart);
        // A place kept after a re-rank doesn't outlast the panel.
        setPlace(null);
        setShowSeq(shown.seq);
        if (shown.kept) return;
        setQuery('');
        setSelectedId(null);
        clearViews();
      });
      // Showing: the cursor goes to the search box. Main keeps the panel
      // transparent until this show's rows are drawn, then reveals it.
      // What was typed before is selected, so typing starts afresh.
      inputRef.current?.focus();
      if (shown.kept) inputRef.current?.select();
      void refresh()
        .then(() => {
          if (paints.got(shown.seq, 'state')) setDrawnShow(shown.seq);
        })
        .catch((error) => console.error('[launcher] show failed:', error));
    });
  }, [clearViews, paints]);

  // The show's state and rows are in and rendered: once they are drawn,
  // main reveals the panel. A frame for a show that has since passed is
  // ignored there.
  useEffect(() => {
    if (drawnShow === null) return;
    afterPaint(() => window.launcher.painted(drawnShow));
  }, [drawnShow]);

  // A copied link follows just after showing, usually before it is seen;
  // Finder's selection a moment later.
  useEffect(
    () =>
      window.launcher.onContext((context) => {
        if (context.clipboardHost) setCopiedHost(context.clipboardHost);
        if (context.copied) setCopied(context.copied);
        if (context.note) setToast(context.note);
        if (context.frontApp) setFrontApp(context.frontApp);
        // One of the things the walkthrough asks for was done: it is ticked.
        if (context.walkthrough !== undefined) {
          setWalkthrough(context.walkthrough);
        }
        if (context.justNow) {
          // Late, it never takes the selection: what is selected stays.
          const keep = selectedItem.current;
          setSelectedId((current) => current ?? keep);
          setJustNow(context.justNow);
        }
        const { finder: selection } = context;
        if (!selection) return;
        // Not once typing has begun: that is a search of everything.
        const typing = !!inputRef.current?.value;
        setFinder((current) => (current || !typing ? selection : null));
      }),
    [],
  );

  // What is held, as main says; Finder's selection follows a moment after
  // showing, and its picture after that.
  useEffect(
    () =>
      window.launcher.onHeld((incoming) => {
        // Choosing a tool's file is as good as typing.
        const typing = !!inputRef.current?.value || !!toolFirstRef.current;
        if (
          takesHeld(heldRef.current, incoming, {
            typing,
            detached: detached.current,
          })
        ) {
          // Chosen with a command: what it was found by isn't a search.
          if (
            incoming?.origin === 'choose' &&
            incoming.id !== heldRef.current?.id
          ) {
            setQuery('');
            setSelectedId(null);
          }
          // Held anew: what was done last to a file of this kind is
          // selected, ready for ↵.
          const last =
            incoming && incoming.id !== heldRef.current?.id
              ? incoming.rows.find((row) => row.last && !row.typed)
              : undefined;
          if (last) setSelectedId(last.id);
          if (incoming?.id !== heldRef.current?.id) setChoosing(null);
          setHeld(incoming);
          // Holding something ends choosing a file for a tool.
          if (incoming) setToolFirst(null);
          // Nothing is left to add to.
          if (!incoming) setAdding(false);
          return;
        }
        // Not shown, so main lets go of it too: nothing it offered for it
        // can be run.
        window.launcher
          .release()
          .catch((error) =>
            console.error('[launcher] letting go failed:', error),
          );
      }),
    [],
  );

  useEffect(() => window.launcher.onJobs(setJobs), []);
  useEffect(() => window.launcher.onFinished(setFinished), []);
  useEffect(() => window.launcher.onKeptOpen(setKeptOpen), []);

  // An item's hotkey has something to show.
  const { push: pushView } = views;
  useEffect(
    () =>
      window.launcher.onPushView(({ viewId, view: pushed }) => {
        setActionPanel(null);
        pushView(viewId, pushed);
      }),
    [pushView],
  );

  // Esc goes back from a view, wherever in it the keyboard is; the ⌘K panel
  // takes it first (and stops it there).
  const back = views.pop;
  const clearViewQuery = views.setQuery;
  useEffect(() => {
    if (!view) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key !== 'Escape' || event.isComposing) return;
      event.preventDefault();
      const step = escapeStep({
        panel: false,
        view: true,
        inJobs: false,
        // What is typed in a list's or a grid's own field is cleared first.
        text:
          view.view.type === 'list' || view.view.type === 'grid'
            ? view.query
            : '',
        held: false,
        key: escapeKey,
      });
      if (step === 'clear-text') clearViewQuery('');
      else if (step === 'back') back();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [view, back, clearViewQuery, escapeKey]);

  // Hiding: clear the page first, and tell main once that is drawn, so the
  // next show never flashes the old query. Told to keep its place, what is
  // typed and the views stay: the next show says whether they still may.
  useEffect(
    () =>
      window.launcher.onWillHide((keep) => {
        window.launcher.cancel();
        hideLater.cancel();
        commandHold.stop();
        flushSync(() => {
          if (!keep) setQuery('');
          setSelectedId(null);
          setActionPanel(null);
          setConfirming(null);
          setAsking(null);
          setCopiedHost(null);
          setCopied(null);
          setKeptOpen(false);
          stopDrag();
          setFrontApp(null);
          setFinder(null);
          setJustNow(null);
          setHeld(null);
          detached.current = false;
          searchBefore.current = '';
          setTicks(NO_TICKS);
          setAdding(false);
          setToolFirst(null);
          setChoosing(null);
          pressed.current = false;
          lastEdit.current = 0;
          lastHide.current = null;
          setTypedAnswer(null);
          waitingEnter.current = null;
          setToast(null);
          setRefused(null);
          setJobs([]);
          setFinished([]);
          setFocusJob(null);
          if (!keep) clearViews();
        });
        afterPaint(() => window.launcher.ready());
      }),
    [clearViews, hideLater, commandHold, stopDrag],
  );

  // Hidden with its place kept, and nobody came back in time: what was
  // typed and the views go, as what the core found for them has.
  useEffect(
    () =>
      window.launcher.onForget(() => {
        setQuery('');
        setSelectedId(null);
        clearViews();
      }),
    [clearViews],
  );

  // ⌘ held alone, anywhere in the panel; put away by any other key,
  // letting go, or the panel losing the keys.
  useEffect(() => {
    const onDown = (event: KeyboardEvent) =>
      commandHold.down(event.key, event.repeat);
    const onUp = (event: KeyboardEvent) => commandHold.up(event.key);
    const onBlur = () => commandHold.stop();
    window.addEventListener('keydown', onDown, true);
    window.addEventListener('keyup', onUp, true);
    window.addEventListener('blur', onBlur);
    return () => {
      window.removeEventListener('keydown', onDown, true);
      window.removeEventListener('keyup', onUp, true);
      window.removeEventListener('blur', onBlur);
    };
  }, [commandHold]);

  // Anything done while a note is shown keeps the panel: a key, or moving
  // the pointer. Seen before any other handler, wherever the focus is.
  useEffect(() => {
    const onKey = () => hideLater.key();
    const onPointer = (event: MouseEvent) =>
      hideLater.pointer(event.screenX, event.screenY);
    window.addEventListener('keydown', onKey, true);
    window.addEventListener('mousemove', onPointer, true);
    return () => {
      window.removeEventListener('keydown', onKey, true);
      window.removeEventListener('mousemove', onPointer, true);
    };
  }, [hideLater]);

  const dropOn = dropItems.find(({ id }) => id === dragging?.itemId);
  const dropNote = dropOn
    ? `Drop to open in ${dropOn.title}`
    : 'Drop to see what you can do';

  return (
    <div className="relative flex h-full flex-col">
      {view?.view.type === 'detail' ? (
        <DetailView key={view.viewId} view={view.view} onBack={back} />
      ) : view?.view.type === 'form' ? (
        <FormView
          key={view.viewId}
          viewId={view.viewId}
          view={view.view}
          kept={view.values}
          combo={comboKey}
          toast={toast}
          onKeep={views.keep}
          onTool={async (tool) => {
            try {
              const result = await window.launcher.formTool(view.viewId, tool);
              if (result?.kind === 'push') settle(result);
              return result;
            } catch (error) {
              setToast(error instanceof Error ? error.message : String(error));
              return null;
            }
          }}
          onSubmit={(values) => submitForm(view.viewId, values)}
          onBack={back}
        />
      ) : view?.view.type === 'list' ? (
        <ListView
          key={view.viewId}
          viewId={view.viewId}
          view={view.view}
          query={view.query}
          filter={view.filter}
          selectedId={view.selectedId}
          inputRef={inputRef}
          toast={coreAway ?? toast}
          frontApp={frontApp}
          aliases={learnt.aliases}
          moveKeys={moveKeys}
          onQuery={views.setQuery}
          onFilter={views.setFilter}
          onSelect={views.select}
          onRun={(item, action) => run(item, action)}
          onActions={(item) => toggleActionPanel(item)}
          onBack={back}
        />
      ) : view?.view.type === 'grid' ? (
        <GridView
          key={view.viewId}
          viewId={view.viewId}
          view={view.view}
          query={view.query}
          filter={view.filter}
          selectedId={view.selectedId}
          inputRef={inputRef}
          toast={coreAway ?? toast}
          moveKeys={moveKeys}
          onQuery={views.setQuery}
          onFilter={views.setFilter}
          onSelect={views.select}
          onRun={(item, action) => run(item, action)}
          onActions={(item) => toggleActionPanel(item)}
          onBack={back}
        />
      ) : walkthrough && walkAt === 'page' ? (
        <WalkPage
          walkthrough={walkthrough}
          note={coreAway ?? toast}
          onNext={() => walkNext(walkthrough.step)}
          onSkip={walkSkip}
          onHotkey={async (accelerator) => {
            const answer = await window.launcher.walkthroughHotkey(accelerator);
            // The step says the hotkey as it is now.
            if (answer.set) void refreshState();
            return answer.set ? null : answer.note;
          }}
          onAllow={() =>
            void window.launcher.walkthroughAllow().catch(walkFailed)
          }
          onRefresh={refreshState}
        />
      ) : (
        <>
          <label className="flex h-launcher-header shrink-0 items-center gap-3 px-4">
            <Search
              size={22}
              className="shrink-0 text-launcher-ink opacity-40"
            />
            {toolFirst && !attached && (
              <ToolChip
                tool={toolFirst.item}
                toolId={toolFirst.toolId}
                onBack={() => {
                  leaveTool();
                  inputRef.current?.focus();
                }}
              />
            )}
            {attached && (
              <HeldChip
                held={attached}
                adding={adding}
                onAdd={toggleAdding}
                onPreview={previewAttached}
                onRelease={() => {
                  letGo();
                  inputRef.current?.focus();
                }}
              />
            )}
            <input
              ref={inputRef}
              autoFocus
              aria-label="Search Offlane"
              role="combobox"
              aria-expanded={rows.length > 0}
              aria-controls={RESULTS_ID}
              aria-activedescendant={
                rows.length > 0 ? resultId(selected) : undefined
              }
              placeholder={
                adding
                  ? 'Search for files to add…'
                  : toolFirst
                    ? 'Which file?'
                    : attached
                      ? 'What do you want to do?'
                      : 'Search, or drop a file…'
              }
              value={query}
              onChange={(event) => {
                // The start of the query's trace, when it is on.
                launcherTrace().keyIn(eventAt(event.timeStamp));
                waitingEnter.current = null;
                setChoosing(null);
                lastEdit.current = Date.now();
                recall.current = null;
                setQuery(event.target.value);
                setSelectedId(null);
                setTicks(NO_TICKS);
              }}
              onPaste={(event) => {
                // Anything into an empty field is main's to look at: files,
                // a picture, a link. With text in it, ⌘V is the field's own.
                if (query) return;
                event.preventDefault();
                void pasteThings(
                  fieldText(event.clipboardData.getData('text/plain')),
                );
              }}
              onKeyDown={(event) => {
                // Keys that build a character in an input method (Japanese,
                // Chinese) belong to it, not to the list.
                if (event.nativeEvent.isComposing) return;
                // Any key ends the place kept after a re-rank: the arrows
                // move on from the row it is on, as they did before.
                keepPlaceNoMore();
                // The view that asks for access to files: ↵ and Esc press
                // the buttons that say so, and ⇥ goes to the buttons.
                if (accessView) {
                  const choice = accessKeyChoice(accessView, event.key);
                  if (choice) {
                    event.preventDefault();
                    if (!event.repeat) void chooseAccess(choice);
                    return;
                  }
                  if (event.key === 'Tab' && !event.shiftKey) {
                    event.preventDefault();
                    accessButtons.current
                      ?.querySelector<HTMLElement>('button')
                      ?.focus();
                    return;
                  }
                }
                if (!pressed.current) {
                  // What is selected stays selected, whichever key it is.
                  pressed.current = true;
                  setSelectedId((current) => current ?? selectedItem.current);
                }
                const move = moveFor(event, moveKeys);
                const step = lineStep(move);
                // Any key but ↑ and ↓ leaves the search recalled as it is.
                if (event.key !== 'ArrowUp' && event.key !== 'ArrowDown') {
                  recall.current = null;
                }
                const recalled =
                  step !== 0 &&
                  (recall.current !== null ||
                    (step < 0 &&
                      startsRecall({
                        query,
                        selected,
                        cards: jobs.length > 0 || walkAt === 'card',
                        busy: !!attached || !!toolFirst || !!view,
                      })))
                    ? recallStep(past, recall.current, step < 0 ? -1 : 1)
                    : null;
                const item = rows[selected];
                /** The row that copies the files held. */
                const copyRow = attached?.rows.find(
                  (row) => row.file === 'copy-file',
                );
                // ⌘C with text selected is the field's own.
                const keyed =
                  event.key === 'c' && event.metaKey && textSelected(event)
                    ? null
                    : keyedAction(event, item);
                const commandOnly =
                  event.metaKey && !event.ctrlKey && !event.altKey;
                // Where ← or → moves the selected row's dial, if they do.
                const dialMoved = view
                  ? null
                  : dialKey(
                      event,
                      {
                        length: event.currentTarget.value.length,
                        selectionStart: event.currentTarget.selectionStart ?? 0,
                        selectionEnd: event.currentTarget.selectionEnd ?? 0,
                      },
                      item,
                      dialHold,
                      query,
                    );
                if (
                  step < 0 &&
                  selected === 0 &&
                  ((walkAt === 'card' && focusWalkCard()) ||
                    (jobs.length > 0 && focusJobs()))
                ) {
                  // Up from the first row: to the walkthrough's buttons, or
                  // the jobs'.
                  event.preventDefault();
                } else if (recalled) {
                  // ↑ in the empty field: what was searched before; ↓ back.
                  event.preventDefault();
                  recall.current = recalled.at;
                  setQuery(recalled.text);
                  setSelectedId(null);
                } else if (step !== 0) {
                  event.preventDefault();
                  const count = rows.length;
                  if (count > 0) select((selected + step + count) % count);
                } else if (move) {
                  // The page keys: a page of rows, stopping at the ends.
                  event.preventDefault();
                  if (rows.length > 0)
                    select(movedIndex(move, selected, rows.length));
                } else if (dialMoved) {
                  // ← and → move the selected row's dial, when nothing
                  // after the phrase could need the caret.
                  event.preventDefault();
                  setDialHold(dialMoved);
                } else if (
                  (event.key === 'ArrowDown' || event.key === 'ArrowUp') &&
                  event.shiftKey &&
                  !event.metaKey &&
                  !event.altKey &&
                  !event.ctrlKey &&
                  rows.some(tickable)
                ) {
                  // ⇧↓, ⇧↑: choose several files, to hold together.
                  event.preventDefault();
                  const moved = extendTicks(
                    ticks,
                    rows,
                    selected,
                    event.key === 'ArrowDown' ? 1 : -1,
                  );
                  setTicks(moved.ticks);
                  select(moved.active);
                } else if (event.key === 'Tab') {
                  // ⇥ fills in what a quicklink takes, holds a file, or goes
                  // to the job cards; ⇧⇥ lets go. The keys stay here.
                  event.preventDefault();
                  if (event.repeat) return;
                  const chosen = tickedInOrder(ticks, rows);
                  const action = tabStep({
                    shift: event.shiftKey,
                    item,
                    held: attached !== null && !adding,
                    jobs: jobs.length > 0,
                    ticked: chosen.length,
                    toolFirst: toolFirst !== null,
                    takesFiles:
                      item?.source === 'tool' &&
                      toolKindsOf(item.id.replace(/^tool:/, '')).length > 0,
                  });
                  if (action === 'fill' && item) run(item, 'fill');
                  else if (action === 'tool-first' && item) pickTool(item);
                  else if (action === 'leave-tool') leaveTool();
                  // For a tool picked first: held, and what it offers listed.
                  else if (action === 'hold' && toolFirst)
                    pickForTool(
                      chosen.length > 0 ? chosen : item ? [item] : [],
                      'show',
                    );
                  else if (action === 'hold' && chosen.length > 0)
                    holdRows(chosen);
                  else if (action === 'hold' && item) holdRows([item]);
                  else if (action === 'jobs') focusJobs();
                  else if (action === 'let-go') letGoBack();
                } else if (
                  event.key === 'ArrowRight' &&
                  !event.metaKey &&
                  !event.altKey &&
                  !event.shiftKey &&
                  !event.ctrlKey &&
                  holdsFile(item) &&
                  event.currentTarget.selectionStart === query.length &&
                  event.currentTarget.selectionEnd === query.length
                ) {
                  // → at the end of the text holds a file, as ⇥ does.
                  event.preventDefault();
                  if (item && !event.repeat) {
                    if (toolFirst) pickForTool([item], 'show');
                    else holdRows([item]);
                  }
                } else if (
                  commandOnly &&
                  !event.shiftKey &&
                  event.key === 'c' &&
                  !textSelected(event) &&
                  (keyed === 'copy-file' || copyRow)
                ) {
                  // ⌘C copies the file, or the files held, to paste elsewhere.
                  event.preventDefault();
                  if (event.repeat) return;
                  const chosen = tickedInOrder(ticks, rows).length;
                  if (chosen > 1) {
                    setToast(`Press ⇥ to hold the ${chosen} files first`);
                  } else if (keyed === 'copy-file') run(item, keyed);
                  else if (copyRow) run(heldItem(copyRow), 'do');
                } else if (keyed) {
                  // ⌘⇧P pins a copy, ⌃X deletes one.
                  event.preventDefault();
                  if (!event.repeat) run(item, keyed);
                } else if (isKey(event, 'add-files')) {
                  // ⌘⇧O: search for files to add to what is held.
                  event.preventDefault();
                  if (attached?.what === 'files') toggleAdding();
                } else if (isKey(event, 'choose-files')) {
                  // ⌘O: choose files, to hold or to add.
                  event.preventDefault();
                  if (!event.repeat) void chooseFiles();
                } else if (isKey(event, 'keep-open')) {
                  // ⌘⇧L: keep it open, or no longer.
                  event.preventDefault();
                  if (!event.repeat) window.launcher.keepOpen(!keptOpen);
                } else if (
                  isKey(event, 'undo') &&
                  undoKeyIsLaunchers({
                    typed: query !== '',
                    sinceEditMs: Date.now() - lastEdit.current,
                    sinceHideMs:
                      lastHide.current === null
                        ? null
                        : Date.now() - lastHide.current,
                  })
                ) {
                  // ⌘Z with nothing typed: undoes the run that just ended;
                  // and just after hiding or disabling a row, brings it
                  // back. With text otherwise, it is the field's own.
                  event.preventDefault();
                  if (!event.repeat) undoLatest();
                } else if (isKey(event, 'cancel')) {
                  // ⌘.: cancels a run under way.
                  event.preventDefault();
                  if (!event.repeat) cancelRun();
                } else if (isKey(event, 'repeat') || reloads(event)) {
                  // ⌘R: with files held, what was done last to files of
                  // their kind; on a run that ended, its files held again
                  // to choose from. Never a reload of the page.
                  event.preventDefault();
                  if (event.repeat || reloads(event)) return;
                  if (attached && !adding) {
                    const again = repeatRow(attached);
                    if (again) run(heldItem(again), 'do');
                    else
                      setToast('Nothing has been done to files like these yet');
                  } else if (item?.actions.includes('repeat')) {
                    run(item, 'repeat');
                  }
                } else if (isKey(event, 'settings')) {
                  // ⌘,: Settings › Launcher.
                  event.preventDefault();
                  if (!event.repeat) {
                    run(launcherSettingsItem, 'run', undefined, '');
                  }
                } else if (isKey(event, 'keys')) {
                  // ⌘/: every key the launcher has, as a page.
                  event.preventDefault();
                  if (!event.repeat) {
                    setActionPanel(null);
                    views.push(KEYS_VIEW_ID, keysView(moveKeys));
                  }
                } else if (isKey(event, 'actions')) {
                  event.preventDefault();
                  toggleActionPanel();
                } else if (isKey(event, 'quick-look')) {
                  // ⌘Y: Quick Look, for a file or what is attached.
                  event.preventDefault();
                  if (attached) previewAttached();
                  else if (item?.actions.includes('quick-look'))
                    run(item, 'quick-look');
                } else if (commandOnly && rowOfKey(event.key) !== null) {
                  // ⌘1…⌘9: what ↵ does, on the Nth row, as numbered.
                  event.preventDefault();
                  if (!event.repeat) enter(rows[rowOfKey(event.key) ?? -1]);
                } else if (event.key === 'Enter') {
                  event.preventDefault();
                  // Held down, ↵ repeats: not a second press.
                  if (!item || event.repeat) return;
                  // Files for a tool picked first: held, and the tool done
                  // with them (↵) or opened to adjust (⌘↵).
                  if (toolFirst && holdsFile(item)) {
                    const ticked = tickedInOrder(ticks, rows);
                    pickForTool(
                      ticked.length > 0 ? ticked : [item],
                      event.metaKey ? 'adjust' : 'do',
                    );
                    return;
                  }
                  // What is typed is still being read as a setting: done
                  // once it is, so ↵ does what was typed.
                  if (typedPending) {
                    waitingEnter.current = { query, meta: event.metaKey };
                    return;
                  }
                  // Several chosen: they are held with ⇥, not opened.
                  const chosen = tickedInOrder(ticks, rows).length;
                  if (chosen > 1) {
                    setToast(`Press ⇥ to hold the ${chosen} files`);
                    return;
                  }
                  if (!event.metaKey) enter(item);
                  else {
                    // ⌘↵: the item's secondary action, if it has one.
                    const secondary = secondaryOf(item);
                    if (secondary) run(item, secondary);
                  }
                } else if (
                  event.key === 'Backspace' &&
                  toolFirst &&
                  !attached &&
                  !query
                ) {
                  // Back from the tool picked first. Not when held down to
                  // clear the text.
                  event.preventDefault();
                  const step = backspaceStep({
                    text: query,
                    held: false,
                    repeat: event.repeat,
                    toolFirst: true,
                  });
                  if (step === 'leave-tool') leaveTool();
                } else if (
                  event.key === 'Backspace' &&
                  attached &&
                  !adding &&
                  !query
                ) {
                  // Takes off the file added last. Not when held down to
                  // clear the text.
                  event.preventDefault();
                  const step = backspaceStep({
                    text: query,
                    held: true,
                    repeat: event.repeat,
                  });
                  if (step === 'drop-last') letGo(true);
                } else if (event.key === 'Escape') {
                  // Esc steps back: the action panel first (handled there),
                  // then the text, what is held, the launcher itself.
                  event.preventDefault();
                  const step = escapeStep({
                    panel: false,
                    view: false,
                    inJobs: false,
                    text: query,
                    held: attached !== null,
                    adding,
                    toolFirst: toolFirst !== null && !attached,
                    key: escapeKey,
                  });
                  if (step === 'clear-text') {
                    setQuery('');
                    setChoosing(null);
                    setSelectedId(null);
                    setTicks(NO_TICKS);
                  } else if (step === 'stop-adding') toggleAdding();
                  else if (step === 'leave-tool') leaveTool();
                  else if (step === 'let-go') letGo();
                  else if (step === 'hide') void window.launcher.hide();
                }
              }}
              className="min-w-0 flex-1 bg-transparent text-launcher-large font-medium text-launcher-ink caret-launcher-ink outline-none select-text placeholder:text-launcher-faint"
            />
            {keptOpen && (
              <button
                type="button"
                aria-label="Keep Launcher Open"
                aria-pressed
                aria-keyshortcuts="Meta+Shift+L"
                title="Kept Open (⌘⇧L)"
                // The cursor stays in the search field.
                onMouseDown={(event) => event.preventDefault()}
                onClick={(event) => {
                  event.preventDefault();
                  window.launcher.keepOpen(false);
                  inputRef.current?.focus();
                }}
                className="flex size-launcher-chip shrink-0 items-center justify-center rounded-launcher-chip-css squircle border border-launcher-line bg-launcher-line text-launcher-ink"
              >
                <MapPin size={14} />
              </button>
            )}
          </label>
          <JobCards
            jobs={jobs}
            focusId={focusJob}
            inputRef={inputRef}
            onAction={(id, action) => void jobAction(id, action)}
            onUndo={undoLatest}
          />
          {walkthrough && walkAt === 'card' && (
            <WalkCard
              walkthrough={walkthrough}
              inputRef={inputRef}
              onNext={() => walkNext(walkthrough.step)}
              onSkip={walkSkip}
              onAbove={() => jobs.length > 0 && focusJobs()}
            />
          )}
          {/* What the core says of what is listed, above it, so it is seen
          with a full list. */}
          {!slim && (
            <ListNotes
              notes={[
                filesNote,
                typedNow?.note,
                !adding ? attached?.note : undefined,
              ].filter((note): note is string => !!note)}
            />
          )}
          {/* The list runs on under the bar, fading out; a selected row always
          stops clear of it. Slim, there is neither list nor bar. */}
          <div
            ref={listRef}
            hidden={slim}
            // While it keeps its place after a re-rank, where the person
            // scrolls it to is the place kept; and the browser mustn't
            // scroll it to follow a row that moved.
            onScroll={
              holding
                ? (event) => {
                    heldTop.current = event.currentTarget.scrollTop;
                  }
                : undefined
            }
            className={`min-h-0 flex-1 scroll-pb-14 overflow-y-auto overscroll-none mask-b-from-85% pb-14 ${holding ? '[overflow-anchor:none]' : ''} ${dragging && dropItems.length === 0 ? 'opacity-40' : coreAway ? 'opacity-50' : ''}`}
          >
            {accessView && dropItems.length === 0 && (
              <FileAccess
                view={accessView}
                buttonsRef={accessButtons}
                onChoose={(choice) => void chooseAccess(choice)}
                onLeave={() => {
                  const leave = accessView.buttons.at(-1)?.choice;
                  if (leave) void chooseAccess(leave);
                }}
              />
            )}
            {preparingNow && <PreparingRow row={preparingNow} />}
            <ResultList
              sections={
                dropItems.length > 0
                  ? [{ heading: 'Drop on a Tool', items: dropItems }]
                  : sections
              }
              selected={
                dropItems.length > 0
                  ? dropItems.findIndex(({ id }) => id === dragging?.itemId)
                  : selected
              }
              numbered
              numbers={numbers && !actionPanel}
              aliases={learnt.aliases}
              ticks={ticks}
              onSelect={select}
              onToggle={(item) => setTicks((now) => toggleTick(now, item))}
              onRun={(item) => run(item)}
              follow={!holding}
              dialOf={(item) => dialFace(item, dialHold, query)}
              onDial={(item, index, at) => {
                select(index);
                setDialHold({ query, itemId: item.id, at });
              }}
            />
            {toolFirst && !attached && !searching && rows.length === 0 && (
              <p className="pt-3 pb-6 text-center text-launcher-body font-medium text-launcher-soft">
                Type part of a file’s name
              </p>
            )}
            {searching &&
              rows.length === 0 &&
              !accessView &&
              ((attached && !adding) || (files.done && !files.note)) && (
                <p className="pt-3 pb-6 text-center text-launcher-body font-medium text-launcher-soft">
                  {attached && !adding
                    ? nothingMatches(query, attached)
                    : emptyLine(query, clipboardOn)}
                </p>
              )}
          </div>
          {/* Said to VoiceOver as what is held changes. */}
          <p aria-live="polite" className="sr-only">
            {attached ? heldAnnouncement(attached) : ''}
          </p>
          {/* Where a drag says what dropping does. */}
          {!dragging && !slim && (
            <Footer
              item={rows[selected]}
              command={footerCommand(rows[selected], dialHold, query)}
              toast={coreAway ?? toast}
              frontApp={frontApp}
              ticked={tickedInOrder(ticks, rows).length}
              details={attached?.details ?? runningSummary(jobs) ?? undefined}
              enterTitle={
                enterHolds(rows[selected], returnOnFile)
                  ? SHOW_ACTIONS
                  : undefined
              }
              repeat={
                attached && !adding && repeatRow(attached)
                  ? repeatHint(repeatRow(attached)!)
                  : undefined
              }
              forTool={
                toolFirst && !attached
                  ? toolFirstVerb(
                      toolLaunches.get(toolFirst.toolId)?.action,
                      (toolLaunches.get(toolFirst.toolId)?.choices?.length ??
                        0) > 0,
                    )
                  : undefined
              }
            />
          )}
        </>
      )}
      {dragging && (
        <div
          role="status"
          className="pointer-events-none absolute inset-0 z-50 flex items-end justify-center rounded-launcher-panel-css squircle border-2 border-brand pb-3"
        >
          <span className="flex h-launcher-bar items-center rounded-launcher-pill-css squircle bg-brand px-4 text-launcher-small font-medium text-launcher-ink">
            {dropNote}
          </span>
        </div>
      )}
      {actionPanel && (
        <ActionPanel
          title={actionPanel.item.title}
          moveKeys={moveKeys}
          actions={actionPanel.actions}
          confirming={confirming}
          onRun={(action) =>
            run(
              actionPanel.item,
              action.id,
              action.toolId,
              undefined,
              action.choice,
              action.index,
            )
          }
          onClose={() => {
            setActionPanel(null);
            setConfirming(null);
            inputRef.current?.focus();
          }}
        />
      )}
      {asking && (
        <ConfirmDialog
          question={asking.question}
          confirm={asking.item.id === DELETE_ALL_ID ? 'Delete All' : 'Delete'}
          onConfirm={() => {
            setAsking(null);
            run(asking.item, asking.action);
          }}
          onCancel={() => {
            setAsking(null);
            // Main drops the question too, so a later delete asks again.
            run(asking.item, 'dismiss');
            inputRef.current?.focus();
          }}
        />
      )}
    </div>
  );
}

/** Actions asked for twice from the ⌘K panel, which stays open for that. */
const ASKS_TWICE: readonly ActionId[] = [
  'trash',
  'delete',
  'delete-all-clips',
  'delete-snippet',
];

/** The actions an item offers, of all there are, in its own order within
 *  the panel's groups. */
const offered = (
  item: LauncherItem,
  all: readonly ActionDescriptor[],
): ActionDescriptor[] =>
  orderActions(
    item.actions.flatMap((id, index) => {
      const action = all.find((one) => one.id === id);
      if (!action) return [];
      return [{ ...action, shortcut: index === 0 ? '↵' : undefined }];
    }),
  );
