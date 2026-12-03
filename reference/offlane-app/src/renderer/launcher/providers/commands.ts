import { APP_COMMANDS, ITEM_ACTIONS } from '../../../shared/launcher/commands';
import { isSystemCommand } from '../../../shared/launcher/systemCommands';
import type { LauncherItem } from '../../../shared/launcher/types';

// Offlane's app commands, as launcher items. The list itself is shared
// (shared/launcher/commands.ts), so main knows exactly which ids it may run.
// How each looks is in rowArt.ts.

/** The command ⌘, runs, which isn't listed. */
export const launcherSettingsItem: LauncherItem = {
  id: 'command:launcher-settings',
  source: 'command',
  title: 'Launcher Settings',
  actions: [...ITEM_ACTIONS.command],
};

/** The app commands, ranked alongside the tools. */
export const commandItems: LauncherItem[] = APP_COMMANDS.filter(
  (command) => !('unlisted' in command),
).map((command) => ({
  id: command.id,
  source: 'command',
  title: command.title,
  subtitle: isSystemCommand(command.id) ? 'System' : 'Offlane',
  keywords: [...command.keywords],
  actions: [...ITEM_ACTIONS.command],
  ...('confirm' in command && { confirm: command.confirm }),
}));
