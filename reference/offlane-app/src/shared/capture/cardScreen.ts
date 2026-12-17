// SPDX-License-Identifier: GPL-3.0-or-later
// The capture cards on screen, as main and the cards' pages speak of them.
// The stack itself (which cards there are, how long each stays, which one
// the keyboard reaches, what a key does and what each action does) is the
// core's; here is only what drawing it needs: the messages between main and
// the pages, what a page is told, where the windows go, the words, and the
// checks of what a page and the core send.
//
// A page never gets a capture's file: only its id, a picture of it, and
// words.
//
// Pure: no Electron, Node or React here.
import {
  type CardAction,
  type CardSent,
  type CardStack,
  type CaptureCard,
  isCardAction,
  MAX_CARDS,
  MAX_PINS,
  offeredOn,
} from 'offlane-core/shared/capture/card';
import {
  type Capture,
  type CaptureOptions,
  isCaptureDelay,
  isCaptureId,
  MAX_SCALE,
} from 'offlane-core/shared/capture/types';

export const CAPTURE_SCREEN_IPC = {
  /** main → the cards' page: what it shows (CardsView), or null for
   *  nothing. */
  cards: 'capture:cards-view',
  /** main → a pinned picture's page: what it shows (PinView). */
  pin: 'capture:pin-view',
  /** main → the scrolling preview's page: what it shows (PreviewView), or
   *  null for nothing. */
  preview: 'capture:preview-view',
  /** page → main, one way: something done to a card or a pin (ScreenAct),
   *  checked by main against the windows it made. */
  act: 'capture:screen-act',
} as const;

/** Settings › Launcher › Captures: the choices for captures taken from the
 *  launcher and by hotkey, as the core keeps them. */
export const CAPTURE_OPTIONS_IPC = {
  get: 'capture:options',
  set: 'capture:set-options',
} as const;

// ---- What the pages are told

/** Where a note was meant: a thing done, or a thing that failed. */
export type NoteTone = 'done' | 'error';

export interface ScreenNote {
  text: string;
  tone: NoteTone;
}

/** A card, as its page draws it: its picture, the words VoiceOver reads,
 *  whether the pointer or the keyboard is on it, and a note of what was
 *  just done to it. */
export interface CardView {
  id: string;
  label: string;
  /** A small copy of the picture, as a data URL; null until it is read. */
  picture: string | null;
  held: boolean;
  /** The card the keys reach, while the cards' window has them. */
  keys: boolean;
  note: ScreenNote | null;
  /** Where its capture was sent, and how that went, a line each; none for
   *  a card not sent on (sentLines). */
  sent: string[];
}

/** The cards' window, top to bottom: the oldest card at the top and the
 *  newest by the corner. `note` is of a card that has gone. */
export interface CardsView {
  cards: CardView[];
  note: ScreenNote | null;
  /** Whether the window has the keys. */
  focused: boolean;
}

/** A pinned picture, as its own window draws it. */
export interface PinView {
  id: string;
  label: string;
  picture: string | null;
  note: ScreenNote | null;
}

/** A scrolling capture's picture so far, as its preview draws it. */
export interface PreviewView {
  picture: string | null;
  /** The long picture's size so far, in pixels. */
  width: number;
  height: number;
  /** Offlane can't scroll for the person until it is allowed in
   *  Accessibility. */
  needsAccess: boolean;
}

// ---- What the pages send

/** What a card's or a pin's page asks of main: an action by its name; a
 *  drag of its file into another app; its menu; a key pressed, as the core
 *  names keys; Tab or ⇧Tab; the pointer on a card or off it; and the
 *  pointer over any card at all, so that clicks between them go through. */
export type ScreenAct =
  | { do: 'act'; id: string; action: PageAction }
  | { do: 'drag'; id: string }
  | { do: 'menu'; id: string }
  | { do: 'key'; id: string; key: string }
  | { do: 'tab'; back: boolean }
  | { do: 'hold'; id: string; on: boolean }
  | { do: 'over'; on: boolean };

