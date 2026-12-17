// SPDX-License-Identifier: GPL-3.0-or-later
// The Top-Edge Tray on screen: one window, at the top centre of the display
// the pointer is on, opened by a drag that reaches the hot zone there (or by
// the pointer resting on it while the tray holds files, or by the core) and
// closed once the pointer has gone. What it holds is the core's: this draws
// it, tells the core what was dropped and taken out, and does with a held
// file what only the screen can (open it, show it in Finder, share it, drag
// it out). Its page is told names and pictures; only main knows the paths.
// No Electron import: the window, the displays, the drag and the person's
// own actions are passed in, so unit tests drive this with fakes (see
// edgeTrayWindow.ts for the real ones).
import {
  EDGE_TRAY_OFF,
  type EdgeTrayAct,
  type EdgeTrayChoice,
  type EdgeTrayState,
  type EdgeTrayView,
  EdgeTrayWatch,
  type TrayDisplay,
  type TrayRect,
  TRAY_CHOICE,
  droppedPathsOf,
  edgeTrayActOf,
  edgeTrayMenu,
  edgeTrayRows,
  isTrayIcon,
  recipeOfChoice,
  toolOfChoice,
  trayBounds,
  type TrayRecipe,
  trayZone,
} from '../../../shared/launcher/edgeTray';
import type { DragLook } from '../../../shared/launcher/dragPhase';

/** The tray's window, as this uses it. */
export interface EdgeTrayWindow {
  /** Its page, by its number, to tell that a message came from it. */
  readonly pageId: number;
  setBounds(bounds: TrayRect): void;
  /** Tells its page what to show; null for nothing. */
  send(view: EdgeTrayView | null): void;
  /** Shows it once its page has what to draw: with the keys, or without
   *  them, leaving them with the app in front. */
  show(keys: boolean): void;
  hide(): void;
  destroy(): void;
  /** Drags these files out of it, as its page began to. */
  dragOut(paths: string[]): void;
  /** A row's menu, at the pointer; `picked` with the choice's id, and
   *  `closed` once it has gone, picked from or not. */
  menu(
    choices: EdgeTrayChoice[],
    picked: (id: string) => void,
    closed: () => void,
  ): void;
  /** The system's share menu for these files, at the pointer (AirDrop,
   *  Messages, Mail); `closed` once it has gone. */
  share(paths: string[], closed: () => void): void;
}

export interface EdgeTrayDeps {
  /** Makes the tray's window, hidden; `lostKeys` is called when another
   *  window takes the keys from it while it shows. */
  make(lostKeys: () => void): EdgeTrayWindow;
  pointer(): { x: number; y: number };
  /** The display a point is on. */
  display(point: { x: number; y: number }): TrayDisplay;
  /** Which buttons are down and how many drags macOS has begun; null where
   *  that can't be read, and then no drag opens the tray. */
  dragState(): DragLook | null;
  /** A file's icon, as Finder shows it, as a PNG data URL; null if it has
   *  none. */
  icon(path: string): Promise<string | null>;
  open(path: string): void;
  reveal(path: string): void;
  /** Told to the core. */
  dropped(paths: string[]): void;
  remove(ids: string[]): void;
  clear(): void;
  send(ids: string[], toolId: string): void;
  /** The person's recipes that take a file, by its name, for its row's
   *  menu: asked each time the menu opens. Without it, the menu offers no
   *  recipe. */
  recipesFor?: (name: string) => Promise<TrayRecipe[]>;
  /** Runs a kept recipe, by its id, on rows, as the core does: it asks
   *  first what the recipe asks at each run, or shows the run's card. */
  runRecipe?: (ids: string[], recipeId: string) => void;
  /** Calls back after a time; what it answers stops it. The clock's own
   *  timer unless a test gives another. */
  later?: (fn: () => void, ms: number) => () => void;
  /** The time, in ms; the clock's unless a test gives another. */
  now?: () => number;
}

