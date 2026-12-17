// The launcher panel's size. No Electron, Node or React imports, so the
// unit tests can load it.
import {
  INTERFACE_SCALE,
  type InterfaceSize,
  scaled,
} from 'offlane-core/shared/launcher/panel';

/** The panel's width and height: always the same, whatever is listed, so
 *  nothing moves as results come and go. */
export const PANEL_WIDTH = 750;
export const PANEL_HEIGHT = 475;

/** The panel's corner, in points: a continuous one, as macOS draws its own
 *  panels. The same as --radius-launcher-panel in the launcher's CSS. */
export const PANEL_RADIUS = 26.5;

/** The tallest the panel is, as a share of the display's work area. */
export const PANEL_MAX_SHARE = 0.7;

/** The panel's height while only the search field shows (Slim Start). The
 *  same as --spacing-launcher-header in the launcher's CSS. */
export const SLIM_HEIGHT = 64;

/** The panel's height on a display whose work area is this tall, at the
 *  size it is drawn: less than usual only where it wouldn't fit. */
export const panelHeight = (
  workAreaHeight: number,
  size: InterfaceSize = 'default',
): number =>
  Math.min(
    scaled(PANEL_HEIGHT, size),
    Math.floor(workAreaHeight * PANEL_MAX_SHARE),
  );

/** The panel's corner at the size it is drawn. Not rounded to a whole
 *  point: the page's own corner, which it lies over, isn't either. */
export const panelRadius = (size: InterfaceSize): number =>
  PANEL_RADIUS * INTERFACE_SCALE[size];

/** A rectangle on screen, in points. */
export interface Bounds {
  x: number;
  y: number;
  width: number;
  height: number;
}

/**
 * Where the panel is on a display with this work area: centred, a little
 * above the middle, at the size it is drawn. Slim, it is only as tall as
 * its search field, with that field where it always is, so the rows appear
 * under it as something is typed and nothing else moves.
 */
export function panelBounds(
  workArea: Bounds,
  size: InterfaceSize,
  slim: boolean,
): Bounds {
  const width = scaled(PANEL_WIDTH, size);
  return {
    x: Math.round(workArea.x + (workArea.width - width) / 2),
    y: workArea.y + Math.round(workArea.height * 0.22),
    width,
    height: slim
      ? scaled(SLIM_HEIGHT, size)
      : panelHeight(workArea.height, size),
  };
}

/**
 * What main tells the page as the panel shows: whether it shows what it
 * had as it hid, or main search with nothing typed; and the two settings it
 * is drawn by, so its first frame is already right.
 */
export interface PanelShown {
  kept: boolean;
  interfaceSize: InterfaceSize;
  slimStart: boolean;
  /** This show's number, which the page sends back once it has drawn the
   *  show, for the panel to be revealed. */
  seq: number;
}

/** The launcher page's messages about its own window, which are the app's:
 *  only its panel is a window to be sized. */
export const PANEL_IPC = {
  /** Only the search field shows now, or no longer: the panel is made as
   *  tall as that. */
  slim: 'launcher-panel:slim',
  /** main → page, while hidden with its place kept: the time it is kept
   *  for is up, so what was typed and the views go now. */
  forget: 'launcher-panel:forget',
} as const;

/** What the name of a menu's window starts with: the only windows the page
 *  may open. */
export const MENU_FRAME = 'launcher-menu';
