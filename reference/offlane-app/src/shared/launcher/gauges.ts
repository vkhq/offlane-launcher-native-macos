// SPDX-License-Identifier: GPL-3.0-or-later
// The menu bar's gauges as the app draws them: what the core said of them,
// checked before it is drawn, the words each shows in the menu bar, and
// which are turned on in Settings. The core decides what each says; this
// only checks it and lays it out. No Electron, Node or React imports, so
// main, the Settings page and the unit tests load it.
import {
  GAUGE_NAMES,
  GAUGES,
  type GaugeApp,
  type GaugeId,
  type GaugeLine,
  type GaugeMenu,
  isGaugeId,
  TOP_APPS,
} from 'offlane-core/shared/system/gauges';

/** The longest title kept: the network's says both speeds. */
const MAX_TITLE = 40;
/** The longest label kept, for VoiceOver. */
const MAX_LABEL = 100;
/** The longest line of a gauge's menu kept. */
const MAX_LINE = 200;
/** The most detail lines a gauge's menu keeps. */
const MAX_LINES = 12;

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

/**
 * The gauges the core said to draw, in its order, if `data` is a list of
 * them: those that can't be drawn are left out, and each gauge is drawn
 * once. Null if `data` isn't a list at all, so nothing changes.
 */
export function gaugeLinesOf(data: unknown): GaugeLine[] | null {
  if (!Array.isArray(data)) return null;
  const lines: GaugeLine[] = [];
  for (const one of data) {
    if (!isRecord(one)) continue;
    const { id, title, level, label } = one;
    if (!isGaugeId(id) || lines.some((line) => line.id === id)) continue;
    if (typeof title !== 'string' || typeof label !== 'string') continue;
    const fill =
      typeof level === 'number' && Number.isFinite(level)
        ? Math.min(1, Math.max(0, level))
        : null;
    lines.push({
      id,
      title: title.slice(0, MAX_TITLE),
      level: fill,
      label: label.slice(0, MAX_LABEL),
    });
    if (lines.length === GAUGES.length) break;
  }
  return lines;
}

/**
 * A gauge's menu as the core said it, if `data` is one for the gauge `id`
 * that was clicked: only strings, short ones, and not many. Null if it
 * isn't, so the menu says it couldn't be read.
 */
export function gaugeMenuOf(data: unknown, id: GaugeId): GaugeMenu | null {
  if (!isRecord(data) || data.id !== id) return null;
  const { title, lines, apps, test } = data;
  if (typeof title !== 'string') return null;
  if (!Array.isArray(lines) || !Array.isArray(apps)) return null;
  const menu: GaugeMenu = {
    id,
    title: title.slice(0, MAX_LINE),
    lines: lines
      .filter((line): line is string => typeof line === 'string')
      .slice(0, MAX_LINES)
      .map((line) => line.slice(0, MAX_LINE)),
    apps: apps
      .filter(
        (app): app is GaugeApp =>
          isRecord(app) &&
          typeof app.name === 'string' &&
          typeof app.value === 'string',
      )
      .slice(0, TOP_APPS)
      .map(({ name, value }) => ({
        name: name.slice(0, MAX_LINE),
        value: value.slice(0, MAX_LINE),
      })),
  };
  // Only the network's menu offers a test; one said of any other is left
  // out, as is one that isn't what a test's state is.
  if (id === 'network' && isRecord(test)) {
    const { running, last } = test;
    if (
      typeof running === 'boolean' &&
      (last === null || typeof last === 'string')
    ) {
      menu.test = {
        running,
        last: last === null ? null : last.slice(0, MAX_LINE),
      };
    }
  }
  return menu;
}

/**
 * What a gauge says in the menu bar. With no picture of its own, each but
 * the network's starts with its name, so two percentages side by side can
 * be told apart; the network's arrows already say what it is.
 */
export function gaugeTitle({ id, title }: Pick<GaugeLine, 'id' | 'title'>) {
  return id === 'network' ? title : `${GAUGE_NAMES[id]} ${title}`;
}

/** Whether two lists name the same gauges in the same order. */
export function sameGauges(
  a: readonly Pick<GaugeLine, 'id'>[],
  b: readonly Pick<GaugeLine, 'id'>[],
): boolean {
  return a.length === b.length && a.every((line, at) => line.id === b[at].id);
}

/** The gauges shown once `id` is turned on or off, in their own order. */
export function withGauge(
  shown: readonly GaugeId[],
  id: GaugeId,
  on: boolean,
): GaugeId[] {
  return GAUGES.filter((one) => (one === id ? on : shown.includes(one)));
}
