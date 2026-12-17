import path from 'node:path';

import {
  app,
  Menu,
  type MenuItemConstructorOptions,
  nativeImage,
  Tray,
} from 'electron';

import { brand } from 'offlane-core/shared/brand';
import { SECOND } from 'offlane-core/shared/launcher/timers';
import type { WorkSessionLine } from 'offlane-core/shared/launcher/workSessions';
import type { GaugeItem } from './gauges';

import { trayText, trayTitle, trayToolTip } from './trayMenu';

/** Black on transparent, and named …Template, so macOS draws it to suit the
 *  menu bar; the @2x beside it is found by name. */
const iconFile = () =>
  path.join(
    app.isPackaged
      ? process.resourcesPath
      : path.join(app.getAppPath(), 'assets', 'brand'),
    'trayTemplate.png',
  );

/**
 * The menu bar icon. Its menu is made each time it opens, so what it lists is
 * never old: at once, or once the core has said what it lists.
 */
export function createTray(
  menu: () =>
    | MenuItemConstructorOptions[]
    | Promise<MenuItemConstructorOptions[]>,
): Tray {
  const tray = new Tray(iconFile());
  tray.setToolTip(brand.productName);
  const popUp = (items: MenuItemConstructorOptions[]) => {
    if (!tray.isDestroyed()) {
      tray.popUpContextMenu(Menu.buildFromTemplate(items));
    }
  };
  const open = () => {
    const items = menu();
    if (!(items instanceof Promise)) return popUp(items);
    items.then(popUp, (error: unknown) =>
      console.error('[launcher] The menu couldn’t be made:', error),
    );
  };
  tray.on('click', open);
  tray.on('right-click', open);
  return tray;
}

/**
 * A gauge's item in the menu bar: words alone, no picture, in digits of
 * one width so it doesn't change size as they change. Its menu is asked for
 * each time it is clicked, as the gauge's details are read only then.
 */
export function createGaugeItem(
  menu: () => Promise<MenuItemConstructorOptions[]>,
): GaugeItem {
  const tray = new Tray(nativeImage.createEmpty());
  const open = () => {
    menu().then(
      (items) => {
        if (!tray.isDestroyed()) {
          tray.popUpContextMenu(Menu.buildFromTemplate(items));
        }
      },
      (error: unknown) =>
        console.error('[launcher] The gauge’s menu couldn’t be made:', error),
    );
  };
  tray.on('click', open);
  tray.on('right-click', open);
  return {
    setTitle: (title) => {
      if (!tray.isDestroyed()) {
        tray.setTitle(title, { fontType: 'monospacedDigit' });
      }
    },
    setLabel: (label) => {
      if (!tray.isDestroyed()) tray.setToolTip(label);
    },
    destroy: () => {
      if (!tray.isDestroyed()) tray.destroy();
    },
  };
}

/** How long what couldn't be notified stays beside the icon. */
const SAY_MS = 60_000;

/** The time left of the timer that ends next, and of a work session under
 *  way, and the next event, beside the menu bar icon, and the red sign
 *  while every microphone is muted. */
export class TrayClock {
  private timer: ReturnType<typeof setTimeout> | null = null;
  private said: { text: string; until: number } | null = null;

  constructor(
    private readonly tray: () => Tray | null,
    /** When it ends; null for none. */
    private readonly ends: () => number | null,
    /** Whether every microphone is muted. */
    private readonly micsMuted: () => boolean,
    /** The work session under way, as the core last said it; null for
     *  none. */
    private readonly session: () => WorkSessionLine | null,
    /** The next event and its countdown, where that line is on; null for
     *  none. */
    private readonly agenda: () => string | null = () => null,
  ) {}

  /** Says something there for a while instead. */
  say(text: string): void {
    this.said = { text, until: Date.now() + SAY_MS };
    this.update();
  }

  /** Draws it, and again as each second passes while there is a
   *  countdown. */
  update(): void {
    if (this.timer) clearTimeout(this.timer);
    this.timer = null;
    const tray = this.tray();
    if (!tray || tray.isDestroyed()) return;
    const now = Date.now();
    if (this.said && this.said.until <= now) this.said = null;
    const timerEnds = this.ends();
    const session = this.session();
    const text = trayText(
      {
        said: this.said?.text ?? null,
        session,
        timerEnds,
        agenda: this.agenda(),
      },
      now,
    );
    const muted = this.micsMuted();
    tray.setTitle(trayTitle(text, muted), { fontType: 'monospacedDigit' });
    tray.setToolTip(trayToolTip(brand.productName, muted, session, now));
    if (this.said) {
      this.timer = setTimeout(() => this.update(), this.said.until - now);
      return;
    }
    // Just after the next second of whichever countdown turns first, so
    // none is skipped.
    const waits = [timerEnds, session?.until ?? null]
      .filter((end): end is number => end !== null)
      .map((end) => {
        const left = end - now;
        return left > 0 ? left % SECOND || SECOND : SECOND;
      });
    if (waits.length > 0) {
      this.timer = setTimeout(() => this.update(), Math.min(...waits) + 5);
    }
  }
}
