import {
  type ComponentProps,
  type DragEvent,
  type MouseEvent as PressEvent,
  type RefObject,
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
} from 'react';

import { gridMoveOf, moveInGrid } from 'offlane-core/shared/launcher/grid';
import { type MapBlock, moveInMap } from 'offlane-core/shared/launcher/heatMap';
import type { MoveKeys } from 'offlane-core/shared/launcher/moveKeys';
import type {
  ActionId,
  LauncherItem,
} from 'offlane-core/shared/launcher/types';
import type {
  GridCell,
  GridLook,
  GridSection,
  GridView as Grid,
  TileState,
} from 'offlane-core/shared/launcher/views';
import {
  allCells,
  barWidth,
  cellKeys,
  cellLabel,
  drawnLook,
  heatStep,
  mapLayout,
  sideWords,
  stateWords,
} from '../../../shared/launcher/gridLooks';
import {
  cellDragsOut,
  cellItem,
  gridKeyAction,
  selectedCell,
} from '../../../shared/launcher/gridView';
import { asksMain } from '../../../shared/launcher/listField';
import { keepsKeysOnPress, rowPress } from '../../../shared/launcher/rowPress';
import { ChevronDown } from '../../components/icons';
import { GridFooter } from '../Footer';
import { isKey } from '../keys';
import { focusedElement, giveKeysBack } from '../rowKeys';
import { useIconKeys } from '../useIcons';
import { HOVER_TINT, usePointerTint } from '../usePointerTint';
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

/** A tile's dot, by what it says. */
const STATE_DOTS: Record<TileState, string> = {
  private: 'bg-launcher-state-private',
  network: 'bg-launcher-state-network',
  system: 'bg-launcher-state-system',
};

/** A heat map's block, by the step its heat is drawn at (heatStep). */
const HEAT = [
  'bg-launcher-heat-0',
  'bg-launcher-heat-1',
  'bg-launcher-heat-2',
  'bg-launcher-heat-3',
  'bg-launcher-heat-4',
  'bg-launcher-heat-5',
] as const;

/** A heat map's block narrower than this, in pixels, has less room around
 *  its words, so that a short name still fits. */
const NARROW_BLOCK = 96;

/** How large a heat map is drawn, in pixels, measured once it is there. */
interface MapSize {
  width: number;
  height: number;
}

/** The map's size as the page draws it, followed as the panel changes:
 *  the blocks are laid out in it, and the arrows move by where they are. */
