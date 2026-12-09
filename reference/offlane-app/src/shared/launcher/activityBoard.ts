// SPDX-License-Identifier: GPL-3.0-or-later
// The Activity Board as the app draws it: what the core said of the Mac,
// checked before it is drawn and kept to what a page may hold, the history
// read a page at a time, the readings kept for each graph, the lines the
// graphs draw, and what each measure and the battery's health say. The
// core reads and works out every value; this only checks it and lays it
// out. No Electron, Node or React imports, so main, the preload, the page
// and the unit tests load it.
import {
  ACTIVITY_TOP_APPS,
  type ActivitySample,
  type BatteryState,
  HISTORY_EVERY_MS,
  HISTORY_KEEP_MS,
  HISTORY_PAGE_MAX,
  HISTORY_SIZE,
  LIVE_EVERY_MS,
  type PowerDraw,
  THERMAL_STATES,
  type ThermalState,
  watts,
} from 'offlane-core/shared/system/activity';
import {
  bytes,
  hoursMinutes,
  NO_READING,
  percent,
  rate,
} from 'offlane-core/shared/system/gauges';
import type { MemoryUse } from 'offlane-core/shared/system/readings';

/** The board's messages to main. Only the main window's page sends them:
 *  the board is a window of that page, on a route of its own. */
export const ACTIVITY_IPC = {
  /** The latest reading, if there is one yet; asking keeps the Mac read
   *  every two seconds while the board shows. */
  live: 'activity-board:live',
  /** The board is out of sight: the Mac needn't be read for it. */
  stop: 'activity-board:stop',
  /** One page of the day's history, after a time or from the start. */
  history: 'activity-board:history',
  /** Opens the board's window, from Settings. */
  open: 'activity-board:open',
} as const;

/** The route the board's window shows, under the main window's page. */
export const ACTIVITY_ROUTE = '/activity-board';

/** An app on the board, beside what it used. Never its path: a page is
 *  never told where a file is. */
export interface BoardApp {
  name: string;
  /** The processor as a share of one core, memory in bytes, or energy in
   *  watts. */
  value: number;
  /** The value as the core words it: "150%", "1.2 GB", "3.4 W". */
  text: string;
}

/** The apps that used the most of each measure, the most first. */
export interface BoardApps {
  cpu: BoardApp[];
  memory: BoardApp[];
  energy: BoardApp[];
}

/** A reading while the board shows: what the Mac did, and the apps. */
export interface BoardLive extends ActivitySample {
  apps: BoardApps;
}

/** One page of the history, the oldest first. */
export interface BoardHistoryPage {
  samples: ActivitySample[];
  /** What to ask for as `after` for the next page; null at the end. */
  next: number | null;
}

/** What the main window's preload exposes as `window.activityBoard`. */
export interface ActivityBoardApi {
  live(): Promise<BoardLive | null>;
  stop(): Promise<void>;
  history(after: number | null): Promise<BoardHistoryPage>;
  open(): Promise<void>;
}

/** The longest name or value kept for an app. */
const MAX_TEXT = 200;

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

const finite = (value: unknown): value is number =>
  typeof value === 'number' && Number.isFinite(value);

/** A number of zero or more; null for anything else. */
const atLeastNothing = (value: unknown): number | null =>
  finite(value) && value >= 0 ? value : null;

/** A share from 0 to 1, held in; null for anything that isn't a number. */
const share = (value: unknown): number | null =>
  finite(value) ? Math.min(1, Math.max(0, value)) : null;

function cpuOf(value: unknown): ActivitySample['cpu'] {
  if (!isRecord(value)) return null;
  const busy = share(value.busy);
  const user = share(value.user);
  const system = share(value.system);
  return busy === null || user === null || system === null
    ? null
    : { busy, user, system };
}

function powerOf(value: unknown): PowerDraw | null {
  if (!isRecord(value)) return null;
  const total = atLeastNothing(value.total);
  if (total === null) return null;
  return {
    cpu: atLeastNothing(value.cpu),
    gpu: atLeastNothing(value.gpu),
    ane: atLeastNothing(value.ane),
    dram: atLeastNothing(value.dram),
    total,
  };
}

