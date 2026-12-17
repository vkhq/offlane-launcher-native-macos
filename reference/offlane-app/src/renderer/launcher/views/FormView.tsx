import { type ReactNode, useEffect, useId, useRef, useState } from 'react';

import { confirmTime } from 'offlane-core/shared/launcher/confirm';
import { automaticIcon } from 'offlane-core/shared/launcher/quicklinks';
import type {
  FormField,
  FormOption,
  FormToolResult,
  FormValues,
  FormView as Form,
} from 'offlane-core/shared/launcher/views';
import type { ComboShown } from 'offlane-core/shared/tweaks/comboKey';
import {
  type FormAnswer,
  isTickList,
  listedTicksFrom,
  sendsAgain,
  valuesToKeep,
} from '../../../shared/launcher/formRules';
import { Kbd } from '../Footer';
import { Dropdown } from './form/Dropdown';
import { HotkeyField } from './form/HotkeyField';
import { IconPicker } from './form/IconPicker';
import { boxClass, inputClass } from './form/parts';
import { TagsField } from './form/TagsField';
import { TextField } from './form/TextField';
import { ViewHeader } from './ViewHeader';

type FormViewProps = {
  viewId: string;
  view: Form;
  /** What was filled in before another screen was opened over it. */
  kept: FormValues | undefined;
  /** Whether Combo Key runs, and with ⇧, so hotkeys are written with ✦;
   *  null while it doesn't. */
  combo: ComboShown | null;
  /** A note of what went wrong. */
  toast: string | null;
  onKeep: (values: FormValues) => void;
  /** Sends what is filled in; answers with what is wrong, by field, and
   *  whether main asks for it again first. */
  onSubmit: (values: FormValues) => Promise<FormAnswer>;
  /** One of its buttons: the link at its top, or a file to choose. */
  onTool: (tool: string) => Promise<FormToolResult>;
  onBack: () => void;
};

/** How long after what is typed main is asked what follows from it. */
const RESOLVE_MS = 200;

/**
 * Fields to fill in. Tab goes from one to the next, ↵ in a text field and
 * ⌘↵ anywhere send it, and Esc goes back.
 */
