// SPDX-License-Identifier: GPL-3.0-or-later
// The Top-Edge Tray: files dragged to the top centre of a display (the notch,
// or the same place on a display without one) are let go of in a tray that
// opens there, and held until the person drags them out, shares them, sends
// them to a tool or clears them. The core keeps what the tray holds, by
// reference, and says whether it is on; the screen watches for the drag,
// draws the tray and tells the core what was dropped and done. What the
// core may say, where the hot zone and the tray are, when the tray opens
// and closes, and what its page may ask are worked out here; no Electron,
// Node or React imports, so main, the launcher page and the unit tests load
// it.
import { fileKindOf } from 'offlane-core/shared/fileKinds';
import {
  HELD_RECIPES,
  recipesForFiles,
} from 'offlane-core/shared/recipes/launcher';
import {
  isRecipeId,
  type RecipeSummary,
} from 'offlane-core/shared/recipes/types';

import type { DragLook } from './dragPhase';

export const EDGE_TRAY_IPC = {
  /** main → page: what the tray shows, or null once it has closed. Not the
   *  core's own `launcher:edge-tray`, which says what the tray holds. */
  view: 'launcher:edge-tray-view',
  /** page → main, one way: files let go of on the tray, by the paths its
   *  preload found for them. */
  drop: 'launcher:edge-tray-drop',
  /** page → main, one way: something done to its rows (see EdgeTrayAct). */
  act: 'launcher:edge-tray-act',
} as const;

/** What the core tells its screen of the tray (an EdgeTrayState): each time
 *  it changes, and again each time it turns the launcher on, as turning it
 *  off closes the tray and leaves it off. The screen's alone: never sent on
 *  to the panel's page, which would be told the paths. */
export const EDGE_TRAY_TOPIC = 'launcher:edgeTray';

/** What the core asks of its screen for the tray, as requests on the
 *  screen's topic, and the methods the screen calls back. */
export const EDGE_TRAY_REQUESTS = {
  /** `{ request }`: opens the tray where the pointer is, with the keys, as
   *  a command in the launcher does. */
  show: 'edgeTrayShow',
  /** `{ request }`: closes it. */
  hide: 'edgeTrayHide',
  /** The tray as it is now, asked as the screen joins. */
  state: 'launcher.edgeTray',
  /** Files let go of on it: `{ paths }`. */
  dropped: 'launcher.edgeTrayDropped',
  /** Rows taken out of it: `{ ids }`. */
  remove: 'launcher.edgeTrayRemove',
  /** Everything taken out of it. */
  clear: 'launcher.edgeTrayClear',
  /** Rows sent to a tool: `{ ids, toolId }`, answered with what the screen
   *  is to do, as any run is. */
  send: 'launcher.edgeTraySend',
} as const;

/** A tool a held file can be sent to. */
export interface EdgeTrayTool {
  id: string;
  title: string;
}

/** One file the tray holds, as the core says it. */
export interface EdgeTrayItem {
  id: string;
  /** Its name, as Finder shows it. */
  name: string;
  /** Where it is now: main's alone, never its page's. */
  path: string;
  /** It was moved or deleted, and couldn't be found again. */
  missing?: true;
  /** The tools that take it, in the order offered. */
  sendTo?: EdgeTrayTool[];
}

/** The tray, as the core says it. */
export interface EdgeTrayState {
  /** Whether the person has it on: only then does a drag open it. */
  on: boolean;
  /** What it holds, the oldest first. */
  items: EdgeTrayItem[];
}

/** Off and empty: until the core says otherwise, and once it can't. */
export const EDGE_TRAY_OFF: EdgeTrayState = Object.freeze({
  on: false,
  items: [],
}) as EdgeTrayState;

/** The most files held, dropped at once, and tools offered for one. */
export const MAX_TRAY_ITEMS = 200;
export const MAX_TRAY_DROP = 100;
export const MAX_TRAY_TOOLS = 12;
const MAX_ID = 64;
const MAX_NAME = 255;
const MAX_TITLE = 80;
/** As long as a path macOS allows. */
const MAX_PATH = 1024;
/** The largest picture of a file sent to the page (a 32-point icon at
 *  twice the size is far less). */
const MAX_ICON = 64 * 1024;

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

const isId = (value: unknown): value is string =>
  typeof value === 'string' && value.length > 0 && value.length <= MAX_ID;

const isText = (value: unknown, most: number): value is string =>
  typeof value === 'string' && value.length > 0 && value.length <= most;

