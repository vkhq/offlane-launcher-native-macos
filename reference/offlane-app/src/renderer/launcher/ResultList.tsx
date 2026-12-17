import { useMemo, useRef } from 'react';

import type { FileKind } from 'offlane-core/shared/fileKinds';
import type {
  CalcCard,
  CalcSpan,
  CalcSpanKind,
} from 'offlane-core/shared/launcher/calc/highlight';
import { CALC_ANSWER_ID } from 'offlane-core/shared/launcher/calc/types';
import {
  cardLabel,
  cardOf,
  type CardTextSize,
  cardTextSize,
  spansOf,
} from '../../shared/launcher/calcSpans';
import {
  CLIP_LABELS,
  type ClipKind,
} from 'offlane-core/shared/launcher/clipboard';
import { rowShortcut } from '../../shared/launcher/commandHold';
import {
  DIAL_HINT,
  type DialFace,
  dialLabel,
} from '../../shared/launcher/dialRow';
import type { CommandId } from 'offlane-core/shared/launcher/commands';
import {
  CAPTURES_COMMAND,
  keptRowOf,
  keptRowSpoken,
} from '../../shared/capture/keptList';
import { SEARCH_FILES_ID } from 'offlane-core/shared/launcher/fallbacks';
import { dragsOut } from '../../shared/launcher/escape';
import { FINDER_REFUSED_ID } from 'offlane-core/shared/launcher/finder';
import {
  heldAgainOf,
  heldFileOf,
  heldInsideOf,
  heldRecipeOf,
  heldToolOf,
} from 'offlane-core/shared/launcher/held';
import { PASTE_COPIED_ID } from 'offlane-core/shared/launcher/pasteRow';
import { AUTOMATION_REFUSED_ID } from 'offlane-core/shared/launcher/systemCommands';
import { isQuicklinkIcon } from 'offlane-core/shared/launcher/quicklinkIcons';
import {
  ariaSelected,
  tickable,
  type Ticks,
} from '../../shared/launcher/multiSelect';
import { keepsKeysOnPress, rowPress } from '../../shared/launcher/rowPress';
import { type Swatch, swatchOf } from '../../shared/launcher/swatch';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';
import { COPIED_LINK_ID } from 'offlane-core/shared/launcher/urls';
import {
  type AppIcon,
  Check,
  File,
  FileImage,
  FilePdf,
  FileText,
  Film,
  Music,
} from '../components/icons';
import { toolEntries } from './providers/tools';
import { HOVER_TINT, usePointerTint } from './usePointerTint';
import {
  commandArt,
  fallbackArt,
  fileArt,
  folderArt,
  heldFileArt,
  otherArt,
  phraseArtOf,
  projectArt,
  reminderArt,
  type RowArt,
  type TileName,
  toolArt,
} from './rowArt';
import { keptArt } from './captureArt';
import { LineIcon, RowIcon } from './RowIcon';
import { focusedElement, giveKeysBack } from './rowKeys';
import { useIcons } from './useIcons';
import { quicklinkIcons } from './views/form/parts';

/** The id of a result's row, for the input's aria-activedescendant. */
export const resultId = (index: number) => `launcher-result-${index}`;

export const RESULTS_ID = 'launcher-results';

/** A file's icon, by its kind. */
export const fileIcons: Record<FileKind, AppIcon> = {
  video: Film,
  audio: Music,
  image: FileImage,
  pdf: FilePdf,
  document: FileText,
  file: File,
};

/** A file's row, or an output's: its name counts more than its folder,
 *  which gives way to it. */
const isFile = (item: LauncherItem) =>
  item.source === 'file' || item.source === 'output';

/** Whether a row's title stays in view and what follows it is cut instead:
 *  a file's name, a calculation, and a run that ended, whose note can be a
 *  whole sentence. */
const keepsTitle = (item: LauncherItem) =>
  isFile(item) || item.source === 'calc' || item.source === 'run';

/** Whether a row's kind is left out of what is read aloud: a run that worked
 *  is under Just Finished already, so "Result" says nothing more, while
 *  "Failed" is still read. */
const kindUnread = (item: LauncherItem) =>
  item.source === 'run' && item.actions.includes('reveal');

/** The picture of a row, or the line icon the person chose for it. */
type Look = RowArt | { Icon: AppIcon; tile: TileName };