export function FormView({
  viewId,
  view,
  kept,
  combo,
  toast,
  onKeep,
  onSubmit,
  onTool,
  onBack,
}: FormViewProps) {
  const [values, setValues] = useState<FormValues>(
    () =>
      kept ??
      Object.fromEntries(view.fields.map(({ id, value }) => [id, value])),
  );
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);
  /** Main has asked for it to be sent again, as said in the footer. */
  const [asked, setAsked] = useState(false);
  /** Choices main has put in place of those it gave, by field. */
  const [resolved, setResolved] = useState<Record<string, FormOption>>({});
  const formRef = useRef<HTMLFormElement>(null);

  const focusField = (id: string) =>
    formRef.current
      ?.querySelector<HTMLElement>(`[data-field="${CSS.escape(id)}"]`)
      ?.focus();

  useEffect(() => {
    formRef.current?.querySelector<HTMLElement>('[data-field]')?.focus();
  }, []);

  const change = (id: string, value: string | boolean) => {
    setValues((current) => ({ ...current, [id]: value }));
    setErrors(({ [id]: _fixed, ...rest }) => rest);
    // What was asked about isn't what is filled in now.
    setAsked(false);
  };

  // The question stands only as long as main waits for the answer.
  useEffect(() => {
    if (!asked) return;
    const timer = setTimeout(() => setAsked(false), confirmTime());
    return () => clearTimeout(timer);
  }, [asked]);

  // Kept for when a screen opened over it is closed; a password isn't.
  useEffect(
    () => onKeep(valuesToKeep(view.fields, values)),
    [onKeep, view.fields, values],
  );

  // What follows from a field, such as the app its link opens in.
  const from = view.resolvesFrom && String(values[view.resolvesFrom]);
  useEffect(() => {
    if (from === undefined) return;
    let current = true;
    const timer = setTimeout(() => {
      window.launcher
        .resolveForm(viewId, from)
        .then((options) => {
          if (current) setResolved(options);
        })
        .catch((error) => console.error('[launcher] form failed:', error));
    }, RESOLVE_MS);
    return () => {
      current = false;
      clearTimeout(timer);
    };
  }, [viewId, from]);

  const submit = async () => {
    if (busy) return;
    const empty = view.fields.filter(
      (field) =>
        field.kind === 'text' &&
        field.required &&
        !String(values[field.id]).trim(),
    );
    if (empty.length > 0) {
      setErrors(Object.fromEntries(empty.map(({ id }) => [id, 'Required'])));
      focusField(empty[0].id);
      return;
    }
    setBusy(true);
    const { errors: wrong, again } = await onSubmit(values);
    setBusy(false);
    setAsked(again === true);
    setErrors(wrong);
    const first = view.fields.find(({ id }) => Object.hasOwn(wrong, id));
    if (first) focusField(first.id);
  };

  const label = toast ?? (view.untitled ? null : view.title);
  /** Where the list of ticks a project's form ends with starts. */
  const ticksAt = listedTicksFrom(view.fields);
  const tick = (field: FormField) => (
    <Tick
      key={field.id}
      field={field}
      value={values[field.id]}
      error={Object.hasOwn(errors, field.id) ? errors[field.id] : ''}
      onChange={(value) => change(field.id, value)}
    />
  );
  return (
    <>
      <ViewHeader onBack={onBack} plain>
        <span className="flex-1" />
        {view.aside && (
          <button
            type="button"
            tabIndex={-1}
            onMouseDown={(event) => event.preventDefault()}
            onClick={() => void onTool('aside')}
            className="text-launcher-small font-medium text-launcher-soft underline underline-offset-3 hover:text-launcher-ink"
          >
            {view.aside}
          </button>
        )}
      </ViewHeader>
      <form
        ref={formRef}
        aria-label={view.title}
        noValidate
        onSubmit={(event) => {
          event.preventDefault();
          void submit();
        }}
        onKeyDownCapture={(event) => {
          if (event.nativeEvent.isComposing || !sendsAgain(event, asked)) {
            return;
          }
          // ↵ again, as the question says, before a field takes it.
          event.preventDefault();
          event.stopPropagation();
          if (!event.repeat) void submit();
        }}
        onKeyDown={(event) => {
          if (event.nativeEvent.isComposing) return;
          // A choice takes a plain ↵ for itself. By hand, as a browser sends
          // a form on ↵ only when it has one field.
          if (event.key !== 'Enter' || event.defaultPrevented) return;
          event.preventDefault();
          if (!event.repeat) void submit();
        }}
        className="min-h-0 flex-1 overflow-y-auto overscroll-none pt-1.5 pb-12"
      >
        {isTickList(view.fields) ? (
          <div className="px-4">{view.fields.map(tick)}</div>
        ) : (
          view.fields.map((field, index) =>
            // Drawn at the end of the box before it, or in the list of
            // ticks after the fields.
            field.kind === 'icon' ||
            (ticksAt >= 0 && index >= ticksAt) ? null : (
              <Field
                key={field.id}
                field={
                  field.kind === 'dropdown' && Object.hasOwn(resolved, field.id)
                    ? withOption(field, resolved[field.id])
                    : field
                }
                value={values[field.id]}
                error={Object.hasOwn(errors, field.id) ? errors[field.id] : ''}
                combo={combo}
                trailing={iconAfter(view.fields[index + 1], values, change)}
                onChooseFile={async () => {
                  const result = await onTool('file');
                  return result?.kind === 'text' ? result.text : null;
                }}
                onChange={(value) => change(field.id, value)}
              />
            ),
          )
        )}
        {ticksAt >= 0 && (
          <div className="px-4 pt-1">
            {view.fields.slice(ticksAt).map(tick)}
          </div>
        )}
      </form>
      <div className="pointer-events-none absolute inset-x-0 bottom-0 flex items-center justify-between gap-3 px-2 pb-2 *:pointer-events-auto">
        <span role="status" className="flex min-w-0">
          {label && (
            <span className="flex h-launcher-bar min-w-0 items-center rounded-launcher-pill-css squircle border border-launcher-line bg-launcher-menu/90 px-3.5 text-launcher-body font-medium text-launcher-soft backdrop-blur-launcher-glass">
              <span className="truncate">{label}</span>
            </span>
          )}
        </span>
        <button
          type="button"
          tabIndex={-1}
          disabled={busy}
          onMouseDown={(event) => event.preventDefault()}
          onClick={() => void submit()}
          className="flex h-launcher-bar shrink-0 items-center gap-1 rounded-launcher-pill-css squircle border border-launcher-line bg-launcher-menu/90 pr-2.5 pl-3.5 text-launcher-body font-medium text-launcher-ink backdrop-blur-launcher-glass"
        >
          <span className="mr-1">{view.submit}</span>
          <Kbd>⌘</Kbd>
          <Kbd>↵</Kbd>
        </button>
      </div>
    </>
  );
}

const withOption = (
  field: Extract<FormField, { kind: 'dropdown' }>,
  option: FormOption,
) => ({
  ...field,
  options: field.options.map((one) =>
    one.value === option.value ? { ...one, ...option } : one,
  ),
});

/** The icon's picker, if an icon is the next field. */
function iconAfter(
  field: FormField | undefined,
  values: FormValues,
  change: (id: string, value: string) => void,
): ReactNode {
  if (field?.kind !== 'icon') return null;
  return (
    <IconPicker
      id={`form-${field.id}`}
      fieldId={field.id}
      label={field.label}
      value={String(values[field.id])}
      automatic={automaticIcon(String(values[field.from]))}
      onChange={(value) => change(field.id, value)}
    />
  );
}

type FieldProps = {
  field: Exclude<FormField, { kind: 'icon' }>;
  value: string | boolean;
  error: string;
  /** Whether hotkeys are written with ✦, as in FormViewProps. */
  combo: ComboShown | null;
  /** Drawn at the end of its box. */
  trailing: ReactNode;
  onChooseFile: () => Promise<string | null>;
  onChange: (value: string | boolean) => void;
};