function memoryOf(value: unknown): MemoryUse | null {
  if (!isRecord(value)) return null;
  const total = atLeastNothing(value.total);
  const used = atLeastNothing(value.used);
  const part = share(value.share);
  if (!total || used === null || part === null) return null;
  return {
    total,
    used,
    apps: atLeastNothing(value.apps) ?? 0,
    wired: atLeastNothing(value.wired) ?? 0,
    compressed: atLeastNothing(value.compressed) ?? 0,
    cached: atLeastNothing(value.cached) ?? 0,
    share: part,
  };
}

function batteryOf(value: unknown): BatteryState | null {
  if (!isRecord(value)) return null;
  const { onBattery, charging, worn } = value;
  if (typeof onBattery !== 'boolean' || typeof charging !== 'boolean') {
    return null;
  }
  const charge = atLeastNothing(value.percent);
  const health = atLeastNothing(value.health);
  const cycles = atLeastNothing(value.cycleCount);
  const design = atLeastNothing(value.designCapacity);
  const max = atLeastNothing(value.maxCapacity);
  return {
    percent: charge === null ? null : Math.min(100, charge),
    onBattery,
    charging,
    minutesLeft: finite(value.minutesLeft) ? value.minutesLeft : -1,
    cycleCount: cycles !== null && Number.isInteger(cycles) ? cycles : null,
    // Never more than half again what it held new: past that the reading
    // went wrong, as the core says too.
    health: health !== null && health <= 1.5 ? health : null,
    worn: worn === true,
    designCapacity: design || null,
    maxCapacity: max || null,
    temperature: finite(value.temperature) ? value.temperature : null,
  };
}

const thermalOf = (value: unknown): ThermalState | null =>
  (THERMAL_STATES as readonly unknown[]).includes(value)
    ? (value as ThermalState)
    : null;

function diskOf(value: unknown): ActivitySample['disk'] {
  if (!isRecord(value)) return null;
  return {
    free: atLeastNothing(value.free),
    total: atLeastNothing(value.total),
    read: atLeastNothing(value.read),
    written: atLeastNothing(value.written),
  };
}

function networkOf(value: unknown): ActivitySample['network'] {
  if (!isRecord(value)) return null;
  const down = atLeastNothing(value.down);
  const up = atLeastNothing(value.up);
  return down === null || up === null ? null : { down, up };
}

/**
 * A reading as the core said it, if `data` is one: a part that isn't what
 * it should be is drawn as not available rather than refusing the rest.
 * Null if it has no time, so nothing is drawn of it.
 */
export function sampleOf(data: unknown): ActivitySample | null {
  if (!isRecord(data) || !finite(data.at) || data.at <= 0) return null;
  return {
    at: data.at,
    span: atLeastNothing(data.span) ?? 0,
    cpu: cpuOf(data.cpu),
    gpu: share(data.gpu),
    power: powerOf(data.power),
    memory: memoryOf(data.memory),
    battery: batteryOf(data.battery),
    thermal: thermalOf(data.thermal),
    disk: diskOf(data.disk),
    network: networkOf(data.network),
  };
}

/** One measure's apps: names and values only, short, and not many. */
function appListOf(value: unknown): BoardApp[] {
  if (!Array.isArray(value)) return [];
  const apps: BoardApp[] = [];
  for (const one of value) {
    if (!isRecord(one)) continue;
    const { name, text } = one;
    const amount = atLeastNothing(one.value);
    if (typeof name !== 'string' || typeof text !== 'string') continue;
    if (amount === null || name === '') continue;
    // Its path stays behind: the page draws a name and a value.
    apps.push({
      name: name.slice(0, MAX_TEXT),
      value: amount,
      text: text.slice(0, MAX_TEXT),
    });
    if (apps.length === ACTIVITY_TOP_APPS) break;
  }
  return apps;
}

/** The latest reading as the core said it, kept to what the page may be
 *  given; null for none yet, or for anything that isn't one. */
export function liveOf(data: unknown): BoardLive | null {
  const sample = sampleOf(data);
  if (!sample || !isRecord(data)) return null;
  const apps = isRecord(data.apps) ? data.apps : {};
  return {
    ...sample,
    apps: {
      cpu: appListOf(apps.cpu),
      memory: appListOf(apps.memory),
      energy: appListOf(apps.energy),
    },
  };
}

