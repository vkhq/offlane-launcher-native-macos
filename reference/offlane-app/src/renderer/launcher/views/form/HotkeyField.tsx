import { useEffect, useRef } from 'react';

import {
  acceleratorFromKey,
  formatAccelerator,
} from '../../../../shared/launcher/hotkey';
import { boxClass } from './parts';

type HotkeyFieldProps = {
  id: string;
  fieldId: string;
  value: string;
  described: string | undefined;
  invalid: boolean;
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
  onChange,
}: HotkeyFieldProps) {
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
      className={`${boxClass(invalid)} h-8.5 w-full px-3 text-left text-[13px] text-white outline-none focus:border-white/50 focus:ring-1 focus:ring-white/40`}
    >
      {value ? (
        formatAccelerator(value)
      ) : (
        <span className="text-launcher-faint">Press keys…</span>
      )}
    </button>
  );
}
