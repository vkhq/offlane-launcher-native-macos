import { useEffect, useRef } from 'react';

import { acceleratorFromKey } from 'offlane-core/shared/launcher/hotkey';
import type { ComboShown } from 'offlane-core/shared/tweaks/comboKey';
import { hotkeyLabel } from '../../../../shared/launcher/hotkeyLabel';
import { boxClass } from './parts';

type HotkeyFieldProps = {
  id: string;
  fieldId: string;
  value: string;
  described: string | undefined;
  invalid: boolean;
  /** Whether Combo Key runs, and with ⇧, so its hotkeys are written with ✦;
   *  null while it doesn't. */
  combo: ComboShown | null;
  onChange: (value: string) => void;
};

/** Takes whichever hotkey is pressed while it has the keys. No hotkey fires
 *  meanwhile: not the launcher's either, which would hide this. */
export function HotkeyField({
  id,
  fieldId,
  value,
  described,
  invalid,
  combo,
  onChange,
}: HotkeyFieldProps) {
  const label = value ? hotkeyLabel(value, combo) : null;
  const ref = useRef<HTMLButtonElement>(null);
  useEffect(() => () => window.launcher.recordHotkey(false), []);
  // Trying one out lets them fire again: if it wasn't to be had, this still
  // has the keys.
  useEffect(() => {
    if (invalid && document.activeElement === ref.current) {
      window.launcher.recordHotkey(true);
    }
  }, [invalid]);
  return (
    <button
      ref={ref}
      id={id}
      type="button"
      data-field={fieldId}
      // Its name, then the hotkey it has, or that it is waiting for one.
      aria-labelledby={`${id}-label ${id}`}
      aria-describedby={described}
      aria-invalid={invalid}
      onFocus={() => window.launcher.recordHotkey(true)}
      onBlur={() => window.launcher.recordHotkey(false)}
      onKeyDown={(event) => {
        const { metaKey, ctrlKey, altKey, shiftKey } = event;
        const plain = !metaKey && !ctrlKey && !altKey && !shiftKey;
        if (plain && (event.key === 'Backspace' || event.key === 'Delete')) {
          event.preventDefault();
          onChange('');
          return;
        }
        const accelerator = acceleratorFromKey(event);
        // ⌘↵ saves.
        if (!accelerator || accelerator === 'Command+Return') return;
        event.preventDefault();
        event.stopPropagation();
        onChange(accelerator);
      }}
      className={`${boxClass(invalid)} h-launcher-field w-full px-3 text-left text-launcher-body text-launcher-ink outline-none focus:border-launcher-focus-edge focus:ring-1 focus:ring-launcher-focus`}
    >
      {label?.spoken ? (
        // ✦ means nothing read aloud: the keys are said in words instead.
        <>
          <span aria-hidden="true">{label.shown}</span>
          <span className="sr-only">{label.spoken}</span>
        </>
      ) : label ? (
        label.shown
      ) : (
        <span className="text-launcher-faint">Press keys…</span>
      )}
    </button>
  );
}
