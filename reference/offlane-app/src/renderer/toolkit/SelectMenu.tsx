import {
  Fragment,
  type ReactNode,
  useEffect,
  useId,
  useLayoutEffect,
  useRef,
  useState,
} from 'react';
import { createPortal } from 'react-dom';

import { Check } from '../components/icons';
import { canvasMoveEvent } from './Canvas';

/**
 * A pop-up button with a macOS-style menu: frosted, translucent glass with a
 * light rim, the chosen item ticked and the item under the pointer in solid
 * blue. The menu is portalled to the body and placed by the trigger, so a
 * scrolling or clipping parent (the options bar) does not cut it off.
 */
export function SelectMenu({
  label,
  value,
  choices,
  disabled = false,
  readOnly = false,
  align = 'start',
  hint,
  field,
  unavailable,
  dividerBefore,
  onChange,
  className,
  children,
}: {
  label: string;
  value: string;
  /** Each choice as [value, label], and words shown after the label, in a
   *  softer grey ("→ 608 × 1080"); and whether it is shown dimmed and
   *  can't be picked, as a choice not offered yet. */
  choices: [string, string, string?, boolean?][];
  disabled?: boolean;
  /** Opens to show the choice made, the rest greyed out, but changes
   *  nothing: a step that has run. */
  readOnly?: boolean;
  /** The trigger's tooltip, when it should say more than `label`. */
  hint?: string;
  /** In place of a list, a field to type in (a number, a name). Return and
   *  Escape close the menu. */
  field?: ReactNode;
  /** Which of the trigger's edges the menu lines up with: its left, or
   *  its right, for a trigger at the end of a row. */
  align?: 'start' | 'end';
  /** Choices shown greyed, which can't be picked: what their words say
   *  isn't possible now. */
  unavailable?: ReadonlySet<string>;
  /** The choice a line goes above, setting off what follows it (as
   *  "Manage Engines…"). */
  dividerBefore?: string;
  onChange: (value: string) => void;
  className: string;
  children: ReactNode;
}) {
  const id = useId();
  const trigger = useRef<HTMLButtonElement>(null);
  const menu = useRef<HTMLDivElement>(null);
  const [open, setOpen] = useState(false);
  const [active, setActive] = useState(-1);
  const [place, setPlace] = useState<{ left: number; top: number } | null>(
    null,
  );

  const close = (refocus = true) => {
    setOpen(false);
    setPlace(null);
    if (refocus) trigger.current?.focus();
  };

  const show = () => {
    setActive(
      Math.max(
        0,
        choices.findIndex(([option]) => option === value),
      ),
    );
    setOpen(true);
  };

  const pick = (index: number) => {
    const choice = choices[index];
    // A greyed choice does nothing, and the menu stays, as macOS's does.
    if (choice && (choice[3] || unavailable?.has(choice[0])) && !readOnly)
      return;
    if (!readOnly && choice && choice[0] !== value) onChange(choice[0]);
    close();
  };

  // Below the trigger, or above it when there is no room; kept on screen.
  useLayoutEffect(() => {
    if (!open || !trigger.current || !menu.current) return;
    const button = trigger.current.getBoundingClientRect();
    const { width, height } = menu.current.getBoundingClientRect();
    const gap = 6;
    const margin = 8;
    const below = button.bottom + gap;
    const top =
      below + height > window.innerHeight - margin &&
      button.top - gap - height > margin
        ? button.top - gap - height
        : below;
    const left = Math.min(
      Math.max(margin, align === 'end' ? button.right - width : button.left),
      window.innerWidth - width - margin,
    );
    setPlace({ left, top });
  }, [open, align, readOnly]);

  // Once placed (a hidden menu can't take focus): a field takes the keys;
  // a list is moved through with the arrows.
  const placed = place !== null;
  useLayoutEffect(() => {
    if (!placed || !menu.current) return;
    const input = menu.current.querySelector('input');
    if (input && !readOnly) input.focus();
    else menu.current.focus();
  }, [placed, readOnly]);

  // Any press outside, scroll, the canvas moving, resize or the window
  // losing focus closes it.
  useEffect(() => {
    if (!open) return;
    const outside = (event: PointerEvent) => {
      const target = event.target as Node;
      if (
        !menu.current?.contains(target) &&
        !trigger.current?.contains(target)
      ) {
        close(false);
      }
    };
    const dismiss = (event: Event) => {
      if (event.target instanceof Node && menu.current?.contains(event.target))
        return;
      close(false);
    };
    document.addEventListener('pointerdown', outside, true);
    window.addEventListener('scroll', dismiss, true);
    window.addEventListener(canvasMoveEvent, dismiss);
    window.addEventListener('resize', dismiss);
    window.addEventListener('blur', dismiss);
    return () => {
      document.removeEventListener('pointerdown', outside, true);
      window.removeEventListener('scroll', dismiss, true);
      window.removeEventListener(canvasMoveEvent, dismiss);
      window.removeEventListener('resize', dismiss);
      window.removeEventListener('blur', dismiss);
    };
  }, [open]);

  const onMenuKey = (event: React.KeyboardEvent) => {
    // Typing in a field: only Return and Escape are the menu's.
    if (event.target instanceof HTMLInputElement) {
      if (event.key === 'Enter' || event.key === 'Escape') {
        event.preventDefault();
        close();
      }
      return;
    }
    const last = choices.length - 1;
    switch (event.key) {
      case 'ArrowDown':
        setActive((index) => (index >= last ? 0 : index + 1));
        break;
      case 'ArrowUp':
        setActive((index) => (index <= 0 ? last : index - 1));
        break;
      case 'Home':
        setActive(0);
        break;
      case 'End':
        setActive(last);
        break;
      case 'Enter':
      case ' ':
        pick(active);
        break;
      case 'Escape':
      case 'Tab':
        close();
        break;
      default:
        return;
    }
    event.preventDefault();
  };

  return (
    <>
      <button
        ref={trigger}
        type="button"
        title={hint ?? label}
        aria-label={hint ?? label}
        aria-haspopup={field ? 'dialog' : 'listbox'}
        aria-expanded={open}
        aria-controls={open ? id : undefined}
        disabled={disabled}
        onClick={() => (open ? close() : show())}
        onKeyDown={(event) => {
          if (['ArrowDown', 'ArrowUp'].includes(event.key)) {
            event.preventDefault();
            show();
          }
        }}
        className={className}
      >
        {children}
      </button>
      {open &&
        createPortal(
          <div
            ref={menu}
            id={id}
            role={field ? 'dialog' : 'listbox'}
            aria-label={label}
            tabIndex={-1}
            aria-activedescendant={active >= 0 ? `${id}-${active}` : undefined}
            onKeyDown={onMenuKey}
            style={
              place
                ? { left: place.left, top: place.top }
                : { left: 0, top: 0, visibility: 'hidden' }
            }
            className="fixed z-50 flex max-h-80 min-w-40 flex-col overflow-y-auto rounded-[14px] bg-menu/70 p-[5px] text-[13px] text-ink shadow-menu outline-none backdrop-blur-xl backdrop-saturate-[1.8]"
          >
            {field}
            {choices.map(([option, text, detail, off], index) => {
              const chosen = option === value;
              const greyed =
                (off ?? false) || (unavailable?.has(option) ?? false);
              // A greyed choice is passed over by the pointer, as macOS's
              // menus do, but still reached by the arrows, to be heard.
              const lit = index === active && !readOnly && !greyed;
              return (
                <Fragment key={option}>
                  {option === dividerBefore && (
                    <div
                      role="separator"
                      className="mx-1.5 my-1 h-px shrink-0 bg-ink/10"
                    />
                  )}
                  <MenuChoice
                    id={`${id}-${index}`}
                    text={text}
                    detail={detail}
                    chosen={chosen}
                    greyed={greyed}
                    lit={lit}
                    active={index === active}
                    readOnly={readOnly}
                    onPointerMove={() => setActive(index)}
                    onClick={() => pick(index)}
                  />
                </Fragment>
              );
            })}
          </div>,
          document.body,
        )}
    </>
  );
}

