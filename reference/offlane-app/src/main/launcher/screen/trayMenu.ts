// What the menu bar icon's menu lists. No Electron import but its types, so
// unit tests can load it.
import type { MenuItemConstructorOptions } from 'electron';

import type { LauncherMenu } from 'offlane-core/shared/core/launcherApi';
import { writeLeft } from 'offlane-core/shared/launcher/timers';
import type { WorkSessionLine } from 'offlane-core/shared/launcher/workSessions';
import type { JobStatus } from 'offlane-core/shared/types';
import type { TrayState as CoreTrayState } from 'offlane-core/dist/types/src/launcher/menu.js';

import { QUIT_OFFLANE } from '../../quitting';
import {
  canReadFaster,
  canReadSlower,
  type ReadingCommand,
} from '../../../shared/launcher/reading';
import type { RulesMenu } from '../../../shared/rules/sentence';
import {
  endsEarly,
  sessionCountdown,
  sessionMenuDetail,
  sessionToolTip,
  type WorkSessionCommand,
} from '../../../shared/launcher/workSessions';

/** What the menu lists, with what the core is doing in the background
 *  when it runs in its own process. */
export type TrayState = CoreTrayState & Pick<LauncherMenu, 'background'>;

/** The longest file name shown whole. */
const MAX_NAME = 40;

/** Downloads being worked on; those waiting their turn aren't. */
const RUNNING: readonly JobStatus[] = ['probing', 'downloading', 'processing'];

export interface TrayActions {
  openLauncher(): void;
  openDownloads(): void;
  openSettings(): void;
  /** Settings › Background. */
  openBackground(): void;
  cancelTimer(id: string): void;
  pauseClipboard(): void;
  resumeClipboard(): void;
  /** Lets the Mac sleep again. */
  stopAwake(): void;
  /** Puts every microphone back as it was before they were muted. */
  unmuteMics(): void;
  /** Runs one of the session's commands: shows it in the launcher, takes
   *  a break or ends one. */
  workSession(command: WorkSessionCommand): void;
  /** Ends the session; `early` while it has work left, so the person is
   *  asked first. */
  endWorkSession(early: boolean): void;
  /** Pauses or resumes, stops, or changes the speed of what is read
   *  aloud. */
  reading(command: ReadingCommand): void;
  /** Pauses every folder rule, or carries on. */
  pauseRules(paused: boolean): void;
  /** Close Project: puts away what the open project started. */
  closeProject(id: string): void;
  /** Quit Offlane: the core, the app and the launcher, asked first while
   *  work is under way. */
  quit(): void;
}

/** Red, then back to the menu bar's own colour: the menu bar's title takes
 *  these colour codes and draws nothing of them. */
const RED = '\u001b[31m';
const PLAIN = '\u001b[0m';

/** Beside the icon while every microphone is muted: red, so it is seen at a
 *  glance, and words, so VoiceOver says what it means. */
export const MICS_MUTED_SIGN = 'Mic Off';

/**
 * What is beside the menu bar icon: the red sign while the microphones are
 * muted, then the time left of the next timer or a note (`text`), each
 * clear of what is before it. Empty for nothing.
 */
export function trayTitle(text: string, micsMuted: boolean): string {
  const sign = micsMuted ? `${RED}${MICS_MUTED_SIGN}${PLAIN}` : '';
  return [sign, text]
    .filter(Boolean)
    .map((part) => ` ${part}`)
    .join('');
}

/**
 * What is said beside the icon, before the sign: a note while there is
 * one, else the countdown of a work session under way, the time left of
 * the next timer (`timerEnds`) and the next event (`agenda`), in that
 * order. Empty for nothing.
 */
export function trayText(
  {
    said,
    session,
    timerEnds,
    agenda = null,
  }: {
    said: string | null;
    session: WorkSessionLine | null;
    timerEnds: number | null;
    /** The next event and its countdown, as the core words it. */
    agenda?: string | null;
  },
  now: number,
): string {
  if (said !== null) return said;
  return [
    session && sessionCountdown(session, now),
    timerEnds !== null && writeLeft(timerEnds - now),
    agenda,
  ]
    .filter(Boolean)
    .join('  ');
}

/** What the icon says when the pointer rests on it, and to VoiceOver: the
 *  microphones muted, and the work session under way. */
export function trayToolTip(
  productName: string,
  micsMuted: boolean,
  session: WorkSessionLine | null = null,
  now = 0,
): string {
  const parts = [
    micsMuted && 'Microphones Muted',
    session && sessionToolTip(session, now),
  ].filter(Boolean);
  return parts.length === 0
    ? productName
    : `${productName}: ${parts.join(', ')}`;
}

/** A long name loses its middle, so its ending still tells what it is; and
 *  menus take a single & for a shortcut key. */
export function menuName(name: string): string {
  const letters = [...name];
  const half = Math.floor((MAX_NAME - 1) / 2);
  const short =
    letters.length > MAX_NAME
      ? `${letters.slice(0, MAX_NAME - 1 - half).join('')}…${letters.slice(-half).join('')}`
      : name;
  return short.replaceAll('&', '&&');
}

