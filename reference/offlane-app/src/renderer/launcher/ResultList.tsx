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
import type { CommandId } from 'offlane-core/shared/launcher/commands';
import { SEARCH_FILES_ID } from 'offlane-core/shared/launcher/fallbacks';
import { dragsOut } from '../../shared/launcher/escape';
import { FINDER_REFUSED_ID } from 'offlane-core/shared/launcher/finder';
import {
  heldAgainOf,
  heldFileOf,
  heldInsideOf,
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
import { type Swatch, swatchOf } from '../../shared/launcher/swatch';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';
import { COPIED_LINK_ID } from 'offlane-core/shared/launcher/urls';
import {
  type AppIcon,
  Check,
  File,
  FileImage,
  FilePdf,
  Film,
  Music,
} from '../components/icons';
import { toolEntries } from './providers/tools';
import {
  commandArt,
  fallbackArt,
  fileArt,
  folderArt,
  heldFileArt,
  otherArt,
  type RowArt,
  type TileName,
  toolArt,
} from './rowArt';
import { LineIcon, RowIcon } from './RowIcon';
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
  file: File,
};

/** A file's row, or an output's: its name counts more than its folder,
 *  which gives way to it. */
const isFile = (item: LauncherItem) =>
  item.source === 'file' || item.source === 'output';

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
      return commandArt[item.id as CommandId];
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
    case 'capture':
      return otherArt.capture;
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
    case 'setting':
      return otherArt.setting;
    case 'fallback':
      return fallbackArt[item.id] ?? otherArt.web;
    // A first-run hint: quiet.
    case 'hint':
      return otherArt.hint;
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

/** The alias a row goes by: one the person gave it, or its own (a
 *  snippet's keyword). */
const aliasOf = (
  item: LauncherItem,
  aliases: Readonly<Record<string, string>> | undefined,
) => aliases?.[item.id] ?? item.alias;

function labelOf(item: LauncherItem): string {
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
  /** Runs a row's item: clicking it, as ↵ does. */
  onRun: (item: LauncherItem) => void;
  /** ⌘1…⌘9 run the first nine rows here. */
  numbered?: boolean;
  /** They show those keys, in place of what kind each row is (⌘ held). */
  numbers?: boolean;
  /** File rows chosen together, each shown with a tick. */
  ticks?: Ticks;
  /** ⌘-click on a row: chooses it, or no longer. */
  onToggle?: (item: LauncherItem) => void;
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
}: ResultListProps) {
  // Where the pointer last was. A row moving under a still pointer (as the
  // list changes while typing) must not take the selection: only a pointer
  // that really moves does.
  const pointer = useRef<{ x: number; y: number } | null>(null);
  const all = useMemo(
    () => sections.flatMap((section) => section.items),
    [sections],
  );
  const icons = useIcons(all);

  if (all.length === 0) return null;
  let first = 0;
  return (
    <div
      id={RESULTS_ID}
      role="listbox"
      aria-label="Results"
      aria-multiselectable={(ticks?.ids.length ?? 0) > 0 || undefined}
      className="px-2 pb-1"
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
                    active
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
                  onMouseMove={(event) => {
                    const { clientX: x, clientY: y } = event;
                    const last = pointer.current;
                    pointer.current = { x, y };
                    if (last && last.x === x && last.y === y) return;
                    if (!active) onSelect(index);
                  }}
                  onClick={(event) => {
                    // ⌘-click chooses a file, to hold several together.
                    if (event.metaKey && onToggle && tickable(item)) {
                      return onToggle(item);
                    }
                    // A double click isn't a second, deliberate one: not
                    // for what asks twice, nor a second run.
                    const once = item.confirm || item.does === 'run';
                    if (!(once && event.detail > 1)) onRun(item);
                  }}
                  aria-disabled={item.dimmed ? true : undefined}
                  // A card is read as one: what was worked out, its answer,
                  // and what ↵ does with it.
                  aria-label={card ? cardLabel(card) : undefined}
                  aria-description={
                    item.dimmed ??
                    (card && item.actions.includes('copy-result')
                      ? 'Copy Answer'
                      : undefined)
                  }
                  className={`${
                    card
                      ? `flex h-launcher-calc-card items-stretch rounded-launcher-card-css squircle px-4 ${
                          active ? 'bg-launcher-active' : 'bg-launcher-field'
                        }`
                      : `flex ${answer ? 'h-launcher-answer' : 'h-launcher-row'} items-center gap-3 rounded-launcher-row-css squircle px-2 text-launcher-body font-medium ${
                          active ? 'bg-launcher-active' : ''
                        }`
                  } ${item.dimmed ? 'opacity-40' : ''}`}
                >
                  {card ? (
                    <CalcCardView card={card} />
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
                              className="size-full"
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
                        className={`truncate text-launcher-ink ${answer ? 'text-launcher-answer' : ''} ${isFile(item) || item.source === 'calc' ? 'max-w-[70%] shrink-0' : ''}`}
                      >
                        <CalcLine line={item.title} parts={item.calc?.title} />
                      </span>
                      {item.subtitle && (
                        <span
                          className={`text-launcher-soft ${isFile(item) || item.source === 'calc' ? 'min-w-0 truncate' : 'shrink-0'}`}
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
