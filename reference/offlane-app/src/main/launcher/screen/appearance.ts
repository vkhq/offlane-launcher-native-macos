import type { BrowserWindow } from 'electron';

/** What window_appearance.node exports (see native_modules beside this). */
export interface WindowAppearance {
  /** Takes a window's native handle; whether it was made dark. */
  setDark(handle: Buffer): boolean;
  /** Takes a window's native handle and a radius in points; whether its
   *  material was clipped to a continuous corner of that radius. A build
   *  from before this was added doesn't have it. */
  setCorner?(handle: Buffer, radius: number): boolean;
}

let loaded: WindowAppearance | null | undefined;

/** The native part, loaded once; null where it doesn't load. */
function windowAppearance(): WindowAppearance | null {
  if (process.platform !== 'darwin') return null;
  if (loaded === undefined) {
    try {
      // Required here, not imported, so it loads only on macOS.
      loaded =
        require('../native_modules/window_appearance.node') as WindowAppearance;
    } catch (error) {
      console.warn('[launcher] The panel’s native look didn’t load:', error);
      loaded = null;
    }
  }
  return loaded;
}

/**
 * Gives one window macOS's dark appearance, so its material, edge and shadow
 * are dark though the app is light only. Should the native part not load,
 * the window stays light, still readable under the page's dark tint.
 */
export function setDarkAppearance(window: BrowserWindow): void {
  const native = windowAppearance();
  if (!native) return;
  try {
    if (native.setDark(window.getNativeWindowHandle())) return;
    console.warn('[launcher] The panel could not be made dark.');
  } catch (error) {
    console.warn('[launcher] The panel could not be made dark:', error);
  }
}

/**
 * Whether a window's corners can be made continuous (see setCorner). A
 * window that will have them is made without the system's rounded corners;
 * one that can't keeps those, rather than having square ones.
 */
export function canRoundCorners(
  native: WindowAppearance | null = windowAppearance(),
): boolean {
  return typeof native?.setCorner === 'function';
}

/**
 * Clips a window's material and content to a continuous corner of `radius`
 * points, and its shadow to match. Does nothing where the native part, or
 * this part of it, isn't there.
 */
export function setContinuousCorners(
  window: Pick<BrowserWindow, 'getNativeWindowHandle'>,
  radius: number,
  native: WindowAppearance | null = windowAppearance(),
): boolean {
  if (!native || !canRoundCorners(native)) return false;
  try {
    if (native.setCorner?.(window.getNativeWindowHandle(), radius)) return true;
    console.warn('[launcher] The panel’s corners could not be rounded.');
  } catch (error) {
    console.warn('[launcher] The panel’s corners could not be rounded:', error);
  }
  return false;
}
