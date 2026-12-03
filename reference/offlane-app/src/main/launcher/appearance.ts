import type { BrowserWindow } from 'electron';

/** What window_appearance.node exports (see native_modules beside this). */
interface WindowAppearance {
  /** Takes a window's native handle; whether it was made dark. */
  setDark(handle: Buffer): boolean;
}

/**
 * Gives one window macOS's dark appearance, so its material, edge and shadow
 * are dark though the app is light only. Should the native part not load,
 * the window stays light, still readable under the page's dark tint.
 */
export function setDarkAppearance(window: BrowserWindow): void {
  if (process.platform !== 'darwin') return;
  try {
    // Required here, not imported, so it loads only on macOS.
    const native =
      require('./native_modules/window_appearance.node') as WindowAppearance;
    if (native.setDark(window.getNativeWindowHandle())) return;
    console.warn('[launcher] The panel could not be made dark.');
  } catch (error) {
    console.warn('[launcher] The panel could not be made dark:', error);
  }
}
