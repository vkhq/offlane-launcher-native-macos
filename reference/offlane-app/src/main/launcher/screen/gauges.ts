// SPDX-License-Identifier: GPL-3.0-or-later
// The menu bar's gauges: an item of its own for each the person turned on,
// beside Offlane's icon, and the menu each opens. The core says what each
// shows and lists; this only puts it there. No Electron import but its
// types: the menu bar items are made by what is passed in, so unit tests
// drive this with fakes.
import type { MenuItemConstructorOptions } from 'electron';

import {
  GAUGE_NAMES,
  type GaugeId,
  type GaugeLine,
  type GaugeMenu,
} from 'offlane-core/shared/system/gauges';
import { gaugeTitle, sameGauges } from '../../../shared/launcher/gauges';
import { menuName } from './trayMenu';

export interface GaugeMenuActions {
  /** Test Connection, in the network's menu. */
  testConnection(): void;
  /** Settings › Launcher, where the gauges are turned on and off. */
  openSettings(): void;
  /** The Activity Board, with graphs of every measure. */
  openBoard(): void;
}

/**
 * What a gauge's menu lists: its name, its details, the apps that used the
 * most, for the network, Test Connection, and the Activity Board, which
 * shows the same and more over time. `menu` is null when the core couldn't
 * be asked, and the menu says so.
 */
export function gaugeMenuItems(
  id: GaugeId,
  menu: GaugeMenu | null,
  actions: GaugeMenuActions,
): MenuItemConstructorOptions[] {
  const details: MenuItemConstructorOptions[] = menu
    ? menu.lines.map((line) => ({ label: menuName(line), enabled: false }))
    : [{ label: 'It couldn’t be read just now.', enabled: false }];
  const apps: MenuItemConstructorOptions[] =
    menu && menu.apps.length > 0
      ? [
          { type: 'separator' },
          { type: 'header', label: 'Using the Most' },
          ...menu.apps.map(({ name, value }) => ({
            label: `${menuName(name)}: ${value.replaceAll('&', '&&')}`,
            enabled: false,
          })),
        ]
      : [];
  const test: MenuItemConstructorOptions[] = menu?.test
    ? [
        { type: 'separator' },
        menu.test.running
          ? { label: 'Testing Connection…', enabled: false }
          : {
              label: 'Test Connection',
              click: () => actions.testConnection(),
            },
        ...(menu.test.last
          ? [
              {
                label: `Last Test: ${menuName(menu.test.last)}`,
                enabled: false,
              },
            ]
          : []),
      ]
    : [];
  return [
    { type: 'header', label: menuName(menu?.title ?? GAUGE_NAMES[id]) },
    ...details,
    ...apps,
    ...test,
    { type: 'separator' },
    { label: 'Open Activity Board', click: () => actions.openBoard() },
    { label: 'Launcher Settings…', click: () => actions.openSettings() },
  ];
}

/** One gauge's item in the menu bar, as far as the gauges use it. */
export interface GaugeItem {
  setTitle(title: string): void;
  /** What it is, for the pointer and VoiceOver: "CPU 12%". */
  setLabel(label: string): void;
  destroy(): void;
}

/**
 * The gauges' items in the menu bar, kept as the core says they are.
 * `make` puts a new item in the menu bar, which opens the gauge's menu
 * when clicked.
 */
export class GaugeItems {
  private shown: {
    id: GaugeId;
    item: GaugeItem;
    title: string;
    label: string;
  }[] = [];

  constructor(private readonly make: (id: GaugeId) => GaugeItem) {}

  /**
   * Draws `lines`, and nothing else. `afresh` makes every item again, as
   * when Offlane's own icon has just been put in the menu bar, so the
   * gauges stay beside it.
   */
  sync(lines: readonly GaugeLine[], afresh = false): void {
    if (afresh || !sameGauges(lines, this.shown)) {
      this.clear();
      // macOS puts each new item to the left of those there already, so
      // they are made last first, to read in their order from the left.
      this.shown = [...lines]
        .reverse()
        .map(({ id }) => ({ id, item: this.make(id), title: '', label: '' }))
        .reverse();
    }
    lines.forEach((line, at) => {
      const one = this.shown[at];
      // Only what changed is drawn again: the processor's changes every
      // few seconds, the rest seldom.
      const title = gaugeTitle(line);
      if (one.title !== title) {
        one.title = title;
        one.item.setTitle(title);
      }
      if (one.label !== line.label) {
        one.label = line.label;
        one.item.setLabel(line.label);
      }
    });
  }

  /** Whether any is in the menu bar. */
  any(): boolean {
    return this.shown.length > 0;
  }

  /** Takes every one out of the menu bar. */
  clear(): void {
    for (const { item } of this.shown) item.destroy();
    this.shown = [];
  }
}