const clockLater = (fn: () => void, ms: number) => {
  const timer = setTimeout(fn, ms);
  return () => clearTimeout(timer);
};

/** How long a row's menu waits for the person's recipes, in ms. */
export const RECIPES_WAIT_MS = 1500;

/** The most icons kept, by path, so a long-lived tray doesn't grow. */
const MAX_ICONS = 400;

export class EdgeTray {
  private state: EdgeTrayState = EDGE_TRAY_OFF;
  private window: EdgeTrayWindow | null = null;
  /** Where it shows, and whether with the keys; null while closed. */
  private shown: {
    bounds: TrayRect;
    display: TrayDisplay;
    keys: boolean;
  } | null = null;
  private watch = new EdgeTrayWatch();
  /** Stops the next look; null while nothing is watched. */
  private stopTick: (() => void) | null = null;
  private began = 0;
  /** How many of its menus are open: a row's, and the share menu one of
   *  its choices opens. */
  private menusOpen = 0;
  /** Files are being dragged out of it, until the button is let go. */
  private draggingOut = false;
  /** Icons found, by path, and those being looked for. */
  private readonly icons = new Map<string, string>();
  private readonly finding = new Set<string>();
  private readonly later: NonNullable<EdgeTrayDeps['later']>;
  private readonly clock: () => number;

  constructor(private readonly deps: EdgeTrayDeps) {
    this.later = deps.later ?? clockLater;
    this.clock = deps.now ?? Date.now;
  }

  /** What the core says the tray is now. Turned off, it closes, and the
   *  drag is no longer watched. */
  setState(state: EdgeTrayState): void {
    this.state = state;
    if (!state.on) {
      this.hide();
      this.stopWatching();
      return;
    }
    this.startWatching();
    this.forgetIcons();
    if (this.shown) this.place(this.shown.display, this.shown.keys);
  }

  /** As the core asks: opens it on the display with the pointer, with the
   *  keys, as from a command. Not while it is off. */
  show(): void {
    if (!this.state.on) return;
    this.place(this.deps.display(this.deps.pointer()), true);
  }

  /** Closes it; it keeps what it holds. */
  hide(): void {
    if (!this.shown) return;
    this.shown = null;
    this.draggingOut = false;
    this.window?.hide();
    // Its page keeps nothing of what it showed.
    this.window?.send(null);
  }

  /** The core can no longer say what the tray holds, or the launcher was
   *  turned off or stood down: it closes, and nothing is watched. */
  off(): void {
    this.setState(EDGE_TRAY_OFF);
  }

  /** Gone for good, its window with it, as the launcher is turned off. */
  destroy(): void {
    this.off();
    this.window?.destroy();
    this.window = null;
    this.icons.clear();
  }

  /** Whether it shows now. */
  isShown(): boolean {
    return this.shown !== null;
  }

  /**
   * Files let go of on the tray, by the paths its preload found, which are
   * untrusted: taken only from the tray's own page while it shows, and only
   * as whole paths. Whether they were taken.
   */
  droppedFrom(pageId: number, value: unknown): boolean {
    if (!this.fromTray(pageId)) return false;
    const paths = droppedPathsOf(value);
    if (!paths) return false;
    this.deps.dropped(paths);
    return true;
  }

  /** Something the tray's page asked, which is untrusted: taken only from
   *  its page while it shows, and only of rows it shows. Whether it was. */
  actFrom(pageId: number, value: unknown): boolean {
    if (!this.fromTray(pageId)) return false;
    const act = edgeTrayActOf(value, this.state);
    if (!act) return false;
    this.carry(act);
    return true;
  }