/** A whole path on this Mac: from the root, within what macOS allows, and
 *  with nothing in it that no file's name has. */
export const isTrayPath = (value: unknown): value is string =>
  isText(value, MAX_PATH) &&
  value.startsWith('/') &&
  !value.includes('\0') &&
  !value.split('/').includes('..');

function toolsOf(value: unknown): EdgeTrayTool[] | null {
  if (!Array.isArray(value) || value.length > MAX_TRAY_TOOLS) return null;
  const tools: EdgeTrayTool[] = [];
  const seen = new Set<string>();
  for (const tool of value as unknown[]) {
    if (!isRecord(tool)) return null;
    const { id, title } = tool;
    if (!isId(id) || seen.has(id) || !isText(title, MAX_TITLE)) return null;
    seen.add(id);
    tools.push({ id, title });
  }
  return tools;
}

/**
 * The tray, if `data` is one the screen can draw: every part of its own
 * kind and within bounds, ids unique, and nothing kept that isn't named
 * here. Null for anything else, which then changes nothing.
 */
export function edgeTrayStateOf(data: unknown): EdgeTrayState | null {
  if (!isRecord(data)) return null;
  const { on, items } = data;
  if (typeof on !== 'boolean') return null;
  if (!Array.isArray(items) || items.length > MAX_TRAY_ITEMS) return null;
  const held: EdgeTrayItem[] = [];
  const seen = new Set<string>();
  for (const item of items as unknown[]) {
    if (!isRecord(item)) return null;
    const { id, name, path, missing, sendTo } = item;
    if (!isId(id) || seen.has(id)) return null;
    if (!isText(name, MAX_NAME) || !isTrayPath(path)) return null;
    if (missing !== undefined && missing !== true) return null;
    const tools = sendTo === undefined ? [] : toolsOf(sendTo);
    if (!tools) return null;
    seen.add(id);
    held.push({
      id,
      name,
      path,
      ...(missing && { missing }),
      // A file that can't be found can't be sent anywhere.
      ...(tools.length > 0 && !missing && { sendTo: tools }),
    });
  }
  return { on, items: held };
}

/** One row of the tray, as its page draws it: never where the file is. */
export interface EdgeTrayRow {
  id: string;
  name: string;
  missing: boolean;
  /** The file's icon, as Finder shows it, once main has it. */
  icon?: string;
}

/** What the tray's page draws. */
export interface EdgeTrayView {
  rows: EdgeTrayRow[];
  /** It was opened from the launcher, and has the keys. */
  keys: boolean;
}

/** The tray's page's rows, from what the core said and the icons main has
 *  found: names and pictures only. */
export function edgeTrayRows(
  state: EdgeTrayState,
  icons: ReadonlyMap<string, string>,
): EdgeTrayRow[] {
  return state.items.map(({ id, name, path, missing }) => {
    const icon = missing ? undefined : icons.get(path);
    return {
      id,
      name,
      missing: missing === true,
      ...(icon !== undefined && { icon }),
    };
  });
}

/** Whether a picture main made may go to the page: a PNG, as a data URL,
 *  and not a large one. */
export const isTrayIcon = (value: unknown): value is string =>
  typeof value === 'string' &&
  value.startsWith('data:image/png;base64,') &&
  value.length <= MAX_ICON;

/**
 * The paths the tray's preload says were let go of on it, which are
 * untrusted: whole paths only, each once, and not too many. Null for
 * anything else, and for none at all.
 */
export function droppedPathsOf(value: unknown): string[] | null {
  if (!Array.isArray(value) || value.length === 0) return null;
  if (value.length > MAX_TRAY_DROP) return null;
  if (!value.every(isTrayPath)) return null;
  return [...new Set(value as string[])];
}

/** What the tray's page may ask, by rows it shows. */
export type EdgeTrayAct =
  /** Opens a file, as a double-click in Finder does. */
  | { do: 'open'; id: string }
  /** Drags files out, as the person has begun to. */
  | { do: 'dragOut'; ids: string[] }
  /** Its menu, at the pointer, for a row. */
  | { do: 'menu'; id: string }
  /** Takes rows out of the tray. */
  | { do: 'remove'; ids: string[] }
  /** Takes everything out. */
  | { do: 'clear' }
  /** Closes the tray: Esc. */
  | { do: 'hide' };

/**
 * What the tray's page asked, which is untrusted, as main takes it: only
 * of rows the tray shows now, and only a file that can be found for what
 * needs one. Null for anything else.
 */