function useMapSize(): [MapSize, (element: HTMLElement | null) => void] {
  const [size, setSize] = useState<MapSize>({ width: 0, height: 0 });
  const watcher = useRef<ResizeObserver | null>(null);
  const measure = useCallback((element: HTMLElement | null) => {
    watcher.current?.disconnect();
    watcher.current = null;
    if (!element) return;
    const take = () => {
      const { width, height } = element.getBoundingClientRect();
      setSize((was) =>
        was.width === width && was.height === height ? was : { width, height },
      );
    };
    take();
    watcher.current = new ResizeObserver(take);
    watcher.current.observe(element);
  }, []);
  useEffect(() => () => watcher.current?.disconnect(), []);
  return [size, measure];
}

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
 * Cells in rows, under section headers: characters, or pictures; or, in
 * the look the core gives the filter's choice, tiles, a heat map's blocks
 * or rows with bars, and a pane at the right with the selected cell's
 * chain. The arrow keys move between them as the core says, ↵ and the
 * cell's keys (its own, or else the view's) do their actions to the
 * selected cell, and ⌘K lists the rest. A grid main searches has a search
 * field of its own; one that isn't searched shows its title there instead,
 * in a field that can't be typed in, so the keys and the ⌘K panel work the
 * same in both.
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
  // The look the core gives this choice of the filter, as the page draws
  // it: a heat map's ⌘P gives the plain list.
  const { look, columns } = drawnLook(view, allCells(sections), filter);
  const [mapSize, measureMap] = useMapSize();
  const layout = useMemo(
    () =>
      look === 'map' ? mapLayout(sections, mapSize.width, mapSize.height) : [],
    [look, sections, mapSize],
  );
  const cell = selectedCell(sections, selectedId);
  // A cell may have keys of its own, in place of the view's.
  const keys = cellKeys(cell, view.keys);
  const item = useMemo(
    () => (cell ? cellItem(cell, keys) : undefined),
    [cell, keys],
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
            const keyed = gridKeyAction(event, keys);
            if (move) {
              event.preventDefault();
              // In a heat map, to the block beside it on screen.
              const to =
                look === 'map'
                  ? moveInMap(layout, cell?.id ?? null, move)
                  : moveInGrid(sections, columns, cell?.id ?? null, move);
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
      <div className="flex min-h-0 flex-1">
        <div className="min-h-0 min-w-0 flex-1 scroll-pb-14 overflow-y-auto overscroll-none mask-b-from-85% pb-14">
          <Cells
            title={view.title}
            sections={sections}
            columns={columns}
            look={look}
            layout={layout}
            measureMap={measureMap}
            side={view.detail === 'side'}
            selectedId={cell?.id ?? null}
            onSelect={onSelect}
            onRun={(pressed) =>
              onRun(cellItem(pressed, cellKeys(pressed, view.keys)))
            }
          />
          {!hasCells && !pending && (
            <p className="pt-3 pb-6 text-center text-launcher-body font-medium text-launcher-soft">
              {view.empty ?? (query.trim() ? 'No results' : 'Nothing here yet')}
            </p>
          )}
        </div>
        {view.detail === 'side' && <SidePane cell={cell} />}
      </div>
      <GridFooter
        cell={cell?.title}
        keys={keys}
        toast={toast}
        command={cell?.command}
      />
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
export function Cells({
  title,
  sections,
  columns,
  look = 'cells',
  layout = [],
  measureMap,
  side = false,
  selectedId,
  onSelect,
  onRun,
}: {
  title: string;
  sections: readonly GridSection[];
  columns: number;
  /** How the cells are drawn: as cells, tiles, a heat map's blocks or
   *  rows with bars. */
  look?: GridLook;
  /** A heat map's blocks, laid out in the map's size. */
  layout?: readonly MapBlock[];
  /** Told the heat map's element, to measure it. */
  measureMap?: (element: HTMLElement | null) => void;
  /** The selected cell's chain is in a pane at the right, and read with
   *  the cell. */
  side?: boolean;
  selectedId: string | null;
  onSelect: (id: string) => void;
  onRun: (cell: GridCell) => void;
}) {
  // What had the keys when a cell that drags out was pressed: such a press
  // can't be cancelled, so the keys are given back after the click.
  const hadKeys = useRef<HTMLElement | null>(null);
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
  const pointer = usePointerTint();

  /** What every cell has, whatever its look: its place, its name read
   *  aloud, its selection, and what a click and a drag do. */
  const cellProps = (cell: GridCell, index: number): CellProps => {
    const active = cell.id === selectedId;
    const drags = cellDragsOut(cell);
    return {
      id: cellElementId(index),
      role: 'gridcell',
      'aria-selected': active,
      'aria-label': cellLabel(cell, look),
      // The pane at the right is only seen: its words are read with the
      // cell selected.
      'aria-description': side && active ? sideWords(cell.side) : undefined,
      title: cell.tile
        ? `${cell.title} · ${stateWords(cell.tile)}`
        : cell.title,
      // Keeps the arrow keys' selection on screen.
      ref: active
        ? (element: HTMLElement | null) =>
            element?.scrollIntoView({ block: 'nearest' })
        : undefined,
      draggable: drags || undefined,
      onDragStart: (event: DragEvent) => {
        if (!drags) return;
        // A drag of the file itself, which main begins, as a found file's
        // row is dragged out.
        event.preventDefault();
        window.launcher.dragOut(cell.id);
      },
      onMouseDown: (event: PressEvent) => {
        // Typing goes on in the search field after a click.
        if (keepsKeysOnPress(drags)) event.preventDefault();
        else hadKeys.current = focusedElement();
      },
      onClick: (event: PressEvent) => {
        giveKeysBack(hadKeys);
        // A click selects, and a double click runs, once: it doesn't paste
        // a second time.
        const press = rowPress(
          { count: event.detail, command: event.metaKey },
          false,
        );
        if (press === 'select') onSelect(cell.id);
        else if (press === 'run') onRun(cell);
      },
    };
  };

  if (look === 'map') {
    return (
      <MapCells
        title={title}
        sections={sections}
        layout={layout}
        measure={measureMap}
        selectedId={selectedId}
        cellProps={cellProps}
        pointer={pointer}
      />
    );
  }

  let first = 0;
  return (
    <div
      id={GRID_ID}
      role="grid"
      aria-label={title}
      // Cells show the hover tint only once the pointer has moved over them.
      {...pointer}
      className="group/rows px-2 pb-1"
    >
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
                className={`grid ${ACROSS[columns - 1]} ${look === 'tiles' ? 'gap-1.5 pb-1.5' : ''}`}
              >
                {row.map((cell, offset) => {
                  const index = start + line * columns + offset;
                  const active = cell.id === selectedId;
                  if (look === 'tiles') {
                    return (
                      <TileCell
                        key={cell.id}
                        cell={cell}
                        active={active}
                        props={cellProps(cell, index)}
                      />
                    );
                  }
                  if (look === 'bars') {
                    return (
                      <BarRow
                        key={cell.id}
                        cell={cell}
                        active={active}
                        props={cellProps(cell, index)}
                      />
                    );
                  }
                  const picture =
                    cell.image ?? (cell.icon && icons.get(cell.icon.key));
                  return (
                    <div
                      key={cell.id}
                      {...cellProps(cell, index)}
                      className={`flex h-launcher-cell min-w-0 items-center justify-center overflow-hidden rounded-launcher-cell-css squircle p-1 ${cell.asks ? 'bg-launcher-asks' : active ? 'bg-launcher-active' : HOVER_TINT}`}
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

/** What every cell's element is given, whatever its look. */
type CellProps = ComponentProps<'div'>;

/**
 * A cell as a tile of the switchboard: its number large, its name and a
 * note under it, and a dot at the top right whose meaning is in its
 * tooltip and read aloud. A cell asked for once is drawn as a warning,
 * saying what the second press does in place of its note.
 */
function TileCell({
  cell,
  active,
  props,
}: {
  cell: GridCell;
  active: boolean;
  props: CellProps;
}) {
  const tile = cell.tile;
  return (
    <div
      {...props}
      className={`relative flex h-launcher-tiles min-w-0 flex-col justify-center overflow-hidden rounded-launcher-cell-css squircle px-3 ${
        cell.asks
          ? 'bg-launcher-asks ring-1 ring-launcher-danger ring-inset'
          : active
            ? 'bg-launcher-active ring-1 ring-launcher-faint ring-inset'
            : `bg-launcher-field ${HOVER_TINT}`
      }`}
    >
      <span
        aria-hidden="true"
        className="truncate pr-4 text-launcher-tile font-semibold text-launcher-ink tabular-nums"
      >
        {tile?.heading ?? cell.title}
      </span>
      {tile && (
        <span aria-hidden="true" className="truncate text-launcher-ink">
          {tile.name}
        </span>
      )}
      <span
        aria-hidden="true"
        className={`truncate text-launcher-small ${cell.asks ? 'text-launcher-error-soft' : 'text-launcher-soft'}`}
      >
        {cell.asks ?? tile?.note}
      </span>
      {tile && (
        <span
          aria-hidden="true"
          className={`absolute top-4 right-3 size-launcher-dot rounded-launcher-pill-css squircle ${STATE_DOTS[tile.state] ?? STATE_DOTS.system}`}
        />
      )}
    </div>
  );
}

/**
 * A cell as a row of a list with bars: its share drawn behind it, its name
 * at the left and its figures lined up at the right. A cell asked for once
 * says what the second press does, in place of its name.
 */
function BarRow({
  cell,
  active,
  props,
}: {
  cell: GridCell;
  active: boolean;
  props: CellProps;
}) {
  return (
    <div
      {...props}
      className={`relative flex h-launcher-row min-w-0 items-center gap-3 overflow-hidden rounded-launcher-row-css squircle px-2 text-launcher-body font-medium ${
        cell.asks
          ? 'bg-launcher-asks'
          : active
            ? 'bg-launcher-active'
            : HOVER_TINT
      }`}
    >
      {cell.bar && (
        <svg
          aria-hidden="true"
          className="pointer-events-none absolute inset-0 size-full"
        >
          <rect
            width={barWidth(cell.bar.share)}
            height="100%"
            className="fill-launcher-meter"
          />
        </svg>
      )}
      <span
        aria-hidden="true"
        className={`relative min-w-0 flex-1 truncate ${cell.asks ? 'text-launcher-error-soft' : 'text-launcher-ink'}`}
      >
        {cell.asks ?? cell.title}
      </span>
      {cell.bar?.columns.map((column, at, columns) => (
        <span
          key={at}
          aria-hidden="true"
          // The last says words ("25 processes"), the others figures.
          className={`relative ${at === columns.length - 1 ? 'w-launcher-bar-last' : 'w-launcher-bar-column'} shrink-0 truncate text-right text-launcher-soft tabular-nums`}
        >
          {column}
        </span>
      ))}
    </div>
  );
}

/**
 * The heat map: each cell a block, as large as its weight and as red as
 * its heat, where the core lays it out for the map's size, with its lines
 * in it. The blocks are placed by the drawing's own measures, so the page
 * needs no style of its own for them. One row of the grid, as the arrows
 * move by what is beside each block on screen.
 */
function MapCells({
  title,
  sections,
  layout,
  measure,
  selectedId,
  cellProps,
  pointer,
}: {
  title: string;
  sections: readonly GridSection[];
  layout: readonly MapBlock[];
  measure?: (element: HTMLElement | null) => void;
  selectedId: string | null;
  cellProps: (cell: GridCell, index: number) => CellProps;
  pointer: ReturnType<typeof usePointerTint>;
}) {
  const cells = allCells(sections);
  const place = new Map(cells.map((cell, at) => [cell.id, at]));
  const { width, height } = layout.reduce(
    (most, block) => ({
      width: Math.max(most.width, block.x + block.width),
      height: Math.max(most.height, block.y + block.height),
    }),
    { width: 0, height: 0 },
  );
  return (
    <div
      id={GRID_ID}
      role="grid"
      aria-label={title}
      {...pointer}
      className="group/rows px-2 pb-1"
    >
      <div ref={measure} role="row" className="relative h-launcher-map">
        {layout.length > 0 && (
          <svg
            role="presentation"
            className="absolute inset-0 size-full"
            viewBox={`0 0 ${width} ${height}`}
            preserveAspectRatio="none"
          >
            {layout.map((block) => {
              const at = place.get(block.id);
              if (at === undefined) return null;
              const cell = cells[at];
              const active = cell.id === selectedId;
              const lines = cell.block?.lines ?? [];
              return (
                <foreignObject
                  key={block.id}
                  x={block.x}
                  y={block.y}
                  width={block.width}
                  height={block.height}
                >
                  <div className="size-full p-0.5">
                    <div
                      {...cellProps(cell, at)}
                      className={`flex size-full min-w-0 flex-col overflow-hidden rounded-launcher-cell-css squircle py-2 ${block.width < NARROW_BLOCK ? 'px-1.5' : 'px-2.5'} ${HEAT[heatStep(cell.block?.heat ?? 0)]} ${
                        cell.asks
                          ? 'ring-2 ring-launcher-danger ring-inset'
                          : active
                            ? 'ring-2 ring-launcher-ink ring-inset'
                            : ''
                      }`}
                    >
                      <span
                        aria-hidden="true"
                        className="truncate font-semibold text-launcher-ink"
                      >
                        {cell.asks ?? lines[0] ?? cell.title}
                      </span>
                      {lines.slice(1).map((line, number) => (
                        <span
                          key={number}
                          aria-hidden="true"
                          className="truncate text-launcher-small text-launcher-soft"
                        >
                          {line}
                        </span>
                      ))}
                    </div>
                  </div>
                </foreignObject>
              );
            })}
          </svg>
        )}
      </div>
    </div>
  );
}

/**
 * The pane at the right of a grid that has one: the selected cell's chain,
 * from what started it to what runs, the one where ending it works for
 * good marked in red and in words, and a line of text under it. The cell
 * reads it aloud with itself, so the pane is only seen.
 */
export function SidePane({ cell }: { cell: GridCell | undefined }) {
  const side = cell?.side;
  return (
    <aside
      aria-hidden="true"
      className="w-launcher-side shrink-0 overflow-y-auto border-l border-launcher-line pt-1.5 pr-2.5 pb-14 pl-4"
    >
      {side && (
        <>
          <p className="mb-2 truncate text-launcher-caption font-medium text-launcher-soft">
            {side.title}
          </p>
          <ol>
            {side.chain.map((link, at) => (
              <li key={at} className="flex items-center gap-2.5 py-1">
                <span
                  className={`size-launcher-dot shrink-0 rounded-launcher-pill-css squircle ${link.end ? 'bg-launcher-danger ring-2 ring-launcher-asks' : 'bg-launcher-faint'}`}
                />
                <span
                  className={`min-w-0 truncate ${link.end ? 'text-launcher-error-soft' : 'text-launcher-ink'}`}
                >
                  {link.name}
                </span>
                {link.end && (
                  <span className="shrink-0 text-launcher-caption text-launcher-soft">
                    Ends It
                  </span>
                )}
              </li>
            ))}
          </ol>
          {side.text && (
            <p className="mt-2.5 text-launcher-small text-launcher-soft">
              {side.text}
            </p>
          )}
        </>
      )}
    </aside>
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
