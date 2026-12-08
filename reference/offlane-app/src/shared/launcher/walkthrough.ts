// SPDX-License-Identifier: GPL-3.0-or-later
// The launcher's first-run walkthrough, as the panel's page draws it. Which
// step shows, what it says and when it is done are the core's (see
// offlane-core/shared/launcher/walkthrough.ts); here are only the page's
// messages for it, the checks of what the page sends, and where on the
// panel a step is drawn. No Electron, Node or React imports, so main, the
// preload, the page and the unit tests load it.
import {
  formatAccelerator,
  isValidAccelerator,
} from 'offlane-core/shared/launcher/hotkey';
import type {
  LauncherSettingsPatch,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import type { Walkthrough } from 'offlane-core/shared/launcher/walkthrough';

/** The launcher page's messages for the walkthrough, each answered. */
export const WALKTHROUGH_IPC = {
  /** A step's button was pressed: the step to show next, or null. */
  next: 'launcher-walkthrough:next',
  /** Skipped: it isn't shown again. */
  skip: 'launcher-walkthrough:skip',
  /** A new hotkey for the launcher was pressed. */
  hotkey: 'launcher-walkthrough:hotkey',
  /** Asks macOS for Accessibility. */
  allow: 'launcher-walkthrough:allow',
} as const;

/**
 * The one change to the launcher's settings the walkthrough may make: its
 * hotkey. What the page sent is untrusted, and names nothing else, so the
 * panel's page can change no other setting through it.
 */
export function hotkeyPatch(
  accelerator: unknown,
): Pick<LauncherSettingsPatch, 'hotkey'> {
  if (!isValidAccelerator(accelerator)) throw new Error('Not a hotkey');
  return { hotkey: accelerator };
}

/** What the page is told of a hotkey it asked for: that it was set, or why
 *  it wasn't. Nothing else of the settings goes to the panel's page. */
export type HotkeyAnswer = { set: true } | { set: false; note: string };

/** The answer for the page, from the settings as they are after the try. */
export function hotkeyAnswer({
  rejected,
  hotkey,
}: Pick<LauncherSettingsState, 'rejected' | 'hotkey'>): HotkeyAnswer {
  if (!rejected) return { set: true };
  return {
    set: false,
    note: `${formatAccelerator(rejected)} is in use by another app, or macOS refused it. ${formatAccelerator(hotkey)} still works.`,
  };
}

/** Where a step is drawn: over the whole panel, or as a card above the
 *  results, with main search as it always is beneath. */
export type WalkPlace = 'page' | 'card';

/**
 * Where the walkthrough is drawn now, or null where it isn't. The last step
 * asks for things to be done in main search, so it is a card above the
 * results; the steps before it take the panel. A view opened over the
 * search hides it, and so does something held while a step has the panel:
 * what the person brought is theirs to finish first, and the walkthrough is
 * there again once it is let go.
 */
export function walkPlace({
  walkthrough,
  view,
  held,
}: {
  walkthrough: Pick<Walkthrough, 'step'> | null;
  /** A view is open over the search. */
  view: boolean;
  /** Something is held. */
  held: boolean;
}): WalkPlace | null {
  if (!walkthrough || view) return null;
  if (walkthrough.step === 'try') return 'card';
  return held ? null : 'page';
}

/** What a key does while the keys are on the card's buttons. */
export type CardKeyStep = 'left' | 'right' | 'above' | 'to-field' | 'type';

/**
 * What a key does on the card's buttons, as on a run's card: ← and → go
 * between them, ↑ to what is above the card, ↓ and Esc back to the search
 * field, and a character typed lands in the field. Null leaves the key to
 * the button (↵ and Space press it).
 */
export function cardKeyStep({
  key,
  metaKey,
  ctrlKey,
  altKey,
}: {
  key: string;
  metaKey: boolean;
  ctrlKey: boolean;
  altKey: boolean;
}): CardKeyStep | null {
  if (metaKey || ctrlKey || altKey) return null;
  if (key === 'ArrowLeft') return 'left';
  if (key === 'ArrowRight') return 'right';
  if (key === 'ArrowUp') return 'above';
  if (key === 'ArrowDown' || key === 'Escape') return 'to-field';
  if (key !== ' ' && (key.length === 1 || key === 'Backspace')) return 'type';
  return null;
}

/** What a key does while a step has the panel. */
export type PageKeyStep = 'next' | 'hide' | 'stop-recording';

/**
 * What a key does while a step has the panel: Esc stops the wait for a new
 * hotkey, or else hides the launcher, where the step is again when it next
 * shows; ↵ moves on, unless the keys are on a button, which it presses.
 * While a new hotkey is waited for, every other key is the hotkey's. Held
 * down, a key does nothing more.
 */
export function pageKeyStep({
  key,
  plain,
  repeat,
  recording,
  onButton,
}: {
  key: string;
  /** No ⌘, ⌃, ⌥ or ⇧ with it. */
  plain: boolean;
  repeat: boolean;
  /** A new hotkey is being waited for. */
  recording: boolean;
  /** The keys are on a button. */
  onButton: boolean;
}): PageKeyStep | null {
  if (!plain || repeat) return null;
  if (key === 'Escape') return recording ? 'stop-recording' : 'hide';
  if (recording) return null;
  return key === 'Enter' && !onButton ? 'next' : null;
}
