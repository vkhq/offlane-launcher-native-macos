import type {
  LauncherSettingsApi,
  LauncherSettingsPatch,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import type { SwitchStatus } from 'offlane-core/shared/launcher/lastWindow';
import {
  DISMISS_NOTE,
  keepNote,
  LAST_WINDOW_NOTE,
  switchNote,
} from '../../shared/launcher/macSwitches';
import { Select } from './LauncherSettings';
import { Row, softButton, Section, Switch } from './settingsParts';

/**
 * Settings › Launcher › Tweaks: switches that change how the whole Mac
 * behaves, each off until the person turns it on. Close Last Window Quits
 * has the apps that stay open; Dismiss All Notifications only lets the
 * launcher's command of that name work. Each row says what it is waiting
 * for, or why it can't work on this Mac, as the core says it stands.
 */
export function LauncherMacSwitches({
  api,
  state,
  save,
  onState,
  onError,
}: {
  api: LauncherSettingsApi;
  state: LauncherSettingsState;
  save: (patch: LauncherSettingsPatch) => void;
  onState: (state: LauncherSettingsState) => void;
  onError: (failure: unknown) => void;
}) {
  const apps = window.lastWindowApps;
  const keep = state.lastWindowKeep;
  return (
    <Section title="Tweaks">
      <SwitchRow
        api={api}
        title="Close Last Window Quits"
        label="Close last window quits"
        status={state.lastWindowQuits}
        plain={LAST_WINDOW_NOTE}
        checked={state.closeLastWindowQuits}
        onChange={(closeLastWindowQuits) => save({ closeLastWindowQuits })}
        onError={onError}
      />
      {apps && (
        <Row label="Apps That Stay Open" note={keepNote(keep)}>
          {keep.length > 0 && (
            <Select
              label="Remove an app that stays open"
              value=""
              placeholder="Remove"
              options={keep.map(({ bundleId, name }) => ({
                value: bundleId,
                label: name,
              }))}
              onChange={(bundleId) =>
                apps.remove(bundleId).then(onState, onError)
              }
            />
          )}
          <button
            type="button"
            onClick={() => apps.add().then(onState, onError)}
            className={softButton}
          >
            Add App…
          </button>
        </Row>
      )}
      <SwitchRow
        api={api}
        title="Dismiss All Notifications"
        label="Dismiss all notifications"
        status={state.notificationDismissal}
        plain={DISMISS_NOTE}
        checked={state.dismissNotifications}
        onChange={(dismissNotifications) => save({ dismissNotifications })}
        onError={onError}
      />
    </Section>
  );
}

/** One switch, with what it says of how it stands, and Open System
 *  Settings while it waits for Accessibility. */
function SwitchRow({
  api,
  title,
  label,
  status,
  plain,
  checked,
  onChange,
  onError,
}: {
  api: LauncherSettingsApi;
  title: string;
  /** The switch's own name, as the other switches' are written. */
  label: string;
  status: SwitchStatus;
  plain: string;
  checked: boolean;
  onChange: (on: boolean) => void;
  onError: (failure: unknown) => void;
}) {
  const note = switchNote(status, plain);
  return (
    <Row
      label={title}
      note={
        note.wrong ? (
          <span className="text-red-600">{note.text}</span>
        ) : (
          note.text
        )
      }
    >
      {note.allow && (
        <button
          type="button"
          onClick={() => api.requestPermission('accessibility').catch(onError)}
          className={softButton}
        >
          Open System Settings
        </button>
      )}
      <Switch label={label} checked={checked} onChange={onChange} />
    </Row>
  );
}
