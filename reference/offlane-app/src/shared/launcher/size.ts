// The launcher panel's size. No Electron, Node or React imports, so the
// unit tests can load it.

/** The panel's width and height: always the same, whatever is listed, so
 *  nothing moves as results come and go. */
export const PANEL_WIDTH = 750;
export const PANEL_HEIGHT = 475;

/** The panel's corner, in points: a continuous one, as macOS draws its own
 *  panels. The same as --radius-launcher-panel in the launcher's CSS. */
export const PANEL_RADIUS = 26.5;

/** The tallest the panel is, as a share of the display's work area. */
export const PANEL_MAX_SHARE = 0.7;

/** The panel's height on a display whose work area is this tall: less than
 *  usual only where it wouldn't fit. */
export const panelHeight = (workAreaHeight: number): number =>
  Math.min(PANEL_HEIGHT, Math.floor(workAreaHeight * PANEL_MAX_SHARE));

/** What the name of a menu's window starts with: the only windows the page
 *  may open. */
export const MENU_FRAME = 'launcher-menu';
