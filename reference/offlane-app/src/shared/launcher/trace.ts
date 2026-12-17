// The launcher's timing trace: how long each query takes on its way from
// the key press to the rows drawn, written as one line per query so the
// launcher's, the core's and the native launcher's lines can be lined up by
// their trace id. It is off unless OFFLANE_TRACE=launcher is set in the
// app's environment, and while off nothing is timed and nothing is written.
// No Electron, Node or React imports, so main, the launcher page and the
// unit tests all load it.

/** The variable that turns the trace on, and the value that does. */
export const TRACE_ENV = 'OFFLANE_TRACE';
export const TRACE_LAUNCHER = 'launcher';

/** What every line starts with, so the lines can be picked from the log. */
export const TRACE_PREFIX = 'launcher-trace ';

/** The launcher page's report of a query's times, and of a show's, one way
 *  to main. */
export const TRACE_IPC = {
  report: 'launcher:trace',
  show: 'launcher:show-trace',
} as const;

/** What the page reports of a show: when it had the first answer after it,
 *  and when that answer's rows were drawn, both in epoch ms. Main writes the
 *  line (see main/launcher/showTrace.ts). */
export interface ShowReport {
  answer: number;
  paint: number;
}

/** Whether the trace is on in an environment such as `process.env`. */
export const traceOn = (
  env: Readonly<Record<string, string | undefined>>,
): boolean => env[TRACE_ENV]?.trim() === TRACE_LAUNCHER;

/** A trace id: 8 lowercase hex characters, made by the launcher per query. */
const TRACE_ID = /^[0-9a-f]{8}$/;

export const isTraceId = (value: unknown): value is string =>
  typeof value === 'string' && TRACE_ID.test(value);

/** A new trace id, from a source of random numbers in [0, 1). */
export const newTraceId = (random: () => number = Math.random): string =>
  Math.floor(random() * 0x1_0000_0000)
    .toString(16)
    .padStart(8, '0')
    .slice(-8);

/** Which launcher, or the core, wrote a line. */
export type TraceSide = 'core' | 'classic' | 'native';

/** One query's times, as a line holds them. */
export interface TraceRecord {
  side: TraceSide;
  id: string;
  /** The query as typed. */
  q: string;
  /** Wall-clock time of the side's first point, in epoch ms. */
  at: number;
  /** Each point's time from `at`, in ms. */
  ms: Record<string, number>;
  /** Set when a part failed; the times up to it are still kept. */
  error?: true;
}

/** Rounds a time to a tenth of a millisecond, as every line has it. */
const tenth = (ms: number): number => Math.round(ms * 10) / 10;

/** The line written for one query: the prefix, then the record as one line
 *  of JSON (JSON escapes any line break in the query). */
export function traceLine(record: TraceRecord): string {
  const ms: Record<string, number> = {};
  for (const [part, value] of Object.entries(record.ms))
    ms[part] = tenth(value);
  return (
    TRACE_PREFIX +
    JSON.stringify({
      side: record.side,
      id: record.id,
      q: record.q,
      at: tenth(record.at),
      ms,
      ...(record.error && { error: true }),
    })
  );
}

/** The points of the Classic launcher, in the order a query passes them:
 *  sent to main, sent to the core, back in main, in the page, drawn. */
export const CLASSIC_POINTS = [
  'toMain',
  'toCore',
  'fromCore',
  'inPage',
  'paint',
] as const;

export type ClassicPoint = (typeof CLASSIC_POINTS)[number];

/** The points the page times itself; main times the other two. */
export const PAGE_POINTS = ['toMain', 'inPage', 'paint'] as const;

export type PagePoint = (typeof PAGE_POINTS)[number];

/** What the page reports of one query. */
export interface PageReport {
  id: string;
  q: string;
  /** When the key was pressed, in epoch ms. */
  at: number;
  /** The page's points, each in ms from `at`. */
  ms: Partial<Record<PagePoint, number>>;
  error?: true;
}

/** The longest query a report may carry, as the core takes no longer. */
export const MAX_TRACE_QUERY = 1000;

/** The longest a point may be from the key press: a minute. Anything later
 *  is not a time worth keeping. */
const MAX_POINT_MS = 60_000;

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

/**
 * A report from the page, which is untrusted: an id of the right shape, a
 * query of a sane length, a time that is a time, and only the page's own
 * points, each a finite number within a minute. Anything else gives null.
 */
