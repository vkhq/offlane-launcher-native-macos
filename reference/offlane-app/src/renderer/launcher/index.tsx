import { createRoot } from 'react-dom/client';

// Inter, bundled with the app (Fontsource, SIL Open Font License), as in
// History's feed.
import '@fontsource-variable/inter';
import './launcher.css';

import { LauncherApp } from './LauncherApp';
import { Pill } from './Pill';
import { followScheme } from './scheme';
import { EdgeTrayView } from './views/EdgeTrayView';
import { OverlayView } from './views/OverlayView';

// The panel and the pill are both drawn by the colour scheme in use.
followScheme();

// The same page draws the pill a hotkey's run shows, each overlay and the
// Top-Edge Tray, in a window of its own (see main/launcher/screen/pill.ts,
// overlayWindow.ts and edgeTrayWindow.ts).
const { hash } = window.location;
// An overlay that is only an outline has no material behind it, and so no
// tint over it either.
if (hash === '#overlay-clear') {
  document.documentElement.dataset.launcherClear = '';
}
createRoot(document.getElementById('root')!).render(
  hash === '#pill' ? (
    <Pill />
  ) : hash === '#overlay' || hash === '#overlay-clear' ? (
    <OverlayView />
  ) : hash === '#edge-tray' ? (
    <EdgeTrayView />
  ) : (
    <LauncherApp />
  ),
);