/** One field: its name at the left, and what is wrong or a hint under it. */
function Field({
  field,
  value,
  error,
  combo,
  trailing,
  onChooseFile,
  onChange,
}: FieldProps) {
  const id = useId();
  const [placeholders, setPlaceholders] = useState(0);
  const note = error || field.hint;
  const described = note ? `${id}-note` : undefined;
  const invalid = error !== '';
  return (
    <div className="mb-5 grid last:mb-0 grid-cols-[var(--spacing-launcher-form-label)_var(--spacing-launcher-form-field)] gap-x-launcher-form-gap">
      <label
        id={`${id}-label`}
        htmlFor={id}
        className="pt-2 text-right text-launcher-small font-medium text-launcher-soft"
      >
        {field.label}
      </label>
      <div className="min-w-0">
        {field.kind === 'text' && trailing ? (
          <div className={`${boxClass(invalid)} flex h-launcher-field`}>
            <input
              id={id}
              data-field={field.id}
              value={String(value)}
              placeholder={field.placeholder}
              spellCheck={false}
              autoComplete="off"
              aria-invalid={invalid}
              aria-required={field.required || undefined}
              aria-describedby={described}
              onChange={(event) => onChange(event.target.value)}
              className={`${inputClass} min-w-0 flex-1 px-3 select-text`}
            />
            {trailing}
          </div>
        ) : field.kind === 'text' ? (
          <TextField
            id={id}
            field={field}
            value={String(value)}
            described={described}
            invalid={invalid}
            openPlaceholders={placeholders}
            onChooseFile={onChooseFile}
            onChange={onChange}
          />
        ) : field.kind === 'tags' ? (
          <TagsField
            id={id}
            fieldId={field.id}
            placeholder={field.placeholder}
            value={String(value)}
            described={described}
            invalid={invalid}
            onChange={onChange}
          />
        ) : field.kind === 'hotkey' ? (
          <HotkeyField
            id={id}
            fieldId={field.id}
            value={String(value)}
            described={described}
            invalid={invalid}
            combo={combo}
            onChange={onChange}
          />
        ) : field.kind === 'checkbox' ? (
          <input
            id={id}
            data-field={field.id}
            type="checkbox"
            checked={value === true}
            aria-describedby={described}
            onChange={(event) => onChange(event.target.checked)}
            className="mt-2 size-launcher-checkbox rounded-launcher-checkbox-css squircle accent-launcher-ink outline-none focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-launcher-focus"
          />
        ) : (
          <Dropdown
            id={id}
            field={field}
            value={String(value)}
            described={described}
            invalid={invalid}
            onChange={onChange}
          />
        )}
        {note && (
          <p
            id={described}
            className={`px-0.5 pt-2 text-launcher-small leading-launcher-note font-medium ${error ? 'text-launcher-error' : 'text-launcher-soft'}`}
          >
            {error ||
              hintParts(field.hint ?? '', () => setPlaceholders((n) => n + 1))}
          </p>
        )}
      </div>
    </div>
  );
}

type TickProps = {
  field: FormField;
  value: string | boolean;
  error: string;
  onChange: (value: boolean) => void;
};

/**
 * One row of a list of ticks: the tick, then its name across the rest of the
 * panel, and what is wrong or a hint under the name. The name wraps where it
 * must, so a long path is read whole. Space ticks it, as any checkbox, and
 * the name and hint are what VoiceOver reads for it.
 */
function Tick({ field, value, error, onChange }: TickProps) {
  const id = useId();
  const note = error || field.hint;
  const described = note ? `${id}-note` : undefined;
  return (
    <div className="mb-3 flex items-start gap-3 last:mb-0">
      <input
        id={id}
        data-field={field.id}
        type="checkbox"
        checked={value === true}
        aria-invalid={error !== ''}
        aria-describedby={described}
        onChange={(event) => onChange(event.target.checked)}
        className="mt-0.5 size-launcher-checkbox shrink-0 rounded-launcher-checkbox-css squircle accent-launcher-ink outline-none focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-launcher-focus"
      />
      <div className="min-w-0 flex-1">
        <label
          htmlFor={id}
          className="block text-launcher-body font-medium wrap-anywhere text-launcher-ink"
        >
          {field.label}
        </label>
        {note && (
          <p
            id={described}
            className={`pt-1 text-launcher-small leading-launcher-note font-medium ${error ? 'text-launcher-error' : 'text-launcher-soft'}`}
          >
            {note}
          </p>
        )}
      </div>
    </div>
  );
}

/** A hint, with what is in braces standing out, and opening what it names. */
const hintParts = (hint: string, onOpen: () => void): ReactNode =>
  hint.split(/(\{[^}]*\})/).map((part) =>
    part.startsWith('{') ? (
      <button
        key={part}
        type="button"
        tabIndex={-1}
        onMouseDown={(event) => event.preventDefault()}
        onClick={onOpen}
        className="text-launcher-insert hover:text-launcher-insert-hover"
      >
        {part}
      </button>
    ) : (
      part
    ),
  );
