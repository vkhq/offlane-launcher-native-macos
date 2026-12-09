// SPDX-License-Identifier: GPL-3.0-or-later
// Disk Tidy's window, as the app draws it: its three parts (what can be
// cleaned up, copies and similar pictures, and apps with what they leave),
// the page's messages to main, what main checks of what the page sends,
// and what the page works out from what the core said: which rows are
// ticked, what they add up to, and the words drawn. What is found, why it
// may go and how sure we are are the core's (offlane-core/shared/tidy/);
// things are named by the ids a scan gave them, never by their paths. No
// Electron, Node or React imports, so main, the preload, the page and the
// unit tests load it.
import { sizeText } from 'offlane-core/shared/launcher/held';
import {
  APP_TIDY_SECTIONS,
  type AppTidyItem,
  type AppTidyMoved,
  type AppTidyPage,
  type AppTidyReport,
  type AppTidySection,
  appMovable,
  UNUSED_MONTHS,
} from 'offlane-core/shared/tidy/apps';
import type { TidyReports } from 'offlane-core/shared/tidy/api';
import {
  DUPLICATE_KINDS,
  DUPLICATE_PLACES,
  DUPLICATE_SIZES,
  type DuplicateGroup,
  type DuplicateKind,
  type DuplicatePage,
  type DuplicatePlace,
  type DuplicateReport,
  duplicateRefusal,
} from 'offlane-core/shared/tidy/duplicates';
import {
  DOWNLOAD_AGES,
  movable,
  TIDY_RULE_IDS,
  type TidyItem,
  type TidyMoved,
  type TidyPage,
  type TidyReport,
  type TidyRuleId,
  tidyRule,
} from 'offlane-core/shared/tidy/rules';

/** The window's route on the main window's page, which draws Disk Tidy
 *  alone. */
export const TIDY_ROUTE = '/disk-tidy';

/** Disk Tidy's messages to main. All but `open` are answered by the
 *  core's methods, each by one. */
export const TIDY_IPC = {
  /** The last answer of each part, for a window opened again. */
  reports: 'disk-tidy:reports',
  /** Caches, logs, build output, backups, old downloads and the Trash. */
  scan: 'disk-tidy:scan',
  /** A page of what the last scan found, for one rule. */
  items: 'disk-tidy:items',
  /** What the last scan found, by id, to the Trash. */
  trash: 'disk-tidy:trash',
  /** The Trash emptied, once the page has asked. */
  emptyTrash: 'disk-tidy:empty-trash',
  /** Copies and similar pictures in the places chosen. */
  duplicatesScan: 'disk-tidy:duplicates-scan',
  /** A page of the last scan's groups, of one kind. */
  duplicatesGroups: 'disk-tidy:duplicates-groups',
  /** Copies, by id, to the Trash; one of each group always stays. */
  duplicatesTrash: 'disk-tidy:duplicates-trash',
  /** Unused apps, what removed apps left, and login items. */
  appsScan: 'disk-tidy:apps-scan',
  /** A page of what the last scan found, for one section. */
  appsItems: 'disk-tidy:apps-items',
  /** What the last scan found, by id, to the Trash. */
  appsTrash: 'disk-tidy:apps-trash',
  /** Opens the window, or brings it forward: from Settings. */
  open: 'disk-tidy:open',
} as const;

/** What the main window's preload exposes as `window.diskTidy`. */
export interface DiskTidyApi {
  reports(): Promise<TidyReports>;
  /** `downloadAge` in days, one of DOWNLOAD_AGES. */
  scan(downloadAge?: number): Promise<TidyReport>;
  items(rule: TidyRuleId, offset?: number): Promise<TidyPage>;
  trash(ids: string[]): Promise<TidyMoved>;
  emptyTrash(): Promise<void>;
  duplicatesScan(choice: DuplicateChoice): Promise<DuplicateReport>;
  duplicatesGroups(
    kind: DuplicateKind,
    offset?: number,
  ): Promise<DuplicatePage>;
  duplicatesTrash(ids: string[]): Promise<TidyMoved>;
  /** `months` one of UNUSED_MONTHS. */
  appsScan(months?: number): Promise<AppTidyReport>;
  appsItems(section: AppTidySection, offset?: number): Promise<AppTidyPage>;
  appsTrash(ids: string[]): Promise<AppTidyMoved>;
  open(): Promise<void>;
}

/** How copies are looked for: where, how small a file may be, and whether
 *  pictures are compared by how they look. */
export interface DuplicateChoice {
  places: DuplicatePlace[];
  smallest: number;
  pictures: boolean;
}

// ---- What main checks of what the page sends

/** How many rows the page asks for at a time. */
export const TIDY_PAGE = 50;
/** The most ids one move may name, and the longest an id is: the core's
 *  own limits. */
export const MOST_IDS = 10_000;
export const MOST_ID_LENGTH = 32;

const refused = (): never => {
  throw new Error('Invalid request');
};

