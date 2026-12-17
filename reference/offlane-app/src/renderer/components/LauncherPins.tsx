import type {
  LauncherSettingsApi,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import { pinWords } from '../../shared/launcher/pinWords';
import { Row, Section, softButton } from './settingsParts';
import { LAUNCHER_PINS } from '../settings/launcher/group';

/**
 * Settings › Launcher › Pinned and Hidden: what is kept at the top of the
 * launcher, and what it no longer lists; each can be let go of here, a
 * hidden one brought back and a disabled command turned back on.
 */
export function LauncherPins({
  api,
  state,
  onState,
  onError,
}: {
  api: LauncherSettingsApi;
  state: LauncherSettingsState;
  onState: (state: LauncherSettingsState) => void;
  onError: (failure: unknown) => void;
}) {
  return (
    <Section title={LAUNCHER_PINS.name} anchor={LAUNCHER_PINS.id}>
      {state.pins.length === 0 ? (
        <Row
          label="None Yet"
          note="In the launcher, press ⌘K on an app, tool, command or an action for files to pin it to the top, to hide it, or to disable a command."
        />
      ) : (
        state.pins.map((row) => {
          const { note, button } = pinWords(row);
          return (
            <Row key={row.id} label={row.title} note={note}>
              <button
                type="button"
                aria-label={`${button} ${row.title}`}
                onClick={() => api.removePin(row.id).then(onState, onError)}
                className={softButton}
              >
                {button}
              </button>
            </Row>
          );
        })
      )}
    </Section>
  );
}
