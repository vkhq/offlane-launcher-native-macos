import { useEffect, useMemo, useRef, useState } from 'react';

import {
  MENU_START,
  type MenuState,
} from 'offlane-core/shared/launcher/actionMenu';
import { GROUP_HEADINGS, panelList } from '../../shared/launcher/actionPanel';
import { menuKey, typeSelect } from '../../shared/launcher/menuKeys';
import type { MoveKeys } from 'offlane-core/shared/launcher/moveKeys';
import type {
  ActionDescriptor,
  ActionId,
  SubAction,
} from 'offlane-core/shared/launcher/types';
import { ActionGlyph } from './ActionGlyph';
import { isKey } from './keys';
import { toolEntries } from './providers/tools';
import { toolIcon } from './ResultList';

type ActionPanelProps = {
  /** The selected item's name, as the panel's heading. */
  title: string;
  /** The sets of ⌃ keys that move the selection. */
  moveKeys: MoveKeys;
  /** As the core lists them for a launcher that draws sub-menus. */
  actions: ActionDescriptor[];
  /** The destructive action awaiting its second ↵. */
  confirming: ActionId | null;
  /** Never a row that holds a sub-menu: that only opens. */
  onRun: (action: SubAction) => void;
  /** Esc: closes this panel only; the launcher stays open. */
  onClose: () => void;
};

/** An action's id in the menu, for the field's aria-activedescendant. */
const rowId = (index: number) => `launcher-action-${index}`;

/** The same, for an action in the open sub-menu. */
const subRowId = (index: number) => `launcher-subaction-${index}`;

export const ACTIONS_MENU_ID = 'launcher-actions';

export const ACTIONS_SUBMENU_ID = 'launcher-subactions';

/** A menu's box: the ⌘K panel's, and a sub-menu's beside it. */
const MENU_BOX =
  'w-launcher-menu overflow-hidden rounded-launcher-menu-css squircle border border-launcher-line bg-launcher-menu shadow-launcher-menu';

/** A row of either menu, before its colours. */
const MENU_ROW =
  'flex h-launcher-menu-row items-center gap-2 rounded-launcher-menu-row-css squircle px-2.5 text-launcher-body font-medium';

/** A tool's action is found by the tool's own words too. */
const withToolWords = <A extends SubAction>(action: A): A =>
  action.toolId && !action.keywords
    ? {
        ...action,
        keywords: toolEntries.get(`tool:${action.toolId}`)?.item.keywords,
      }
    : action;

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

/** The mark at the right of a row that holds a sub-menu, drawn as the
 *  panel's glyphs are. */
function SubmenuMark() {
  return (
    <svg
      aria-hidden
      width={16}
      height={16}
      viewBox="0 0 16 16"
      fill="none"
      stroke="currentColor"
      strokeWidth={1.5}
      strokeLinecap="round"
      strokeLinejoin="round"
      className="shrink-0 text-launcher-soft"
    >
      <path d="m6 3.5 4.5 4.5L6 12.5" />
    </svg>
  );
}

/**
 * The ⌘K panel: every action for the selected item, in a menu anchored over
 * the bottom right of the launcher, with its own filter. The actions are in
 * groups (the item, its file, tools, then what can't be undone), each with
 * its icon and its key. A row may hold a sub-menu, one level deep, which
 * opens beside the menu: → or ↵ opens it and ← or Esc closes it. Typing
 * finds every action as the launcher's own list does, those in sub-menus
 * too, best first in one list, and selects the first whose name begins
 * with what is typed. ↑/↓ choose, ↵ runs, Esc closes the menu and goes
 * back to the list. VoiceOver reads it as a menu: the keys stay in its
 * filter field, which points at the selected item.
 */
