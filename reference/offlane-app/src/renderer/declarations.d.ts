declare module '*.css';

declare module '*.jpg' {
  const url: string;
  export default url;
}

declare module '*.webp' {
  const url: string;
  export default url;
}

/** A context menu line: an item, or null for a divider. */
type MenuLine = { id: string; label: string; enabled?: boolean } | null;

/** What the preload script exposes to the page. */
interface Window {
  app: {
    /** Whether macOS's translucent sidebar material is behind the window. */
    vibrancy: boolean;
    quit: () => void;
    /** The full name of the person signed in to this computer. */
    userName: () => Promise<string>;
    /** This app's version, from package.json. */
    version: () => Promise<string>;
    /** Says whether a tool's canvas is on screen: while one is, Cmd +, −
     *  and 0 zoom it rather than the whole app. */
    setCanvasShown: (shown: boolean) => void;
    /** Shows a native menu at the pointer; resolves to the chosen id. */
    contextMenu: (lines: MenuLine[]) => Promise<string | null>;
    /** Opens pages picked in the launcher (`path`): a tool in a new tab,
     *  History, Settings' modal. Returns an unsubscribe. */
    onOpen: (
      cb: (request: import('../shared/launcher/types').OpenRequest) => void,
    ) => () => void;
  };
  downloader: import('../shared/types').DownloaderApi;
  /** Copying, dragging out and trashing what was made. */
  results: import('../shared/results').ResultsApi;
  toolkits: import('../shared/toolkits').ToolkitsApi;
  externalTools: import('../shared/externalTools').ExternalToolsApi;
  storage: import('../shared/storage').StorageApi;
  tools: import('../shared/tools').ToolsApi;
  sessions: import('../shared/types').SessionsApi;
  media: import('../shared/types').MediaApi;
  /** Files a tool page is given that main reads for it: a paste's, a
   *  dropped folder's. */
  pageInput: import('../shared/pageInput').PageInputApi;
  /** PDFs a page works on, by token and then by id; never a path. */
  pdf: import('../shared/pdf/types').PdfApi;
  /** The launcher panel's bridge (src/preload/launcher.ts); only the
   *  launcher page has it. */
  launcher: import('../preload/launcher').LauncherApi;
  /** Settings › Launcher, in the main window; macOS only. */
  launcherSettings?: import('../shared/launcher/types').LauncherSettingsApi;
  /** What each tool was last run with, to start a new page from. */
  toolSettings: import('../shared/toolSettings').ToolSettingsApi;
  /** Saved signatures, to sign PDFs with. */
  signatures: import('../shared/pdf/signatures').SignaturesApi;
  /** What tools' pages are told of this Mac: languages and reasons. */
  mac: import('../shared/helper/reasons').MacApi;
  /** The engines each tool offers, for its Engine option. */
  engines: import('../shared/engines').EnginesApi;
  /** Downloading engines: the sheet, their progress, Settings › Engines. */
  engineDownloads: import('../shared/engineDownloads').EngineDownloadsApi;
  /** What can be done with files given to Home or History, as the
   *  launcher offers it; macOS only. */
  windowActions?: import('../shared/launcher/window').WindowActionsApi;
}
