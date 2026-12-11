// The launcher page's half of the timing trace (see shared/launcher/trace.ts):
// when the key was pressed, when the request went to main, when the answer
// came back, and when its rows were drawn. Main adds its own points and
// writes the line. With the trace off nothing here reads the clock or sends
// anything. The clock and the way to main are passed in, so the unit tests
// run it with fakes.
import {
  newTraceId,
  type PagePoint,
  type PageReport,
} from '../../shared/launcher/trace';

/** One query on its way through the page. */
export interface TraceRun {
  /** The id sent with the request, so main and the core repeat it. */
  readonly id: string;
  /** The answer is in the page. */
  answered(): void;
  /** Its rows are drawn: the last point, and the report goes to main. */
  painted(): void;
  /** A newer query took its place before its rows were drawn: reported
   *  with the points it reached. */
  dropped(): void;
  /** The request failed: reported with the points it reached. */
  failed(): void;
}

export interface PageTrace {
  /** A key changed the query, at `at` (epoch ms): the next query's start. */
  keyIn(at: number): void;
  /** A query is about to be sent to main; null with the trace off. */
  begin(query: string): TraceRun | null;
}

export interface PageTraceDeps {
  on: boolean;
  /** Wall-clock time in epoch ms, with fractions. */
  now: () => number;
  send: (report: PageReport) => void;
  newId?: () => string;
}

const off: PageTrace = { keyIn: () => {}, begin: () => null };

export function pageTrace(deps: PageTraceDeps): PageTrace {
  if (!deps.on) return off;
  const { now, send, newId = newTraceId } = deps;
  /** When the key behind the next query was pressed, if one was. */
  let key: number | null = null;

  return {
    keyIn(at) {
      key = at;
    },
    begin(q) {
      // A query asked again without a key (on show, say) starts now.
      const at = key ?? now();
      key = null;
      const ms: Partial<Record<PagePoint, number>> = { toMain: now() - at };
      const id = newId();
      let done = false;
      const end = (error: boolean) => {
        if (done) return;
        done = true;
        send({ id, q, at, ms, ...(error && { error: true }) });
      };
      return {
        id,
        answered() {
          if (!done) ms.inPage = now() - at;
        },
        painted() {
          if (done) return;
          ms.paint = now() - at;
          end(false);
        },
        dropped: () => end(false),
        failed: () => end(true),
      };
    },
  };
}

/** Wall-clock time in epoch ms on the page's own fine clock. */
export const pageNow = (): number => performance.timeOrigin + performance.now();

/** An input event's time in epoch ms: its time stamp is on the same clock. */
export const eventAt = (timeStamp: number): number =>
  performance.timeOrigin + timeStamp;

let page: PageTrace | null = null;

/** The launcher page's trace, made on first use from what its preload says. */
export function launcherTrace(): PageTrace {
  page ??= pageTrace({
    on: window.launcher.traceOn,
    now: pageNow,
    send: (report) => window.launcher.trace(report),
  });
  return page;
}