  private carry(act: EdgeTrayAct): void {
    switch (act.do) {
      case 'open': {
        const path = this.pathOf(act.id);
        if (path) this.deps.open(path);
        return;
      }
      case 'dragOut': {
        const paths = act.ids.flatMap((id) => this.pathOf(id) ?? []);
        if (paths.length === 0 || !this.window) return;
        // Kept open until the button is let go, wherever it goes.
        this.draggingOut = true;
        this.window.dragOut(paths);
        return;
      }
      case 'menu':
        this.openMenu(act.id);
        return;
      case 'remove':
        this.deps.remove(act.ids);
        return;
      case 'clear':
        this.deps.clear();
        return;
      case 'hide':
        this.hide();
        return;
    }
  }

  private openMenu(id: string): void {
    const item = this.state.items.find((held) => held.id === id);
    if (!item || !this.window) return;
    /** One more menu open, and how it is told it has gone: once. */
    const opened = () => {
      this.menusOpen += 1;
      let gone = false;
      return () => {
        if (gone) return;
        gone = true;
        this.menusOpen = Math.max(this.menusOpen - 1, 0);
      };
    };
    // Counted as open while the recipes are asked for, so the tray stays.
    const closed = opened();
    const recipesFor = this.deps.recipesFor;
    if (!recipesFor || item.missing) {
      this.showMenu(id, edgeTrayMenu(item), opened, closed);
      return;
    }
    // A core that doesn't answer in time leaves the menu without recipes,
    // rather than the tray held open for good.
    let stop = () => {};
    const late = new Promise<TrayRecipe[]>((resolve) => {
      stop = this.later(() => resolve([]), RECIPES_WAIT_MS);
    });
    Promise.race([recipesFor(item.name), late])
      .catch((error: unknown) => {
        console.warn('[launcher] The tray’s recipes couldn’t be read:', error);
        return [];
      })
      .then((recipes) => {
        stop();
        // What is shown is of the tray as it is now: the row, or the tray,
        // may have gone meanwhile.
        const now = this.state.items.find((held) => held.id === id);
        if (!now || !this.shown) return closed();
        this.showMenu(id, edgeTrayMenu(now, recipes), opened, closed);
      })
      .catch((error: unknown) => {
        closed();
        console.warn('[launcher] The tray’s menu couldn’t be shown:', error);
      });
  }

  /** Shows a row's menu, and does what is picked from it. */
  private showMenu(
    id: string,
    choices: EdgeTrayChoice[],
    opened: () => () => void,
    closed: () => void,
  ): void {
    const window = this.window;
    if (!window) return closed();
    const offered = new Set(
      choices.flatMap((choice) =>
        (choice.submenu ?? []).map((one) => recipeOfChoice(one.id)),
      ),
    );
    window.menu(
      choices,
      (choice) => {
        // What was picked is of the tray as it is now: the row may have
        // gone while the menu was open.
        const now = this.state.items.find((held) => held.id === id);
        if (!now) return;
        const here = now.missing ? null : now.path;
        switch (choice) {
          case TRAY_CHOICE.open:
            if (here) this.deps.open(here);
            return;
          case TRAY_CHOICE.reveal:
            if (here) this.deps.reveal(here);
            return;
          case TRAY_CHOICE.share:
            if (!here || !this.window) return;
            this.window.share([here], opened());
            return;
          case TRAY_CHOICE.remove:
            this.deps.remove([id]);
            return;
        }
        const toolId = toolOfChoice(choice);
        if (toolId && now.sendTo?.some((tool) => tool.id === toolId)) {
          this.deps.send([id], toolId);
          return;
        }
        // Only a recipe the menu offered, on a file that can be found.
        const recipeId = recipeOfChoice(choice);
        if (recipeId && offered.has(recipeId) && here) {
          this.deps.runRecipe?.([id], recipeId);
        }
      },
      closed,
    );
  }

  /** Where a row's file is now, if it can be found. */
  private pathOf(id: string): string | null {
    const item = this.state.items.find((held) => held.id === id);
    return item && !item.missing ? item.path : null;
  }

  private fromTray(pageId: number): boolean {
    return this.shown !== null && this.window?.pageId === pageId;
  }

