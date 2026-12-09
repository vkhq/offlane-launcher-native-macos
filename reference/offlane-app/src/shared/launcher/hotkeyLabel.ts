// How the launcher page writes a hotkey, and how a screen reader hears it.
// While Combo Key runs, a hotkey made of the modifiers it stands for is
// written with ✦ in their place (the core's formatAccelerator decides that),
// and ✦ alone means nothing read aloud, so such a hotkey is then also given
// in words. No Electron, Node or React imports, so the launcher page and the
// unit tests load it.
import { formatAccelerator } from 'offlane-core/shared/launcher/hotkey';
import type { ComboShown } from 'offlane-core/shared/tweaks/comboKey';

export interface HotkeyLabel {
  /** As it is drawn: "✦L", or "⌃⌥L" where Combo Key plays no part. */
  shown: string;
  /** In words, for a screen reader, where `shown` has ✦ in it:
   *  "Control Option Command L". Null where `shown` reads well as it is. */
  spoken: string | null;
}

/** Modifiers as accelerators name them, said as macOS says them, in the
 *  order macOS writes them. */
const SPOKEN_MODIFIERS: ReadonlyArray<readonly [string, string]> = [
  ['Control', 'Control'],
  ['Alt', 'Option'],
  ['Shift', 'Shift'],
  ['Command', 'Command'],
];

/** The hotkey as drawn, and in words where it is drawn with ✦. */
export function hotkeyLabel(
  accelerator: string,
  combo: ComboShown | null,
): HotkeyLabel {
  const shown = formatAccelerator(accelerator, combo);
  if (shown === formatAccelerator(accelerator)) return { shown, spoken: null };
  const parts = accelerator.split('+');
  const key = parts.pop() ?? '';
  const held = SPOKEN_MODIFIERS.filter(([name]) => parts.includes(name)).map(
    ([, said]) => said,
  );
  return { shown, spoken: [...held, key].join(' ') };
}
