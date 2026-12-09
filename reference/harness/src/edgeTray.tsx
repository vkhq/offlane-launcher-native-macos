// The Top-Edge Tray's page as Electron loads it: EdgeTrayView, told the
// fixture's `edgeTray` (its rows, as main makes them) as main tells it, in a
// window its size, with the panel's tint (html's background).
import { createRoot } from 'react-dom/client';

import { EdgeTrayView } from '../../offlane-app/src/renderer/launcher/views/EdgeTrayView';

type Tray = { rows: unknown[]; keys: boolean };
const { edgeTray } = (window as unknown as { __fixture: { edgeTray: Tray } }).__fixture;

(window as unknown as { launcher: unknown }).launcher = {
  onEdgeTray: (take: (view: Tray) => void) => {
    take(edgeTray);
    return () => {};
  },
  edgeTrayAct: () => {},
  edgeTrayDrop: () => {},
};

createRoot(document.getElementById('root')!).render(
  <div data-sheet="edge-tray" className="h-full">
    <EdgeTrayView />
  </div>,
);