  /** Puts the tray on a display, sized for what it holds, and shows it. */
  private place(display: TrayDisplay, keys: boolean): void {
    const window = this.ensureWindow();
    const bounds = trayBounds(display, this.state.items.length);
    // Opened by a drag, then by a command: it takes the keys then.
    const withKeys = keys || (this.shown?.keys ?? false);
    this.shown = { bounds, display, keys: withKeys };
    window.setBounds(bounds);
    this.findIcons();
    this.draw();
    window.show(withKeys);
  }

  /** Tells its page what to show now. */
  private draw(): void {
    if (!this.shown) return;
    this.window?.send({
      rows: edgeTrayRows(this.state, this.icons),
      keys: this.shown.keys,
    });
  }

  private ensureWindow(): EdgeTrayWindow {
    this.window ??= this.deps.make(() => {
      // Clicking elsewhere closes a tray opened with the keys, but not as
      // its own menu or a drag out of it takes them.
      if (this.shown?.keys && this.menusOpen === 0 && !this.draggingOut) {
        this.hide();
      }
    });
    return this.window;
  }

  /** The paths of what it holds that can be found. */
  private heldPaths(): Set<string> {
    return new Set(
      this.state.items.filter((item) => !item.missing).map((item) => item.path),
    );
  }

  /** Forgets the icons of files it no longer holds. Nothing is read. */
  private forgetIcons(): void {
    const paths = this.heldPaths();
    for (const path of this.icons.keys()) {
      if (!paths.has(path)) this.icons.delete(path);
    }
  }

  /**
   * Looks for the icons of what it holds that it hasn't yet, and redraws
   * as each is found. Only as the tray shows: finding an icon reads the
   * file, and what the core says it holds comes as the app starts, when a
   * file on the Desktop or in Documents or Downloads would have macOS ask
   * the person for that folder before they have touched the tray.
   */
  private findIcons(): void {
    this.forgetIcons();
    for (const path of this.heldPaths()) {
      if (this.icons.has(path) || this.finding.has(path)) continue;
      if (this.icons.size + this.finding.size >= MAX_ICONS) break;
      this.finding.add(path);
      this.deps
        .icon(path)
        .then((icon) => {
          this.finding.delete(path);
          if (!isTrayIcon(icon)) return;
          // Only if it is still held.
          if (!this.state.items.some((item) => item.path === path)) return;
          this.icons.set(path, icon);
          this.draw();
        })
        .catch(() => {
          // Drawn without its icon.
          this.finding.delete(path);
        });
    }
  }

  private startWatching(): void {
    if (this.stopTick) return;
    this.watch = new EdgeTrayWatch();
    this.began = this.clock();
    this.schedule(0);
  }

  private stopWatching(): void {
    this.stopTick?.();
    this.stopTick = null;
  }

  private schedule(ms: number): void {
    this.stopTick = this.later(() => this.tick(), ms);
  }

  /** One look at the drag and the pointer, and the next one scheduled. */
  private tick(): void {
    this.stopTick = null;
    if (!this.state.on) return;
    const drag = this.deps.dragState();
    const pointer = this.deps.pointer();
    const display = this.deps.display(pointer);
    const zone = trayZone(display);
    const buttons = drag?.buttons ?? 0;
    // The drag out of it is over once the button is let go.
    if (this.draggingOut && !(buttons & 1)) this.draggingOut = false;
    const look = {
      ms: this.clock() - this.began,
      // Without the drag's state, no drag is seen: only resting opens it.
      buttons,
      dragCount: drag?.dragCount ?? 0,
      pointer,
      zone,
      tray: this.shown?.bounds ?? null,
      count: this.state.items.length,
      held:
        this.menusOpen > 0 || this.draggingOut || (this.shown?.keys ?? false),
    };
    const step = this.watch.look(look);
    if (step === 'open') this.place(display, false);
    if (step === 'close') this.hide();
    this.schedule(
      this.watch.nextTick({ ...look, tray: this.shown?.bounds ?? null }),
    );
  }
}
