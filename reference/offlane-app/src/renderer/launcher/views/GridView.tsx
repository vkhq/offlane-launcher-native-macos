import { type RefObject, useEffect, useMemo, useRef, useState } from 'react';

import { gridMoveOf, moveInGrid } from 'offlane-core/shared/launcher/grid';
import type { MoveKeys } from 'offlane-core/shared/launcher/moveKeys';
import type {
  ActionId,
  LauncherItem,
} from 'offlane-core/shared/launcher/types';
import type {
  GridCell,
  GridSection,
  GridView as Grid,
} from 'offlane-core/shared/launcher/views';
import {
  cellDragsOut,
  cellItem,
  gridColumns,
  gridKeyAction,
  selectedCell,
} from '../../../shared/launcher/gridView';
import { asksMain } from '../../../shared/launcher/listField';
import { ChevronDown } from '../../components/icons';
import { GridFooter } from '../Footer';
import { isKey } from '../keys';
import { useIconKeys } from '../useIcons';
import { Menu } from './form/Menu';
import { ViewHeader } from './ViewHeader';

/** The cells' list, which the search field controls. */
const GRID_ID = 'launcher-grid';

/** Each cell's element, by its place among all the cells: an id main gave
 *  may hold anything, so it isn't used as one. */
const cellElementId = (index: number) => `${GRID_ID}-cell-${index}`;

/** The classes that set how many cells go across, written out whole so
 *  that Tailwind makes each of them. */
const ACROSS = [
  'grid-cols-1',
  'grid-cols-2',
  'grid-cols-3',
  'grid-cols-4',
  'grid-cols-5',
  'grid-cols-6',
  'grid-cols-7',
  'grid-cols-8',
  'grid-cols-9',
  'grid-cols-10',
  'grid-cols-11',
  'grid-cols-12',
] as const;

type GridViewProps = {
  viewId: string;
  view: Grid;
  query: string;
  /** Its filter's choice, once changed. */
  filter: string | undefined;
  selectedId: string | null;
  inputRef: RefObject<HTMLInputElement | null>;
  toast: string | null;
  /** The sets of ⌃ keys that move the selection. */
  moveKeys: MoveKeys;
  onQuery: (query: string) => void;
  onFilter: (filter: string) => void;
  onSelect: (itemId: string | null) => void;
  onRun: (item: LauncherItem, action?: ActionId) => void;
  /** ⌘K. */
  onActions: (item: LauncherItem) => void;
  onBack: () => void;
};

/**
 * Cells in rows, under section headers: characters, or pictures. The arrow
 * keys move between them as the core says, ↵ and the view's other keys do
 * its actions to the selected cell, and ⌘K lists the rest. A grid main
 * searches has a search field of its own; one that isn't searched shows its
 * title there instead, in a field that can't be typed in, so the keys and
 * the ⌘K panel work the same in both.
 */
