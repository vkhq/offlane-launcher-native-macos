// SPDX-License-Identifier: GPL-3.0-or-later
// The overlay: a small panel away from the launcher's own, for a note that
// shows for a moment (a HUD), the outline of a place on screen (a
// selection), or a short list to pick from (a shelf). The launcher's
// service decides what one shows and where; the screen only puts it there.
// Only a grid takes the keys: cells drawn over a display for the person to
// cover, whose keys and drags are told to the service, which draws it again.
// What one may hold, where it goes and how large it is are worked out here;
// no Electron, Node or React imports, so main, the launcher page and the
// unit tests load it.
import { pillPlace } from 'offlane-core/shared/launcher/pill';
import {
  type GridArrow,
  type GridInput,
  type GridSpan,
  isGridSide,
  readGridInput,
} from 'offlane-core/shared/windows/grid';

export const OVERLAY_IPC = {
  /** main → page: what the overlay shows, or null once it has gone. */
  view: 'launcher:overlay',
  /** page → main, one way: the overlay was pressed, on a row of its list
   *  (by the row's id) or anywhere else (null). */
  press: 'launcher:overlay-press',
  /** page → main, one way: a key or a drag on a grid, the drag's point
   *  from the grid's own top left. */
  input: 'launcher:overlay-input',
} as const;

/** What the launcher's service asks of its screen for overlays, as requests
 *  on the screen's topic, and what the screen tells it back. */
export const OVERLAY_REQUESTS = {
  /** `{ request, view }`: shows an overlay, in place of any with its id. */
  show: 'overlay',
  /** `{ request, id }`: the overlay with that id goes. */
  hide: 'overlayHide',
  /** The method told that an overlay was pressed: `{ id, itemId }`. */
  pressed: 'launcher.overlayPressed',
  /** The method told of a key or a drag on a grid: `{ id, input }`, the
   *  drag's point from the main display's top left. */
  input: 'launcher.overlayInput',
} as const;

/** A place on screen, in points from the top left of the main display. */
export interface OverlayRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

/** Where an overlay goes: a named place on the display with the pointer,
 *  or a frame of its own. */
export type OverlayPlace =
  | { at: 'centre' | 'top' | 'bottom' | 'pointer' }
  | { frame: OverlayRect };

/** One row of an overlay's list. */
export interface OverlayItem {
  id: string;
  title: string;
  detail?: string;
}

/** What an overlay shows. */
export type OverlayContent =
  /** A note: what happened, and how far along it is (0 to 100). */
  | {
      kind: 'hud';
      title: string;
      detail?: string;
      tone?: 'plain' | 'done' | 'warning';
      progress?: number;
    }
  /** The outline of its frame: a selection, or where a window will go. */
  | { kind: 'frame' }
  /** Rows to pick from, one of them selected. */
  | { kind: 'list'; items: OverlayItem[]; selectedId?: string }
  /** Its frame cut into columns and rows, the cells of `selected` shown as
   *  covered, with a line saying what it takes. It has the keys and the
   *  pointer while it shows. */
  | {
      kind: 'grid';
      columns: number;
      rows: number;
      selected: GridSpan;
      title: string;
    };

/** An overlay, as the service asks for it. */
export interface OverlayView {
  type: 'overlay';
  /** Which overlay it is: one with the same id takes this one's place. */
  id: string;
  place: OverlayPlace;
  content: OverlayContent;
  /** Clicks and the pointer go through it, to what is under it. */
  clickThrough: boolean;
  /** How long it stays; without it, until it is told to go. */
  ms?: number;
}

/** The most overlays shown at once; one more takes the oldest's place. */
export const MAX_OVERLAYS = 4;
/** The longest id, line of text and list taken. */
const MAX_ID = 64;
const MAX_LINE = 200;
export const MAX_ITEMS = 50;
/** The least and most time one that goes by itself stays. */
const MIN_MS = 300;
const MAX_MS = 60_000;
/** The largest frame taken, each way, and the furthest from the main
 *  display's corner: more than any arrangement of displays reaches. */