/** The actions a page names itself. A drag goes by its own message, and a
 *  recipe is picked from a card's menu, which only main shows. */
export type PageAction = Exclude<CardAction, 'drag' | 'recipe'>;

/** The longest key name taken from a page: "⌃⌥⇧⌘⌫" and a little more. */
const MAX_KEY = 12;

/** A page's message, checked; null for anything else. */
export function screenActOf(raw: unknown): ScreenAct | null {
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) {
    return null;
  }
  const act = raw as Record<string, unknown>;
  switch (act.do) {
    case 'act':
      return isCaptureId(act.id) &&
        isCardAction(act.action) &&
        act.action !== 'drag' &&
        act.action !== 'recipe'
        ? { do: 'act', id: act.id, action: act.action }
        : null;
    case 'drag':
    case 'menu':
      return isCaptureId(act.id) ? { do: act.do, id: act.id } : null;
    case 'key':
      return isCaptureId(act.id) &&
        typeof act.key === 'string' &&
        act.key.length > 0 &&
        act.key.length <= MAX_KEY
        ? { do: 'key', id: act.id, key: act.key }
        : null;
    case 'tab':
      return typeof act.back === 'boolean'
        ? { do: 'tab', back: act.back }
        : null;
    case 'hold':
      return isCaptureId(act.id) && typeof act.on === 'boolean'
        ? { do: 'hold', id: act.id, on: act.on }
        : null;
    case 'over':
      return typeof act.on === 'boolean' ? { do: 'over', on: act.on } : null;
    default:
      return null;
  }
}

/** A key as a page saw it. */
export interface KeyPress {
  key: string;
  code: string;
  metaKey: boolean;
  shiftKey: boolean;
  altKey: boolean;
  ctrlKey: boolean;
}

/** A key's name as the core writes it in its lists of keys ("⌘C", "⇧⌘C",
 *  "⌘⌫", "Esc"); null for Tab and for a key alone that names nothing. A
 *  letter is read from where it is on the keyboard, so ⌥ or another
 *  layout doesn't change it. */
export function keyNameOf(press: KeyPress): string | null {
  const letter = /^Key([A-Z])$/.exec(press.code)?.[1];
  const named =
    letter ??
    (press.key === 'Backspace' || press.key === 'Delete'
      ? '⌫'
      : press.key === 'Escape'
        ? 'Esc'
        : null);
  if (named === null) return null;
  const mods =
    (press.ctrlKey ? '⌃' : '') +
    (press.altKey ? '⌥' : '') +
    (press.shiftKey ? '⇧' : '') +
    (press.metaKey ? '⌘' : '');
  return named === 'Esc' && mods === '' ? 'Esc' : `${mods}${named}`;
}

// ---- What the core sends

/** A side of a picture in pixels. */
const isSide = (value: unknown) =>
  Number.isSafeInteger(value) && (value as number) >= 1;

/** A capture as the core sent it, checked; null for one that doesn't fit. */
export function captureOfWire(raw: unknown): Capture | null {
  if (typeof raw !== 'object' || raw === null) return null;
  const { id, kind, width, height, scale, app, at } = raw as Record<
    string,
    unknown
  >;
  if (!isCaptureId(id)) return null;
  if (kind !== 'picture' && kind !== 'recording') return null;
  if (!isSide(width) || !isSide(height)) return null;
  if (typeof scale !== 'number' || !(scale > 0) || scale > MAX_SCALE) {
    return null;
  }
  if (!Number.isSafeInteger(at)) return null;
  return {
    id,
    kind,
    width: width as number,
    height: height as number,
    scale,
    ...(typeof app === 'string' && app !== '' && { app: app.slice(0, 200) }),
    at: at as number,
  };
}

/** The longest run id taken from the core. */
const MAX_JOB = 200;

/** Where a card was sent, as the core told it, checked; null for none, and
 *  for one this doesn't know, which is drawn as a card not sent on rather
 *  than costing the whole stack. */
