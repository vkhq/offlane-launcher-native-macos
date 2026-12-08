import { useEffect, useRef, useState } from 'react';

import type { FormField } from 'offlane-core/shared/launcher/views';
import { Folder, InsertText } from '../../../components/icons';
import { Menu } from './Menu';
import { BoxButton, boxClass, inputClass } from './parts';

/** What can be put in a link, and what each becomes. */
const PLACEHOLDERS = [
  { value: '{query}', label: 'Query', note: undefined },
  { value: '{argument name=""}', label: 'Argument' },
  { value: '{clipboard}', label: 'Copied Text' },
  { value: '{browser-tab}', label: 'Browser Tab' },
  { value: '{date}', label: 'Date' },
  { value: '{time}', label: 'Time' },
  { value: '{datetime}', label: 'Date and Time' },
  { value: '{uuid}', label: 'Unique ID' },
];

/** And what can be put in a snippet's text. */
const TEXT_PLACEHOLDERS = [
  { value: '{clipboard}', label: 'Copied Text' },
  { value: '{selection}', label: 'Selected Text' },
  { value: '{browser-tab}', label: 'Browser Tab' },
  { value: '{cursor}', label: 'Cursor Position' },
  { value: '{argument name=""}', label: 'Argument' },
  { value: '{date}', label: 'Date' },
  { value: '{time}', label: 'Time' },
  { value: '{datetime}', label: 'Date and Time' },
  { value: '{uuid}', label: 'Unique ID' },
];

type TextFieldProps = {
  id: string;
  field: Extract<FormField, { kind: 'text' }>;
  value: string;
  described: string | undefined;
  invalid: boolean;
  /** Bumped to open the placeholders, from the hint. */
  openPlaceholders: number;
  /** Asks main for a file's link. */
  onChooseFile: () => Promise<string | null>;
  onChange: (value: string) => void;
};

/** A line of text; or, for a link or a snippet's text, a tall box with what
 *  can be put in it. */
export function TextField({
  id,
  field,
  value,
  described,
  invalid,
  openPlaceholders,
  onChooseFile,
  onChange,
}: TextFieldProps) {
  const ref = useRef<HTMLTextAreaElement>(null);
  const insertRef = useRef<HTMLDivElement>(null);
  const [menu, setMenu] = useState(false);
  /** Where the cursor was as the menu opened. */
  const at = useRef<[number, number]>([0, 0]);

  const open = () => {
    const box = ref.current;
    at.current = box
      ? [box.selectionStart, box.selectionEnd]
      : [value.length, value.length];
    setMenu(true);
  };
  useEffect(() => {
    if (openPlaceholders > 0) open();
    // Only when asked: not as what is typed changes.
    // oxlint-disable-next-line react-hooks/exhaustive-deps
  }, [openPlaceholders]);

  if (!field.link && !field.multiline) {
    return (
      <div className={`${boxClass(invalid)} h-launcher-field`}>
        <input
          id={id}
          data-field={field.id}
          // A password shows as dots.
          type={field.secret ? 'password' : 'text'}
          value={value}
          placeholder={field.placeholder}
          spellCheck={false}
          autoComplete="off"
          aria-invalid={invalid}
          aria-required={field.required || undefined}
          aria-describedby={described}
          maxLength={field.maxLength}
          onChange={(event) => onChange(event.target.value)}
          className={`${inputClass} size-full px-3 select-text`}
        />
      </div>
    );
  }

  const insert = (placeholder: string) => {
    const [start, end] = at.current;
    onChange(value.slice(0, start) + placeholder + value.slice(end));
    // An argument's name is next; after anything else, what follows it.
    const quotes = placeholder.indexOf('""');
    const cursor = start + (quotes < 0 ? placeholder.length : quotes + 1);
    requestAnimationFrame(() => {
      ref.current?.focus();
      ref.current?.setSelectionRange(cursor, cursor);
    });
  };

  return (
    <div className={`${boxClass(invalid)} relative h-launcher-field-tall`}>
      <textarea
        ref={ref}
        id={id}
        data-field={field.id}
        value={value}
        placeholder={field.placeholder}
        spellCheck={false}
        autoComplete="off"
        aria-invalid={invalid}
        aria-required={field.required || undefined}
        aria-describedby={described}
        maxLength={field.maxLength}
        // A link is one line, however long it looks; a text keeps its lines.
        onChange={(event) =>
          onChange(
            field.multiline
              ? event.target.value
              : event.target.value.replace(/\s*[\r\n]+\s*/g, ''),
          )
        }
        onKeyDown={(event) => {
          // ↵ is a new line here, not the form sent: ⌘↵ sends it.
          if (
            field.multiline &&
            event.key === 'Enter' &&
            !event.metaKey &&
            !event.nativeEvent.isComposing
          ) {
            event.stopPropagation();
          }
        }}
        className={`${inputClass} h-launcher-text-box w-full resize-none px-3 pt-2 leading-snug select-text`}
      />
      <div className="absolute right-1.5 bottom-1.5 flex gap-1.5">
        <div ref={insertRef}>
          <BoxButton label="Insert Placeholder" onClick={open}>
            <InsertText size={16} />
          </BoxButton>
        </div>
        {field.link && (
          <BoxButton
            label="Choose File or Folder"
            onClick={() => {
              void onChooseFile().then((link) => {
                if (link) onChange(link);
                ref.current?.focus();
              });
            }}
          >
            <Folder size={16} />
          </BoxButton>
        )}
      </div>
      {menu && insertRef.current && (
        <Menu
          id={`${id}-placeholders`}
          label="Placeholders"
          anchor={insertRef.current}
          options={field.multiline ? TEXT_PLACEHOLDERS : PLACEHOLDERS}
          onPick={insert}
          onClose={(back) => {
            setMenu(false);
            if (back) ref.current?.focus();
          }}
        />
      )}
    </div>
  );
}