const MAX_SIDE = 16_384;
const MAX_FAR = 100_000;

/** A HUD's size, in points: the pill's, as it is drawn the same way. */
export const HUD_WIDTH = 280;
export const HUD_HEIGHT = 64;
/** A list: its width, each row (--spacing-launcher-row in the launcher's
 *  CSS), the space above and below its rows, and the most rows shown before
 *  it scrolls. */
export const LIST_WIDTH = 320;
export const LIST_ROW = 38;
export const LIST_PAD = 8;
export const LIST_ROWS = 8;
/** How far a named place is from the top or the foot of the work area. */
const EDGE_TOP = 24;
const EDGE_BOTTOM = 96;

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

const isId = (value: unknown): value is string =>
  typeof value === 'string' && value.length > 0 && value.length <= MAX_ID;

const isLine = (value: unknown): value is string =>
  typeof value === 'string' && value.length <= MAX_LINE;

/** A whole number from 0 to `most`. */
const isCount = (value: unknown, most: number): value is number =>
  typeof value === 'number' &&
  Number.isInteger(value) &&
  value >= 0 &&
  value <= most;

/** An overlay's id, if `value` is one. */
export const overlayIdOf = (value: unknown): string | null =>
  isId(value) ? value : null;

function rectOf(value: unknown): OverlayRect | null {
  if (!isRecord(value)) return null;
  const { x, y, width, height } = value;
  for (const side of [x, y, width, height]) {
    if (typeof side !== 'number' || !Number.isFinite(side)) return null;
  }
  const rect = value as unknown as OverlayRect;
  if (Math.abs(rect.x) > MAX_FAR || Math.abs(rect.y) > MAX_FAR) return null;
  if (rect.width < 1 || rect.width > MAX_SIDE) return null;
  if (rect.height < 1 || rect.height > MAX_SIDE) return null;
  return {
    x: Math.round(rect.x),
    y: Math.round(rect.y),
    width: Math.round(rect.width),
    height: Math.round(rect.height),
  };
}

function placeOf(value: unknown): OverlayPlace | null {
  if (!isRecord(value)) return null;
  if (value.frame !== undefined) {
    const frame = rectOf(value.frame);
    return frame && { frame };
  }
  const { at } = value;
  if (at === 'centre' || at === 'top' || at === 'bottom' || at === 'pointer') {
    return { at };
  }
  return null;
}

function contentOf(value: unknown): OverlayContent | null {
  if (!isRecord(value)) return null;
  switch (value.kind) {
    case 'frame':
      return { kind: 'frame' };
    case 'hud': {
      const { title, detail, tone, progress } = value;
      if (!isLine(title) || title.length === 0) return null;
      if (detail !== undefined && !isLine(detail)) return null;
      if (
        tone !== undefined &&
        tone !== 'plain' &&
        tone !== 'done' &&
        tone !== 'warning'
      ) {
        return null;
      }
      if (
        progress !== undefined &&
        (typeof progress !== 'number' || !Number.isFinite(progress))
      ) {
        return null;
      }
      return {
        kind: 'hud',
        title,
        ...(detail !== undefined && { detail }),
        ...(tone !== undefined && { tone }),
        ...(progress !== undefined && {
          progress: Math.min(Math.max(progress, 0), 100),
        }),
      };
    }
    case 'list': {
      const { items, selectedId } = value;
      if (!Array.isArray(items) || items.length === 0) return null;
      if (items.length > MAX_ITEMS) return null;
      const rows: OverlayItem[] = [];
      const seen = new Set<string>();
      for (const item of items as unknown[]) {
        if (!isRecord(item)) return null;
        const { id, title, detail } = item;
        if (!isId(id) || seen.has(id)) return null;
        if (!isLine(title) || title.length === 0) return null;
        if (detail !== undefined && !isLine(detail)) return null;
        seen.add(id);
        rows.push({ id, title, ...(detail !== undefined && { detail }) });
      }
      // A row that isn't listed can't be the selected one.
      if (
        selectedId !== undefined &&
        !(isId(selectedId) && seen.has(selectedId))
      )
        return null;
      return {
        kind: 'list',
        items: rows,
        ...(selectedId !== undefined && { selectedId }),
      };
    }
    case 'grid': {
      const { columns, rows, selected, title } = value;
      if (!isGridSide(columns) || !isGridSide(rows)) return null;
      if (!isLine(title) || title.length === 0) return null;
      if (!isRecord(selected)) return null;
      const { column, row } = selected;
      // Every covered cell is on the grid, and at least one is.
      if (!isCount(column, columns - 1) || !isCount(row, rows - 1)) {
        return null;
      }
      const across = selected.columns;
      const down = selected.rows;
      if (!isCount(across, columns - column) || across < 1) return null;
      if (!isCount(down, rows - row) || down < 1) return null;
      return {
        kind: 'grid',
        columns,
        rows,
        selected: { column, row, columns: across, rows: down },
        title,
      };
    }
    default:
      return null;
  }
}