/** A quicklink's or script's own icon, or else its kind's picture. */
const chosen = (symbol: string | undefined, art: RowArt): Look =>
  isQuicklinkIcon(symbol) && symbol !== 'link'
    ? { Icon: quicklinkIcons[symbol], tile: art.tile }
    : art;

function lookOf(item: LauncherItem): Look {
  switch (item.source) {
    case 'command':
      // The list of captures is the app's own command, not the core's.
      return item.id === CAPTURES_COMMAND.id
        ? keptArt.list
        : commandArt[item.id as CommandId];
    case 'quicklink':
      return chosen(item.symbol, otherArt.quicklink);
    case 'library':
      return chosen(item.symbol, otherArt.library);
    case 'script':
      return chosen(item.symbol, otherArt.script);
    case 'timer':
      return otherArt.timer;
    case 'new-timer':
      return otherArt.newTimer;
    case 'calc':
      return otherArt.calc;
    case 'phrase':
      return phraseArtOf(item.id);
    // A process in one of those commands' lists: a command in a terminal,
    // an app, or what keeps the Mac awake.
    case 'process':
      return otherArt.phrase;
    // One of the person's recipes: its steps, run as one.
    case 'recipe':
      return otherArt.recipe;
    case 'clip':
      return clipArt[item.clip ?? 'text'];
    case 'snippet':
      return otherArt.snippet;
    // A translation, and two languages saved as a command: Translate's.
    case 'translation':
    case 'translate-pair':
      return otherArt.translation;
    // A cell of Character Finder's grid, or of Screenshot Finder's, should
    // one be drawn as a row: its finder's picture.
    case 'character':
      return otherArt.character;
    // A row of the list of captures: a picture's own shows in its place,
    // once it comes.
    case 'capture': {
      const kept = keptRowOf(item.id);
      if (kept === 'all') return keptArt.deleteAll;
      return kept !== null && !item.icon ? keptArt.recording : otherArt.capture;
    }
    // A menu item of the app in front, a window that is open (whose app's
    // icon shows where the launcher knows it), a layout or window command
    // of the person's own, and a journey's travel time.
    case 'menu':
      return otherArt.menu;
    case 'window':
      return otherArt.window;
    case 'window-layout':
      return otherArt.windowLayout;
    case 'travel':
      return otherArt.travel;
    // A page of Pad's.
    case 'pad':
      return otherArt.pad;
    // What Copy Text from Screen found, a QR code made, and a way to
    // reshape copied text: each as the command it came from.
    case 'screen-code':
      return commandArt['command:copy-screen-text'];
    case 'qr-code':
      return commandArt['command:show-qr-code'];
    case 'reshape':
      return commandArt['command:reshape-text'];
    case 'setting':
      return otherArt.setting;
    case 'fallback':
      return fallbackArt[item.id] ?? otherArt.web;
    // A first-run hint: quiet.
    case 'hint':
      return otherArt.hint;
    case 'quick-add':
      return commandArt['command:quick-add'];
    case 'said':
      return commandArt['command:search-recordings'];
    case 'project':
      return projectArt;
    // Today's and the agenda's rows: a reminder, or an event.
    case 'agenda':
      return item.actions.includes('tick-off') ||
        item.actions.includes('allow-reminders')
        ? reminderArt
        : commandArt['command:agenda'];
    // A run that ended lately: how it ended.
    case 'run':
      return item.actions.includes('change-settings') &&
        !item.actions.includes('reveal')
        ? otherArt.failed
        : otherArt.done;
    case 'file':
    case 'output':
      return item.folder ? folderArt : fileArt[item.kind ?? 'file'];
    case 'held': {
      const file = heldFileOf(item.id);
      if (file) return heldFileArt[file];
      // Two runs done again, one after the other.
      if (heldAgainOf(item.id)) return otherArt.again;
      // One of the person's recipes that takes them all.
      if (heldRecipeOf(item.id) !== null) return otherArt.recipe;
      // What is inside a folder held: as a file of that kind, or a folder.
      const inside = heldInsideOf(item.id);
      if (inside) return inside === 'all' ? folderArt : fileArt[inside];
      break;
    }
  }
  if (item.id === COPIED_LINK_ID) return toolArt['download-video'];
  if (item.id === PASTE_COPIED_ID) return otherArt.paste;
  if (item.id === AUTOMATION_REFUSED_ID) return otherArt.setting;
  if (item.id === FINDER_REFUSED_ID) return otherArt.folder;
  // A tool, or one offered for what is held.
  const toolId = item.source === 'held' ? heldToolOf(item.id) : null;
  const id = toolId ?? item.id.replace(/^tool:/, '');
  return (
    toolArt[id] ?? {
      Icon: toolIcon(id) ?? File,
      tile: 'system',
    }
  );
}

