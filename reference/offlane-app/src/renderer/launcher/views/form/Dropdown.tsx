import { useMemo, useRef, useState } from 'react';

import type { FormField, FormOption } from 'offlane-core/shared/launcher/views';
import { ChevronDown } from '../../../components/icons';
import { useIconKeys } from '../../useIcons';
import { Menu } from './Menu';
import { AppPicture, boxClass } from './parts';

type DropdownProps = {
  id: string;
  field: Extract<FormField, { kind: 'dropdown' }>;
  value: string;
  described: string | undefined;
  invalid: boolean;
  onChange: (value: string) => void;
};

/** A choice: ↵, Space, ↑ or ↓ opens its menu. */
export function Dropdown({
  id,
  field,
  value,
  described,
  invalid,
  onChange,
}: DropdownProps) {
  const [open, setOpen] = useState(false);
  const [box, setBox] = useState<HTMLButtonElement | null>(null);
  const buttonRef = useRef<HTMLButtonElement>(null);
  /** Pressed with the menu open, which that closes: it isn't to open again. */
  const closing = useRef(false);
  const { options } = field;
  const chosen = options.find((option) => option.value === value);
  /** Whether they have icons: then each has a place for one. */
  const pictured = options.some(({ iconKey, iconUrl }) => iconKey ?? iconUrl);
  // All of them once it opens; until then, only the one chosen.
  const keys = useMemo(
    () =>
      options.flatMap((option) =>
        option.iconKey && (open || option.value === value)
          ? [option.iconKey]
          : [],
      ),
    [options, open, value],
  );
  const icons = useIconKeys(keys);
  const picture = ({ value: of, iconKey, iconUrl }: FormOption) => (
    <AppPicture
      url={(iconKey && icons.get(iconKey)) || iconUrl}
      plain={of === ''}
    />
  );

  return (
    <>
      <button
        ref={(button) => {
          buttonRef.current = button;
          setBox(button);
        }}
        id={id}
        type="button"
        data-field={field.id}
        // Its name, then what is chosen: "Open With, Safari".
        aria-labelledby={`${id}-label ${id}`}
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-invalid={invalid}
        aria-describedby={described}
        onMouseDown={() => {
          closing.current = open;
        }}
        onClick={() => {
          if (!closing.current) setOpen(true);
          closing.current = false;
        }}
        onKeyDown={(event) => {
          if (event.key === 'Enter' && event.metaKey) return;
          if (!['Enter', ' ', 'ArrowDown', 'ArrowUp'].includes(event.key)) {
            return;
          }
          event.preventDefault();
          setOpen(true);
        }}
        className={`${boxClass(invalid)} flex h-launcher-field w-full items-center gap-2 px-3 text-left text-launcher-body font-medium text-launcher-ink outline-none ${
          open
            ? 'border-launcher-focus-edge ring-1 ring-launcher-focus'
            : 'focus:border-launcher-focus-edge focus:ring-1 focus:ring-launcher-focus'
        }`}
      >
        {pictured && chosen && picture(chosen)}
        <span className="flex-1 truncate">{chosen?.label}</span>
        <ChevronDown
          size={12}
          strokeWidth={3}
          className={open ? 'rotate-180' : ''}
        />
      </button>
      {open && box && (
        <Menu
          id={`${id}-list`}
          label={field.label}
          wide
          anchor={box}
          value={value}
          options={options.map((option) => ({
            value: option.value,
            label: option.label,
            note: option.note,
            icon: pictured ? picture(option) : undefined,
          }))}
          onPick={onChange}
          onClose={(back) => {
            setOpen(false);
            if (back) buttonRef.current?.focus();
          }}
        />
      )}
    </>
  );
}