export function GridView({
  viewId,
  view,
  query,
  filter: chosen,
  selectedId,
  inputRef,
  toast,
  moveKeys,
  onQuery,
  onFilter,
  onSelect,
  onRun,
  onActions,
  onBack,
}: GridViewProps) {
  const filter = chosen ?? view.filter?.value;
  const { sections, pending } = useCells(viewId, view, query, filter);
  const [filtering, setFiltering] = useState(false);
  const [filterBox, setFilterBox] = useState<HTMLButtonElement | null>(null);
  const columns = gridColumns(view.columns);
  const cell = selectedCell(sections, selectedId);
  const item = useMemo(
    () => (cell ? cellItem(cell, view.keys) : undefined),
    [cell, view.keys],
  );
  const searched = view.search === 'main';
  const filterLabel = view.filter?.options.find(
    ({ value }) => value === filter,
  )?.label;
  const hasCells = sections.some(({ cells }) => cells.length > 0);

  return (
    <>
      <ViewHeader onBack={onBack}>
        <input
          ref={inputRef}
          autoFocus
          aria-label={view.title}
          role="combobox"
          aria-haspopup="grid"
          aria-expanded={hasCells}
          aria-controls={GRID_ID}
          aria-activedescendant={
            cell ? cellElementId(indexOf(sections, cell.id)) : undefined
          }
          readOnly={!searched}
          placeholder={
            searched
              ? (view.searchPlaceholder ?? `Search ${view.title}…`)
              : undefined
          }
          value={searched ? query : view.title}
          onChange={(event) => {
            if (searched) onQuery(event.target.value);
          }}
          onKeyDown={(event) => {
            if (event.nativeEvent.isComposing) return;
            const move = gridMoveOf(event, moveKeys);
            const keyed = gridKeyAction(event, view.keys);
            if (move) {
              event.preventDefault();
              const to = moveInGrid(sections, columns, cell?.id ?? null, move);
              if (to !== null) onSelect(to);
            } else if (keyed) {
              // ⌘C copies the cell, not what is selected in the field. A
              // key the cell has no such action for does nothing to it.
              event.preventDefault();
              if (item?.actions.includes(keyed) && !event.repeat) {
                onRun(item, keyed);
              }
            } else if (view.filter && isKey(event, 'filter')) {
              // ⌘P: which cells to show.
              event.preventDefault();
              setFiltering(true);
            } else if (isKey(event, 'actions')) {
              event.preventDefault();
              if (item && item.actions.length > 0) onActions(item);
            } else if (
              event.key === 'Enter' &&
              !event.metaKey &&
              !event.ctrlKey &&
              !event.altKey &&
              !event.shiftKey
            ) {
              // A grid whose keys don't name ↵ does what its first does.
              event.preventDefault();
              if (item && !event.repeat) onRun(item);
            }
          }}
          className={`min-w-0 flex-1 bg-transparent text-launcher-large font-medium text-launcher-ink outline-none placeholder:text-launcher-faint ${searched ? 'caret-launcher-ink select-text' : 'caret-transparent'}`}
        />
        {view.filter && (
          <button
            ref={setFilterBox}
            type="button"
            tabIndex={-1}
            aria-haspopup="listbox"
            aria-expanded={filtering}
            aria-label={`${view.filter.label}: ${filterLabel ?? ''}`}
            title="⌘P"
            // The keys stay in the search field.
            onMouseDown={(event) => event.preventDefault()}
            onClick={() => setFiltering(true)}
            className="flex h-7 shrink-0 items-center gap-1.5 rounded-launcher-button-css squircle border border-launcher-line bg-launcher-bar px-2.5 text-launcher-small font-medium text-launcher-ink hover:bg-launcher-line"
          >
            {filterLabel}
            <ChevronDown size={11} strokeWidth={3} />
          </button>
        )}
        {view.filter && filtering && filterBox && (
          <Menu
            id={`${viewId}-filter`}
            label={view.filter.label}
            anchor={filterBox}
            value={filter}
            options={view.filter.options}
            onPick={onFilter}
            onClose={() => {
              setFiltering(false);
              inputRef.current?.focus();
            }}
          />
        )}
      </ViewHeader>
      <div className="min-h-0 flex-1 scroll-pb-14 overflow-y-auto overscroll-none mask-b-from-85% pb-14">
        <Cells
          title={view.title}
          sections={sections}
          columns={columns}
          selectedId={cell?.id ?? null}
          onSelect={onSelect}
          onRun={(pressed) => onRun(cellItem(pressed, view.keys))}
        />
        {!hasCells && !pending && (
          <p className="pt-3 pb-6 text-center text-launcher-body font-medium text-launcher-soft">
            {view.empty ?? (query.trim() ? 'No results' : 'Nothing here yet')}
          </p>
        )}
      </div>
      <GridFooter cell={cell?.title} keys={view.keys} toast={toast} />
    </>
  );
}

/** Where a cell is among all the cells, top to bottom. */
function indexOf(sections: readonly GridSection[], id: string): number {
  let at = 0;
  for (const { cells } of sections) {
    const found = cells.findIndex((one) => one.id === id);
    if (found !== -1) return at + found;
    at += cells.length;
  }
  return -1;
}

/**
 * The cells, a section at a time under its header, each section's rows as
 * many across as the view says: a section's last row may be short, and the
 * next section starts on a row of its own, as the core moves through them.
 * A cell is read out by its name.
 */