/** A tool's line icon, by its id: for where there is no tile. */
export const toolIcon = (toolId: string): AppIcon | undefined =>
  toolEntries.get(`tool:${toolId}`)?.manifest.icon;

/** What a row's item is, shown at its right edge. */
const kindLabel: Record<LauncherItem['source'], string> = {
  tool: 'Tool',
  command: 'Command',
  app: 'Application',
  file: 'File',
  output: 'Output',
  setting: 'System Setting',
  fallback: 'Quicklink',
  context: '',
  calc: 'Calculation',
  quicklink: 'Quicklink',
  library: 'Quicklink',
  timer: 'Timer',
  'new-timer': 'Timer',
  clip: 'Text',
  snippet: 'Snippet',
  script: 'Script',
  held: 'Tool',
  run: 'Result',
  hint: 'Tip',
  translation: 'Translation',
  'translate-pair': 'Command',
  character: 'Character',
  capture: 'Screenshot',
  menu: 'Menu Item',
  window: 'Window',
  // A layout saved, or a window command of the person's own: each is run.
  'window-layout': 'Command',
  travel: 'Travel Time',
  pad: 'Pad Page',
  // What Copy Text from Screen found, a QR code made, and copied text
  // reshaped.
  'screen-code': 'Found on Screen',
  'qr-code': 'QR Code',
  reshape: 'Reshape',
  // A row offered for a phrase that names one of the Mac's commands.
  phrase: 'Command',
  process: 'Process',
  recipe: 'Recipe',
  // A typed line about to become a reminder, an event or a note; and a
  // moment of a recording something was said at.
  'quick-add': 'Quick Add',
  said: 'Recording',
  project: 'Project',
  agenda: 'Today',
};

/** A copy's picture, by its kind; a picture and a colour show themselves. */
const clipArt: Record<ClipKind, RowArt> = {
  text: otherArt.text,
  link: otherArt.link,
  colour: otherArt.text,
  image: otherArt.image,
};

/** A copied picture's thumbnail, or a colour's swatch, in a row's tile. */
export function ClipSample({
  item,
  className,
}: {
  item: LauncherItem;
  className: string;
}) {
  const { image, colour } = item.detail ?? {};
  if (image) {
    return (
      <img
        src={image}
        alt=""
        draggable={false}
        className={`${className} object-cover`}
      />
    );
  }
  if (!colour) return null;
  // As SVG's fill: the colour is the copy's own, checked in main.
  return (
    <svg viewBox="0 0 1 1" aria-hidden className={className}>
      <rect width="1" height="1" fill={colour} />
    </svg>
  );
}

/**
 * A calculation's colour in its row's tile, in place of the calculator's
 * picture. A contrast shows the text's colour as a dot on its ground, a
 * quarter of the tile in radius: the less the two differ, the less of the
 * dot is seen. Not announced: the row's title already says the colour, or
 * the ratio, in words.
 */
function CalcSwatch({ swatch }: { swatch: Swatch }) {
  // As SVG's fills: each is a colour, checked by swatchOf.
  return (
    <svg
      viewBox="0 0 4 4"
      aria-hidden
      className="size-launcher-tile shrink-0 overflow-hidden rounded-launcher-tile-css squircle border border-launcher-line"
    >
      <rect width="4" height="4" fill={swatch.ground} />
      {swatch.text && <circle cx="2" cy="2" r="1" fill={swatch.text} />}
    </svg>
  );
}

/** The colour of each kind of part. A number and plain text keep their
 *  line's own; a word that joins an amount to what it is given in is
 *  dimmed. */
const SPAN_COLOURS: Record<CalcSpanKind, string> = {
  number: '',
  text: '',
  unit: 'text-launcher-calc-unit',
  operator: 'text-launcher-calc-operator',
  connector: 'text-launcher-soft',
};

