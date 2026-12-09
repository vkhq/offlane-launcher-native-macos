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
      cb: (request: import('../shared/usage').PageRequest) => void,
    ) => () => void;
  };
  /** Whether Offlane's core is away; the main window's page only. */
  coreState?: {
    onAway: (
      cb: (away: import('../shared/coreState').CoreAway) => void,
    ) => () => void;
  };
  downloader: import('offlane-core/shared/types').DownloaderApi;
  /** Copying, dragging out and trashing what was made. */
  results: import('offlane-core/shared/results').ResultsApi;
  toolkits: import('offlane-core/shared/toolkits').ToolkitsApi;
  externalTools: import('offlane-core/shared/externalTools').ExternalToolsApi;
  storage: import('offlane-core/shared/storage').StorageApi;
  tools: import('offlane-core/shared/tools').ToolsApi;
  sessions: import('offlane-core/shared/types').SessionsApi;
  media: import('offlane-core/shared/types').MediaApi;
  /** Files a tool page is given that main reads for it: a paste's, a
   *  dropped folder's. */
  pageInput: import('offlane-core/shared/pageInput').PageInputApi;
  /** PDFs a page works on, by token and then by id; never a path. */
  pdf: import('offlane-core/shared/pdf/types').PdfApi;
  /** The launcher panel's bridge (src/preload/launcher.ts); only the
   *  launcher page has it. */
  launcher: import('../preload/launcher').LauncherApi;
  /** Settings › Launcher, in the main window; macOS only. */
  launcherSettings?: import('offlane-core/shared/launcher/types').LauncherSettingsApi;
  /** Settings › Launcher's apps that stay open as their last window
   *  closes; macOS only. */
  lastWindowApps?: import('../shared/launcher/macSwitches').LastWindowAppsApi;
  /** The Activity Board's readings, and opening its window; macOS only. */
  activityBoard?: import('../shared/launcher/activityBoard').ActivityBoardApi;
  /** Disk Tidy's scans and moves to the Trash, and opening its window;
   *  macOS only. */
  diskTidy?: import('../shared/launcher/diskTidy').DiskTidyApi;
  /** Settings › Launcher › Work Sessions: the lists saved and the time
   *  kept; macOS only. */
  workSessions?: import('../shared/launcher/workSessions').WorkSessionsApi;
  /** Settings › Launcher › Speak to Type: what was said, and how much;
   *  macOS only. */
  speakHistory?: import('../shared/launcher/speakHistory').SpeakHistoryApi;
  /** Settings › Keys and Names: the launcher's short names and hotkeys;
   *  macOS only. */
  launcherKeys?: import('../shared/launcher/keysPage').KeysApi;
  /** Settings › Launcher's choice of launcher, Classic or Native; macOS
   *  only. */
  launcherKind?: import('../shared/launcherKind').LauncherKindApi;
  /** Settings › Launcher's colour schemes; macOS only. */
  launcherSchemes?: import('../shared/launcher/schemeList').SchemesApi;
  /** What each tool was last run with, to start a new page from. */
  toolSettings: import('offlane-core/shared/toolSettings').ToolSettingsApi;
  /** Saved signatures, to sign PDFs with. */
  signatures: import('offlane-core/shared/pdf/signatures').SignaturesApi;
  /** Settings › Connected Apps: the AI apps let use Offlane. */
  connectedApps: import('../shared/connectedApps').ConnectedAppsApi;
  /** Settings › Background: Offlane's background part. */
  background: import('../shared/background').BackgroundApi;
  /** Settings › Tweaks: the switches that change how the Mac behaves. */
  tweaks: import('../shared/tweaks').TweaksApi;
  /** Settings › Support: Send Diagnostics and Send Feedback. */
  support: import('../shared/support').SupportApi;
  /** The Recordings Library: its list, a take kept, and the edits. */
  recordings: import('../shared/recordings').RecordingsApi;
  /** Record Meeting: its window, the meeting and its transcript. */
  meetings: import('../shared/meetings').MeetingsApi;
  /** Sharing anonymous usage data: the person's answer, what was sent, and
   *  reporting what the window saw. */
  usage: import('../shared/usage').UsageApi;
  /** The person's Offlane account: how it stands, signing in and out. */
  account: import('../shared/account').AccountApi;
  /** What tools' pages are told of this Mac: languages and reasons. */
  mac: import('offlane-core/shared/helper/reasons').MacApi;
  /** The engines each tool offers, for its Engine option. */
  engines: import('offlane-core/shared/engines').EnginesApi;
  /** Downloading engines: the sheet, their progress, Settings › Engines. */
  engineDownloads: import('offlane-core/shared/engineDownloads').EngineDownloadsApi;
  /** What can be done with files given to Home or History, as the
   *  launcher offers it; macOS only. */
  windowActions?: import('offlane-core/shared/launcher/window').WindowActionsApi;
}
