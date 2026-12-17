// A grid's other looks on the launcher's page: the switchboard's tiles,
// the heat map's blocks and rows with bars, and the pane at the right with
// the selected cell's chain. Which look a choice of the filter has is the
// core's (lookOf in views.ts), and so are where a heat map's blocks go and
// where an arrow moves among them (heatMap.ts); this only says which of
// them the page can draw, the keys a cell answers, what each cell is read
// aloud as, and how hot a block is drawn. Pure: no Electron, Node or React
// imports, so the unit tests load it.
import {
  clampHeat,
  layoutMap,
  type MapBlock,
} from 'offlane-core/shared/launcher/heatMap';
import {
  type GridCell,
  type GridKey,
  type GridLook,
  type GridSection,
  type GridView,
  lookOf,
  type TileState,
} from 'offlane-core/shared/launcher/views';
import { gridColumns } from './gridView';

/** The looks the page draws. */
const LOOKS: readonly GridLook[] = ['cells', 'tiles', 'map', 'bars'];

/** A grid's look and columns, as drawn, for the filter's choice. */
export interface DrawnLook {
  look: GridLook;
  columns: number;
}

/**
 * How a grid is drawn for the filter's choice: the look the core gives it,
 * with as many columns as the panel holds. A look the page doesn't know,
 * from a newer core, is drawn as cells, each with its glyph; so is a map
 * with no block that can be drawn, so its cells can still be reached. Bars
 * are always one across.
 */
export function drawnLook(
  view: Pick<GridView, 'look' | 'looks' | 'columns'>,
  cells: readonly Pick<GridCell, 'id' | 'block'>[],
  filter?: string,
): DrawnLook {
  const chosen = lookOf(view, filter);
  const look = LOOKS.includes(chosen.look) ? chosen.look : 'cells';
  if (look === 'map' && layoutMap(cells, 1, 1).length === 0) {
    return { look: 'cells', columns: gridColumns(chosen.columns) };
  }
  if (look === 'bars') return { look, columns: 1 };
  return { look, columns: gridColumns(chosen.columns) };
}

/** Every cell of a grid, top to bottom: a heat map draws them as one. */
export const allCells = (sections: readonly GridSection[]): GridCell[] =>
  sections.flatMap(({ cells }) => cells);

/** The keys a cell answers: its own, or else the view's. */
export const cellKeys = (
  cell: Pick<GridCell, 'keys'> | undefined,
  keys: readonly GridKey[],
): readonly GridKey[] => cell?.keys ?? keys;

/** What a tile's dot says, in words, where the cell doesn't. */
const STATE_WORDS: Record<TileState, string> = {
  private: 'This Mac only',
  network: 'Open to your network',
  system: 'Part of macOS',
};

/** What a tile's dot says, in words: the cell's own, or the state's. */
export const stateWords = (tile: NonNullable<GridCell['tile']>): string =>
  tile.stateText.trim() || STATE_WORDS[tile.state] || '';

/**
 * A cell as VoiceOver reads it, in its look: a tile's port, name, note and
 * what its dot means; a block's or a bar's lines; or else its name. What a
 * first press asked is said first, as it is the warning the cell shows.
 */
export function cellLabel(cell: GridCell, look: GridLook): string {
  const parts: string[] = [];
  if (look === 'tiles' && cell.tile) {
    const { heading, name, note } = cell.tile;
    parts.push(heading, name, note, stateWords(cell.tile));
  } else if (look === 'map' && cell.block) {
    parts.push(cell.title, ...cell.block.lines, heatWords(cell.block.heat));
  } else if (look === 'bars' && cell.bar) {
    parts.push(cell.title, ...cell.bar.columns);
  } else {
    parts.push(cell.title);
  }
  const said = parts.map((part) => part.trim()).filter(Boolean);
  // A block's or bar's first line is often its name again.
  const once = said.filter((part, at) => said.indexOf(part) === at);
  const label = once.join(', ');
  return cell.asks ? `${cell.asks}. ${label}` : label;
}

/** How many steps a block's heat is drawn in, from cool to hot. */
export const HEAT_STEPS = 6;

/** The step a block's heat is drawn at: 0 for none, HEAT_STEPS - 1 for
 *  the most. Heat that isn't a number is none. */
export const heatStep = (heat: number): number =>
  Math.round(clampHeat(heat) * (HEAT_STEPS - 1));

/** How hot a block is, in words, so its colour is never the only sign. */
export function heatWords(heat: number): string {
  const step = heatStep(heat);
  if (step >= 4) return 'Very busy';
  if (step >= 2) return 'Busy';
  return 'Quiet';
}

/**
 * The pane at the right, as words: the chain from what started it to what
 * runs, which one ending stops it for good, and its line of text. Read with
 * the selected cell, as the pane itself is only seen.
 */
export function sideWords(side: GridCell['side']): string | undefined {
  if (!side) return undefined;
  const chain = side.chain.map(({ name }) => name).join(' → ');
  const end = side.chain.find((link) => link.end);
  return [
    chain,
    end && `Ending ${end.name} stops it for good`,
    side.text.trim(),
  ]
    .filter(Boolean)
    .join('. ');
}

/** How a bar's share is drawn: a percentage of its row, from 0 to 100. */
export const barWidth = (share: number): string =>
  `${Number.isFinite(share) ? Math.min(100, Math.max(0, share * 100)) : 0}%`;

/** The heat map's blocks, laid out in a map of that size. */
export const mapLayout = (
  sections: readonly GridSection[],
  width: number,
  height: number,
): MapBlock[] => layoutMap(allCells(sections), width, height);
