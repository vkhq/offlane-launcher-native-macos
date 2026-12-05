import { useRef, useState } from 'react';

import { QUICKLINK_ICONS } from 'offlane-core/shared/launcher/quicklinkIcons';
import { ChevronDown } from '../../../components/icons';
import { Menu } from './Menu';
import { IconTile } from './parts';

type IconPickerProps = {
  id: string;
  fieldId: string;
  label: string;
  /** The icon's name; empty for the automatic one. */
  value: string;
  /** Which that is now. */
  automatic: string;
  onChange: (value: string) => void;
};

/** A quicklink's icon, at the end of its name's box. */
export function IconPicker({
  id,
  fieldId,
  label,
  value,
  automatic,
  onChange,
}: IconPickerProps) {
  const [open, setOpen] = useState(false);
  const [button, setButton] = useState<HTMLButtonElement | null>(null);
  /** Pressed with the menu open, which that closes: it isn't to open again. */
  const closing = useRef(false);
  return (
    <>
      <button
        ref={setButton}
        type="button"
        data-field={fieldId}
        aria-label={label}
        aria-haspopup="listbox"
        aria-expanded={open}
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
        className="my-1.5 flex shrink-0 items-center gap-2.5 border-l border-launcher-line px-3 outline-none focus-visible:[&>svg]:text-launcher-ink"
      >
        <IconTile icon={value || automatic} />
        <ChevronDown
          size={12}
          strokeWidth={3}
          className={open ? 'rotate-180' : 'text-launcher-soft'}
        />
      </button>
      {open && button && (
        <Menu
          id={`${id}-icons`}
          label={label}
          anchor={button}
          value={value}
          options={[
            {
              value: '',
              label: 'Automatic',
              note: 'Default',
              icon: <IconTile icon={automatic} />,
            },
            ...QUICKLINK_ICONS.map((icon) => ({
              value: icon.id,
              label: icon.name,
              icon: <IconTile icon={icon.id} />,
            })),
          ]}
          onPick={onChange}
          onClose={(back) => {
            setOpen(false);
            if (back) button.focus();
          }}
        />
      )}
    </>
  );
}
