import path from 'node:path';

import {
  app,
  Menu,
  type MenuItemConstructorOptions,
  nativeImage,
  Tray,
} from 'electron';

import { brand } from 'offlane-core/shared/brand';
import { SECOND, writeLeft } from 'offlane-core/shared/launcher/timers';
import type { GaugeItem } from './gauges';

import { trayTitle, trayToolTip } from './trayMenu';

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

/** The time left of the timer that ends next, beside the menu bar icon, and
 *  the red sign while every microphone is muted. */
export class TrayClock {
  private timer: ReturnType<typeof setTimeout> | null = null;
  private said: { text: string; until: number } | null = null;

  constructor(
    private readonly tray: () => Tray | null,
    /** When it ends; null for none. */
    private readonly ends: () => number | null,
    /** Whether every microphone is muted. */
    private readonly micsMuted: () => boolean,
  ) {}

  /** Says something there for a while instead. */
  say(text: string): void {
    this.said = { text, until: Date.now() + SAY_MS };
    this.update();
  }

  /** Draws it, and again as each second passes while there is one. */
  update(): void {
    if (this.timer) clearTimeout(this.timer);
    this.timer = null;
    const tray = this.tray();
    if (!tray || tray.isDestroyed()) return;
    const now = Date.now();
    if (this.said && this.said.until <= now) this.said = null;
    const ends = this.ends();
    const left = ends === null ? null : ends - now;
    const text = this.said?.text ?? (left === null ? '' : writeLeft(left));
    const muted = this.micsMuted();
    tray.setTitle(trayTitle(text, muted), { fontType: 'monospacedDigit' });
    tray.setToolTip(trayToolTip(brand.productName, muted));
    if (this.said) {
      this.timer = setTimeout(() => this.update(), this.said.until - now);
    } else if (left !== null) {
      // Just after the next second, so none is skipped.
      const wait = left > 0 ? left % SECOND || SECOND : SECOND;
      this.timer = setTimeout(() => this.update(), wait + 5);
    }
  }
}
