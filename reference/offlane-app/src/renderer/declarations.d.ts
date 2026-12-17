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
  sessions: import('../shared/sessions').SessionsApi;
  media: import('offlane-core/shared/types').MediaApi;
  /** Cut Silences: what would be cut of the file its page shows. */
  silences: import('../shared/silences').SilencesApi;
  /** Every tool's page: where its results will be saved, said by its Run
   *  button before it runs. */
  savesTo: import('../shared/savesTo').SavesToApi;
  /** Cut by Words: the words of the file its page shows. */
  cutWords: import('../shared/cutWords').CutWordsApi;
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
  /** Settings › Launcher › File Search: the file index's folders, Look
   *  Again and Delete Index; macOS only. */
  fileSearch?: import('../shared/launcher/fileSearch').FileSearchApi;
  /** The Activity Board's readings, and opening its window; macOS only. */
  activityBoard?: import('../shared/launcher/activityBoard').ActivityBoardApi;
  /** Disk Tidy's scans and moves to the Trash, and opening its window;
   *  macOS only. */
  diskTidy?: import('../shared/launcher/diskTidy').DiskTidyApi;
  /** Settings › Launcher › Work Sessions: the lists saved and the time
   *  kept; macOS only. */
  workSessions?: import('../shared/launcher/workSessions').WorkSessionsApi;
  /** Settings › Launcher › Captures: the wait before a capture, and a
   *  window's shadow; macOS only. */
  captureOptions?: import('../shared/capture/cardScreen').CaptureOptionsApi;
  /** Settings › Launcher › Notes Folder: the folder notes are added to,
   *  and the name of the day's note; macOS only. */
  notesFolder?: import('../shared/notesFolder').NotesFolderApi;
  /** The Offlane folder, asked for on first start and from Home; macOS
   *  only. */
  offlaneFolder?: import('../shared/offlaneFolder').OfflaneFolderApi;
  /** Settings › Launcher › Break Nudges: whether a nudge comes after a
   *  stretch of work, and when; macOS only. */
  breakNudges?: import('../shared/breakNudges').BreakNudgesApi;
  /** Settings › Launcher › Agenda: the notification before an event, the
   *  menu bar line, the calendars read; macOS only. */
  agenda?: import('../shared/agenda').AgendaApi;
  /** The Today page: the day's events, reminders and free time; macOS
   *  only. */
  today?: import('../shared/today').TodayApi;
  /** Settings › Launcher › Save as Project: the browsers whose tabs it may
   *  read; macOS only. */
  projects?: import('../shared/projects').ProjectsApi;
  /** Search Recordings: its switches, and recordings left out of it;
   *  macOS only. */
  recordingSearch?: import('../shared/recordingSearch').RecordingSearchApi;
  /** Make Notes: notes from a recording, its switch, and the reminder
   *  before the first meeting is recorded; macOS only. */
  meetingNotes?: import('../shared/meetingNotes').MeetingNotesApi;
  /** Settings › Launcher › Speak to Type: what was said, and how much;
   *  macOS only. */
  speakHistory?: import('../shared/launcher/speakHistory').SpeakHistoryApi;
  /** Settings › Launcher › Speak to Type: the microphones it can hear;
   *  macOS only. */
  speakToType?: import('../shared/launcher/speakSettings').SpeakToTypeApi;
  /** Read Aloud, for a run's text result; macOS only. */
  readAloud?: import('../shared/launcher/reading').ReadAloudApi;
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
  /** Record Screen: the sound chosen, a start, and how a recording stands;
   *  only the main window's page has it. */
  recordScreen: import('../shared/recordScreen').RecordScreenApi;
  /** Recipes: the list, the editor, and Save as Recipe. */
  recipes: import('../shared/recipes/ipc').RecipesApi;
  /** Folder rules, on the Recipes page's Folder Rules tab. */
  rules: import('../shared/rules/ipc').RulesApi;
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