/**
 * An overlay, if `data` is one the screen can show: every part of its own
 * kind and within bounds, and nothing kept that isn't named here. Null for
 * anything else, which is then not shown at all.
 */
export function overlayOf(data: unknown): OverlayView | null {
  if (!isRecord(data) || data.type !== 'overlay') return null;
  const { id, clickThrough, ms } = data;
  if (!isId(id) || typeof clickThrough !== 'boolean') return null;
  const place = placeOf(data.place);
  const content = contentOf(data.content);
  if (!place || !content) return null;
  // An outline is of a frame: a named place gives it nothing to outline.
  if (content.kind === 'frame' && !('frame' in place)) return null;
  // A grid is drawn over a frame, takes the pointer, and stays until it is
  // done with: it can't go by itself while the person is still on it.
  if (
    content.kind === 'grid' &&
    (!('frame' in place) || clickThrough || ms !== undefined)
  ) {
    return null;
  }
  if (ms !== undefined && (typeof ms !== 'number' || !Number.isFinite(ms)))
    return null;
  return {
    type: 'overlay',
    id,
    place,
    content,
    clickThrough,
    ...(ms !== undefined && {
      ms: Math.round(Math.min(Math.max(ms, MIN_MS), MAX_MS)),
    }),
  };
}

/**
 * Which window an overlay needs: one on the screen's material, as the pill
 * is, for a note or a list; a clear one for an outline, so what it outlines
 * shows through it; or a clear one that takes the keys, for a grid. Only
 * one of the same kind is ever shown in another's window.
 */
export type OverlayKind = 'material' | 'clear' | 'grid';

export function overlayKind(view: OverlayView): OverlayKind {
  switch (view.content.kind) {
    case 'frame':
      return 'clear';
    case 'grid':
      return 'grid';
    default:
      return 'material';
  }
}

/** How large an overlay's content is drawn, apart from an outline or a
 *  grid, which is as large as its frame. */
export function overlaySize(content: OverlayContent): {
  width: number;
  height: number;
} | null {
  switch (content.kind) {
    case 'frame':
    case 'grid':
      return null;
    case 'hud':
      return { width: HUD_WIDTH, height: HUD_HEIGHT };
    case 'list':
      return {
        width: LIST_WIDTH,
        height:
          2 * LIST_PAD + Math.min(content.items.length, LIST_ROWS) * LIST_ROW,
      };
  }
}

/** The point whose display an overlay goes on: the middle of its frame, or
 *  the pointer. */
export function overlayAnchor(
  place: OverlayPlace,
  pointer: { x: number; y: number },
): { x: number; y: number } {
  if (!('frame' in place)) return pointer;
  const { x, y, width, height } = place.frame;
  return { x: Math.round(x + width / 2), y: Math.round(y + height / 2) };
}

/**
 * Where an overlay's window goes, given the pointer and the work area of
 * the display it is on. An outline or a grid is its frame, as it was
 * asked for. A
 * note or a list is in the middle of its frame, or at its named place, and
 * always whole inside the work area.
 */
