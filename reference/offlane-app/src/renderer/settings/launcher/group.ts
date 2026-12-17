import type { SearchGroup, SearchSection } from '../search';

// Settings › Launcher as a search sees it: its own module, without the page,
// so what a search finds can be checked without drawing Settings. Each
// section here is a heading the page draws, which uses its name and id.

/** The Settings group for the launcher. */
export const LAUNCHER_GROUP = 'launcher';

/** A section of Launcher, drawn by the part named `needs` where it is given. */
const section = (
  id: string,
  name: string,
  words: string,
  needs?: keyof Window & string,
): SearchSection => ({ id: `launcher-${id}`, name, words, needs });

export const LAUNCHER_MAIN = section(
  'main',
  'Launcher',
  'hotkey shortcut enable launcher classic native show on display pointer front window menu bar icon notify when done open at login startup login items search anywhere',
);
export const LAUNCHER_SCHEMES = section(
  'schemes',
  'Colour Schemes',
  'colour color scheme appearance theme light dark',
  'launcherSchemes',
);
export const LAUNCHER_ALIASES = section(
  'aliases',
  'Aliases and Hotkeys',
  'alias keys and names short names',
);
export const LAUNCHER_PINS = section(
  'pins',
  'Pinned and Hidden',
  'pin pinned hide hidden',
);
export const LAUNCHER_PANEL = section(
  'panel',
  'Panel',
  'interface size slim start keyboard on open escape key return to main search site icons',
);
export const LAUNCHER_SEARCH = section('search', 'Search', 'matching');
export const LAUNCHER_FALLBACKS = section(
  'fallbacks',
  'When Nothing Else Matches',
  'fallback rows listed after every search',
);
export const LAUNCHER_FILES_RESULTS = section(
  'files-results',
  'Files and Results',
  'decimal separator return on a file save results time to confirm just now',
);
export const LAUNCHER_CAPTURES = section(
  'captures',
  'Captures',
  'capture area window screen screenshot wait before capturing window shadow',
  'captureOptions',
);
export const LAUNCHER_KEYS = section('keys', 'Keys', 'move every key');
export const LAUNCHER_GAUGES = section(
  'gauges',
  'Menu Bar Gauges',
  'gauge processor cpu memory',
);
export const LAUNCHER_ACTIVITY = section(
  'activity',
  'Activity Board',
  'graphs processor memory energy disk network keep a day of history',
);
export const LAUNCHER_ALERTS = section(
  'alerts',
  'System Alerts',
  'alert notification',
);
export const LAUNCHER_WINDOWS = section(
  'windows',
  'Window Layouts',
  'gap between windows screen edges',
);
export const LAUNCHER_FINDER = section(
  'finder',
  'Finder',
  'use finder selection install apps from disk images dmg',
);
export const LAUNCHER_FILE_SEARCH = section(
  'file-search',
  'File Search',
  'index full disk access home folder other folders look again delete index',
  'fileSearch',
);
export const LAUNCHER_APPS = section(
  'apps',
  'Apps and Notifications',
  'apps that stay open dismiss all notifications',
);
export const LAUNCHER_WORK = section(
  'work',
  'Work Sessions',
  'start work session time kept lists',
  'workSessions',
);
export const LAUNCHER_BREAKS = section(
  'breaks',
  'Break Nudges',
  'nudge me to take a break nudge after later waits',
  'breakNudges',
);
export const LAUNCHER_AGENDA = section(
  'agenda',
  'Agenda',
  'calendar next event notify me before each event',
  'agenda',
);
export const LAUNCHER_PROJECTS = section(
  'projects',
  'Save as Project',
  'project browsers open tabs',
  'projects',
);
export const LAUNCHER_NOTES = section(
  'notes',
  'Notes Folder',
  'add to today’s note name of the day’s note',
  'notesFolder',
);
export const LAUNCHER_RECORDINGS = section(
  'recordings',
  'Search Recordings',
  'search what was said transcribe transcript',
  'recordingSearch',
);
export const LAUNCHER_DISK_TIDY = section(
  'disk-tidy',
  'Disk Tidy',
  'space caches old downloads copies unused apps removed apps trash',
  'diskTidy',
);

/** Names Save Results, for a link that opens Launcher there: the line by
 *  a Run button that says where its results will be saved. */
export const SAVE_RESULTS_SECTION = 'save-results';

/** Names Speak to Type's section, for a search that opens Launcher there. */
export const SPEAK_TO_TYPE_SECTION = 'speak-to-type';

/**
 * Speak to Type, found by its name, its switch, its key, microphone and
 * engine rows and the rest of its section, and by the words people use for
 * talking instead of typing.
 */
export const SPEAK_TO_TYPE_SEARCH: SearchSection = {
  id: SPEAK_TO_TYPE_SECTION,
  name: 'Speak to Type',
  words:
    'speak to type enable speak to type speech dictation dictate dictating voice type by voice talk key hold to talk microphone mic engine automatic whisper what writes the words words spoken play sounds keep history',
  needs: 'speakHistory',
};

export const LAUNCHER_CLIPBOARD = section(
  'clipboard',
  'Clipboard History',
  'keep clipboard history copy paste keep items for excluded apps',
);
export const LAUNCHER_SCRIPTS = section(
  'scripts',
  'Script Commands',
  'scripts folder',
);
export const LAUNCHER_PERMISSIONS = section(
  'permissions',
  'Permissions',
  'accessibility automation allow open system settings',
);
export const LAUNCHER_LEARNING = section(
  'learning',
  'Learning',
  'reset learning ranking calculator history',
);

/** Settings › Launcher as a search sees it, its sections in page order. */
export const LAUNCHER_SEARCH_GROUP: SearchGroup = {
  name: 'Launcher',
  sections: [
    LAUNCHER_MAIN,
    LAUNCHER_SCHEMES,
    LAUNCHER_ALIASES,
    LAUNCHER_PINS,
    LAUNCHER_PANEL,
    LAUNCHER_SEARCH,
    LAUNCHER_FALLBACKS,
    LAUNCHER_FILES_RESULTS,
    LAUNCHER_CAPTURES,
    LAUNCHER_KEYS,
    LAUNCHER_GAUGES,
    LAUNCHER_ACTIVITY,
    LAUNCHER_ALERTS,
    LAUNCHER_WINDOWS,
    LAUNCHER_FINDER,
    LAUNCHER_FILE_SEARCH,
    LAUNCHER_APPS,
    LAUNCHER_WORK,
    LAUNCHER_BREAKS,
    LAUNCHER_AGENDA,
    LAUNCHER_PROJECTS,
    LAUNCHER_NOTES,
    LAUNCHER_RECORDINGS,
    LAUNCHER_DISK_TIDY,
    SPEAK_TO_TYPE_SEARCH,
    LAUNCHER_CLIPBOARD,
    LAUNCHER_SCRIPTS,
    LAUNCHER_PERMISSIONS,
    LAUNCHER_LEARNING,
  ],
};