/** A page of the history as the core said it: readings that aren't one
 *  are left out. An answer that isn't a page is an empty last one. */
export function historyOf(data: unknown): BoardHistoryPage {
  if (!isRecord(data) || !Array.isArray(data.samples)) {
    return { samples: [], next: null };
  }
  const samples = data.samples
    .slice(0, HISTORY_PAGE_MAX)
    .map(sampleOf)
    .filter((one): one is ActivitySample => one !== null);
  return { samples, next: finite(data.next) ? data.next : null };
}

/** The params for a page of the history, from what the page asked: from
 *  the start, or after a time. Anything else is refused. */
export function historyParams(after: unknown): { after?: number } {
  if (after === null || after === undefined) return {};
  if (!finite(after) || after < 0) throw new Error('Not a time');
  return { after };
}

/** The most pages read in one go: a full day, and one over. */
export const MOST_HISTORY_PAGES =
  Math.ceil(HISTORY_SIZE / HISTORY_PAGE_MAX) + 1;

/**
 * Every reading of the history after `after` (all of it without), a page
 * at a time, the oldest first. It stops at the last page, at a page that
 * says to go on from no later than the one before (which would never end),
 * and after a day's worth of pages.
 */
export async function readHistory(
  page: (after: number | null) => Promise<BoardHistoryPage>,
  after: number | null = null,
): Promise<ActivitySample[]> {
  const read: ActivitySample[] = [];
  let from = after;
  for (let count = 0; count < MOST_HISTORY_PAGES; count += 1) {
    const { samples, next } = await page(from);
    read.push(...samples);
    if (next === null || samples.length === 0) break;
    if (from !== null && next <= from) break;
    from = next;
  }
  return read;
}

/**
 * The readings a graph keeps: `kept` and `more` together, each time once
 * (a later one for the same time wins), the oldest first, none from before
 * `since`, and at most `most`, the newest kept.
 */
export function keepSamples<T extends Pick<ActivitySample, 'at'>>(
  kept: readonly T[],
  more: readonly T[],
  since: number,
  most: number,
): T[] {
  const byTime = new Map<number, T>();
  for (const one of [...kept, ...more]) {
    if (one.at >= since) byTime.set(one.at, one);
  }
  const all = [...byTime.values()].sort((a, b) => a.at - b.at);
  return most > 0 ? all.slice(-most) : [];
}

/** What the board shows: the last few minutes as they come, or the day. */
export type BoardSpan = 'live' | 'day';

/** How far back each span goes, and how far apart its readings are. */
export const SPANS: Readonly<
  Record<BoardSpan, { title: string; keepMs: number; everyMs: number }>
> = {
  live: { title: 'Live', keepMs: 5 * 60_000, everyMs: LIVE_EVERY_MS },
  day: {
    title: 'Last 24 Hours',
    keepMs: HISTORY_KEEP_MS,
    everyMs: HISTORY_EVERY_MS,
  },
};

/** The most readings a span keeps: all of its time, and a few over. */
export const spanMost = (span: BoardSpan): number =>
  Math.ceil(SPANS[span].keepMs / SPANS[span].everyMs) + 10;

/** The board's measures, each a graph. */
export const MEASURES = [
  'cpu',
  'gpu',
  'memory',
  'power',
  'network',
  'disk',
  'battery',
] as const;
export type MeasureId = (typeof MEASURES)[number];

/** One line of a graph: what it is called and where it reads from. */
export interface GraphLine {
  name: string;
  read: (sample: ActivitySample) => number | null;
}

/** How a graph is scaled: a share (0 to 1) or a battery's charge (0 to
 *  100) fill it; anything else is scaled to the most it shows. */
export type GraphScale = 'share' | 'charge' | 'most';

export interface MeasureSpec {
  title: string;
  scale: GraphScale;
  /** The first line is drawn strong, the second (if any) quieter. */
  lines: GraphLine[];
}

