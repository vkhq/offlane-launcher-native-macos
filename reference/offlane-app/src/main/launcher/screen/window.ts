import path from 'node:path';

import { app, BrowserWindow, screen } from 'electron';

import {
  type Bounds,
  MENU_FRAME,
  PANEL_IPC,
  PANEL_HEIGHT,
  PANEL_RADIUS,
  PANEL_WIDTH,
  panelBounds,
  panelRadius,
  type PanelShown,
} from '../../../shared/launcher/size';
import {
  DRAG_LIMIT_MS,
  DRAG_TICK_MS,
  DROP_GRACE_MS,
  DragWatch,
  type DragLook,
} from '../../../shared/launcher/dragPhase';
import {
  PREVIEW_TICK_MS,
  PreviewWatch,
} from '../../../shared/launcher/preview';
import { swallowedInPanel } from '../../../shared/launcher/quitKey';
import {
  type InterfaceSize,
  type ReturnAfter,
} from 'offlane-core/shared/launcher/panel';
import { LAUNCHER_IPC } from 'offlane-core/shared/launcher/types';
import {
  canRoundCorners,
  setContinuousCorners,
  setDarkAppearance,
  keepInactive,
} from './appearance';
import { experimentOn } from '../../experiments';
import { recoverPage } from '../../pageRecovery';
import { logWindowLife } from '../../windowLog';
import { hiddenSaving } from './hiddenSaving';
import { quickLookState } from './quickLook';
import { forgetAfterMs, keepsAtHide, keptAtShow, revealGate } from './showGate';

declare const LAUNCHER_WINDOW_WEBPACK_ENTRY: string;
declare const LAUNCHER_WINDOW_PRELOAD_WEBPACK_ENTRY: string;

/** How long hiding waits for the page to clear itself (see hide below). */
const HIDE_TIMEOUT_MS = 120;

/** How long after one window loses the keys it is seen which has them: the
 *  panel's, its menu's, or none of them. */
const FOCUS_SETTLE_MS = 40;

/** How long showing waits for the page's first fresh frame (see show). */
const SHOW_TIMEOUT_MS = 150;

/** How long showing waits to hear whether the panel's place was kept. Not
 *  told in time, the page is told it wasn't, and shows main search. */
const KEPT_TIMEOUT_MS = 100;

/** How the panel is drawn and kept, as Settings › Launcher says. */
export interface PanelLook {
  /** How large it is drawn. */
  interfaceSize: InterfaceSize;
  /** Whether only the search field shows until something is typed. */
  slimStart: boolean;
  /** How long a hidden panel keeps what was typed and the view it was in,
   *  in seconds: not at all, a while, or until it shows again. */
  returnAfter: ReturnAfter;
}

const PLAIN_LOOK: PanelLook = {
  interfaceSize: 'default',
  slimStart: false,
  returnAfter: 0,
};

/**
 * A hotkey press this soon after the panel hid on losing focus is ignored.
 * Pressing the hotkey to close the panel can take focus from it first,
 * hiding it, and the press would then show it again at once.
 */
const TOGGLE_AFTER_BLUR_MS = 150;

/** The panel without its window: what the rest of the launcher uses, so
 *  it can stand for whichever panel exists (or none, while turned off). */
export type PanelHandle = Omit<PanelControl, 'window'>;

/** The launcher panel, and how main shows and hides it. */
export interface PanelControl {
  window: BrowserWindow;
  show(): void;
  /** Hides the panel once its page has cleared itself (see below);
   *  resolves when it is hidden, or at once if it already was. */
  hide(): Promise<void>;
  toggle(): void;
  isVisible(): boolean;
  /** Shows a file in Quick Look over the panel, or closes the preview that
   *  is up. */
  preview(file: string): void;
  /** While true, losing the keys doesn't hide it: a file is being chosen. */
  hold(on: boolean): void;
  /** Keeps it open when it loses the keys, or no longer; until it hides. */
  keepOpen(on: boolean): void;
  isKeptOpen(): boolean;
  /** Something was dropped on it: it stays, and takes the keys. */
  droppedOn(): void;
  /** Files are dragged out of it: it stays until they are let go of, and
   *  hides if that was elsewhere. */
  dragOut(files: string[]): Promise<void>;
  /** The page has drawn in the menu window it opened: show it. */
  showMenu(): void;
  /** Makes the menu's window this tall, its top where it is; `height` is
   *  from the page, and untrusted. */
  sizeMenu(height: unknown): void;
  /** The page says only its search field shows, or no longer: the panel
   *  is made as tall as that, where Slim Start is on. `on` is from the
   *  page, and untrusted. */
  slim(on: unknown): void;
  /** The page has cleared itself after `will-hide`: hide now. */
  ready(): void;
  /** The page has drawn the show it was last told of, by its number,
   *  which is from the page and untrusted: reveal it. */
  painted(seq: unknown): void;
}

