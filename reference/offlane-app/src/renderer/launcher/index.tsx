import { createRoot } from 'react-dom/client';

// Inter, bundled with the app (Fontsource, SIL Open Font License), as in
// History's feed.
import '@fontsource-variable/inter';
import './launcher.css';

import { LauncherApp } from './LauncherApp';
import { Pill } from './Pill';
import { RecordingBar } from './RecordingBar';
import { followScheme } from './scheme';
import { CaptureCardsView } from './views/CaptureCardsView';
import { CapturePinView } from './views/CapturePinView';
import { ScrollPreviewView } from './views/ScrollPreviewView';
import { EdgeTrayView } from './views/EdgeTrayView';
import { OverlayView } from './views/OverlayView';

// The panel and the pill are both drawn by the colour scheme in use.
followScheme();

// The same page draws the pill a hotkey's run shows, each overlay and the
// Top-Edge Tray, in a window of its own (see main/launcher/screen/pill.ts,
// overlayWindow.ts and edgeTrayWindow.ts).
const { hash } = window.location;
// An overlay that is only an outline has no material behind it, and so no
// tint over it either; nor have the capture cards, which draw their own.
if (hash === '#overlay-clear' || hash === '#capture-cards') {
  document.documentElement.dataset.launcherClear = '';
}
createRoot(document.getElementById('root')!).render(
  hash === '#pill' ? (
    <Pill />
  ) : hash === '#overlay' || hash === '#overlay-clear' ? (
    <OverlayView />
  ) : hash === '#edge-tray' ? (
    <EdgeTrayView />
  ) : hash === '#capture-cards' ? (
    <CaptureCardsView />
  ) : hash === '#capture-pin' ? (
    <CapturePinView />
  ) : hash === '#capture-preview' ? (
    <ScrollPreviewView />
  ) : hash === '#recording-bar' ? (
    <RecordingBar />
  ) : (
    <LauncherApp />
  ),
);
