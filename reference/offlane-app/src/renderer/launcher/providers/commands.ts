import {
  APP_COMMANDS,
  ITEM_ACTIONS,
} from 'offlane-core/shared/launcher/commands';
import { isSystemCommand } from 'offlane-core/shared/launcher/systemCommands';
import type { LauncherItem } from 'offlane-core/shared/launcher/types';
import { CAPTURES_COMMAND } from '../../../shared/capture/keptList';

// Offlane's app commands, as launcher items. The list itself is shared
// (offlane-core/shared/launcher/commands.ts), so main knows exactly which ids it may run.
// How each looks is in rowArt.ts.

/** The command ⌘, runs, which isn't listed. */
export const launcherSettingsItem: LauncherItem = {
  id: 'command:launcher-settings',
  source: 'command',
  title: 'Launcher Settings',
  actions: [...ITEM_ACTIONS.command],
};

/** The app's own commands, which main answers rather than the core: only
 *  this panel lists them, and they can only be run. */
const appCommandItems: LauncherItem[] = [
  {
    id: CAPTURES_COMMAND.id,
    source: 'command',
    title: CAPTURES_COMMAND.title,
    subtitle: 'Offlane',
    keywords: [...CAPTURES_COMMAND.keywords],
    actions: ['run'],
  },
];

/** The app commands, ranked alongside the tools. */
export const commandItems: LauncherItem[] = [
  ...APP_COMMANDS.filter((command) => !('unlisted' in command)).map(
    (command): LauncherItem => ({
      id: command.id,
      source: 'command',
      title: command.title,
      subtitle: isSystemCommand(command.id) ? 'System' : 'Offlane',
      keywords: [...command.keywords],
      actions: [...ITEM_ACTIONS.command],
      ...('confirm' in command && { confirm: command.confirm }),
    }),
  ),
  ...appCommandItems,
];
