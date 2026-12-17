import { type ReactNode, useEffect, useRef } from 'react';

import { settingsSection, useSettingsModal } from '../settingsModal';
import { smallButton } from '../toolkit/styles';

// The Settings window's building blocks, shared by its groups: sections of
// option rows, switches and the quiet button. Their own module so a group
// kept in its own file (LauncherSettings) can use them without importing
// SettingsModal, which imports it.

// The tool pages' quiet text button.
export const softButton = `${smallButton} disabled:text-ink-faint`;

/**
 * A group of settings, drawn as a tool page draws a step that needs a
 * toolkit: a small heading (with an optional line beside it), then a
 * dashed, rounded panel holding the rows, divided by hairlines. `intro` is
 * the panel's own lead paragraph, centred, as on that page. `anchor` is the
 * id a Settings search finds the section by (see `settings/searchGroups`).
 */
export function Section({
  title,
  detail,
  intro,
  footer,
  anchor,
  children,
}: {
  title: string;
  detail?: ReactNode;
  intro?: ReactNode;
  footer?: ReactNode;
  anchor?: string;
  children: ReactNode;
}) {
  // Found by a search in Settings, the section is brought into view, at
  // once if it is drawn, else as soon as it is. The focus stays in the
  // search field, where the person is typing.
  const here = useRef<HTMLElement>(null);
  const wanted = useSettingsModal().section;
  useEffect(() => {
    if (anchor !== undefined && wanted === anchor && settingsSection(anchor)) {
      here.current?.scrollIntoView({ block: 'start' });
    }
  }, [anchor, wanted]);

  return (
    <section ref={here} className="flex flex-col gap-1.5">
      <header className="flex h-7 items-center gap-2 pl-1">
        <h2 className="shrink-0 text-[12px] font-semibold text-ink-soft">
          {title}
        </h2>
        {detail && (
          <p className="min-w-0 flex-1 truncate text-[12px] text-ink-faint">
            {detail}
          </p>
        )}
      </header>
      <div className={panel}>
        {intro && (
          <p className="pt-3 pb-1 text-[13px] text-ink-soft">{intro}</p>
        )}
        {/* Rows divided by hairlines, none above the first or below the last. */}
        <div className="flex flex-col [&>*]:py-3 [&>*+*]:border-t [&>*+*]:border-rule">
          {children}
        </div>
        {footer && <div className="pb-3">{footer}</div>}
      </div>
    </section>
  );
}

/** The panel itself, as round a tool page's missing toolkit. */
const panel =
  'flex w-full flex-col rounded-xl border border-dashed border-line bg-canvas/60 px-6 py-2';

/** An option row: its name (and a line under it), then its control. */
export function Row({
  label,
  note,
  children,
}: {
  label: ReactNode;
  note?: ReactNode;
  children?: ReactNode;
}) {
  return (
    <div className="flex items-center gap-4">
      <div className="min-w-0 flex-1">
        <p className="truncate text-[13px] font-medium text-ink">{label}</p>
        {note && <p className="text-xs text-ink-soft">{note}</p>}
      </div>
      {children}
    </div>
  );
}

export function Switch({
  label,
  checked,
  disabled = false,
  onChange,
}: {
  label: string;
  checked: boolean;
  disabled?: boolean;
  onChange: (checked: boolean) => void;
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className={`flex h-5.5 w-9.5 shrink-0 items-center rounded-full px-0.5 transition-colors duration-150 disabled:opacity-40 ${
        checked ? 'bg-accent' : 'bg-field-strong'
      }`}
    >
      <span
        className={`size-4.5 rounded-full bg-canvas shadow-float transition-transform duration-150 motion-reduce:transition-none ${
          checked ? 'translate-x-4' : ''
        }`}
      />
    </button>
  );
}