/** The colour of each kind of part in a card. Its line is read as one,
 *  amounts and units in the ink colour, and only the word that joins them
 *  is dimmed; operators keep theirs, so that a sum still reads at a
 *  glance. */
const CARD_SPAN_COLOURS: Record<CalcSpanKind, string> = {
  ...SPAN_COLOURS,
  unit: '',
};

/** Parts drawn in their colours, in the order they come. */
const coloured = (
  spans: readonly CalcSpan[],
  colours: Record<CalcSpanKind, string> = SPAN_COLOURS,
) =>
  // A line's parts never change places: where each is names it.
  spans.map(({ text, kind }, index) =>
    colours[kind] ? (
      <span key={index} className={colours[kind]}>
        {text}
      </span>
    ) : (
      text
    ),
  );

/**
 * A row's line: a calculation's with its units and operators coloured, any
 * other as it is. The colours add nothing that isn't in the words, so the
 * line reads the same aloud, and the parts leave no gaps in it.
 */
function CalcLine({ line, parts }: { line: string; parts: unknown }) {
  const spans = spansOf(line, parts);
  return spans ? coloured(spans) : line;
}

/** A half of a card's text at each size it is drawn at. */
const CARD_TEXT: Record<CardTextSize, string> = {
  large: 'text-launcher-calc-card',
  middle: 'text-launcher-calc-card-middle',
  least: 'text-launcher-calc-card-least',
};

/**
 * A half of a calculation's card: what was worked out, or the answer, in
 * the ink colour, and under it a pill that names its unit in full. Long
 * text is drawn smaller, then ends with "…", the whole of it in its
 * tooltip. Where the other half
 * has a pill and this one hasn't, the room is kept, so that both lines of
 * text stay level.
 */
function CardHalf({
  spans,
  name,
  pills,
}: {
  spans: CalcSpan[];
  name: string | undefined;
  pills: boolean;
}) {
  const text = spans.map((span) => span.text).join('');
  return (
    <span className="flex min-w-0 flex-1 basis-0 flex-col items-center justify-center gap-2">
      <span
        title={text}
        className={`max-w-full truncate font-semibold text-launcher-ink ${CARD_TEXT[cardTextSize(spans)]}`}
      >
        {coloured(spans, CARD_SPAN_COLOURS)}
      </span>
      {pills && (
        <span
          className={`flex h-launcher-calc-name max-w-full items-center rounded-launcher-pill-css squircle bg-launcher-field px-2 text-launcher-caption font-medium text-launcher-soft ${name ? '' : 'invisible'}`}
        >
          <span className="truncate">{name}</span>
        </span>
      )}
    </span>
  );
}

/**
 * A calculation drawn as a card, which is its whole row: what was worked
 * out on the left, the answer on the right, and between them a line with an
 * arrow in a circle at its middle. The row it is in is read as one, by its
 * label, so nothing in here is read on its own.
 */
function CalcCardView({ card }: { card: CalcCard }) {
  const pills = Boolean(card.leftName || card.rightName);
  return (
    <>
      <CardHalf spans={card.left} name={card.leftName} pills={pills} />
      <span className="flex shrink-0 flex-col items-center px-4">
        <span className="w-px flex-1 bg-launcher-line" />
        <span className="flex size-launcher-calc-arrow shrink-0 items-center justify-center rounded-launcher-pill-css squircle border border-launcher-line text-launcher-small text-launcher-soft">
          →
        </span>
        <span className="w-px flex-1 bg-launcher-line" />
      </span>
      <CardHalf spans={card.right} name={card.rightName} pills={pills} />
    </>
  );
}

/**
 * A row drawn as a dial, which is its whole row: the stop chosen large at
 * the left and its note at the right, and under them the scale, one cell
 * for each stop, with the line filled in the brand colour up to the knob at
 * the stop chosen, and the stop's label under it. A label pressed chooses
 * its stop. The row is read as one, by its label, so nothing in here is
 * read on its own.
 */