export function checkPageReport(value: unknown): PageReport | null {
  if (!isRecord(value)) return null;
  const { id, q, at, ms, error } = value;
  if (!isTraceId(id)) return null;
  if (typeof q !== 'string' || q.length > MAX_TRACE_QUERY) return null;
  if (typeof at !== 'number' || !Number.isFinite(at) || at <= 0) return null;
  if (!isRecord(ms)) return null;
  const points: Partial<Record<PagePoint, number>> = {};
  for (const [part, time] of Object.entries(ms)) {
    if (!(PAGE_POINTS as readonly string[]).includes(part)) return null;
    if (typeof time !== 'number' || !Number.isFinite(time)) return null;
    if (time < 0 || time > MAX_POINT_MS) return null;
    points[part as PagePoint] = time;
  }
  if (error !== undefined && error !== true) return null;
  return { id, q, at, ms: points, ...(error && { error: true }) };
}

/** Main's own points for a query: when it sent the request to the core and
 *  when the answer came back, in epoch ms. */
export interface MainPoints {
  toCore?: number;
  fromCore?: number;
}

/** The Classic launcher's record for a query: the page's points and main's,
 *  all from the key press, in the order the query passed them. */
export function classicRecord(
  report: PageReport,
  main: MainPoints,
): TraceRecord {
  const all: Partial<Record<ClassicPoint, number>> = {
    ...report.ms,
    ...(main.toCore !== undefined && { toCore: main.toCore - report.at }),
    ...(main.fromCore !== undefined && { fromCore: main.fromCore - report.at }),
  };
  const ms: Record<string, number> = {};
  for (const point of CLASSIC_POINTS) {
    const time = all[point];
    if (time !== undefined) ms[point] = time;
  }
  return {
    side: 'classic',
    id: report.id,
    q: report.q,
    at: report.at,
    ms,
    ...(report.error && { error: true }),
  };
}

/** How many queries main keeps its points for while their page reports are
 *  awaited: those the page never reports, and those whose call failed, are
 *  let go of, oldest first. */
export const MAIN_TRACE_KEPT = 64;

/** Main's half of the Classic launcher's trace. Requests and answers are
 *  the page's and the core's, so untrusted: read for their ids only. */
export interface MainTrace {
  /** A search request is being sent to the core. */
  toCore(request: unknown): void;
  /** A search's answer came back from the core. */
  fromCore(answer: unknown): void;
  /** The page's report: written as one line with main's points, once, and
   *  only for a query main sent on. */
  report(value: unknown): void;
}

const off: MainTrace = {
  toCore: () => {},
  fromCore: () => {},
  report: () => {},
};

/** A search's request id, if it has one that can be. */
const requestIdOf = (value: unknown): number | null => {
  const id = isRecord(value) ? value.requestId : undefined;
  return Number.isSafeInteger(id) ? (id as number) : null;
};

/**
 * Main's half of the trace: it times what passes through it, keeps those
 * times by trace id, and writes the whole line when the page reports. With
 * the trace off it does nothing at all, not even read the clock. A page can
 * have a line written only for a query it sent through main, and only once,
 * so a hostile page can't fill the log with lines of its own making; and
 * what is kept meanwhile is bounded, whatever the page sends.
 */
export function mainTrace(deps: {
  on: boolean;
  /** Wall-clock time in epoch ms, with fractions. */
  now: () => number;
  log: (line: string) => void;
  kept?: number;
}): MainTrace {
  if (!deps.on) return off;
  const { now, log, kept = MAIN_TRACE_KEPT } = deps;
  /** Main's points by trace id, oldest first. */
  const points = new Map<string, MainPoints & { requestId: number }>();

  return {
    toCore(request) {
      const requestId = requestIdOf(request);
      const id = isRecord(request) ? request.traceId : undefined;
      if (requestId === null || !isTraceId(id)) return;
      points.delete(id);
      points.set(id, { requestId, toCore: now() });
      while (points.size > kept) {
        points.delete(points.keys().next().value as string);
      }
    },
    fromCore(answer) {
      const requestId = requestIdOf(answer);
      if (requestId === null) return;
      for (const found of points.values()) {
        if (found.requestId === requestId && found.fromCore === undefined) {
          found.fromCore = now();
          return;
        }
      }
    },
    report(value) {
      const report = checkPageReport(value);
      if (!report) return;
      const main = points.get(report.id);
      if (!main) return;
      points.delete(report.id);
      log(traceLine(classicRecord(report, main)));
    },
  };
}
