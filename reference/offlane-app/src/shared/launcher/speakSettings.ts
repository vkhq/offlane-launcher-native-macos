// SPDX-License-Identifier: GPL-3.0-or-later
// Speak to Type's own settings, as Settings › Launcher draws them: whether
// it listens, the key it listens for, the microphone it hears and the
// engine that writes the words. What each may be, and how it listens, are
// the core's (see offlane-core/shared/launcher/speakToType.ts); here are
// only the page's message for the microphones, the choices drawn and the
// words said of how it stands. No Electron, Node or React imports, so
// main, the preload, the page and the unit tests load it.
import type { EngineOffer } from 'offlane-core/shared/engines';
import {
  isMicrophoneUid,
  isSpeakKey,
  type SpeakNeed,
  type SpeakToTypeStatus,
} from 'offlane-core/shared/launcher/speakToType';

/** The main window's message for Speak to Type's microphones, answered by
 *  the core. */
export const SPEAK_TO_TYPE_IPC = {
  /** The microphones it can hear, by uid and name. */
  microphones: 'launcher-speak-to-type:microphones',
} as const;

/** A microphone as the core lists it. */
export interface SpeakMicrophone {
  uid: string;
  name: string;
}

/** What the main window's preload exposes as `window.speakToType`. */
export interface SpeakToTypeApi {
  microphones(): Promise<SpeakMicrophone[]>;
}

/** A choice in one of the section's menus. The empty value stands for
 *  null, the setting's own default, as a menu can only hold text. */
export interface SpeakChoice {
  value: string;
  label: string;
}

// ---- The key

/** The key a press makes, if Speak to Type can listen for it: null for one
 *  a Mac has no code for, which is left unset rather than refused. */
export const speakKeyOf = (accelerator: string | null): string | null =>
  accelerator !== null && isSpeakKey(accelerator) ? accelerator : null;

// ---- The microphone

/** The Mac's default input, which the setting's null stands for. */
export const DEFAULT_MICROPHONE = 'Mac’s Default';

/**
 * The microphones to choose from: the Mac's default first, then each the
 * core lists. One chosen that isn't plugged in now is kept on the list,
 * said to be missing, so the menu shows what is set and it can be put
 * back; it is heard again as soon as it is plugged in. `listed` is null
 * while what is plugged in isn't known, and the one chosen isn't said to be
 * missing then.
 */
export function microphoneChoices(
  listed: readonly SpeakMicrophone[] | null,
  chosen: string | null,
): SpeakChoice[] {
  const choices: SpeakChoice[] = [{ value: '', label: DEFAULT_MICROPHONE }];
  // A uid listed twice is offered once, as the menu keys its choices by it.
  const seen = new Set<string>();
  for (const { uid, name } of listed ?? []) {
    if (!isMicrophoneUid(uid) || seen.has(uid)) continue;
    seen.add(uid);
    choices.push({ value: uid, label: name.trim() || 'Unnamed Microphone' });
  }
  if (chosen !== null && !choices.some(({ value }) => value === chosen)) {
    choices.push({
      value: chosen,
      label:
        listed === null
          ? 'Chosen Microphone'
          : 'Chosen Microphone (Not Connected)',
    });
  }
  return choices;
}

/** The setting for a microphone chosen in the menu. */
export const microphoneSetting = (value: string): string | null =>
  value === '' ? null : value;

// ---- The engine

/** The engine the core picks while none is chosen. */
export const AUTOMATIC_ENGINE = 'Automatic';

/**
 * The speech engines to choose from: Automatic first (macOS's where this
 * Mac has it, else the quickest Whisper downloaded), then each that can
 * run now. One chosen that can't any more, as when it was removed, stays
 * on the list, said to be missing: until it is back, the core uses what
 * Automatic would. `offers` is null while the engines aren't known, and
 * the one chosen isn't said to be missing then.
 */
export function engineChoices(
  offers: readonly EngineOffer[] | null,
  chosen: string | null,
): SpeakChoice[] {
  const choices: SpeakChoice[] = [{ value: '', label: AUTOMATIC_ENGINE }];
  for (const offer of offers ?? []) {
    if (offer.area === 'speech' && offer.ready) {
      choices.push({ value: offer.id, label: offer.name });
    }
  }
  if (chosen !== null && !choices.some(({ value }) => value === chosen)) {
    if (offers === null) {
      choices.push({ value: chosen, label: 'Chosen Engine' });
    } else {
      const name =
        offers.find(({ id }) => id === chosen)?.name ?? 'Chosen Engine';
      choices.push({ value: chosen, label: `${name} (Not Downloaded)` });
    }
  }
  return choices;
}