function DialCard({
  face,
  onStop,
}: {
  face: DialFace;
  onStop: (at: number) => void;
}) {
  const last = face.stops.length - 1;
  return (
    <>
      <span className="flex items-baseline justify-between gap-3">
        <span className="truncate text-launcher-dial font-semibold text-launcher-ink">
          {face.stop.title}
        </span>
        <span className="shrink-0 text-launcher-soft">{face.stop.note}</span>
      </span>
      <span aria-hidden className="mt-3 flex">
        {face.stops.map((stop, at) => (
          <span
            key={at}
            className="flex min-w-0 flex-1 flex-col items-center gap-1.5"
            onMouseDown={(event) => {
              // The keys stay in the search field.
              event.preventDefault();
            }}
            onClick={(event) => {
              // Chooses this stop; it doesn't run the row.
              event.stopPropagation();
              onStop(at);
            }}
          >
            <span className="relative flex h-launcher-dial-knob w-full items-center">
              <span
                className={`h-launcher-dial-track flex-1 transition-colors ${
                  at === 0
                    ? 'invisible'
                    : at <= face.at
                      ? 'bg-brand'
                      : 'bg-launcher-line'
                }`}
              />
              <span
                className={`h-launcher-dial-track flex-1 transition-colors ${
                  at === last
                    ? 'invisible'
                    : at < face.at
                      ? 'bg-brand'
                      : 'bg-launcher-line'
                }`}
              />
              {at === face.at && (
                <span className="absolute inset-0 flex items-center justify-center">
                  <span className="size-launcher-dial-knob rounded-launcher-pill-css squircle bg-launcher-ink" />
                </span>
              )}
            </span>
            <span
              className={`max-w-full truncate text-launcher-caption ${
                at === face.at ? 'text-launcher-ink' : 'text-launcher-soft'
              }`}
            >
              {stop.label}
            </span>
          </span>
        ))}
      </span>
    </>
  );
}

/** The alias a row goes by: one the person gave it, or its own (a
 *  snippet's keyword). */
const aliasOf = (
  item: LauncherItem,
  aliases: Readonly<Record<string, string>> | undefined,
) => aliases?.[item.id] ?? item.alias;

function labelOf(item: LauncherItem): string {
  // Some say what they are themselves: "Setting", or nothing at all.
  if (item.label !== undefined) return item.label;
  if (item.source === 'clip') return CLIP_LABELS[item.clip ?? 'text'];
  if (item.folder) return 'Folder';
  if (item.id === COPIED_LINK_ID) return 'Copied Link';
  if (item.id === SEARCH_FILES_ID) return 'Command';
  if (item.source === 'held') {
    const file = heldFileOf(item.id);
    if (file) return file.endsWith('-link') ? 'Link' : 'File';
    if (heldInsideOf(item.id)) return 'Folder';
    if (heldAgainOf(item.id)) return 'Run';
    // In words, not colour alone: what ↵ does with it.
    if (item.does) return item.does === 'run' ? 'Run' : 'Opens';
  }
  if (item.id === PASTE_COPIED_ID) return 'Clipboard';
  // In words, not colour alone: whether it worked.
  if (item.source === 'run') {
    return item.actions.includes('reveal') ? 'Result' : 'Failed';
  }
  return kindLabel[item.source];
}

/** A group of rows under a heading; one with no rows isn't shown. */
export interface ResultSection {
  heading: string;
  items: LauncherItem[];
}

type ResultListProps = {
  sections: ResultSection[];
  /** Which row, counted across all sections. */
  selected: number;
  onSelect: (index: number) => void;
  /** The short names the person gave items, by id. */
  aliases?: Readonly<Record<string, string>>;
  /** Runs a row's item: a double click on it, as ↵ does. */
  onRun: (item: LauncherItem) => void;
  /** ⌘1…⌘9 run the first nine rows here. */
  numbered?: boolean;
  /** They show those keys, in place of what kind each row is (⌘ held). */
  numbers?: boolean;
  /** File rows chosen together, each shown with a tick. */
  ticks?: Ticks;
  /** ⌘-click on a row: chooses it, or no longer. */
  onToggle?: (item: LauncherItem) => void;
  /** Whether the selected row is scrolled into view: not while the list
   *  keeps its place after a re-rank. */
  follow?: boolean;
  /** How a row with a dial shows it now; null draws it as a plain row. */
  dialOf?: (item: LauncherItem) => DialFace | null;
  /** A stop of a row's dial was pressed. */
  onDial?: (item: LauncherItem, index: number, at: number) => void;
};

