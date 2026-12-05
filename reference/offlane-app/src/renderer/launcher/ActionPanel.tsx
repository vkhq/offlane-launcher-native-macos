import { useEffect, useMemo, useRef, useState } from 'react';

import { GROUP_HEADINGS, panelList } from '../../shared/launcher/actionPanel';
import { menuKey, typeSelect } from '../../shared/launcher/menuKeys';
import type {
  ActionDescriptor,
  ActionId,
} from 'offlane-core/shared/launcher/types';
import { ActionGlyph } from './ActionGlyph';
import { toolEntries } from './providers/tools';
import { toolIcon } from './ResultList';

type ActionPanelProps = {
  /** The selected item's name, as the panel's heading. */
  title: string;
  actions: ActionDescriptor[];
  /** The destructive action awaiting its second ↵. */
  confirming: ActionId | null;
  onRun: (action: ActionDescriptor) => void;
  /** Esc: closes this panel only; the launcher stays open. */
  onClose: () => void;
};

/** An action's id in the menu, for the field's aria-activedescendant. */
const rowId = (index: number) => `launcher-action-${index}`;

export const ACTIONS_MENU_ID = 'launcher-actions';

/** An action's icon, in the colour of its words: a tool's own, for what is
 *  done in that tool, or the action's. */
function ActionIcon({ action }: { action: ActionDescriptor }) {
  const inTool = action.id === 'open-in-tool' || action.id === 'quick-run';
  const Icon = inTool && action.toolId ? toolIcon(action.toolId) : undefined;
  // On the tools' 24-unit grid, 18 pixels have the glyphs' 1.5-pixel line
  // and fill as much of the 16.
  return Icon ? (
    <Icon size={18} className="-m-px shrink-0" />
  ) : (
    <ActionGlyph id={action.id} />
  );
}

/**
 * The ⌘K panel: every action for the selected item, in a menu anchored over
 * the bottom right of the launcher, with its own filter. The actions are in
 * groups (the item, its file, tools, then what can't be undone), each with
 * its icon and its key; typing finds them as the launcher's own list does,
 * best first, and selects the first whose name begins with what is typed.
 * ↑/↓ choose, ↵ runs, Esc closes it and goes back to the list. VoiceOver
 * reads it as a menu: the keys stay in its filter field, which points at
 * the selected item.
 */
