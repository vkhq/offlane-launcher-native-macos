// The launcher page as Electron loads it (renderer/launcher/index.tsx), with
// the stub in place of the preload. The pill's window is left out (tools).
import './stub';

import { createRoot } from 'react-dom/client';

import { LauncherApp } from '../../offlane-app/src/renderer/launcher/LauncherApp';

createRoot(document.getElementById('root')!).render(<LauncherApp />);