export function trayMenu(
  {
    hotkey,
    downloads,
    runs = [],
    timers,
    clipboard,
    awake,
    micsMuted,
    workSession,
    reading,
    background,
    project,
  }: TrayState,
  actions: TrayActions,
  /** The folder rules at work, or paused; null for none. */
  rules: RulesMenu | null = null,
): MenuItemConstructorOptions[] {
  const running = downloads.filter(({ status }) =>
    RUNNING.includes(status),
  ).length;
  return [
    {
      label: 'Open Launcher',
      click: () => actions.openLauncher(),
      // Only shown: the hotkey is held elsewhere.
      ...(hotkey && { accelerator: hotkey, registerAccelerator: false }),
    },
    { type: 'separator' },
    ...(timers.length === 0
      ? []
      : [
          { type: 'header' as const, label: 'Timers' },
          ...timers.map(({ id, name, ends }) => ({
            label: `${menuName(name)}, ends at ${ends}`,
            submenu: [
              { label: 'Cancel Timer', click: () => actions.cancelTimer(id) },
            ],
          })),
          { type: 'separator' as const },
        ]),
    // While a work session runs: its goal, which shows it in the launcher,
    // what is left of it, and the commands for it. Ending it with work
    // left asks first, which the dots say.
    ...(workSession
      ? [
          { type: 'header' as const, label: 'Work Session' },
          {
            label: menuName(workSession.goal),
            sublabel: sessionMenuDetail(workSession),
            click: () => actions.workSession('view'),
          },
          workSession.onBreak
            ? {
                label: 'End Break',
                click: () => actions.workSession('resume'),
              }
            : {
                label: 'Take a Break',
                click: () => actions.workSession('break'),
              },
          {
            label: endsEarly(workSession)
              ? 'End Work Session…'
              : 'End Work Session',
            click: () => actions.endWorkSession(endsEarly(workSession)),
          },
          { type: 'separator' as const },
        ]
      : []),
    // While a project is open: its name, and Close Project, which puts away
    // what it started.
    ...(project
      ? [
          { type: 'header' as const, label: 'Project' },
          { label: menuName(project.name), enabled: false },
          {
            label: 'Close Project',
            click: () => actions.closeProject(project.id),
          },
          { type: 'separator' as const },
        ]
      : []),
    // While something is read aloud, or paused: its first words and its
    // speed, then Pause or Resume, the speed changed a step either way
    // (each greyed at its end) and Stop.
    ...(reading
      ? [
          { type: 'header' as const, label: 'Reading Aloud' },
          {
            label: menuName(reading.title),
            sublabel: reading.paused
              ? `Paused · ${reading.speedText}`
              : reading.speedText,
            enabled: false,
          },
          {
            label: reading.paused ? 'Resume Reading' : 'Pause Reading',
            click: () => actions.reading('pause'),
          },
          {
            label: 'Read Faster',
            enabled: canReadFaster(reading),
            click: () => actions.reading('faster'),
          },
          {
            label: 'Read Slower',
            enabled: canReadSlower(reading),
            click: () => actions.reading('slower'),
          },
          {
            label: 'Stop Reading',
            click: () => actions.reading('stop'),
          },
          { type: 'separator' as const },
        ]
      : []),
    // While the Mac is kept awake, how, as the core says it ("Staying
    // Awake Until 15:42"), with a way to stop, as a timer has.
    ...(awake
      ? [
          {
            label: menuName(awake),
            submenu: [
              {
                label: 'Stop Staying Awake',
                click: () => actions.stopAwake(),
              },
            ],
          },
          { type: 'separator' as const },
        ]
      : []),
    // While every microphone is muted, which the red sign beside the icon
    // says too, with the way to put them back.
    ...(micsMuted
      ? [
          { type: 'header' as const, label: 'Microphones Muted' },
          {
            label: 'Unmute All Microphones',
            click: () => actions.unmuteMics(),
          },
          { type: 'separator' as const },
        ]
      : []),
    // While a folder rule is at work: its folder and what it is doing,
    // with Pause All Rules; while they are paused, the way to carry on.
    ...(rules
      ? [
          { type: 'header' as const, label: 'Folder Rules' },
          ...rules.lines.map((line) => ({
            label: menuName(line),
            enabled: false,
          })),
          rules.paused
            ? {
                label: 'Resume All Rules',
                click: () => actions.pauseRules(false),
              }
            : {
                label: 'Pause All Rules',
                click: () => actions.pauseRules(true),
              },
          { type: 'separator' as const },
        ]
      : []),
    {
      label: `Downloads: ${running || 'None'} Running`,
      click: () => actions.openDownloads(),
    },
    // What the core is doing in the background, which goes on after the
    // app's windows close: "Background: 2 Jobs", and toolkit and engine downloads,
    // each opening Settings › Background.
    ...[
      ...(background?.jobsLine ? [background.jobsLine] : []),
      ...(background?.downloads ?? []),
    ].map((line) => ({
      label: menuName(line),
      click: () => actions.openBackground(),
    })),
    // The launcher's runs, each shown in the launcher when picked.
    ...runs.map(({ title, detail }) => ({
      label: menuName(title),
      sublabel: detail,
      click: () => actions.openLauncher(),
    })),
    ...(clipboard === 'off'
      ? []
      : [
          clipboard === 'paused'
            ? {
                label: 'Resume Clipboard History',
                click: () => actions.resumeClipboard(),
              }
            : {
                label: 'Pause Clipboard History for 5 Minutes',
                click: () => actions.pauseClipboard(),
              },
        ]),
    { type: 'separator' },
    { label: 'Launcher Settings…', click: () => actions.openSettings() },
    // Last, on its own: it ends all of Offlane, not only the launcher.
    { type: 'separator' },
    { label: QUIT_OFFLANE, click: () => actions.quit() },
  ];
}
