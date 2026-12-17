// A row drawn as a scale with stops (Don't Sleep's times), as the launcher
// page keeps and draws it: which stop it shows, where a key moves it, which
// stop a run asks for, the terminal command at the footer's left, and what
// is read aloud. Which keys move a dial, and how far, are the core's
// (offlane-core's shared/launcher/dial.ts); this only keeps the stop the
// person chose until what is typed changes. Pure: no Electron, Node or
// React imports, so the unit tests load it.
import {
  commandAt,
  dialMoveOf,
  type FieldCaret,
  moveDial,
  stopOf,
} from 'offlane-core/shared/launcher/dial';
import type { KeyPress } from 'offlane-core/shared/launcher/moveKeys';
import type {
  DialStop,
  LauncherItem,
} from 'offlane-core/shared/launcher/types';

/** The stop a row's dial was moved to, for what was typed when it was. */
export interface DialHold {
  query: string;
  itemId: string;
  at: number;
}

type DialItem = Pick<LauncherItem, 'id' | 'dial' | 'command'>;

/**
 * The stop a row's dial shows: the one the person moved it to, while the
 * same text is typed, or else the dial's own. Null for a row with no dial,
 * or one with no stop to show, which is drawn as a plain row.
 */
export function shownStop(
  item: DialItem,
  hold: DialHold | null,
  query: string,
): number | null {
  const { dial } = item;
  if (!dial || dial.stops.length === 0) return null;
  if (
    hold !== null &&
    hold.itemId === item.id &&
    hold.query === query &&
    stopOf(dial, hold.at)
  ) {
    return hold.at;
  }
  return stopOf(dial, dial.at) ? dial.at : 0;
}

/**
 * Where a key press in the search field moves the selected row's dial: the
 * stop it is held at from now on, or null when the key isn't the dial's
 * and keeps its meaning in the field. At either end the dial stays, and the
 * key is still the dial's, so the caret doesn't move instead.
 */
export function dialKey(
  press: KeyPress,
  caret: FieldCaret,
  item: DialItem | undefined,
  hold: DialHold | null,
  query: string,
): DialHold | null {
  if (!item?.dial) return null;
  const at = shownStop(item, hold, query);
  if (at === null) return null;
  const by = dialMoveOf(press, caret);
  if (by === null) return null;
  return { query, itemId: item.id, at: moveDial(item.dial, at, by) };
}

/** The stop a run of the row asks for: the one shown, for a row with a
 *  dial; none for any other row, which the core would refuse. */
export const runStop = (
  item: DialItem,
  hold: DialHold | null,
  query: string,
): number | undefined => shownStop(item, hold, query) ?? undefined;

/** A dial as it is drawn: the stop chosen and where it is on the scale. */
export interface DialFace {
  stop: DialStop;
  at: number;
  stops: readonly DialStop[];
  /** How far along the scale the stop is, from 0 to 1. */
  share: number;
}

/** What a row's dial shows now; null for a row drawn without one. */
export function dialFace(
  item: DialItem,
  hold: DialHold | null,
  query: string,
): DialFace | null {
  const at = shownStop(item, hold, query);
  if (at === null || !item.dial) return null;
  const { stops } = item.dial;
  return {
    stop: stops[at],
    at,
    stops,
    share: stops.length > 1 ? at / (stops.length - 1) : 0,
  };
}

/** The terminal command the selected row stands for, shown at the
 *  footer's left: a dial's at the stop shown, else the row's own. */
export function footerCommand(
  item: DialItem | undefined,
  hold: DialHold | null,
  query: string,
): string | undefined {
  if (!item) return undefined;
  const at = shownStop(item, hold, query);
  return at === null ? item.command : commandAt(item, at);
}

/** A dial's row read aloud as one: its stop's title and note, and where
 *  that is on the scale, as words. */
export const dialLabel = ({ stop, at, stops }: DialFace): string =>
  `${stop.title}, ${stop.note}, ${at + 1} of ${stops.length}`;

/** What VoiceOver adds after it: how to move it. */
export const DIAL_HINT = '← and → change it';
