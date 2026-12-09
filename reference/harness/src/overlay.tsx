// An overlay's page as Electron loads it (renderer/launcher/index.tsx with
// #overlay or #overlay-clear): OverlayView, told the fixture's `overlay` as
// main tells it, in a window its size. A note's and a list's window has the
// panel's tint (html's background); an outline's and a grid's is clear.
import { createRoot } from 'react-dom/client';

import { OverlayView } from '../../offlane-app/src/renderer/launcher/views/OverlayView';

type Overlay = { content: { kind: string } };
const { overlay, now } = (window as unknown as { __fixture: { overlay: Overlay; now?: number } }).__fixture;
// A lock counts down from the fixture's own time.
if (now !== undefined) Date.now = () => now;
const clear = overlay.content.kind === 'frame' || overlay.content.kind === 'grid';
if (clear) document.documentElement.dataset.launcherClear = '';

(window as unknown as { launcher: unknown }).launcher = {
  onOverlay: (take: (view: Overlay) => void) => {
    take(overlay);
    return () => {};
  },
  overlayPress: () => {},
  overlayInput: () => {},
};

createRoot(document.getElementById('root')!).render(
  <div data-sheet="overlay" className="h-full">
    <OverlayView />
  </div>,
);