/** A choice from a list offered, or nothing; anything else is refused. */
function oneOf<T>(offered: readonly T[], value: unknown): T | undefined {
  if (value === undefined || value === null) return undefined;
  return offered.includes(value as T) ? (value as T) : refused();
}

/** Where a page starts: nothing, or a whole number not below nought. */
function offsetOf(value: unknown): number {
  if (value === undefined || value === null) return 0;
  return Number.isSafeInteger(value) && (value as number) >= 0
    ? (value as number)
    : refused();
}

/** The params of a clean-up scan: Downloads older than one of the ages
 *  offered, or the core's own choice. */
export function scanRequest(downloadAge: unknown): { downloadAge?: number } {
  const age = oneOf(DOWNLOAD_AGES, downloadAge);
  return age === undefined ? {} : { downloadAge: age };
}

/** The params of an apps scan: unused for one of the months offered, or
 *  the core's own choice. */
export function appsScanRequest(months: unknown): { months?: number } {
  const chosen = oneOf(UNUSED_MONTHS, months);
  return chosen === undefined ? {} : { months: chosen };
}

/** The params of a page of one part's rows: which rule, kind or section
 *  (always one: the window reads each apart), and where the page starts. */
function pageRequest<K extends string, T extends string>(
  key: K,
  offered: readonly T[],
) {
  return (which: unknown, offset: unknown) => {
    if (!offered.includes(which as T)) refused();
    return {
      [key]: which as T,
      offset: offsetOf(offset),
      limit: TIDY_PAGE,
    } as Record<K, T> & { offset: number; limit: number };
  };
}

export const itemsRequest = pageRequest('rule', TIDY_RULE_IDS);
export const groupsRequest = pageRequest('kind', DUPLICATE_KINDS);
export const appsItemsRequest = pageRequest('section', APP_TIDY_SECTIONS);

/** The params of a move to the Trash: ids a scan gave, each once, as many
 *  as the core takes. */
export function idsRequest(ids: unknown): { ids: string[] } {
  if (
    !Array.isArray(ids) ||
    ids.length === 0 ||
    ids.length > MOST_IDS ||
    !ids.every(
      (id) =>
        typeof id === 'string' && id.length > 0 && id.length <= MOST_ID_LENGTH,
    )
  ) {
    refused();
  }
  return { ids: [...new Set(ids as string[])] };
}

/** The params of a duplicates scan: places among those offered, each once
 *  and at least one; a smallest size offered; and whether pictures are
 *  compared. Nothing else is taken. */
export function duplicatesScanRequest(choice: unknown): DuplicateChoice {
  if (typeof choice !== 'object' || choice === null || Array.isArray(choice)) {
    refused();
  }
  const { places, smallest, pictures, ...rest } = choice as Record<
    string,
    unknown
  >;
  if (Object.keys(rest).length > 0) refused();
  if (
    !Array.isArray(places) ||
    places.length === 0 ||
    places.length > DUPLICATE_PLACES.length ||
    new Set(places).size !== places.length ||
    !places.every((place) => DUPLICATE_PLACES.includes(place))
  ) {
    refused();
  }
  const size = oneOf(DUPLICATE_SIZES, smallest);
  if (size === undefined || typeof pictures !== 'boolean') refused();
  return {
    places: places as DuplicatePlace[],
    smallest: size as number,
    pictures: pictures as boolean,
  };
}

// ---- The window

/** The window's parts, in the order its switch shows them. */
export const TIDY_PARTS = ['disk', 'duplicates', 'apps'] as const;
export type TidyPart = (typeof TIDY_PARTS)[number];

export const PART_TITLES: Record<TidyPart, string> = {
  disk: 'Clean Up',
  duplicates: 'Duplicates',
  apps: 'Apps',
};

/** What each part looks through, as a line under the switch before its
 *  first scan. */
export const PART_INTROS: Record<TidyPart, string> = {
  disk: 'Caches, logs, build output, old downloads and the Trash, in your home folder.',
  duplicates:
    'Files that are exact copies, and pictures that look alike, in the folders you choose.',
  apps: 'Apps you haven’t opened for a while, what removed apps left behind, and what starts at login.',
};

/** The places copies are looked in at first: all of them. */
export const FIRST_DUPLICATE_CHOICE: DuplicateChoice = {
  places: [...DUPLICATE_PLACES],
  smallest: DUPLICATE_SIZES[2],
  pictures: true,
};

/** A number of days, as a choice says it: "30 Days", "3 Months", "1 Year". */
export function daysText(days: number): string {
  if (days % 365 === 0) return countText(days / 365, 'Year');
  if (days % 30 === 0 && days > 30) return countText(days / 30, 'Month');
  return countText(days, 'Day');
}

/** A number of months, as a choice says it: "6 Months", "2 Years". */
export const monthsText = (months: number): string =>
  months % 12 === 0
    ? countText(months / 12, 'Year')
    : countText(months, 'Month');

const countText = (count: number, unit: string) =>
  `${count} ${unit}${count === 1 ? '' : 's'}`;