/** The setting for an engine chosen in the menu. */
export const engineSetting = (value: string): string | null =>
  value === '' ? null : value;

// ---- How it stands

/** What each of macOS's permissions is called in System Settings. */
const NEED_NAMES: Record<SpeakNeed, string> = {
  'input-monitoring': 'Input Monitoring',
  accessibility: 'Accessibility',
  microphone: 'Microphone',
};

/** "A", "A and B", "A, B and C". */
function listed(names: readonly string[]): string {
  if (names.length <= 1) return names.join('');
  return `${names.slice(0, -1).join(', ')} and ${names.at(-1)}`;
}

/** What the switch says while the launcher is off: the core listens for
 *  the key only while the launcher is on. */
export const LAUNCHER_OFF_NOTE = 'Turn on the launcher to use it.';

/** What the section says beside its name: the key to hold while it is on
 *  and the launcher is too; while the launcher is off, that it waits for
 *  it; while it is off, what it does. */
export function speakDetail(
  on: boolean,
  status: SpeakToTypeStatus,
  launcherOn: boolean,
): string {
  if (!on) return 'Type by speaking, in any app';
  if (!launcherOn) return 'Off while the launcher is off';
  return `Hold ${status.keyLabel} in any app and speak`;
}

/** How a note under the switch is drawn: as a plain note; as a warning,
 *  for a choice the person made that keeps it waiting, with nothing
 *  broken; or as an error, for something in its way that needs mending. */
export type SpeakNoteTone = 'note' | 'warning' | 'error';

/**
 * What the switch says under it, from how the core says Speak to Type
 * stands: what it does while off; while on, the first thing in its way
 * (the launcher is off, this Mac can't do it, a permission macOS hasn't
 * given, the key, no engine), else the engine that writes the words. The
 * core listens only while the launcher is on, whatever its status says, so
 * that comes first. The launcher being off is only a warning: it was
 * turned off on purpose and nothing is broken. `engines` is set when
 * Settings › Engines mends it.
 */
export function speakNote(
  on: boolean,
  status: SpeakToTypeStatus,
  launcherOn: boolean,
): { text: string; tone: SpeakNoteTone; engines?: true } {
  if (!on) {
    return {
      text: 'Hold a key in any app, speak, and the words are typed where you are. Nothing you say leaves this Mac.',
      tone: 'note',
    };
  }
  if (!launcherOn) return { text: LAUNCHER_OFF_NOTE, tone: 'warning' };
  if (!status.available) {
    return {
      text: 'This Mac can’t hear the microphone for Offlane.',
      tone: 'error',
    };
  }
  if (status.missing.length > 0) {
    return {
      text: `Allow Offlane in System Settings › Privacy & Security › ${listed(
        status.missing.map((need) => NEED_NAMES[need]),
      )}.`,
      tone: 'error',
    };
  }
  if (status.problem) return { text: status.problem, tone: 'error' };
  if (status.engine === null) {
    return {
      text: 'No speech engine. Download Whisper in Settings › Engines.',
      tone: 'error',
      engines: true,
    };
  }
  return { text: `Words are written by ${status.engine}.`, tone: 'note' };
}

/** What the Key row says under it: what to press while a new key is
 *  pressed; else why the last key chosen wasn't kept, as a warning, which
 *  stays until a new key is tried; else how the key is used. */
export function keyNote(
  recording: boolean,
  error: string,
): { text: string; warning: boolean } {
  if (recording) {
    return {
      text: 'Press the new shortcut, with ⌘, ⌃ or ⌥. Esc cancels.',
      warning: false,
    };
  }
  if (error !== '') return { text: error, warning: true };
  return {
    text: 'Hold it and speak, or tap it to start and again to stop. Click to change it.',
    warning: false,
  };
}

/** Why a key wasn't kept, as the core or the page said it, ending with a
 *  full stop as every error in Settings does ("That key opens the
 *  launcher."). */
export function keyErrorText(failure: unknown): string {
  const text = (
    failure instanceof Error ? failure.message : String(failure)
  ).trim();
  if (text === '') return 'That key couldn’t be set.';
  return /[.!?…]$/.test(text) ? text : `${text}.`;
}

/** The key as the key button names it, for VoiceOver. */
export const speakKeyLabel = (status: SpeakToTypeStatus): string =>
  `Speak to Type key: ${status.keyLabel}`;