export function edgeTrayActOf(
  value: unknown,
  state: EdgeTrayState,
): EdgeTrayAct | null {
  if (!isRecord(value)) return null;
  const byId = new Map(state.items.map((item) => [item.id, item]));
  const found = (id: unknown) =>
    isId(id) && byId.has(id) && byId.get(id)?.missing !== true;
  const shown = (id: unknown) => isId(id) && byId.has(id);
  const someOf = (ids: unknown, each: (id: unknown) => boolean) =>
    Array.isArray(ids) &&
    ids.length > 0 &&
    ids.length <= MAX_TRAY_ITEMS &&
    ids.every(each)
      ? [...new Set(ids as string[])]
      : null;
  switch (value.do) {
    case 'open':
      return found(value.id) ? { do: 'open', id: value.id as string } : null;
    case 'menu':
      return shown(value.id) ? { do: 'menu', id: value.id as string } : null;
    case 'dragOut': {
      const ids = someOf(value.ids, found);
      return ids && { do: 'dragOut', ids };
    }
    case 'remove': {
      const ids = someOf(value.ids, shown);
      return ids && { do: 'remove', ids };
    }
    case 'clear':
      return state.items.length > 0 ? { do: 'clear' } : null;
    case 'hide':
      return { do: 'hide' };
    default:
      return null;
  }
}

/** One choice of a row's menu: what it does, by id, and its words. */
export interface EdgeTrayChoice {
  id: string;
  label: string;
  enabled: boolean;
  /** Its own menu, for Send To. */
  submenu?: EdgeTrayChoice[];
}

/** The ids of a row's menu that aren't a tool's. */
export const TRAY_CHOICE = {
  open: 'open',
  reveal: 'reveal',
  share: 'share',
  remove: 'remove',
} as const;

/** The id of a Send To choice, by its tool. */
export const sendChoice = (toolId: string) => `send:${toolId}`;

/** The tool a choice sends to, if it is a Send To one. */
export const toolOfChoice = (choice: string): string | null =>
  choice.startsWith('send:') ? choice.slice('send:'.length) || null : null;

/** The id of a Run Recipe choice, by its recipe. */
export const recipeChoice = (recipeId: string) => `recipe:${recipeId}`;

/** The recipe a choice runs, if it is a Run Recipe one; null for any
 *  other, or for one that names no recipe's id. */
export function recipeOfChoice(choice: string): string | null {
  if (!choice.startsWith('recipe:')) return null;
  const id = choice.slice('recipe:'.length);
  return isRecipeId(id) ? id : null;
}

/** A recipe as a row's menu offers it. */
export interface TrayRecipe {
  id: string;
  name: string;
}

/** The most recipes a row's menu offers: as many as the launcher offers
 *  for files held before anything is typed, and a few more, as a menu
 *  can't be typed in. */
export const TRAY_RECIPES = HELD_RECIPES * 3;

/** What a row's menu needs of a recipe as the core lists it. */
type ListedRecipe = Pick<
  RecipeSummary,
  'id' | 'name' | 'accepts' | 'used' | 'problem'
>;

/** The most recipes read from the core's list. */
const MAX_LISTED = 1000;

/** The recipes the core listed, each of the shape a menu needs; any other
 *  is left out. */
export function trayRecipesOf(listed: readonly unknown[]): ListedRecipe[] {
  return listed.slice(0, MAX_LISTED).flatMap((raw): ListedRecipe[] => {
    if (typeof raw !== 'object' || raw === null) return [];
    const { id, name, accepts, used, problem } = raw as Record<string, unknown>;
    if (
      !isRecipeId(id) ||
      typeof name !== 'string' ||
      name.length === 0 ||
      name.length > MAX_NAME ||
      !Array.isArray(accepts) ||
      !accepts.every((kind) => typeof kind === 'string') ||
      typeof used !== 'number' ||
      (problem !== null && typeof problem !== 'object')
    ) {
      return [];
    }
    return [
      {
        id,
        name,
        accepts: accepts as ListedRecipe['accepts'],
        used,
        problem: problem as ListedRecipe['problem'],
      },
    ];
  });
}

/**
 * The recipes a row's menu offers for a file, by the kind its name says:
 * those that can run now and take it, the most used first, as the
 * launcher offers them for files held.
 */