export function cardSentOf(raw: unknown): CardSent | null {
  if (typeof raw !== 'object' || raw === null) return null;
  const { to, job } = raw as Record<string, unknown>;
  if (to === 'tool') return { to };
  if (to !== 'recipe') return null;
  return typeof job === 'string' && job !== '' && job.length <= MAX_JOB
    ? { to, job }
    : { to };
}

/** The stack as the core told it, checked; null where it isn't one. */
export function cardStackOf(raw: unknown): CardStack | null {
  if (typeof raw !== 'object' || raw === null) return null;
  const { cards, pins, keys, tabbed } = raw as Record<string, unknown>;
  if (!Array.isArray(cards) || !Array.isArray(pins)) return null;
  // No more than the core allows.
  if (cards.length > MAX_CARDS || pins.length > MAX_PINS) return null;
  const checked: CaptureCard[] = [];
  for (const one of cards) {
    const capture = captureOfWire(one);
    if (!capture) return null;
    const { held, until, sent } = one as Record<string, unknown>;
    if (typeof held !== 'boolean') return null;
    if (until !== null && !Number.isSafeInteger(until)) return null;
    const sentOn = cardSentOf(sent);
    checked.push({
      ...capture,
      held,
      until: until as number | null,
      ...(sentOn && { sent: sentOn }),
    });
  }
  const pinned: Capture[] = [];
  for (const one of pins) {
    const capture = captureOfWire(one);
    if (!capture) return null;
    pinned.push(capture);
  }
  const ids = new Set(checked.map(({ id }) => id));
  const keyed = (value: unknown) =>
    typeof value === 'string' && ids.has(value) ? value : null;
  return {
    cards: checked,
    pins: pinned,
    keys: keyed(keys),
    tabbed: keyed(tabbed),
  };
}

// ---- Words

/** What VoiceOver reads for a capture: what it is, of which app, and how
 *  large. */
export function captureLabel(capture: Capture): string {
  const what = capture.kind === 'recording' ? 'Recording' : 'Capture';
  const of = capture.app ? ` of ${capture.app}` : '';
  return `${what}${of}, ${capture.width} × ${capture.height}`;
}

/** A recipe's run, as far as a card sent to it says: how it stands, and
 *  where its results went once it is done: the Download Folder, another
 *  folder by its name, or null while that isn't known or for results in
 *  more than one place. */
export interface SentRun {
  state: 'running' | 'done' | 'failed' | 'cancelled';
  savedIn: 'download' | { folder: string } | null;
}

/**
 * What a card sent on says, a line each: where it went ("Sent to a Tool",
 * "Ran Shrink Images") and, once a recipe's run is done, where its results
 * were saved. A tool is picked in the launcher after the card was sent, so
 * which one isn't known here. `recipe` is the recipe's name where it is
 * known; `run` the run it started, once there is one.
 */
export function sentLines(
  sent: CardSent,
  recipe: string | null,
  run: SentRun | null,
): string[] {
  if (sent.to === 'tool') return ['Sent to a Tool'];
  const name = recipe ?? 'a Recipe';
  // A recipe asking its options first starts no run until they are given.
  if (sent.job === undefined) return [`Sent to ${name}`];
  switch (run?.state) {
    case undefined:
    case 'running':
      return [`Running ${name}`];
    case 'failed':
      return [`${recipe ?? 'The recipe'} didn’t work`];
    case 'cancelled':
      return [`${recipe ?? 'The recipe'} was cancelled`];
    case 'done': {
      const where = run.savedIn;
      if (where === null) return [`Ran ${name}`];
      return [
        `Ran ${name}`,
        where === 'download'
          ? 'Saved in the Download Folder'
          : `Saved in “${where.folder}”`,
      ];
    }
  }
}

/** What VoiceOver reads for a card: the capture, then what its lines say
 *  of where it was sent. */
export function cardName(card: Pick<CardView, 'label' | 'sent'>): string {
  return [card.label, ...card.sent].join(', ');
}