function Cells({
  title,
  sections,
  columns,
  selectedId,
  onSelect,
  onRun,
}: {
  title: string;
  sections: readonly GridSection[];
  columns: number;
  selectedId: string | null;
  onSelect: (id: string) => void;
  onRun: (cell: GridCell) => void;
}) {
  // Where the pointer last was: cells moving under a still pointer, as
  // they change while typing, must not take the selection.
  const pointer = useRef<{ x: number; y: number } | null>(null);
  // Pictures main keeps are asked for once their cells are here; a grid of
  // them is given a page at a time.
  const keys = useMemo(
    () =>
      sections.flatMap(({ cells }) =>
        cells.flatMap(({ icon }) => (icon ? [icon.key] : [])),
      ),
    [sections],
  );
  const icons = useIconKeys(keys);

  let first = 0;
  return (
    <div id={GRID_ID} role="grid" aria-label={title} className="px-2 pb-1">
      {sections.map(({ title: heading, cells }, place) => {
        if (cells.length === 0) return null;
        const start = first;
        first += cells.length;
        const rows: GridCell[][] = [];
        for (let at = 0; at < cells.length; at += columns) {
          rows.push(cells.slice(at, at + columns));
        }
        return (
          <div
            key={heading ?? `section-${place}`}
            role="rowgroup"
            aria-label={heading}
          >
            {heading && (
              <p
                // The group is named by it already.
                aria-hidden="true"
                className="flex h-launcher-heading items-end px-2 pb-1.5 text-launcher-caption font-medium text-launcher-soft"
              >
                {heading}
              </p>
            )}
            {rows.map((row, line) => (
              <div
                key={row[0].id}
                role="row"
                className={`grid ${ACROSS[columns - 1]}`}
              >
                {row.map((cell, offset) => {
                  const index = start + line * columns + offset;
                  const active = cell.id === selectedId;
                  const picture =
                    cell.image ?? (cell.icon && icons.get(cell.icon.key));
                  const drags = cellDragsOut(cell);
                  return (
                    <div
                      key={cell.id}
                      id={cellElementId(index)}
                      role="gridcell"
                      aria-selected={active}
                      aria-label={cell.title}
                      title={cell.title}
                      // Keeps the arrow keys' selection on screen.
                      ref={
                        active
                          ? (element) =>
                              element?.scrollIntoView({ block: 'nearest' })
                          : undefined
                      }
                      draggable={drags || undefined}
                      onDragStart={(event) => {
                        if (!drags) return;
                        // A drag of the file itself, which main begins, as
                        // a found file's row is dragged out.
                        event.preventDefault();
                        window.launcher.dragOut(cell.id);
                      }}
                      onMouseMove={(event) => {
                        const { clientX: x, clientY: y } = event;
                        const last = pointer.current;
                        pointer.current = { x, y };
                        if (last && last.x === x && last.y === y) return;
                        if (!active) onSelect(cell.id);
                      }}
                      onClick={(event) => {
                        // A double click doesn't paste a second time.
                        if (event.detail === 1) onRun(cell);
                      }}
                      className={`flex h-launcher-cell min-w-0 items-center justify-center overflow-hidden rounded-launcher-cell-css squircle p-1 ${active ? 'bg-launcher-active' : ''}`}
                    >
                      {picture ? (
                        <img
                          src={picture}
                          alt=""
                          draggable={false}
                          className="max-h-full max-w-full rounded-launcher-cell-image-css squircle object-contain"
                        />
                      ) : cell.icon ? null : (
                        <span
                          aria-hidden="true"
                          className="truncate text-launcher-glyph leading-none text-launcher-ink"
                        >
                          {cell.glyph ?? ''}
                        </span>
                      )}
                    </div>
                  );
                })}
              </div>
            ))}
          </div>
        );
      })}
    </div>
  );
}

/** The cells to show: as main gave them, or as main found them for what
 *  is typed and the filter. Until main's answer to what is typed now, the
 *  last one stands. Main is asked from the first change on, as a list's
 *  rows are (`asksMain`), and again when it changes the grid. */
function useCells(
  viewId: string,
  view: Grid,
  query: string,
  filter: string | undefined,
) {
  const [asked, setAsked] = useState(false);
  const inMain = asksMain(view, query, filter, asked);
  const [found, setFound] = useState<GridSection[] | null>(null);
  const [pending, setPending] = useState(false);
  const latest = useRef(0);
  const { sections: given } = view;

  useEffect(() => {
    const request = ++latest.current;
    if (!inMain) {
      setFound(null);
      setPending(false);
      return;
    }
    setAsked(true);
    setPending(true);
    window.launcher
      .gridSearch(viewId, query, view.filter ? filter : undefined)
      .then((sections) => {
        if (request === latest.current) setFound(sections);
      })
      .catch((error) => console.error('[launcher] grid search failed:', error))
      .finally(() => {
        if (request === latest.current) setPending(false);
      });
  }, [inMain, viewId, query, filter, view.filter, given]);

  const sections = (inMain ? found : null) ?? view.sections;
  return { sections, pending };
}