export function trayRecipesFor(
  recipes: readonly ListedRecipe[],
  name: string,
): TrayRecipe[] {
  return recipesForFiles(recipes, [fileKindOf(name)])
    .slice(0, TRAY_RECIPES)
    .map(({ id, name: title }) => ({ id, name: title }));
}

/** A row's menu: what can be done with a file that can be found, and only
 *  Remove from Tray for one that can't. Run Recipe is there only where the
 *  person has a recipe that takes the file. */
export function edgeTrayMenu(
  item: EdgeTrayItem,
  recipes: readonly TrayRecipe[] = [],
): EdgeTrayChoice[] {
  const here = item.missing !== true;
  const tools = item.sendTo ?? [];
  return [
    { id: TRAY_CHOICE.open, label: 'Open', enabled: here },
    { id: TRAY_CHOICE.reveal, label: 'Show in Finder', enabled: here },
    { id: TRAY_CHOICE.share, label: 'Share…', enabled: here },
    {
      id: 'send',
      label: 'Send To',
      enabled: here && tools.length > 0,
      submenu: tools.map((tool) => ({
        id: sendChoice(tool.id),
        label: tool.title,
        enabled: here,
      })),
    },
    ...(here && recipes.length > 0
      ? [
          {
            id: 'recipes',
            label: 'Run Recipe',
            enabled: true,
            submenu: recipes.map((recipe) => ({
              id: recipeChoice(recipe.id),
              label: recipe.name,
              enabled: true,
            })),
          },
        ]
      : []),
    { id: TRAY_CHOICE.remove, label: 'Remove from Tray', enabled: true },
  ];
}

/** A place on screen, in points from the top left of the main display. */
export interface TrayRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

/** A display, as the tray needs to know it. */
export interface TrayDisplay {
  /** All of it. */
  bounds: TrayRect;
  /** Without the menu bar and the Dock. */
  workArea: TrayRect;
}

/** The menu bar's height where the display doesn't say (it is hidden, as
 *  in a full-screen app or when it hides itself). */
export const MENU_BAR = 24;
/** About as wide as the notch is, on every Mac that has one. */
export const NOTCH_WIDTH = 200;
/** How far the hot zone reaches past the notch on each side, so a drag
 *  needn't find it exactly. */
export const ZONE_MARGIN = 40;
/** The tallest menu bar believed: any more is a work area moved down by
 *  something else. */
const MAX_MENU_BAR = 64;

/** How tall the display's menu bar is, from where its work area begins;
 *  MENU_BAR where that says nothing. Beside a notch macOS makes it as tall
 *  as the notch (about 37 points), where it is otherwise 24 or 25. */
export function menuBarHeight(display: TrayDisplay): number {
  const height = display.workArea.y - display.bounds.y;
  return height > 0 && height <= MAX_MENU_BAR ? height : MENU_BAR;
}

/**
 * The hot zone of a display: the top centre, as wide as the notch with a
 * margin each side, and as tall as the menu bar. On a display with a notch
 * that is the notch and a little either side of it, as the menu bar there
 * is as tall as the notch; on one without, it is the same place, as tall
 * as its own menu bar.
 */
export function trayZone(display: TrayDisplay): TrayRect {
  const { bounds } = display;
  const width = Math.min(NOTCH_WIDTH + 2 * ZONE_MARGIN, bounds.width);
  return {
    x: Math.round(bounds.x + (bounds.width - width) / 2),
    y: bounds.y,
    width,
    height: menuBarHeight(display),
  };
}

/** Whether a point is in a place: its top and left edges in, the others
 *  out, as with the pixels it covers. */
export const isIn = (point: { x: number; y: number }, rect: TrayRect) =>
  point.x >= rect.x &&
  point.x < rect.x + rect.width &&
  point.y >= rect.y &&
  point.y < rect.y + rect.height;

/** The tray's width; each row (--spacing-launcher-row in the launcher's
 *  CSS); the space around its rows; its foot (--spacing-launcher-bar); and
 *  the most rows shown before it scrolls. */
export const TRAY_WIDTH = 360;
export const TRAY_ROW = 38;
export const TRAY_PAD = 8;
export const TRAY_FOOT = 36;
export const TRAY_ROWS = 6;

/**
 * Where the tray's window goes on a display, holding `count` files: just
 * under the hot zone, in the middle, so a drag goes straight down into it.
 * Empty, it has one row's room, for what to do; holding files, a row each
 * up to TRAY_ROWS, and its foot.
 */