export const MEASURE_SPECS: Readonly<Record<MeasureId, MeasureSpec>> = {
  cpu: {
    title: 'CPU',
    scale: 'share',
    lines: [{ name: 'Busy', read: (s) => s.cpu?.busy ?? null }],
  },
  gpu: {
    title: 'GPU',
    scale: 'share',
    lines: [{ name: 'Busy', read: (s) => s.gpu }],
  },
  memory: {
    title: 'Memory',
    scale: 'share',
    lines: [{ name: 'In Use', read: (s) => s.memory?.share ?? null }],
  },
  power: {
    title: 'Power',
    scale: 'most',
    lines: [
      { name: 'Total', read: (s) => s.power?.total ?? null },
      { name: 'GPU', read: (s) => s.power?.gpu ?? null },
    ],
  },
  network: {
    title: 'Network',
    scale: 'most',
    lines: [
      { name: 'Down', read: (s) => s.network?.down ?? null },
      { name: 'Up', read: (s) => s.network?.up ?? null },
    ],
  },
  disk: {
    title: 'Disk',
    scale: 'most',
    lines: [
      { name: 'Read', read: (s) => s.disk?.read ?? null },
      { name: 'Written', read: (s) => s.disk?.written ?? null },
    ],
  },
  battery: {
    title: 'Battery',
    scale: 'charge',
    lines: [{ name: 'Charge', read: (s) => s.battery?.percent ?? null }],
  },
};

/** The top of a graph scaled to the most it shows: a round number just
 *  over it (1, 2 or 5 of a power of ten), and never under `floor`. */
export function graphTop(values: readonly number[], floor: number): number {
  const most = Math.max(floor, ...values.filter((n) => Number.isFinite(n)));
  if (!(most > 0)) return 1;
  const power = 10 ** Math.floor(Math.log10(most));
  for (const step of [1, 2, 5, 10]) {
    if (step * power >= most) return step * power;
  }
  return 10 * power;
}

/** Where a graph's lines are drawn: a box this wide and high. */
export const GRAPH_WIDTH = 300;
export const GRAPH_HEIGHT = 80;

/**
 * One line of a graph, as an SVG path across the box, from `from` (its
 * left edge) to `to` (its right): each reading where its time and value
 * fall, `top` at the top. A reading not available, or a gap of more than
 * three readings' time, breaks the line rather than drawing across what
 * wasn't read. Empty where there is nothing to draw.
 */
export function linePath(
  samples: readonly ActivitySample[],
  read: (sample: ActivitySample) => number | null,
  {
    from,
    to,
    top,
    everyMs,
  }: { from: number; to: number; top: number; everyMs: number },
): string {
  if (!(to > from) || !(top > 0)) return '';
  const parts: string[] = [];
  let last: number | null = null;
  for (const sample of samples) {
    const value = read(sample);
    if (value === null || !Number.isFinite(value) || sample.at < from) {
      last = null;
      continue;
    }
    const x = ((Math.min(sample.at, to) - from) / (to - from)) * GRAPH_WIDTH;
    const y =
      GRAPH_HEIGHT - (Math.min(top, Math.max(0, value)) / top) * GRAPH_HEIGHT;
    const joined = last !== null && sample.at - last <= everyMs * 3;
    parts.push(`${joined ? 'L' : 'M'}${x.toFixed(1)} ${y.toFixed(1)}`);
    last = sample.at;
  }
  return parts.join(' ');
}

/** What a scaled graph's top says: "5 W", "10 MB/s". */
export function topText(id: MeasureId, top: number): string {
  if (id === 'power') return watts(top);
  if (id === 'battery') return '100%';
  if (id === 'network' || id === 'disk') return rate(top);
  return '100%';
}

/** What a measure says now, beside its name, and a line under it. */
export interface MeasureText {
  value: string;
  detail: string;
}

const notAvailable: MeasureText = {
  value: NO_READING,
  detail: 'Not available on this Mac',
};

