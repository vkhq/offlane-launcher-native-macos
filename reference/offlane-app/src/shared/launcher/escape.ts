// What Esc, ⌫ and ⇥ do in the launcher, as decisions apart from the page,
// so the order can be tested. No Electron, Node or React imports.
import type { EscapeKey } from 'offlane-core/shared/launcher/panel';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';

/** One rung of what Esc steps back through. */
export type EscapeStep =
  | 'close-panel'
  | 'back'
  | 'to-field'
  | 'clear-text'
  | 'stop-adding'
  | 'leave-tool'
  | 'let-go'
  | 'hide';

export interface EscapeState {
  /** The ⌘K panel is open. */
  panel: boolean;
  /** A view is open over the search. */
  view: boolean;
  /** The keys are on a job card's buttons. */
  inJobs: boolean;
  /** What is typed in the field Esc was pressed in: the search field, or
   *  a list view's. */
  text: string;
  /** Something is held. */
  held: boolean;
  /** Files are being searched for, to add to those held. */
  adding?: boolean;
  /** Files are being searched for, for a tool picked first. */
  toolFirst?: boolean;
  /** What Esc does with something typed (Settings › Launcher): clears it
   *  first, as it does unless told, or closes. */
  key?: EscapeKey;
}

/**
 * What one Esc does: it closes the ⌘K panel, brings the keys back from the
 * job cards, clears what is typed, goes back from a view, stops adding
 * files, goes back from a tool picked first to the search it was found by,
 * lets go of what is held, and only then hides the launcher. Each press
 * takes one step. Set to close, it clears nothing: a view is left at once,
 * and from the search the launcher hides at once, whatever is typed or
 * held. As the core's escapeDoes decides it, for every launcher.
 */
export function escapeStep(state: EscapeState): EscapeStep {
  const closes = state.key === 'close';
  if (state.panel) return 'close-panel';
  if (state.inJobs && !closes) return 'to-field';
  if (state.text !== '' && !closes) return 'clear-text';
  if (state.view) return 'back';
  if (closes) return 'hide';
  if (state.adding) return 'stop-adding';
  if (state.toolFirst) return 'leave-tool';
  if (state.held) return 'let-go';
  return 'hide';
}

/**
 * What ⌫ does with nothing typed: goes back from a tool picked first, or
 * takes off the file added last (which, of one, lets go). Not when it is
 * held down, as it is to clear the text: that never lets go of anything.
 */
export function backspaceStep({
  text,
  held,
  repeat,
  toolFirst = false,
}: {
  text: string;
  held: boolean;
  repeat: boolean;
  toolFirst?: boolean;
}): 'drop-last' | 'leave-tool' | null {
  if (text !== '' || repeat) return null;
  if (toolFirst) return 'leave-tool';
  return held ? 'drop-last' : null;
}

/** Whether a row stands for a file that ⇥ can hold: a file found, one
 *  Offlane made, or what a run that ended lately made. */
export const holdsFile = (item: LauncherItem | undefined) =>
  item !== undefined &&
  (item.source === 'file' ||
    item.source === 'output' ||
    (item.source === 'run' && item.actions.includes('hold')));

/** Whether a row's files can be dragged out: those of a file found, folders
 *  too, or of what a run made. */
export const dragsOut = (item: LauncherItem) =>
  item.source === 'file' ||
  item.source === 'output' ||
  (item.source === 'run' && item.actions.includes('copy-file'));

/**
 * What ⇥ does in the search field. It fills in what a quicklink takes,
 * holds a file or an output, and on a tool that takes files, with nothing
 * held, asks which file (`tool-first`); otherwise it goes to the job
 * cards, if there are any, or does nothing, the keys staying in the field.
 * ⇧⇥ goes back from a tool picked first, or lets go of what is held.
 */
export function tabStep({
  shift,
  item,
  held,
  jobs,
  ticked = 0,
  toolFirst = false,
  takesFiles = false,
}: {
  shift: boolean;
  /** The selected row. */
  item: LauncherItem | undefined;
  held: boolean;
  /** There are job cards to go to. */
  jobs: boolean;
  /** How many file rows are chosen (⇧↓, ⌘-click): ⇥ holds them all. */
  ticked?: number;
  /** A tool was picked first, and its file is being searched for. */
  toolFirst?: boolean;
  /** The selected row is a tool that takes files. */
  takesFiles?: boolean;
}): 'fill' | 'hold' | 'jobs' | 'let-go' | 'leave-tool' | 'tool-first' | 'stay' {
  if (shift) return toolFirst ? 'leave-tool' : held ? 'let-go' : 'stay';
  if (ticked) return 'hold';
  if (item?.actions.includes('fill')) return 'fill';
  if (holdsFile(item)) return 'hold';
  if (item?.source === 'tool' && takesFiles && !held && !toolFirst) {
    return 'tool-first';
  }
  return jobs ? 'jobs' : 'stay';
}

/**
 * The text in the field once ⇧⇥ has let go: the search it was held from,
 * unless something has been typed since, which stays. Whatever is in the
 * field is never lost.
 */
export const textAfterLetGo = (typed: string, before: string) =>
  typed.trim() ? typed : before;