export function trayBounds(display: TrayDisplay, count: number): TrayRect {
  const zone = trayZone(display);
  const { bounds } = display;
  const rows = Math.min(Math.max(count, 1), TRAY_ROWS);
  const width = Math.min(TRAY_WIDTH, bounds.width);
  return {
    x: Math.round(bounds.x + (bounds.width - width) / 2),
    y: zone.y + zone.height,
    width,
    height: 2 * TRAY_PAD + rows * TRAY_ROW + (count > 0 ? TRAY_FOOT : 0),
  };
}

/** How often the drag is looked at while the tray is on: often while a
 *  button is down or the tray shows, seldom otherwise. */
export const TRAY_TICK_MS = 50;
export const TRAY_IDLE_TICK_MS = 200;
/** How long the pointer rests on the hot zone, with no drag, before a tray
 *  that holds files opens. */
export const TRAY_HOVER_MS = 400;
/** How long the pointer is away from the tray and its zone before it
 *  closes. */
export const TRAY_LEAVE_MS = 700;

/** What the tray's watch sees at one moment. */
export interface TrayLook extends DragLook {
  /** Since the watch began. */
  ms: number;
  pointer: { x: number; y: number };
  /** The hot zone of the display the pointer is on. */
  zone: TrayRect;
  /** Where the tray is, while it shows. */
  tray: TrayRect | null;
  /** How many files it holds. */
  count: number;
  /** Something keeps it open, whatever the pointer does: its menu, a drag
   *  out of it, or the keys it was opened with. */
  held: boolean;
}

const LEFT = 1;

/**
 * When the tray opens and closes, a look at a time. A drag is a press of
 * the left button during which macOS began a drag: dragging a window or
 * selecting text begins none. A drag that reaches the hot zone opens the
 * tray; so does the pointer resting there, with no button down, while it
 * holds files. It closes once the pointer has been away from it and its
 * zone for a moment, unless something holds it open.
 */
export class EdgeTrayWatch {
  /** How many drags macOS had begun when the left button was last up. */
  private countUp: number | null = null;
  /** How many it had begun as this press began. */
  private countAtPress: number | null = null;
  private zoneSince: number | null = null;
  private awaySince: number | null = null;

  /** Whether a drag is under way now: as of the last look. */
  dragging = false;

  look(now: TrayLook): 'open' | 'close' | null {
    const down = (now.buttons & LEFT) !== 0;
    if (down) {
      // The press began between two looks: the count it began at is the
      // one seen last with the button up, as a drag may have begun since.
      this.countAtPress ??= this.countUp ?? now.dragCount;
      this.dragging = now.dragCount !== this.countAtPress;
    } else {
      this.countUp = now.dragCount;
      this.countAtPress = null;
      this.dragging = false;
    }
    const inZone = isIn(now.pointer, now.zone);
    if (!now.tray) {
      this.awaySince = null;
      if (this.dragging && inZone) return this.opened();
      if (!down && inZone && now.count > 0) {
        this.zoneSince ??= now.ms;
        if (now.ms - this.zoneSince >= TRAY_HOVER_MS) return this.opened();
      } else {
        this.zoneSince = null;
      }
      return null;
    }
    if (now.held || inZone || isIn(now.pointer, now.tray)) {
      this.awaySince = null;
      return null;
    }
    this.awaySince ??= now.ms;
    if (now.ms - this.awaySince < TRAY_LEAVE_MS) return null;
    this.awaySince = null;
    return 'close';
  }

  /** How long until the next look: soon while anything may happen. */
  nextTick(now: Pick<TrayLook, 'buttons' | 'tray' | 'pointer' | 'zone'>) {
    const near = now.pointer.y < now.zone.y + now.zone.height * 2;
    return now.tray || now.buttons & LEFT || near
      ? TRAY_TICK_MS
      : TRAY_IDLE_TICK_MS;
  }

  private opened(): 'open' {
    this.zoneSince = null;
    this.awaySince = null;
    return 'open';
  }
}

/** What the tray's page does with a key, while it has them: ↑ and ↓ move,
 *  ↵ opens, ⌫ takes the row out, Esc closes. Null for any other key. */
export function trayKeyOf(
  key: string,
): 'up' | 'down' | 'open' | 'remove' | 'hide' | null {
  switch (key) {
    case 'ArrowUp':
      return 'up';
    case 'ArrowDown':
      return 'down';
    case 'Enter':
      return 'open';
    case 'Backspace':
    case 'Delete':
      return 'remove';
    case 'Escape':
      return 'hide';
    default:
      return null;
  }
}
