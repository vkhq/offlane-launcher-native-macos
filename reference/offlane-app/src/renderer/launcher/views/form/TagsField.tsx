import { useState } from 'react';

import { splitTags } from 'offlane-core/shared/launcher/quicklinks';
import { X } from '../../../components/icons';
import { boxClass, inputClass } from './parts';

type TagsFieldProps = {
  id: string;
  fieldId: string;
  placeholder?: string;
  /** Tags with commas between, the last perhaps still being typed. */
  value: string;
  described: string | undefined;
  invalid: boolean;
  onChange: (value: string) => void;
};

/** Words to find it by: ↵ or a comma ends one, and ⌫ takes the last off. */
export function TagsField({
  id,
  fieldId,
  placeholder,
  value,
  described,
  invalid,
  onChange,
}: TagsFieldProps) {
  const [typed, setTyped] = useState('');
  const tags = splitTags(value.slice(0, value.length - typed.length));
  const set = (next: readonly string[], rest = '') => {
    setTyped(rest);
    onChange([...next, rest].join(','));
  };
  return (
    <div
      className={`${boxClass(invalid)} flex min-h-launcher-field flex-wrap items-center gap-1.5 px-1.5 py-1`}
    >
      {tags.map((tag) => (
        <span
          key={tag}
          className="flex h-launcher-tag items-center gap-1 rounded-launcher-chip-css squircle bg-launcher-bar pr-1 pl-2 text-launcher-small font-medium"
        >
          {tag}
          <button
            type="button"
            tabIndex={-1}
            aria-label={`Remove ${tag}`}
            onMouseDown={(event) => event.preventDefault()}
            onClick={() =>
              set(
                tags.filter((one) => one !== tag),
                typed,
              )
            }
            className="text-launcher-soft hover:text-launcher-ink"
          >
            <X size={11} />
          </button>
        </span>
      ))}
      <input
        id={id}
        data-field={fieldId}
        value={typed}
        placeholder={tags.length === 0 ? placeholder : undefined}
        spellCheck={false}
        autoComplete="off"
        aria-invalid={invalid}
        aria-describedby={described}
        onChange={(event) => {
          const { value: text } = event.target;
          if (!text.includes(',')) return set(tags, text);
          set(splitTags([...tags, text].join(',')));
        }}
        onKeyDown={(event) => {
          if (event.nativeEvent.isComposing) return;
          if (event.key === 'Enter' && !event.metaKey && typed.trim()) {
            // Ends the tag; with none, it sends the form.
            event.preventDefault();
            set(splitTags([...tags, typed].join(',')));
          } else if (event.key === 'Backspace' && !typed && !event.repeat) {
            set(tags.slice(0, -1));
          }
        }}
        // Already in the value: it only becomes a tag to look at.
        onBlur={() => setTyped('')}
        className={`${inputClass} h-6 min-w-20 flex-1 px-1.5 select-text`}
      />
    </div>
  );
}
