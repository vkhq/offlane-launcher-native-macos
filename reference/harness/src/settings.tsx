// Settings › Launcher as the main window's Settings shows it: in the
// modal's content column (components/SettingsModal.tsx), whose classes are
// copied here, over the modal's canvas.
import './stub';

import { createRoot } from 'react-dom/client';

import { LauncherSettings } from '../../offlane-app/src/renderer/components/LauncherSettings';

createRoot(document.getElementById('root')!).render(
  <div className="h-screen bg-canvas text-ink">
    <div
      id="settings-pane"
      className="flex h-full min-w-0 flex-1 flex-col gap-6 overflow-y-auto px-6 pt-5 pb-8"
    >
      <LauncherSettings />
    </div>
  </div>,
);