/** Each action's name, as its button and menu item say it. */
export const ACTION_TITLES: Readonly<Record<CardAction, string>> = {
  drag: 'Drag into an App',
  copy: 'Copy',
  save: 'Save',
  markup: 'Mark Up',
  text: 'Copy Text',
  pin: 'Pin on Top',
  unpin: 'Unpin',
  tool: 'Send to a Tool',
  recipe: 'Run Recipe',
  close: 'Close',
  delete: 'Delete',
};

/** The buttons a card shows, in order; the rest are in its menu. */
export const CARD_BUTTONS: readonly PageAction[] = [
  'copy',
  'save',
  'markup',
  'pin',
];

/** The buttons a pinned picture shows; the rest are in its menu. */
export const PIN_BUTTONS: readonly PageAction[] = ['copy', 'save', 'markup'];

/** What a card's or a pin's menu offers, in order: a recipe last, as a
 *  list of the person's recipes that take a picture. */
export function menuActions(place: 'card' | 'pin'): CardAction[] {
  const order: CardAction[] = ['text', 'tool', 'recipe', 'delete'];
  return order.filter((action) => offeredOn(action, place));
}

/** How long a note stays. */
export const NOTE_MS = 2_400;

// ---- Where the windows go

/** A rectangle in points on the screen. */
export interface Box {
  x: number;
  y: number;
  width: number;
  height: number;
}

/** A card, and the space round the cards that holds their shadows. The
 *  same as the tokens --spacing-launcher-capture-card,
 *  --spacing-launcher-capture-card-tall, --spacing-launcher-capture-gap,
 *  --spacing-launcher-capture-pad and --spacing-launcher-capture-note,
 *  which draw them. */
export const CARD_WIDTH = 208;
export const CARD_HEIGHT = 136;
export const CARD_GAP = 10;
export const CARD_PAD = 12;
export const NOTE_HEIGHT = 32;

/** How far the cards' window keeps from the edges of the screen. */
export const CORNER_MARGIN = 8;

/** The cards' window: in the bottom right corner of `workArea`, as tall as
 *  the cards it holds and the note under them. Null for nothing. */
export function cardsBounds(
  workArea: Box,
  count: number,
  note: boolean,
): Box | null {
  const parts = count + (note ? 1 : 0);
  if (parts === 0) return null;
  const width = CARD_WIDTH + 2 * CARD_PAD;
  const height =
    count * CARD_HEIGHT +
    (note ? NOTE_HEIGHT : 0) +
    (parts - 1) * CARD_GAP +
    2 * CARD_PAD;
  return {
    x: Math.round(workArea.x + workArea.width - CORNER_MARGIN - width),
    y: Math.round(workArea.y + workArea.height - CORNER_MARGIN - height),
    width,
    height,
  };
}

/** The share of the screen a pin may take at first, each way. */
const PIN_SHARE = 0.45;

/** The smallest side a pin is made with, and may be made, in points. */
export const MIN_PIN = 48;

/** How far each further pin is set from the one before. */
const PIN_STEP = 24;

/**
 * Where a picture is pinned at first: at its own size in points, made
 * smaller to fit a share of the screen, by the corner the cards are in,
 * each further pin set up and to the left of the one before.
 */
export function pinBounds(
  workArea: Box,
  capture: Pick<Capture, 'width' | 'height' | 'scale'>,
  index: number,
): Box {
  const natural = {
    width: capture.width / capture.scale,
    height: capture.height / capture.scale,
  };
  const fit = Math.min(
    1,
    (workArea.width * PIN_SHARE) / natural.width,
    (workArea.height * PIN_SHARE) / natural.height,
  );
  const width = Math.max(MIN_PIN, Math.round(natural.width * fit));
  const height = Math.max(MIN_PIN, Math.round(natural.height * fit));
  const step = (index % MAX_PINS) * PIN_STEP;
  const x = workArea.x + workArea.width - CORNER_MARGIN - CARD_WIDTH - width;
  const y = workArea.y + workArea.height - CORNER_MARGIN - height;
  return {
    x: Math.round(Math.max(workArea.x, x - step)),
    y: Math.round(Math.max(workArea.y, y - step)),
    width,
    height,
  };
}