export function ActionPanel({
  title,
  actions,
  confirming,
  onRun,
  onClose,
}: ActionPanelProps) {
  const [filter, setFilter] = useState('');
  const [selected, setSelected] = useState(0);
  const inputRef = useRef<HTMLInputElement>(null);

  useEffect(() => inputRef.current?.focus(), []);
  // A file has an action for each tool that takes it: more than fit. The
  // result isn't returned: it is a promise, which React would take for the
  // effect's cleanup.
  useEffect(() => {
    document
      .getElementById(rowId(selected))
      ?.scrollIntoView({ block: 'nearest' });
  }, [selected, filter]);

  // A tool's action is found by the tool's own words too.
  const withKeywords = useMemo(
    () =>
      actions.map((action) =>
        action.toolId && !action.keywords
          ? {
              ...action,
              keywords: toolEntries.get(`tool:${action.toolId}`)?.item.keywords,
            }
          : action,
      ),
    [actions],
  );
  const { sections, more } = useMemo(
    () => panelList(withKeywords, filter),
    [withKeywords, filter],
  );
  const shown = sections.flatMap((section) => section.actions);

  let first = 0;
  return (
    <div className="absolute right-2 bottom-launcher-menu-bottom z-10 w-launcher-menu overflow-hidden rounded-launcher-menu-css squircle border border-launcher-line bg-launcher-menu shadow-launcher-menu">
      {/* Said as the menu's own name, so not again on its own. */}
      <p
        aria-hidden
        className="truncate px-4 pt-2.5 pb-1 text-launcher-caption font-medium text-launcher-soft"
      >
        {title}
      </p>
      <div
        id={ACTIONS_MENU_ID}
        role="menu"
        aria-label={`Actions for ${title}`}
        className="max-h-launcher-menu-list overflow-y-auto overscroll-none px-1.5 pb-1.5"
      >
        {sections.map((section, place) => {
          const start = first;
          first += section.actions.length;
          const heading = section.group && GROUP_HEADINGS[section.group];
          const headingId = `launcher-actions-heading-${place}`;
          return (
            <div
              key={`${section.group}:${place}`}
              role="group"
              aria-labelledby={heading ? headingId : undefined}
              aria-label={
                heading
                  ? undefined
                  : section.group === 'danger'
                    ? 'Can’t be undone'
                    : undefined
              }
              // A line between groups, as menus have.
              className={
                place > 0 ? 'mt-1 border-t border-launcher-line pt-1' : ''
              }
            >
              {heading && (
                <p
                  id={headingId}
                  // It names its group; it isn't an item to choose.
                  role="presentation"
                  className="px-2.5 pt-1 pb-0.5 text-launcher-caption font-medium text-launcher-soft"
                >
                  {heading}
                </p>
              )}
              {section.actions.map((action, offset) => {
                const index = start + offset;
                return (
                  <div
                    key={`${action.id}:${action.toolId ?? ''}:${action.index ?? ''}`}
                    id={rowId(index)}
                    role="menuitem"
                    aria-keyshortcuts={keysOf(action.shortcut)}
                    // Only a pointer that really moves: not a list scrolled
                    // under it.
                    onMouseMove={(event) => {
                      if (event.movementX || event.movementY) {
                        setSelected(index);
                      }
                    }}
                    onClick={(event) => {
                      // Nor is a double click a second, deliberate one.
                      if (!(action.destructive && event.detail > 1)) {
                        onRun(action);
                      }
                    }}
                    className={`flex h-launcher-menu-row items-center gap-2 rounded-launcher-menu-row-css squircle px-2.5 text-launcher-body font-medium ${
                      action.destructive
                        ? 'text-launcher-danger'
                        : 'text-launcher-ink'
                    } ${index === selected ? 'bg-launcher-active' : ''}`}
                  >
                    <ActionIcon action={action} />
                    <span className="flex-1 truncate">
                      {confirming === action.id
                        ? `Press ↵ Again to ${action.title}`
                        : action.title}
                    </span>
                    {action.shortcut && (
                      <kbd className="font-sans text-launcher-small text-launcher-soft">
                        {action.shortcut}
                      </kbd>
                    )}
                  </div>
                );
              })}
              {section.group === 'tools' && more > 0 && (
                // An item that can't be chosen, so VoiceOver reads it in
                // its place among them.
                <p
                  role="menuitem"
                  aria-disabled
                  className="px-2.5 py-1.5 text-launcher-small text-launcher-soft"
                >
                  {more} more: type to find {more === 1 ? 'it' : 'them'}
                </p>
              )}
            </div>
          );
        })}
        {shown.length === 0 && (
          <p
            role="menuitem"
            aria-disabled
            className="px-2.5 py-2 text-launcher-small text-launcher-soft"
          >
            No actions
          </p>
        )}
      </div>
      <input
        ref={inputRef}
        aria-label="Filter Actions"
        aria-controls={ACTIONS_MENU_ID}
        aria-activedescendant={shown.length > 0 ? rowId(selected) : undefined}
        placeholder="Search for actions…"
        value={filter}
        onChange={(event) => {
          const typed = event.target.value;
          setFilter(typed);
          // The list for what is typed now, to select in.
          const found = panelList(withKeywords, typed).sections.flatMap(
            (section) => section.actions,
          );
          setSelected(
            typeSelect(
              found.map((action) => action.title),
              typed,
            ),
          );
        }}
        onKeyDown={(event) => {
          if (event.nativeEvent.isComposing) return;
          if (event.key === 'y' && event.metaKey) {
            event.preventDefault();
            const action = actions.find(({ id }) => id === 'quick-look');
            if (action) onRun(action);
            return;
          }
          const effect = menuKey(event, selected, shown.length);
          if (!effect) return;
          event.preventDefault();
          if (effect.kind === 'select') setSelected(effect.index);
          else if (effect.kind === 'run') {
            const action = shown[selected];
            // Held down, ↵ repeats: not a second press.
            if (action && !(action.destructive && event.repeat)) onRun(action);
          } else if (effect.kind === 'close') {
            // Esc closes only this panel; ⌘K toggles it off, as it opened.
            event.stopPropagation();
            onClose();
          }
        }}
        className="h-launcher-menu-filter w-full border-t border-launcher-line bg-transparent px-4 text-launcher-body text-launcher-ink caret-launcher-ink outline-none select-text placeholder:text-launcher-faint"
      />
    </div>
  );
}

/** A shortcut as aria-keyshortcuts names it: "⌘⇧P" → "Meta+Shift+P". */
function keysOf(shortcut: string | undefined): string | undefined {
  if (!shortcut) return undefined;
  const names: Record<string, string> = {
    '⌘': 'Meta',
    '⇧': 'Shift',
    '⌃': 'Control',
    '⌥': 'Alt',
    '↵': 'Enter',
    '⇥': 'Tab',
  };
  return [...shortcut].map((key) => names[key] ?? key).join('+');
}
