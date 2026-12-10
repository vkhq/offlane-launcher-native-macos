// SPDX-License-Identifier: GPL-3.0-or-later
// What Quit Offlane does, and what it asks first. Quit Offlane ends all of
// Offlane: the core, the app and the launcher. The core is asked first,
// and says how many jobs and downloads would stop; while any would, the
// person is asked, with Cancel the default, and only then is the core told
// to quit regardless. ⌘Q is not a quit: it closes the app's windows, and
// the core, the launcher and their work carry on. No Electron import, so
// unit tests can load it.

/** How many tool jobs are under way or waiting their turn. */
export const tasksRunning = (jobs: readonly { status: string }[]): number =>
  jobs.filter(({ status }) => status === 'queued' || status === 'running')
    .length;

/** A download's statuses while it is waiting its turn or being worked on. */
const DOWNLOADING: readonly string[] = [
  'queued',
  'probing',
  'downloading',
  'processing',
];

/** How many downloads are queued or going. */
export const downloadsRunning = (
  downloads: readonly { status: string }[],
): number =>
  downloads.filter(({ status }) => DOWNLOADING.includes(status)).length;

/** A dialog as macOS's message box takes it. */
export type QuitWords = {
  message: string;
  detail: string;
  buttons: string[];
  defaultId: number;
  cancelId: number;
};

/** What the core answers `core.quit`: quitting, or refused while work is
 *  under way, with how much. */
export type QuitAnswer =
  | { stopped: true }
  | { stopped: false; jobs: number; downloads: number };

/** The menu item, in the app's menu and the menu bar icon's. */
export const QUIT_OFFLANE = 'Quit Offlane';

const count = (value: unknown): number =>
  typeof value === 'number' && Number.isFinite(value) && value >= 0
    ? Math.floor(value)
    : 0;

/** The core's answer to `core.quit`, as the app reads it. Anything but a
 *  refusal it can read counts as quitting, as Settings › Background reads
 *  the core's other answers. */
export function quitAnswerOf(raw: unknown): QuitAnswer {
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) {
    return { stopped: true };
  }
  const answer = raw as Record<string, unknown>;
  if (answer.stopped !== false) return { stopped: true };
  return {
    stopped: false,
    jobs: count(answer.jobs),
    downloads: count(answer.downloads),
  };
}

/** The same answer, decided by the app with the core in its own process
 *  (the way back): refused while work is under way, unless `force`. */
export function quitAnswerHere(
  toolJobs: readonly { status: string }[],
  downloads: readonly { status: string }[],
  force: boolean,
): QuitAnswer {
  const jobs = tasksRunning(toolJobs);
  const going = downloadsRunning(downloads);
  if (force || jobs + going === 0) return { stopped: true };
  return { stopped: false, jobs, downloads: going };
}

const plural = (n: number, one: string) =>
  n === 1 ? `1 ${one}` : `${n} ${one}s`;

/** "2 jobs and 1 download will stop.", naming only what there is. */
export function willStopWords(jobs: number, downloads: number): string {
  const parts = [
    jobs > 0 && plural(jobs, 'job'),
    downloads > 0 && plural(downloads, 'download'),
  ].filter(Boolean);
  // Refused with nothing counted: the core still had something going.
  if (parts.length === 0) return 'Work under way will stop.';
  return `${parts.join(' and ')} will stop.`;
}

/** What to ask before quitting with work under way, as macOS's dialog takes
 *  it: Cancel first, and chosen by default. */
export function quitQuestion(jobs: number, downloads: number): QuitWords {
  return {
    message: 'Quit Offlane?',
    detail: willStopWords(jobs, downloads),
    buttons: ['Cancel', 'Quit'],
    defaultId: 0,
    cancelId: 0,
  };
}

/** Whether the answer to `quitQuestion` was to quit. */
export const quitChosen = (response: number) => response === 1;

/** The file, in the app's data folder, that once said a notice about
 *  quitting had been seen. The notice is gone, so the file is removed. */
export const QUIT_NOTICE_FILE = 'quit-notice.json';