/**
 * A choice in a SelectMenu's list: an option, said to be selected when it
 * is the choice made (ticked), and dimmed when it can't be picked, so a
 * screen reader hears which is chosen as the arrows move through them.
 */
export function MenuChoice({
  id,
  text,
  detail,
  chosen,
  greyed,
  lit,
  active,
  readOnly,
  onPointerMove,
  onClick,
}: {
  id: string;
  text: string;
  /** Words after it, in a softer grey. */
  detail?: string;
  /** It is the choice made. */
  chosen: boolean;
  /** It can't be picked. */
  greyed: boolean;
  /** Drawn lit: the one the arrows or the pointer are on. */
  lit: boolean;
  /** The arrows are on it, lit or not. */
  active: boolean;
  readOnly: boolean;
  onPointerMove?: () => void;
  onClick?: () => void;
}) {
  return (
    <div
      id={id}
      role="option"
      aria-selected={chosen}
      aria-disabled={greyed || undefined}
      onPointerMove={onPointerMove}
      onClick={onClick}
      className={`flex h-[26px] shrink-0 cursor-default items-center gap-1.5 rounded-[8px] pr-4 pl-1.5 whitespace-nowrap ${
        lit ? 'bg-accent text-accent-ink' : ''
      } ${(readOnly && !chosen) || greyed ? 'text-ink-faint' : ''} ${
        active && greyed && !readOnly ? 'bg-ink/[0.06]' : ''
      }`}
    >
      <span className="flex w-3.5 shrink-0 justify-center">
        {chosen && <Check size={12} strokeWidth={2.75} />}
      </span>
      {text}
      {detail && (
        // What the row says on its right ("Downloaded · 470 MB") is read
        // as fully as its name; a greyed row's stays as grey as the row.
        <span
          className={`ml-auto pl-4 ${
            lit
              ? 'text-accent-ink'
              : (readOnly && !chosen) || greyed
                ? ''
                : 'text-ink-soft'
          }`}
        >
          {detail}
        </span>
      )}
    </div>
  );
}