export function overlayBounds(
  view: OverlayView,
  pointer: { x: number; y: number },
  area: OverlayRect,
): OverlayRect {
  const size = overlaySize(view.content);
  const { place } = view;
  if (!size) {
    // Checked as it was taken: an outline or a grid always has a frame.
    return 'frame' in place ? place.frame : area;
  }
  const clamp = (value: number, low: number, high: number) =>
    Math.round(Math.min(Math.max(value, low), Math.max(low, high)));
  const inside = (x: number, y: number): OverlayRect => ({
    x: clamp(x, area.x, area.x + area.width - size.width),
    y: clamp(y, area.y, area.y + area.height - size.height),
    ...size,
  });
  if ('frame' in place) {
    const { frame } = place;
    return inside(
      frame.x + (frame.width - size.width) / 2,
      frame.y + (frame.height - size.height) / 2,
    );
  }
  if (place.at === 'pointer') {
    return { ...pillPlace(pointer, area, size), ...size };
  }
  const x = area.x + (area.width - size.width) / 2;
  switch (place.at) {
    case 'top':
      return inside(x, area.y + EDGE_TOP);
    case 'bottom':
      return inside(x, area.y + area.height - EDGE_BOTTOM - size.height);
    case 'centre':
      return inside(x, area.y + (area.height - size.height) / 2);
  }
}

/**
 * What a press on an overlay means, from its page, which is untrusted: the
 * id of a row it lists, or null for a press anywhere else. Undefined for a
 * press that isn't taken: on one clicks go through, of a row not shown, or
 * on a grid, which says what was done on it as input instead.
 */
export function overlayPress(
  view: OverlayView,
  itemId: unknown,
): string | null | undefined {
  if (view.clickThrough || view.content.kind === 'grid') return undefined;
  if (itemId === null) return null;
  if (!isId(itemId) || view.content.kind !== 'list') return undefined;
  return view.content.items.some((item) => item.id === itemId)
    ? itemId
    : undefined;
}

/**
 * What a grid's page says was done on it, which is untrusted, as the
 * service takes it: a key as it is, and a drag's point moved from the
 * grid's own top left to the main display's, by the frame its window was
 * put at. Null for what isn't input, for input on an overlay that isn't a
 * grid, and for a point further off the grid than any display reaches
 * (which the reading itself refuses).
 */
export function overlayInput(
  view: OverlayView,
  value: unknown,
): GridInput | null {
  if (view.content.kind !== 'grid' || !('frame' in view.place)) return null;
  const input = readGridInput(value);
  if (!input || !('drag' in input)) return input;
  const { x, y } = view.place.frame;
  return {
    drag: input.drag,
    x: Math.round(x + input.x),
    y: Math.round(y + input.y),
  };
}

/** The keys a grid takes, by the name the page's keyboard event gives. */
const GRID_ARROWS: Readonly<Record<string, GridArrow>> = {
  ArrowLeft: 'left',
  ArrowRight: 'right',
  ArrowUp: 'up',
  ArrowDown: 'down',
};

/** What a key pressed on a grid's page is to the grid: an arrow, with ⇧ or
 *  without, ↵ or Esc. Null for any other key, which the grid leaves be. */
export function gridKeyOf(key: string, shift: boolean): GridInput | null {
  if (Object.hasOwn(GRID_ARROWS, key)) {
    return { key: GRID_ARROWS[key], shift };
  }
  if (key === 'Enter') return { key: 'enter' };
  if (key === 'Escape') return { key: 'escape' };
  return null;
}

/** The cells a grid covers, said in words, for VoiceOver: "Columns 2 to 4
 *  of 6, Row 1 of 4". */
export function gridCoverLabel(
  content: Extract<OverlayContent, { kind: 'grid' }>,
): string {
  const { selected, columns, rows } = content;
  const part = (name: string, start: number, count: number, of: number) =>
    count === 1
      ? `${name} ${start + 1} of ${of}`
      : `${name}s ${start + 1} to ${start + count} of ${of}`;
  return `${part('Column', selected.column, selected.columns, columns)}, ${part(
    'Row',
    selected.row,
    selected.rows,
    rows,
  )}`;
}
