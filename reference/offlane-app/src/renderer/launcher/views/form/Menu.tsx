import { type ReactNode, useEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';

import { normalize } from 'offlane-core/shared/launcher/normalize';
import { ruleCount, ruledAfter } from '../../../../shared/launcher/formRules';
import { useMenuWindow } from './useMenuWindow';

export interface MenuOption {
  value: string;
  label: string;
  /** Shown at the right: "Default". Those with one are ruled off from
   *  those without that follow. */
  note?: string;
  icon?: ReactNode;
}

type MenuProps = {
  id: string;
  label: string;
  options: readonly MenuOption[];
  value?: string;
  /** What it opens from. */
  anchor: HTMLElement;
  /** As wide as that, or narrow and at its right. */
  wide?: boolean;
  onPick: (value: string) => void;
  /** Closed without a choice, or after one: `back` is whether the keys go
   *  back to where they were. */
  onClose: (back: boolean) => void;
};

/** How tall its parts are (px), to open a window that fits them. */
const SEARCH = 41;
const ROW = 36;
const RULE = 17;
const PADDING = 16;
const NONE = 30;

/** About six rows, as in the design; it scrolls. */
const MAX_HEIGHT = 280;

/** How wide one is that isn't as wide as what it opens from. */
const NARROW = 240;

/**
 * A menu, in a small window of its own under what it opens from, so that it
 * can reach past the panel. Typing narrows it, ↑/↓ choose, ↵ takes it, and
 * Esc closes it and nothing else.
 */
export function Menu({
  id,
  label,
  options,
  value,
  anchor,
  wide = false,
  onPick,
  onClose,
}: MenuProps) {
  const [filter, setFilter] = useState('');
  const [active, setActive] = useState(() =>
    Math.max(
      0,
      options.findIndex((option) => option.value === value),
    ),
  );
  const inputRef = useRef<HTMLInputElement>(null);
  const listRef = useRef<HTMLDivElement>(null);
  const needle = normalize(filter);
  const shown = needle
    ? options.filter((option) => normalize(option.label).includes(needle))
    : options;

  const body = useMenuWindow(
    {
      anchor,
      width: wide ? null : NARROW,
      height: Math.min(
        MAX_HEIGHT,
        SEARCH +
          PADDING +
          (shown.length > 0 ? shown.length * ROW : NONE) +
          ruleCount(shown) * RULE,
      ),
    },
    () => onClose(false),
  );
  useEffect(() => inputRef.current?.focus(), [body]);
  useEffect(() => {
    listRef.current
      ?.querySelector('[aria-selected=true]')
      ?.scrollIntoView({ block: 'nearest' });
  }, [body, active, filter]);

  const take = (index: number) => {
    const option = shown[index];
    if (!option) return;
    onPick(option.value);
    onClose(true);
  };

  if (!body) return null;
  return createPortal(
    <div className="flex h-full flex-col text-launcher-ink">
      <input
        ref={inputRef}
        role="combobox"
        aria-label={`Search ${label}`}
        aria-expanded
        aria-controls={id}
        aria-activedescendant={shown.length > 0 ? `${id}-${active}` : undefined}
        autoComplete="off"
        spellCheck={false}
        placeholder="Search…"
        value={filter}
        onChange={(event) => {
          setFilter(event.target.value);
          setActive(0);
        }}
        onKeyDown={(event) => {
          if (event.nativeEvent.isComposing) return;
          if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
            event.preventDefault();
            const step = event.key === 'ArrowDown' ? 1 : -1;
            if (shown.length > 0)
              setActive((active + step + shown.length) % shown.length);
          } else if (event.key === 'Enter') {
            // Not the form's.
            event.preventDefault();
            event.stopPropagation();
            if (!event.repeat) take(active);
          } else if (event.key === 'Escape') {
            event.preventDefault();
            event.stopPropagation();
            onClose(true);
          } else if (event.key === 'Tab') {
            event.preventDefault();
            onClose(true);
          }
        }}
        className="h-launcher-dropdown-filter shrink-0 border-b border-launcher-line bg-transparent px-4 text-launcher-body text-launcher-ink caret-launcher-ink outline-none select-text placeholder:text-launcher-faint"
      />
      <div
        ref={listRef}
        id={id}
        role="listbox"
        aria-label={label}
        // The field above keeps the keys.
        onMouseDown={(event) => event.preventDefault()}
        className="min-h-0 scroll-py-2 overflow-y-auto overscroll-none p-2"
      >
        {shown.map((option, index) => (
          <div key={option.value}>
            <div
              id={`${id}-${index}`}
              role="option"
              aria-selected={index === active}
              onMouseMove={(event) => {
                if (event.movementX || event.movementY) setActive(index);
              }}
              onClick={() => take(index)}
              className={`flex h-launcher-dropdown-row items-center gap-2 rounded-launcher-dropdown-css squircle px-2 text-launcher-body font-medium ${index === active ? 'bg-launcher-active' : ''}`}
            >
              {option.icon}
              <span className="flex-1 truncate">{option.label}</span>
              {option.note && (
                <span className="text-launcher-soft">{option.note}</span>
              )}
            </div>
            {ruledAfter(shown, index) && (
              <div className="mx-1 my-2 border-t border-launcher-line" />
            )}
          </div>
        ))}
        {shown.length === 0 && (
          <p className="px-2 py-1.5 text-launcher-small text-launcher-soft">
            No results
          </p>
        )}
      </div>
    </div>,
    body,
  );
}