/**
 * The rows under the search field, in sections under headings: 38px rows with the
 * item's picture on its coloured tile, its name and group, and what
 * kind of item it is at the right. A calculation the core gives a card is
 * drawn as that card, a taller row of its own; the list scrolls to the row
 * that is chosen by the row itself, so it needs no other measure of it.
 */
export function ResultList({
  sections,
  selected,
  aliases,
  onSelect,
  onRun,
  numbered = false,
  numbers = false,
  ticks,
  onToggle,
  follow = true,
  dialOf,
  onDial,
}: ResultListProps) {
  // What had the keys when a row that drags out was pressed: such a press
  // can't be cancelled, so the keys are given back after the click.
  const hadKeys = useRef<HTMLElement | null>(null);
  const all = useMemo(
    () => sections.flatMap((section) => section.items),
    [sections],
  );
  const icons = useIcons(all);
  const pointer = usePointerTint();

  if (all.length === 0) return null;
  let first = 0;
  return (
    <div
      id={RESULTS_ID}
      role="listbox"
      aria-label="Results"
      aria-multiselectable={(ticks?.ids.length ?? 0) > 0 || undefined}
      // Rows show the hover tint only once the pointer has moved over them.
      {...pointer}
      className="group/rows px-2 pb-1"
    >
      {sections.map(({ heading, items }, place) => {
        if (items.length === 0) return null;
        const start = first;
        first += items.length;
        const headingId = `${RESULTS_ID}-heading-${place}`;
        return (
          <div key={heading} role="group" aria-labelledby={headingId}>
            <p
              id={headingId}
              // It names its group; it isn't a row to choose.
              role="presentation"
              className="flex h-launcher-heading items-end px-2 pb-1.5 text-launcher-caption font-medium text-launcher-soft"
            >
              {heading}
            </p>
            {items.map((item, offset) => {
              const index = start + offset;
              const active = index === selected;
              const look = lookOf(item);
              const image = item.icon && icons.get(item.icon.key);
              // The answer to what is typed: large, what it answers small.
              const answer = item.id === CALC_ANSWER_ID;
              const shortcut = numbered ? rowShortcut(index) : null;
              const ticked = ticks?.ids.includes(item.id) ?? false;
              const swatch = swatchOf(item);
              const card = cardOf(item);
              const dial = card ? null : (dialOf?.(item) ?? null);
              return (
                <div
                  key={item.id}
                  id={resultId(index)}
                  data-item={item.id}
                  role="option"
                  aria-selected={
                    ticks ? ariaSelected(item, active, ticks) : active
                  }
                  aria-keyshortcuts={
                    shortcut ? `Meta+${shortcut.slice(1)}` : undefined
                  }
                  // Keeps the arrow-key selection on screen.
                  ref={
                    active && follow
                      ? (row) => row?.scrollIntoView({ block: 'nearest' })
                      : undefined
                  }
                  draggable={dragsOut(item) || undefined}
                  onDragStart={(event) => {
                    if (!dragsOut(item)) return;
                    // A drag of the files themselves, which main begins.
                    event.preventDefault();
                    window.launcher.dragOut(item.id);
                  }}
                  onMouseDown={(event) => {
                    // Typing goes on in the search field after a click.
                    if (keepsKeysOnPress(dragsOut(item))) {
                      event.preventDefault();
                    } else {
                      hadKeys.current = focusedElement();
                    }
                  }}
                  onClick={(event) => {
                    giveKeysBack(hadKeys);
                    // ⌘-click chooses a file, to hold several together; a
                    // click selects, and a double click runs, once.
                    const press = rowPress(
                      { count: event.detail, command: event.metaKey },
                      Boolean(onToggle) && tickable(item),
                    );
                    if (press === 'tick') onToggle?.(item);
                    else if (press === 'select') onSelect(index);
                    else if (press === 'run') onRun(item);
                  }}
                  aria-disabled={item.dimmed ? true : undefined}
                  // A card is read as one: what was worked out, its answer,
                  // and what ↵ does with it. So is a dial: its stop, and
                  // how to move it; and a capture kept, what it is, when it
                  // was taken and how large it is.
                  aria-label={
                    card
                      ? cardLabel(card)
                      : dial
                        ? dialLabel(dial)
                        : keptRowSpoken(item)
                  }
                  aria-description={
                    item.dimmed ??
                    (card && item.actions.includes('copy-result')
                      ? 'Copy Answer'
                      : dial
                        ? DIAL_HINT
                        : undefined)
                  }
                  className={`${
                    dial
                      ? `flex h-launcher-dial flex-col justify-center rounded-launcher-card-css squircle px-4 ${
                          active
                            ? 'bg-launcher-active'
                            : `bg-launcher-field ${HOVER_TINT}`
                        }`
                      : card
                        ? `flex h-launcher-calc-card items-stretch rounded-launcher-card-css squircle px-4 ${
                            active
                              ? 'bg-launcher-active'
                              : `bg-launcher-field ${HOVER_TINT}`
                          }`
                        : `flex ${answer ? 'h-launcher-answer' : 'h-launcher-row'} items-center gap-3 rounded-launcher-row-css squircle px-2 text-launcher-body font-medium ${
                            active ? 'bg-launcher-active' : HOVER_TINT
                          }`
                  } ${item.dimmed ? 'opacity-40' : ''}`}
                >
                  {card ? (
                    <CalcCardView card={card} />
                  ) : dial ? (
                    <DialCard
                      face={dial}
                      onStop={(at) => onDial?.(item, index, at)}
                    />
                  ) : (
                    <>
                      {item.icon ? (
                        // An app's own icon, drawn as it is (it has its own shape);
                        // an empty square of the same size until it comes. Bigger
                        // than a tile, as app icons have a clear margin all round.
                        <span className="-m-0.5 size-launcher-app-icon shrink-0">
                          {image && (
                            <img
                              src={image}
                              alt=""
                              draggable={false}
                              // A capture's picture is square, with a
                              // tile's corners, as it has no shape of its
                              // own.
                              className={
                                item.source === 'capture'
                                  ? 'size-full rounded-launcher-tile-css squircle'
                                  : 'size-full'
                              }
                            />
                          )}
                        </span>
                      ) : item.detail?.image || item.detail?.colour ? (
                        <ClipSample
                          item={item}
                          className="size-launcher-tile shrink-0 overflow-hidden rounded-launcher-tile-css squircle border border-launcher-line"
                        />
                      ) : swatch ? (
                        <CalcSwatch swatch={swatch} />
                      ) : ticked ? (
                        // A file chosen with others.
                        <span className="flex size-launcher-tile shrink-0 items-center justify-center rounded-launcher-tile-css squircle bg-brand">
                          <Check size={14} className="text-launcher-ink" />
                        </span>
                      ) : 'marks' in look ? (
                        <RowIcon art={look} />
                      ) : (
                        <LineIcon {...look} />
                      )}
                      <span
                        className={`truncate text-launcher-ink ${answer ? 'text-launcher-answer' : ''} ${keepsTitle(item) ? 'max-w-[70%] shrink-0' : ''}`}
                      >
                        <CalcLine line={item.title} parts={item.calc?.title} />
                      </span>
                      {item.subtitle && (
                        <span
                          className={`text-launcher-soft ${keepsTitle(item) ? 'min-w-0 truncate' : 'shrink-0'}`}
                        >
                          <CalcLine
                            line={item.subtitle}
                            parts={item.calc?.subtitle}
                          />
                        </span>
                      )}
                      {aliasOf(item, aliases) &&
                        aliasOf(item, aliases) !== item.title && (
                          <span className="shrink-0 rounded-launcher-keycap-css squircle border border-launcher-line px-1.5 text-launcher-caption text-launcher-soft">
                            {aliasOf(item, aliases)}
                          </span>
                        )}
                      {/* The kind, or with ⌘ held its key, in one cell, as wide as
                      the wider, so the row never moves. */}
                      <span className="ml-auto grid shrink-0 pl-3 text-launcher-soft">
                        <span
                          aria-hidden={kindUnread(item) || undefined}
                          className={`col-start-1 row-start-1 ${numbers && shortcut ? 'invisible' : ''}`}
                        >
                          {labelOf(item)}
                        </span>
                        {numbers && shortcut && (
                          <kbd
                            aria-hidden
                            className="col-start-1 row-start-1 text-right font-sans"
                          >
                            {shortcut}
                          </kbd>
                        )}
                      </span>
                    </>
                  )}
                </div>
              );
            })}
          </div>
        );
      })}
    </div>
  );
}