/** What a measure says of a reading; not available where it is null. */
export function measureText(
  id: MeasureId,
  sample: ActivitySample | null,
): MeasureText {
  if (!sample) return { value: NO_READING, detail: 'Waiting for a reading' };
  switch (id) {
    case 'cpu':
      return sample.cpu
        ? {
            value: percent(sample.cpu.busy),
            detail: `User ${percent(sample.cpu.user)}, system ${percent(sample.cpu.system)}`,
          }
        : notAvailable;
    case 'gpu':
      return sample.gpu === null
        ? notAvailable
        : { value: percent(sample.gpu), detail: 'Time spent busy' };
    case 'memory':
      return sample.memory
        ? {
            value: percent(sample.memory.share),
            detail: `${bytes(sample.memory.used)} of ${bytes(sample.memory.total)} in use, ${bytes(sample.memory.cached)} cached`,
          }
        : notAvailable;
    case 'power': {
      const power = sample.power;
      if (!power) return notAvailable;
      const named: [string, number | null][] = [
        ['CPU', power.cpu],
        ['GPU', power.gpu],
        ['Neural Engine', power.ane],
        ['memory', power.dram],
      ];
      const parts = named.flatMap(([name, value]) =>
        value === null ? [] : [`${name} ${watts(value)}`],
      );
      return { value: watts(power.total), detail: parts.join(', ') };
    }
    case 'network':
      return sample.network
        ? {
            value: `↓ ${rate(sample.network.down)}`,
            detail: `↑ ${rate(sample.network.up)}`,
          }
        : notAvailable;
    case 'disk': {
      const disk = sample.disk;
      if (!disk) return notAvailable;
      const space =
        disk.free !== null && disk.total !== null
          ? `${bytes(disk.free)} free of ${bytes(disk.total)}`
          : 'Free space not available';
      return {
        value:
          disk.read === null || disk.written === null
            ? NO_READING
            : `${rate(disk.read)} read, ${rate(disk.written)} written`,
        detail: space,
      };
    }
    case 'battery': {
      const battery = sample.battery;
      if (!battery)
        return { value: NO_READING, detail: 'This Mac has no battery' };
      return {
        value:
          battery.percent === null
            ? NO_READING
            : percent(battery.percent / 100),
        detail: chargeText(battery),
      };
    }
  }
}

/** How the battery charges, or how long it lasts. */
function chargeText(battery: BatteryState): string {
  if (battery.onBattery) {
    return battery.minutesLeft >= 0
      ? `On battery, ${hoursMinutes(battery.minutesLeft)} left`
      : 'On battery, working out the time left';
  }
  return battery.charging ? 'Charging' : 'On power';
}

/** How warm the Mac runs, in words. */
export const THERMAL_TEXT: Readonly<Record<ThermalState, string>> = {
  nominal: 'Normal',
  fair: 'Warm',
  serious: 'Hot, and slowed down to cool',
  critical: 'Very hot, and slowed down hard to cool',
};

/** One line of the battery's health: a name and what it says. */
export interface HealthLine {
  label: string;
  value: string;
}

/** The battery's health, as the board lists it; each part the battery's
 *  controller didn't say is said to be not available. */
export function batteryHealth(battery: BatteryState): HealthLine[] {
  const unknown = 'Not available';
  const condition =
    battery.health === null
      ? unknown
      : battery.worn
        ? 'Worn: it holds much less than it did new'
        : 'Normal';
  const holds =
    battery.health === null
      ? unknown
      : `${percent(Math.min(1, battery.health))} of what it held new`;
  const capacity =
    battery.maxCapacity !== null && battery.designCapacity !== null
      ? `${Math.round(battery.maxCapacity)} of ${Math.round(battery.designCapacity)} mAh`
      : unknown;
  return [
    { label: 'Condition', value: condition },
    { label: 'Holds', value: holds },
    { label: 'Capacity', value: capacity },
    {
      label: 'Cycle Count',
      value: battery.cycleCount === null ? unknown : String(battery.cycleCount),
    },
    {
      label: 'Temperature',
      value:
        battery.temperature === null
          ? unknown
          : `${battery.temperature.toFixed(1)} °C`,
    },
  ];
}

/** How long the board waits for its first reading before it says why
 *  none came. */
export const FIRST_READING_MS = 6000;

/**
 * What the board says above its graphs, if anything: that it is reading,
 * that nothing came (the core reads the Mac only while the launcher is
 * on), or that the readings stopped. `openedAt` is when it began asking.
 */
export function boardNote(
  latest: Pick<ActivitySample, 'at'> | null,
  openedAt: number,
  now: number,
): string | null {
  if (!latest) {
    return now - openedAt < FIRST_READING_MS
      ? 'Reading this Mac…'
      : 'Nothing has been read. The Activity Board reads this Mac while the launcher is on: turn it on in Settings › Launcher.';
  }
  if (now - latest.at > LIVE_EVERY_MS * 5) {
    return 'The readings have stopped. They carry on while the launcher is on.';
  }
  return null;
}