/** A scrolling capture's preview: how wide, and the space round its
 *  picture. The same as --spacing-launcher-capture-preview and
 *  --spacing-launcher-capture-preview-pad. */
export const PREVIEW_WIDTH = 168;
export const PREVIEW_PAD = 8;

/** The share of the screen's height the preview may grow to: it stays in
 *  the top part of the right edge, away from the helper's bar of Done and
 *  Cancel, which is drawn by the area and the foot of the screen. */
const PREVIEW_SHARE = 0.6;

/** How far the preview keeps from the top and right of the screen. */
const PREVIEW_MARGIN = 16;

/** The preview's window by the top right of `workArea`, as tall as the
 *  picture so far drawn at its width, and no taller than its share. */
export function previewBounds(
  workArea: Box,
  picture: { width: number; height: number } | null,
): Box {
  const inner = PREVIEW_WIDTH - 2 * PREVIEW_PAD;
  const tall =
    picture && picture.width > 0
      ? (picture.height / picture.width) * inner
      : inner;
  const most = Math.max(inner, workArea.height * PREVIEW_SHARE);
  const height = Math.round(
    Math.min(most, Math.max(inner / 2, tall)) + 2 * PREVIEW_PAD,
  );
  return {
    x: Math.round(workArea.x + workArea.width - PREVIEW_MARGIN - PREVIEW_WIDTH),
    y: Math.round(workArea.y + PREVIEW_MARGIN),
    width: PREVIEW_WIDTH,
    height,
  };
}

// ---- Who holds a card

/**
 * Whether the pointer or the keyboard is on each card, as the core is to be
 * told: the core keeps one mark for both, so a card is held while either is
 * on it, and let go only once both have left. Answers the changes to tell.
 */
export class CardHolds {
  private readonly pointer = new Set<string>();
  private keys: string | null = null;

  private on(id: string): boolean {
    return this.pointer.has(id) || this.keys === id;
  }

  /** The pointer came onto a card, or left it. */
  pointerOn(id: string, on: boolean): { id: string; on: boolean }[] {
    const before = this.on(id);
    if (on) this.pointer.add(id);
    else this.pointer.delete(id);
    return before === this.on(id) ? [] : [{ id, on: this.on(id) }];
  }

  /** The keyboard is on this card now, or (null) on none. */
  keysOn(id: string | null): { id: string; on: boolean }[] {
    const was = this.keys;
    if (was === id) return [];
    const changed = new Set([was, id].filter((one) => one !== null));
    const before = new Map([...changed].map((one) => [one, this.on(one)]));
    this.keys = id;
    return [...changed].flatMap((one) =>
      before.get(one) === this.on(one) ? [] : [{ id: one, on: this.on(one) }],
    );
  }

  /** Cards that have gone are forgotten; nothing is told of them. */
  keep(ids: ReadonlySet<string>): void {
    for (const id of this.pointer) if (!ids.has(id)) this.pointer.delete(id);
    if (this.keys !== null && !ids.has(this.keys)) this.keys = null;
  }
}

// ---- Settings

/** A change to the capture choices from Settings, checked; what isn't a
 *  choice is left out, and null where nothing is left. */
export function captureOptionsPatchOf(
  raw: unknown,
): Partial<CaptureOptions> | null {
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) {
    return null;
  }
  const { delay, shadow } = raw as Record<string, unknown>;
  const patch: Partial<CaptureOptions> = {
    ...(isCaptureDelay(delay) && { delay }),
    ...(typeof shadow === 'boolean' && { shadow }),
  };
  return Object.keys(patch).length > 0 ? patch : null;
}

/** The page's way to the capture choices. */
export interface CaptureOptionsApi {
  get(): Promise<{ options: CaptureOptions; delays: number[] }>;
  set(patch: Partial<CaptureOptions>): Promise<{ options: CaptureOptions }>;
}
