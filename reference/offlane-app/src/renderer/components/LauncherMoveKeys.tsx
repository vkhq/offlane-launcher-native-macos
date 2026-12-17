import {
  MOVE_KEY_SETS,
  type MoveKeySet,
} from 'offlane-core/shared/launcher/moveKeys';
import type {
  LauncherSettingsPatch,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import { moveSetTitle } from '../launcher/keys';
import { Row, Section, Switch } from './settingsParts';
import { LAUNCHER_KEYS } from '../settings/launcher/group';

/** What is said under each set of keys. */
const NOTES: Record<MoveKeySet, string> = {
  ctrlNP: 'Move down and up through the launcher’s rows, as ↓ and ↑ do.',
  ctrlJK:
    'Move down and up as well. While this is on, ⌃K no longer deletes to the end of the line in the launcher’s search field.',
};

/**
 * Settings › Launcher › Keys: the sets of ⌃ keys that move through the
 * rows, each on or off. The arrows and the page keys always work.
 */
export function LauncherMoveKeys({
  state,
  save,
}: {
  state: LauncherSettingsState;
  save: (patch: LauncherSettingsPatch) => void;
}) {
  return (
    <Section
      title={LAUNCHER_KEYS.name}
      anchor={LAUNCHER_KEYS.id}
      detail="⌘/ in the launcher lists every key."
    >
      {MOVE_KEY_SETS.map((set) => (
        <Row key={set} label={moveSetTitle(set)} note={NOTES[set]}>
          <Switch
            label={moveSetTitle(set)}
            checked={state.moveKeys[set]}
            // Only the set changed is sent: the other stays as it is.
            onChange={(on) => save({ moveKeys: { [set]: on } })}
          />
        </Row>
      ))}
    </Section>
  );
}