/** What the quit flow is given. */
export interface QuitFlowDeps {
  /** Asks the core to quit (`core.quit`), or decides it here with the core
   *  in this process; answers what the core answered. */
  ask(force: boolean): Promise<unknown>;
  /** Asks the person; true to quit. */
  confirm(words: QuitWords): Promise<boolean>;
  /** Lets go of the core at once, so nothing reaches for it again and
   *  starts another while it goes. */
  leave(): Promise<void>;
  /** Quits the native launcher, if it is the one in use. */
  quitLauncher(): Promise<void>;
  /** Quits the app. */
  quitApp(): void;
  log(line: string): void;
}

/**
 * Quit Offlane, from the app's menu, the menu bar icon's menu or Settings ›
 * Background's Stop: one at a time, however often it is chosen. The core
 * also tells the app when it quits for whatever reason (`coreQuitting`),
 * and the app then goes without asking.
 */
export class QuitFlow {
  readonly #deps: QuitFlowDeps;
  #asking = false;
  #leaving = false;

  constructor(deps: QuitFlowDeps) {
    this.#deps = deps;
  }

  /** Whether Offlane is on its way out. */
  get leaving(): boolean {
    return this.#leaving;
  }

  /**
   * Asks the core to quit; with work under way, asks the person first, and
   * on Quit tells the core to quit regardless. Then the native launcher and
   * the app go. True once Offlane is quitting; false when the person chose
   * Cancel, or a quit was already being asked about.
   */
  async quit(): Promise<boolean> {
    if (this.#leaving) return true;
    if (this.#asking) return false;
    this.#asking = true;
    try {
      const answer = quitAnswerOf(await this.#deps.ask(false));
      if (!answer.stopped) {
        const quit = await this.#deps.confirm(
          quitQuestion(answer.jobs, answer.downloads),
        );
        // The core may have quit meanwhile, asked from elsewhere.
        if (this.#leaving) return true;
        if (!quit) return false;
        await this.#deps.ask(true);
      }
      await this.#leave();
      return true;
    } finally {
      this.#asking = false;
    }
  }

  /** The core said it is quitting (`core:quitting`): the app goes, without
   *  asking, and the native launcher with it. */
  coreQuitting(): void {
    this.#leave().catch((error: unknown) => {
      this.#deps.log(`Quitting failed: ${String(error)}`);
    });
  }

  async #leave(): Promise<void> {
    if (this.#leaving) return;
    this.#leaving = true;
    // Let go of first, before the core has gone, so the app never starts
    // it again on finding it away.
    this.#deps.leave().catch((error: unknown) => {
      this.#deps.log(`The core couldn’t be let go of: ${String(error)}`);
    });
    await this.#deps.quitLauncher().catch((error: unknown) => {
      this.#deps.log(`The native launcher couldn’t be quit: ${String(error)}`);
    });
    this.#deps.quitApp();
  }
}

/** What ⌘Q does: nothing in the launcher's panel, which only Esc puts
 *  away; anywhere else, the app's windows close and its Dock icon goes. The
 *  app itself, the launcher and the core all carry on. */
export function commandQ(given: {
  inLauncher: boolean;
}): 'nothing' | 'close-windows' {
  return given.inLauncher ? 'nothing' : 'close-windows';
}

/**
 * How long quitting the app may take with the core in its own process: the
 * app only lets go of its connections, so whatever the core does (it may
 * have stopped answering, or be turning the app away), a quit, a SIGTERM's
 * included, is over within this. With the core in the app's process, its
 * shutdown is given the time it asks for instead, to write what it keeps.
 */
export const QUIT_WITHIN_MS = 5000;

/** The longest a quit may take, by where the core runs. */
export const quitWithinMs = (overSocket: boolean, shutdownMs: number): number =>
  overSocket ? QUIT_WITHIN_MS : shutdownMs;

/**
 * Waits for `work` for at most `ms`: 'done' when it settled in time, either
 * way, and 'late' when it didn't, so a quit waiting on the core never waits
 * longer than it may.
 */
export function waitAtMost(
  work: Promise<unknown>,
  ms: number,
): Promise<'done' | 'late'> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<'late'>((resolve) => {
    timer = setTimeout(() => resolve('late'), ms);
  });
  const done = work.then(
    () => 'done' as const,
    () => 'done' as const,
  );
  return Promise.race([done, late]).finally(() => clearTimeout(timer));
}
