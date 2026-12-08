import { createRoot } from 'react-dom/client';

// Inter, bundled with the app (Fontsource, SIL Open Font License), as in
// History's feed.
import '@fontsource-variable/inter';
import './launcher.css';

import { LauncherApp } from './LauncherApp';
import { Pill } from './Pill';
import { followScheme } from './scheme';

// The panel and the pill are both drawn by the colour scheme in use.
followScheme();

// The same page draws the pill a hotkey's run shows, in a window of its own
// (see main/launcher/pill.ts).
createRoot(document.getElementById('root')!).render(
  window.location.hash === '#pill' ? <Pill /> : <LauncherApp />,
);