export function ActionPanel({
  title,
  moveKeys,
  actions,
  confirming,
  onRun,
  onClose,
}: ActionPanelProps) {
  const [filter, setFilter] = useState('');
  const [menu, setMenu] = useState<MenuState>(MENU_START);
  const inputRef = useRef<HTMLInputElement>(null);

  useEffect(() => inputRef.current?.focus(), []);
  // A file has an action for each tool that takes it: more than fit. The
  // result isn't returned: it is a promise, which React would take for the
  // effect's cleanup.
  useEffect(() => {
    document
      .getElementById(menu.open ? subRowId(menu.sub) : rowId(menu.selected))
      ?.scrollIntoView({ block: 'nearest' });
  }, [menu, filter]);

  const withKeywords = useMemo(
    () =>
      actions.map((action) =>
        withToolWords(
          action.submenu
            ? { ...action, submenu: action.submenu.map(withToolWords) }
            : action,
        ),
      ),
    [actions],
  );
  const { sections, more } = useMemo(
    () => panelList(withKeywords, filter),
    [withKeywords, filter],
  );
  const shown = sections.flatMap((section) => section.actions);
  // The rows may have changed under the selection: never past them.
  const selected = Math.min(menu.selected, Math.max(0, shown.length - 1));
  const inside = shown[selected]?.submenu ?? [];
  const open = menu.open && inside.length > 0;
  const sub = Math.min(menu.sub, Math.max(0, inside.length - 1));

  let first = 0;
  return (
    <div className="absolute right-2 bottom-launcher-menu-bottom z-10 flex items-end gap-1">
      {open && (
        <div className={MENU_BOX}>
          <div
            id={ACTIONS_SUBMENU_ID}
            role="menu"
            aria-label={shown[selected].title}
            className="max-h-launcher-menu-list overflow-y-auto overscroll-none p-1.5"
          >
            {inside.map((action, index) => (
              <div
                key={`${action.id}:${action.toolId ?? ''}:${action.choice ?? ''}:${action.index ?? ''}`}
                id={subRowId(index)}
                role="menuitem"
                // Only a pointer that really moves, as in the menu itself.
                onMouseMove={(event) => {
                  if (event.movementX || event.movementY) {
                    setMenu({ selected, open: true, sub: index });
                  }
                }}
                onClick={() => onRun(action)}
                className={`${MENU_ROW} text-launcher-ink ${
                  index === sub ? 'bg-launcher-active' : ''
                }`}
              >
                <ActionIcon action={action} />
                <span className="flex-1 truncate">{action.title}</span>
              </div>
            ))}
          </div>
        </div>
      )}
      <div className={MENU_BOX}>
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
                  const holds = (action.submenu?.length ?? 0) > 0;
                  return (
                    <div
                      key={`${action.id}:${action.toolId ?? ''}:${action.choice ?? ''}:${action.index ?? ''}`}
                      id={rowId(index)}
                      role="menuitem"
                      aria-keyshortcuts={keysOf(action.shortcut)}
                      aria-haspopup={holds ? 'menu' : undefined}
                      aria-expanded={
                        holds ? open && index === selected : undefined
                      }
                      aria-controls={
                        holds && open && index === selected
                          ? ACTIONS_SUBMENU_ID
                          : undefined
                      }
                      // Only a pointer that really moves: not a list
                      // scrolled under it. Nor while a sub-menu is open:
                      // the pointer crosses other rows on its way there.
                      onMouseMove={(event) => {
                        if (!open && (event.movementX || event.movementY)) {
                          setMenu({ selected: index, open: false, sub: 0 });
                        }
                      }}
                      onClick={(event) => {
                        if (holds) {
                          // Opens, or closes again if it was this one's.
                          setMenu({
                            selected: index,
                            open: !(open && index === selected),
                            sub: 0,
                          });
                          return;
                        }
                        // Chosen too, as VoiceOver presses a row without the
                        // pointer: the ↵ it then asks for is this row's.
                        setMenu({ selected: index, open: false, sub: 0 });
                        // Nor is a double click a second, deliberate one.
                        if (!(action.destructive && event.detail > 1)) {
                          onRun(action);
                        }
                      }}
                      className={`${MENU_ROW} ${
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
                      {holds && <SubmenuMark />}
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
          aria-activedescendant={
            shown.length === 0
              ? undefined
              : open
                ? subRowId(sub)
                : rowId(selected)
          }
          placeholder="Search for actions…"
          value={filter}
          onChange={(event) => {
            const typed = event.target.value;
            setFilter(typed);
            // The list for what is typed now, to select in.
            const found = panelList(withKeywords, typed).sections.flatMap(
              (section) => section.actions,
            );
            setMenu({
              selected: typeSelect(
                found.map((action) => action.title),
                typed,
              ),
              open: false,
              sub: 0,
            });
          }}
          onKeyDown={(event) => {
            if (event.nativeEvent.isComposing) return;
            if (isKey(event, 'quick-look')) {
              event.preventDefault();
              const action = actions.find(({ id }) => id === 'quick-look');
              if (action) onRun(action);
              return;
            }
            const effect = menuKey(
              event,
              { selected, open, sub },
              shown,
              moveKeys,
            );
            if (!effect) return;
            event.preventDefault();
            if (effect.kind === 'stay') return;
            // Esc closes only this panel, or only its sub-menu; ⌘K toggles
            // the panel off, as it opened.
            if (event.key === 'Escape' || effect.kind === 'close') {
              event.stopPropagation();
            }
            if (effect.kind === 'close' || effect.step.close) {
              onClose();
              return;
            }
            setMenu(effect.step.state);
            const { run } = effect.step;
            // Held down, ↵ repeats: not a second press.
            // Nor, on a row that holds a sub-menu, a press for what is in it.
            if (run && !(event.repeat && (run.destructive || open))) {
              onRun(run);
            }
          }}
          className="h-launcher-menu-filter w-full border-t border-launcher-line bg-transparent px-4 text-launcher-body text-launcher-ink caret-launcher-ink outline-none select-text placeholder:text-launcher-faint"
        />
      </div>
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
