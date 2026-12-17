import {
  ALERTS,
  type AlertId,
  BATTERY_LOW,
  CPU_BUSY,
  CPU_FOR_MS,
  DISK_LOW,
} from 'offlane-core/shared/system/alerts';
import {
  GAUGE_NAMES,
  GAUGES,
  type GaugeId,
} from 'offlane-core/shared/system/gauges';
import type {
  LauncherSettingsPatch,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import { withGauge } from '../../shared/launcher/gauges';
import { Row, Section, softButton, Switch } from './settingsParts';
import {
  LAUNCHER_ACTIVITY,
  LAUNCHER_ALERTS,
  LAUNCHER_GAUGES,
} from '../settings/launcher/group';

/** What is said under each gauge. */
const GAUGE_NOTES: Record<GaugeId, string> = {
  cpu: 'How busy the processor is. Its menu lists the apps using it most.',
  memory:
    'How much memory is in use. Its menu lists the apps holding the most.',
  battery:
    'The time left on battery, or the charge while plugged in. Its menu lists the apps using the most energy.',
  network:
    'What comes down and goes up each second. Its menu lists the apps moving the most, this Mac’s addresses and Test Connection. Opening it asks a service that keeps no log for your public address, and only then.',
};

const ALERT_TITLES: Record<AlertId, string> = {
  disk: 'Disk Nearly Full',
  battery: 'Battery Low',
  cpu: 'CPU Busy',
};

const ALERT_NOTES: Record<AlertId, string> = {
  disk: `When less than ${DISK_LOW / 1e9} GB is free on the startup disk.`,
  battery: `When the battery is under ${BATTERY_LOW}% and the Mac isn’t plugged in.`,
  cpu: `When the processor is over ${Math.round(CPU_BUSY * 100)}% busy for ${CPU_FOR_MS / 60_000} minutes.`,
};

/**
 * Settings › Launcher › Menu Bar Gauges, the Activity Board and System
 * Alerts: which gauges show in the menu bar, of those this Mac can show,
 * whether the board keeps a day of history, and which alerts are said. The
 * core keeps all three and does the measuring.
 */
export function LauncherGauges({
  state,
  save,
}: {
  state: LauncherSettingsState;
  save: (patch: LauncherSettingsPatch) => void;
}) {
  const available = GAUGES.filter((id) => state.gaugesAvailable.includes(id));
  return (
    <>
      <Section
        title={LAUNCHER_GAUGES.name}
        anchor={LAUNCHER_GAUGES.id}
        detail="Each shows beside Offlane’s icon while the launcher is on."
      >
        {available.length === 0 ? (
          <Row
            label="Not Available"
            note="This Mac can’t show the gauges: the part of Offlane that reads them didn’t load."
          />
        ) : (
          available.map((id) => (
            <Row key={id} label={GAUGE_NAMES[id]} note={GAUGE_NOTES[id]}>
              <Switch
                label={`Show ${GAUGE_NAMES[id]} in the menu bar`}
                checked={state.menuBarGauges.includes(id)}
                onChange={(on) =>
                  save({
                    menuBarGauges: withGauge(state.menuBarGauges, id, on),
                  })
                }
              />
            </Row>
          ))
        )}
      </Section>
      <Section
        title={LAUNCHER_ACTIVITY.name}
        anchor={LAUNCHER_ACTIVITY.id}
        detail="Graphs of the processor, memory, energy, disk and network, while the launcher is on."
      >
        <Row label="Open Activity Board" note="A gauge’s menu opens it too.">
          <button
            type="button"
            disabled={!window.activityBoard}
            onClick={() => void window.activityBoard?.open().catch(() => {})}
            className={softButton}
          >
            Open
          </button>
        </Row>
        <Row
          label="Keep a Day of History"
          note="A reading each minute for the last 24 hours, kept in memory alone and gone when Offlane’s background part stops."
        >
          <Switch
            label="Keep a day of history"
            checked={state.activityHistory}
            onChange={(on) => save({ activityHistory: on })}
          />
        </Row>
      </Section>
      <Section
        title={LAUNCHER_ALERTS.name}
        anchor={LAUNCHER_ALERTS.id}
        detail="A notification as it starts, and not again until it clears."
      >
        {ALERTS.map((id) => (
          <Row key={id} label={ALERT_TITLES[id]} note={ALERT_NOTES[id]}>
            <Switch
              label={ALERT_TITLES[id]}
              checked={state.systemAlerts[id]}
              // Only the alert changed is sent: the others stay as they are.
              onChange={(on) => save({ systemAlerts: { [id]: on } })}
            />
          </Row>
        ))}
      </Section>
    </>
  );
}