/** A smallest size, as a choice says it: "1 MB". */
export const smallestText = (bytes: number): string => sizeText(bytes);

/** What a Move to Trash button asks before anything goes. */
export function moveQuestion(count: number, bytes: number): string {
  const items =
    count === 1 ? '1 item' : `${count.toLocaleString('en-GB')} items`;
  return `Move ${items} (${sizeText(bytes)}) to the Trash?`;
}

/** What the window says of a part's last scan: when it was. */
export function scannedText(at: number, now: number): string {
  const minutes = Math.floor(Math.max(0, now - at) / 60_000);
  if (minutes < 1) return 'Scanned just now';
  if (minutes < 60) return `Scanned ${countText(minutes, 'minute')} ago`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `Scanned ${countText(hours, 'hour')} ago`;
  return `Scanned ${countText(Math.floor(hours / 24), 'day')} ago`;
}

/** Rows read so far, with a page added: those already there kept as they
 *  are, so a row read twice is drawn once. */
export function addPage<T extends { id: string }>(
  kept: readonly T[],
  page: readonly T[],
): T[] {
  const ids = new Set(kept.map((row) => row.id));
  return [...kept, ...page.filter((row) => !ids.has(row.id))];
}

/** Whether something a clean-up scan found may be ticked. */
export const diskMovable = (item: TidyItem): boolean =>
  movable(tidyRule(item.rule), item);

/** Whether something an apps scan found may be ticked. */
export const appsMovable = (item: AppTidyItem): boolean => appMovable(item);

/** The rows ticked as the list first shows them: those the core ticked,
 *  where they may go. */
export function firstTicks<T extends { id: string; ticked: boolean }>(
  rows: readonly T[],
  canGo: (row: T) => boolean,
): Set<string> {
  return new Set(
    rows.filter((row) => row.ticked && canGo(row)).map((row) => row.id),
  );
}

/** The ticks as they are with rows newly read: those already decided
 *  stay, and new rows come as the core ticked them. */
export function ticksWith<T extends { id: string; ticked: boolean }>(
  ticked: ReadonlySet<string>,
  seen: ReadonlySet<string>,
  rows: readonly T[],
  canGo: (row: T) => boolean,
): Set<string> {
  const next = new Set(ticked);
  for (const row of rows) {
    if (!seen.has(row.id) && row.ticked && canGo(row)) next.add(row.id);
  }
  return next;
}

/** The ticks that still name a row: after a move, what went is no longer
 *  there, and what couldn't go stays ticked. */
export function keptTicks(
  ticked: ReadonlySet<string>,
  rows: readonly { id: string }[],
): Set<string> {
  const there = new Set(rows.map((row) => row.id));
  return new Set([...ticked].filter((id) => there.has(id)));
}

/** A tick turned on or off, as a new set. */
export function withTick(
  ticked: ReadonlySet<string>,
  id: string,
  on: boolean,
): Set<string> {
  const next = new Set(ticked);
  if (on) next.add(id);
  else next.delete(id);
  return next;
}

/** Every row of a section ticked or none: only those that may go. */
export function withSection<T extends { id: string }>(
  ticked: ReadonlySet<string>,
  rows: readonly T[],
  canGo: (row: T) => boolean,
  on: boolean,
): Set<string> {
  const next = new Set(ticked);
  for (const row of rows) {
    if (!canGo(row)) continue;
    if (on) next.add(row.id);
    else next.delete(row.id);
  }
  return next;
}

/** What the ticked rows that may go add up to, and their ids. */
export function tickedSum<T extends { id: string; bytes: number }>(
  rows: readonly T[],
  ticked: ReadonlySet<string>,
  canGo: (row: T) => boolean,
): { ids: string[]; count: number; bytes: number } {
  const going = rows.filter((row) => ticked.has(row.id) && canGo(row));
  return {
    ids: going.map((row) => row.id),
    count: going.length,
    bytes: going.reduce((sum, row) => sum + row.bytes, 0),
  };
}

/** Every file of the groups read, for the sums and the ticks. */
export const duplicateFiles = (groups: readonly DuplicateGroup[]) =>
  groups.flatMap((group) => group.files);

/** Why each group's ticks can't all go, by the group's id: only groups
 *  with every file ticked, as one of each always stays. */
export function groupRefusals(
  groups: readonly DuplicateGroup[],
  ticked: ReadonlySet<string>,
): Map<string, string> {
  const refusals = new Map<string, string>();
  for (const group of groups) {
    const count = group.files.filter((file) => ticked.has(file.id)).length;
    // A group the core cut short has files the page never saw, which stay.
    const refusal = duplicateRefusal(
      group,
      group.files.length < group.count ? 0 : count,
    );
    if (refusal) refusals.set(group.id, refusal);
  }
  return refusals;
}

/** Whether a section of a clean-up scan lists rows that may be ticked:
 *  not the Trash itself, which is only emptied, nor what is only listed. */
export const ruleTicks = (rule: TidyRuleId): boolean =>
  tidyRule(rule).action === 'trash';
