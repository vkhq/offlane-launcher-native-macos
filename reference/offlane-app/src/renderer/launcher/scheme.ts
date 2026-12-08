// The colour scheme the launcher's page is drawn by: asked of main as the
// page starts, and taken again whenever main says it changed. The set's
// colours become the launcher's colour tokens, in a stylesheet of their own
// that outweighs the launcher's CSS, so every part is redrawn by them with
// nothing of its own to change. A menu's window copies the page's
// stylesheets as it opens, this one among them.
import { schemeCss } from 'offlane-core/shared/launcher/scheme';
import type { SchemeInUse } from 'offlane-core/shared/launcher/schemeList';

/** The stylesheet's element, made the first time there is a set to draw by. */
let sheet: HTMLStyleElement | null = null;

/** Draws the page by `scheme`; with no colours, by the launcher's own. */
function draw(scheme: SchemeInUse): void {
  let css = '';
  try {
    if (scheme.colours) css = schemeCss(scheme.colours, scheme.mode);
  } catch (error) {
    // Anything that isn't a whole set of colours leaves the launcher's own.
    console.error('[launcher] the colour scheme couldn’t be drawn:', error);
  }
  if (css === '' && !sheet) return;
  if (!sheet) {
    sheet = document.createElement('style');
    document.head.append(sheet);
  }
  sheet.textContent = css;
  // Which of a scheme's two sets is drawn, by name, as the size is.
  document.documentElement.dataset.launcherMode = scheme.mode;
}

/** Draws the page by the scheme in use, from now on. */
export function followScheme(): void {
  window.launcher.onScheme(draw);
  window.launcher
    .scheme()
    .then(draw)
    .catch((error) =>
      console.error('[launcher] the colour scheme couldn’t be read:', error),
    );
}