const isBuilt = () => LAUNCHER_WINDOW_WEBPACK_ENTRY.startsWith('file:');

/**
 * The panel's page: the dev server's address, or app:// when built. Always
 * the page's file, never its folder: app:// answers any path that isn't a
 * file with the main window's page (serveRenderer in ../index.ts).
 */
export const pageUrl = () =>
  isBuilt()
    ? 'app://bundle/launcher_window/index.html'
    : LAUNCHER_WINDOW_WEBPACK_ENTRY;

/** What every URL of the panel's page starts with, for IPC sender checks. */
export const launcherOrigin = () =>
  isBuilt()
    ? 'app://bundle/launcher_window'
    : LAUNCHER_WINDOW_WEBPACK_ENTRY.replace(/\/index\.html$/, '');

/**
 * Creates the launcher's floating panel, hidden. It lives as long as the
 * app: closing it only hides it, until the app is quitting.
 *
 * A 'panel' window takes keys over another app without bringing Offlane to
 * the front, and stays on the current Space, full-screen ones included, with
 * plain show().
 */
export function createPanel(
  isQuitting: () => boolean,
  /** Called as it shows: whether it shows what it had as it hid. */
  onShown: () => boolean | Promise<boolean> = () => false,
  /** Where the display to show on is; null for the pointer's. */
  showAt: () => { x: number; y: number } | null = () => null,
  /** Which mouse buttons are down, and how often a drag has begun; null
   *  where macOS can't be asked. */
  dragState: () => DragLook | null = () => null,
  /** How it is drawn and kept, as it is set now. */
  look: () => PanelLook = () => PLAIN_LOOK,
  /** Whether its glass is macOS's dark one, as the launcher's own colours
   *  are drawn on, or the light one, for a colour scheme's light set. */
  dark = true,
  /** Called each time the page drops its views: what main keeps for the
   *  rows they show can go with them. */
  forgot: () => void = () => {},
): PanelControl {
  // Its own continuous corner, set below, where the native part can; the
  // system's rounded one otherwise.
  const continuous = canRoundCorners();
  const window = new BrowserWindow({
    type: 'panel',
    show: false,
    // Drawn while hidden, so its first showing isn't blank.
    paintWhenInitiallyHidden: true,
    frame: false,
    resizable: false,
    movable: false,
    minimizable: false,
    maximizable: false,
    fullscreenable: false,
    skipTaskbar: true,
    hiddenInMissionControl: true,
    hasShadow: true,
    roundedCorners: !continuous,
    // macOS's HUD material, translucent and blurring what lies behind, made
    // dark below. Kept active, as the panel is shown while another app
    // stays the active one.
    vibrancy: 'hud',
    visualEffectState: 'active',
    backgroundColor: '#00000000',
    width: PANEL_WIDTH,
    height: PANEL_HEIGHT,
    webPreferences: {
      preload: LAUNCHER_WINDOW_PRELOAD_WEBPACK_ENTRY,
      sandbox: true,
      contextIsolation: true,
      nodeIntegration: false,
      // Hidden, it keeps painting, so it can reset itself before it shows.
      backgroundThrottling: false,
      spellcheck: false,
    },
  });
  logWindowLife(window, 'launcher');
  // Dark even while the rest of the app is light; left light, as the app
  // is, only for a light set of colours.
  if (dark) setDarkAppearance(window);
  // The panel's corner, as the native launcher's: its material and the page
  // are clipped to it, and its shadow follows.
  if (continuous) setContinuousCorners(window, PANEL_RADIUS);
  // Above other apps' windows, full-screen ones included, on every Space;
  // skipTransformProcessType keeps the Dock icon from flickering.
  window.setAlwaysOnTop(true, 'pop-up-menu');
  window.setVisibleOnAllWorkspaces(true, {
    visibleOnFullScreen: true,
    skipTransformProcessType: true,
  });
  keepInactive(window);

  /** The size its continuous corner was last cut for; null once its
   *  material has been made again, which drops the corner (see below). */
  let cornerFor: InterfaceSize | null = 'default';
  /**
   * What the hidden panel gives back, where an experiment asks for it: its
   * page throttled again after a while, and its material dropped. Both are
   * taken back at the start of a show, before the page draws; material
   * made again has lost its corner, which the show then cuts again.
   */
  const saving = hiddenSaving({
    throttle: experimentOn('throttle-hidden', app.isPackaged),
    bare: experimentOn('bare-hidden', app.isPackaged),
    setThrottling: (on) => {
      if (!window.isDestroyed()) window.webContents.setBackgroundThrottling(on);
    },
    setMaterial: (on) => {
      if (window.isDestroyed()) return;
      window.setVibrancy(on ? 'hud' : null);
      if (on) cornerFor = null;
    },
  });

  // The panel's page never navigates, and opens no window but a menu's.
  window.webContents.on('will-navigate', (event) => event.preventDefault());

  /** The menu's window, while one is open. */
  let menu: BrowserWindow | null = null;
  // Blank, and drawn in by the panel's page, so it needs no preload: it can
  // ask nothing of main itself.
  window.webContents.setWindowOpenHandler(({ url, frameName }) =>
    url === 'about:blank' &&
    frameName.startsWith(`${MENU_FRAME}-`) &&
    isVisible() &&
    !hiding
      ? {
          action: 'allow',
          overrideBrowserWindowOptions: {
            type: 'panel',
            parent: window,
            show: false,
            frame: false,
            resizable: false,
            movable: false,
            minimizable: false,
            maximizable: false,
            fullscreenable: false,
            skipTaskbar: true,
            hiddenInMissionControl: true,
            hasShadow: true,
            roundedCorners: true,
            vibrancy: 'hud',
            visualEffectState: 'active',
            backgroundColor: '#00000000',
            webPreferences: {
              preload: undefined,
              sandbox: true,
              contextIsolation: true,
              nodeIntegration: false,
              spellcheck: false,
            },
          },
        }
      : { action: 'deny' },
  );
  window.webContents.on('did-create-window', (child) => {
    // One at a time: this takes the place of any there was.
    const before = menu;
    menu = child;
    before?.destroy();
    if (dark) setDarkAppearance(child);
    child.setAlwaysOnTop(true, 'pop-up-menu');
    child.setVisibleOnAllWorkspaces(true, {
      visibleOnFullScreen: true,
      skipTransformProcessType: true,
    });
    keepInactive(child);
    child.webContents.on('will-navigate', (event) => event.preventDefault());
    child.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
    child.on('blur', settleFocus);
    child.on('closed', () => {
      if (menu !== child) return;
      menu = null;
      // Back to the panel, unless it is going too.
      if (isVisible() && !hiding) window.focus();
    });
  });

  /** One of the two windows has lost the keys. If neither has them, they went
   *  to another app, and the panel hides; if the panel has, its menu goes. */
  const settleFocus = () =>
    setTimeout(() => {
      if (!menu || menu.isDestroyed() || !isVisible() || hiding) return;
      // Still to be shown: it hasn't had them yet.
      if (!menu.isVisible() || menu.isFocused()) return;
      if (window.isFocused()) menu.close();
      else if (!keptOpen && !window.webContents.isDevToolsFocused()) {
        blurHiddenAt = Date.now();
        void hide();
      }
    }, FOCUS_SETTLE_MS);

  // Closing (Cmd+W in the panel, say) hides it; only quitting closes it.
  window.on('close', (event) => {
    if (isQuitting()) return;
    event.preventDefault();
    window.hide();
    saving.hidden();
  });

  void window.loadURL(pageUrl());

  /** The hide under way: waiting for the page's `ready`, or its timeout. */
  let hiding: ReturnType<typeof setTimeout> | null = null;
  /** Those waiting for the hide under way to end. */
  const waiting: (() => void)[] = [];
  const settle = () => {
    for (const resolve of waiting.splice(0)) resolve();
  };

  /** The preview being watched, while one is up. */
  let previewing: ReturnType<typeof setInterval> | null = null;
  /** Whether it has been told to close, which it takes a moment to do. */
  let closing = false;
  const endPreview = () => {
    if (previewing) clearInterval(previewing);
    previewing = null;
    closing = false;
  };
  const closePreview = () => {
    closing = true;
    window.closeFilePreview();
  };

  // ⌘R is the panel's own (Repeat): the View menu's Reload, which a
  // development build has, never takes it, nor ⌘⇧R.
  window.webContents.on('before-input-event', (_event, input) => {
    if (input.type !== 'keyDown') return;
    window.webContents.setIgnoreMenuShortcuts(
      input.meta && input.key.toLowerCase() === 'r',
    );
  });

  // ⌘Q does nothing in the panel: neither the page nor the app menu's ⌘Q,
  // which closes the app's windows, is given it. Esc still puts it away.
  window.webContents.on('before-input-event', (event, input) => {
    if (swallowedInPanel(input)) event.preventDefault();
  });

  // While a preview is up, keys still come to the panel's page. Those that
  // close a preview anywhere else close this one, and don't reach the page.
  window.webContents.on('before-input-event', (event, input) => {
    if (!previewing || input.type !== 'keyDown') return;
    const closes =
      input.key === 'Escape' ||
      input.key === ' ' ||
      (input.meta && input.key.toLowerCase() === 'y');
    if (!closes) return;
    event.preventDefault();
    if (!closing && !input.isAutoRepeat) closePreview();
  });

  /**
   * Quick Look takes the keyboard from the panel, with no event for it, nor
   * for being closed. So the preview is watched: the keyboard is taken back
   * as it opens; closed, the panel has the keyboard again by itself; and
   * when another app takes it, the panel hides as it would on blur.
   */
  const preview = (file: string) => {
    if (previewing) {
      if (!closing) closePreview();
      return;
    }
    // Unwatched, it could leave the panel stuck on screen.
    if (!isVisible() || hiding) return;
    if (!quickLookState()) throw new Error('Quick Look is unavailable');
    const watch = new PreviewWatch();
    previewing = setInterval(() => {
      const now = quickLookState();
      if (!now || !isVisible()) return endPreview();
      const step = watch.tick({
        open: now.open,
        keyboard: closing || now.keyboard || window.isFocused(),
      });
      if (step === 'focus') window.focus();
      else if (step === 'closed') endPreview();
      else if (step === 'hide') {
        if (keptOpen) closePreview();
        else void hide();
      }
    }, PREVIEW_TICK_MS);
    window.previewFile(file, path.basename(file));
  };

  const finishHide = () => {
    if (hiding) clearTimeout(hiding);
    // While it still counts as hiding: the keys don't come back to it.
    if (menu && !menu.isDestroyed()) menu.destroy();
    menu = null;
    hiding = null;
    if (!window.isDestroyed()) {
      window.hide();
      // After the panel: closing it first would hand the panel the keyboard.
      if (previewing) window.closeFilePreview();
      saving.hidden();
    }
    endPreview();
    endDragWatch();
    endDragOut();
    gate.end();
    setKeptOpen(false);
    forgetLater();
    settle();
  };

  /** A show waiting for the page's fresh frame, or its timeout. */
  let revealing: ReturnType<typeof setTimeout> | null = null;
  /** Which show's frame it waits for. */
  const gate = revealGate();

  /** The size the panel was last shown at. */
  let size: InterfaceSize = 'default';
  /** The work area of the display it was last shown on. */
  let shownOn: Bounds | null = null;
  /** Whether the page says only its search field shows. */
  let slim = false;
  /** Whether the page was told, as it last hid, to keep what it had. */
  let toldKeep = false;
  /** Waiting to tell a hidden page that the time its place is kept for is
   *  up. */
  let forgetting: ReturnType<typeof setTimeout> | null = null;
  const endForgetting = () => {
    if (forgetting) clearTimeout(forgetting);
    forgetting = null;
  };
  /**
   * The panel has hidden with its place kept. The service forgets what it
   * found once the time is up; so does the page, then, what was typed and
   * its views, rather than hold them for a panel nobody came back to. A
   * timer stands still while the Mac sleeps, so it may be late: as the
   * panel shows, the service's clock decides, not this.
   */
  const forgetLater = () => {
    endForgetting();
    const after = forgetAfterMs(look().returnAfter, toldKeep);
    if (after === null) return;
    forgetting = setTimeout(() => {
      forgetting = null;
      if (window.isDestroyed() || isVisible()) return;
      toldKeep = false;
      window.webContents.send(PANEL_IPC.forget);
      forgot();
    }, after);
  };
  /** Rises with each show: an answer for an older one is dropped. */
  let shows = 0;

  // Without its page it is blank and takes no keys, so it is put away, with
  // nothing kept. Shown again before the page is back, it is loaded at once,
  // and told of that show once it can hear it.
  let recovering = false;
  const recovery = recoverPage(window, {
    label: 'launcher',
    gone: () => {
      recovering = true;
      toldKeep = false;
      slim = false;
      // A page loaded again has no views.
      forgot();
      if (isVisible() || hiding) finishHide();
    },
  });
  window.webContents.on('did-finish-load', () => {
    if (!recovering) return;
    recovering = false;
    if (!isVisible() || hiding) return;
    shows += 1;
    tellShown(shows, false);
  });

  /** Puts the panel where it belongs on the display it shows on, as tall
   *  as what the page shows now. */
  const place = () => {
    if (!shownOn || window.isDestroyed()) return;
    window.setBounds(panelBounds(shownOn, size, slim && look().slimStart));
  };

  /** Tells the page it shows, and what: once, for the show it was for. */
  const tellShown = (show: number, kept: boolean) => {
    if (show !== shows || window.isDestroyed()) return;
    // Told: an answer that comes after this one finds its show has passed.
    shows += 1;
    const { slimStart } = look();
    const told: PanelShown = {
      kept,
      interfaceSize: size,
      slimStart,
      seq: show,
    };
    window.webContents.send(LAUNCHER_IPC.shown, told);
    // Told it can't keep what it had, the page drops its views.
    if (!kept) forgot();
  };

  const reveal = () => {
    if (revealing) clearTimeout(revealing);
    revealing = null;
    gate.end();
    if (!window.isDestroyed()) window.setOpacity(1);
  };

  /**
   * Showing waits for a fresh frame. While hidden, Chromium stops drawing
   * the panel, and after a while drops what it last drew: shown at once,
   * the panel would flash blank or stale before the page caught up. So it
   * is shown fully transparent, taking the keys at once, and made opaque
   * when the page says it has drawn this show's own rows, found for it, so
   * the first frame seen is the one that stays; or after 150 ms anyway.
   */
  const show = () => {
    // A show during a hide (the hotkey pressed again at once) cancels it;
    // the panel is still on screen, so it needs no reveal.
    const stillShown = isVisible();
    recovery.now();
    endForgetting();
    // What is on the page is what it shows: it was never hidden, or was
    // told to keep it as the hide now cancelled began.
    const live = stillShown && (!hiding || toldKeep);
    // Whatever the hidden panel gave back, taken again before it draws.
    if (!stillShown) saving.showing();
    if (hiding) {
      clearTimeout(hiding);
      hiding = null;
      settle();
    }
    // On the display the pointer is on, the main one, or the front
    // window's, centred, a little above the middle, at the size chosen.
    ({ interfaceSize: size } = look());
    shownOn = screen.getDisplayNearestPoint(
      showAt() ?? screen.getCursorScreenPoint(),
    ).workArea;
    place();
    if (continuous && cornerFor !== size) {
      setContinuousCorners(window, panelRadius(size));
      cornerFor = size;
    }
    if (!stillShown) {
      window.setOpacity(0);
      if (revealing) clearTimeout(revealing);
      revealing = setTimeout(reveal, SHOW_TIMEOUT_MS);
    }
    window.show();
    window.focus();
    // The page is told once it is known whether its place was kept, which
    // the service decides; asked of the core's own process, that takes a
    // moment, and is not waited for long. Where the page kept nothing as
    // it hid, it isn't waited for at all (keptAtShow).
    shows += 1;
    const show = shows;
    // Still transparent from a show a moment ago, it is revealed by this
    // show's frame now, not that one's.
    if (!stillShown || revealing) gate.wait(show);
    const kept = onShown();
    const told = keptAtShow({ live, toldKeep, kept });
    if (told !== null) {
      tellShown(show, told);
      // Not waited for, but a failure is still caught.
      if (typeof kept !== 'boolean') void kept.catch(() => false);
    } else if (typeof kept !== 'boolean') {
      const late = setTimeout(() => tellShown(show, false), KEPT_TIMEOUT_MS);
      void kept
        .catch(() => false)
        .then((answer) => {
          clearTimeout(late);
          tellShown(show, answer);
        });
    }
  };

  /**
   * Hiding is a handshake, so the next show doesn't flash what was there
   * before: Chromium shows a window's last frame when it comes back. The
   * page is told it will hide, clears itself, waits for that to be drawn
   * and says it is ready; then it hides. A page that doesn't answer within
   * 120 ms is hidden anyway. Where a hidden panel keeps its place, the page
   * is told to keep what was typed and the view it was in: as it shows
   * again it is told whether it still may.
   */
  const hide = (): Promise<void> => {
    if (!isVisible()) return Promise.resolve();
    const done = new Promise<void>((resolve) => waiting.push(resolve));
    if (hiding) return done;
    hiding = setTimeout(() => {
      console.warn(
        `[launcher] The page didn't answer will-hide in ${HIDE_TIMEOUT_MS} ms; hiding anyway.`,
      );
      finishHide();
    }, HIDE_TIMEOUT_MS);
    // Kept at all, for however long.
    toldKeep = keepsAtHide(look().returnAfter);
    window.webContents.send(LAUNCHER_IPC.willHide, toldKeep);
    // Told to keep nothing, the page drops its views as it hides.
    if (!toldKeep) forgot();
    return done;
  };

  const isVisible = () => !window.isDestroyed() && window.isVisible();

  /** A file is being chosen, in a window of its own. */
  let held = false;

  /** It stays when it loses the keys. */
  let keptOpen = false;
  const setKeptOpen = (on: boolean) => {
    if (keptOpen === on) return;
    keptOpen = on;
    if (!window.isDestroyed()) {
      window.webContents.send(LAUNCHER_IPC.keptOpen, on);
    }
  };

  /** The drag being watched, which began elsewhere as the panel lost the
   *  keys: it may be on its way here. */
  let dragging: ReturnType<typeof setInterval> | null = null;
  const endDragWatch = () => {
    if (dragging) clearInterval(dragging);
    dragging = null;
  };
  const hideOnBlur = () => {
    endDragWatch();
    blurHiddenAt = Date.now();
    void hide();
  };
  /** Stays while something is dragged from another app; whether it does. */
  const watchDrag = (): boolean => {
    const now = dragState();
    if (!now) return false;
    const watch = new DragWatch(now);
    if (watch.tick({ ...now, ms: 0 }) === 'hide') return false;
    endDragWatch();
    const began = Date.now();
    dragging = setInterval(() => {
      const look = dragState();
      // Back in the panel (a drop gives it the keys), or gone.
      if (!isVisible() || hiding || window.isFocused()) return endDragWatch();
      const ms = Date.now() - began;
      if (!look || ms > DRAG_LIMIT_MS) return hideOnBlur();
      if (watch.tick({ ...look, ms }) === 'hide') hideOnBlur();
    }, DRAG_TICK_MS);
    return true;
  };

  /** Files being dragged out of the panel, and watched until let go of. */
  let draggingOut: ReturnType<typeof setInterval> | null = null;
  const endDragOut = () => {
    if (draggingOut) clearInterval(draggingOut);
    draggingOut = null;
  };
  const dragOut = async (files: string[]): Promise<void> => {
    const [file] = files;
    if (!file) return;
    // As Finder shows it.
    const icon = await app.getFileIcon(file, { size: 'normal' });
    // Let go of before it could begin.
    const buttons = dragState()?.buttons ?? 1;
    if (!isVisible() || hiding || !(buttons & 1)) return;
    endDragOut();
    const began = Date.now();
    let endedAt: number | null = null;
    draggingOut = setInterval(() => {
      const look = dragState();
      const now = Date.now();
      if (!isVisible() || hiding) return endDragOut();
      if (look && look.buttons & 1 && now - began < DRAG_LIMIT_MS) return;
      endedAt ??= now;
      // The drop may still be on its way to the app it was let go of in.
      if (now - endedAt < DROP_GRACE_MS) return;
      endDragOut();
      const { x, y } = screen.getCursorScreenPoint();
      const at = window.getBounds();
      const inside =
        x >= at.x && x < at.x + at.width && y >= at.y && y < at.y + at.height;
      if (inside) window.focus();
      else if (!keptOpen) void hide();
    }, DRAG_TICK_MS);
    window.webContents.startDrag({ file, files, icon });
  };

  /** When the panel last hid on losing focus (see TOGGLE_AFTER_BLUR_MS). */
  let blurHiddenAt = 0;

  // Clicking anywhere else, or another app coming forward, hides it; except
  // while its DevTools has the focus.
  window.on('blur', () => {
    if (!isVisible() || hiding || held || keptOpen) return;
    // To where its files are dropped: the drag's own watch decides.
    if (draggingOut) return;
    if (menu) return void settleFocus();
    // Perhaps only its preview taking the keyboard: the watch decides.
    if (previewing) return;
    if (window.webContents.isDevToolsFocused()) return;
    // Perhaps to fetch something to drop on it.
    if (watchDrag()) return;
    hideOnBlur();
  });

  // A display added, removed or rearranged may leave the panel off screen
  // or on the wrong one: it hides, and shows on the right one next time.
  const hideOnDisplayChange = () => void hide();
  screen.on('display-added', hideOnDisplayChange);
  screen.on('display-removed', hideOnDisplayChange);
  screen.on('display-metrics-changed', hideOnDisplayChange);
  window.on('closed', () => {
    saving.end();
    endForgetting();
    endPreview();
    endDragWatch();
    endDragOut();
    screen.off('display-added', hideOnDisplayChange);
    screen.off('display-removed', hideOnDisplayChange);
    screen.off('display-metrics-changed', hideOnDisplayChange);
  });

  return {
    window,
    show,
    hide,
    toggle: () => {
      if (Date.now() - blurHiddenAt < TOGGLE_AFTER_BLUR_MS) return;
      // Kept open behind what is being worked in: to it, not away.
      if (isVisible() && !hiding && keptOpen && !window.isFocused()) {
        window.focus();
      } else if (isVisible() && !hiding) void hide();
      else show();
    },
    isVisible,
    hold: (on) => {
      held = on;
      if (!on && isVisible()) window.focus();
    },
    keepOpen: (on) => {
      if (isVisible() && !hiding) setKeptOpen(on);
    },
    isKeptOpen: () => keptOpen,
    droppedOn: () => {
      endDragWatch();
      if (isVisible() && !hiding) window.focus();
    },
    dragOut,
    preview,
    sizeMenu: (height) => {
      if (!menu || menu.isDestroyed()) return;
      if (!Number.isInteger(height)) return;
      const tall = Math.min(Math.max(height as number, 40), 600);
      menu.setBounds({ ...menu.getBounds(), height: tall });
    },
    showMenu: () => {
      if (!menu || menu.isDestroyed() || !isVisible() || hiding) return;
      menu.show();
      menu.focus();
    },
    painted: (seq) => {
      if (revealing && gate.painted(seq)) reveal();
    },
    slim: (on) => {
      slim = on === true;
      // Hidden or hiding, it is sized as it next shows.
      if (isVisible() && !hiding) place();
    },
    ready: () => {
      if (hiding) finishHide();
    },
  };
}
