import { useCallback, useEffect, useState } from 'react';

import {
  type AgendaCalendars,
  type AlertChange,
  type AlertsState,
  calendarAccessRow,
  isChosen,
  MINUTE_CHOICES,
  toggleCalendar,
} from '../../shared/agenda';
import { Select } from './LauncherSettings';
import { Row, Section, softButton, Switch } from './settingsParts';
import { LAUNCHER_AGENDA } from '../settings/launcher/group';

const errorText = (error: unknown) =>
  error instanceof Error ? error.message : String(error);

/**
 * Settings › Launcher › Agenda: a notification before each event and how
 * many minutes before, the next event's countdown in the menu bar, each
 * off until turned on; Calendar's permission, which macOS is asked for
 * only when Allow Calendar is pressed; and which calendars are read. The
 * core keeps them, reads the calendars and shows the notification. Shown
 * only where `window.agenda` exists.
 */
export function LauncherAgenda() {
  const api = window.agenda;
  const [alerts, setAlerts] = useState<AlertsState | null>(null);
  const [calendars, setCalendars] = useState<AgendaCalendars | null>(null);
  const [error, setError] = useState('');

  const failed = (failure: unknown) => setError(errorText(failure));

  /** Reads both again: back from System Settings, Calendar may be
   *  allowed now. Neither asks macOS. */
  const load = useCallback(
    (gone: () => boolean = () => false) => {
      if (!api) return;
      api.alerts().then(
        (fresh) => {
          if (!gone()) setAlerts(fresh);
        },
        (failure: unknown) => {
          if (!gone()) setError(errorText(failure));
        },
      );
      api.calendars().then(
        (fresh) => {
          if (!gone()) setCalendars(fresh);
        },
        (failure: unknown) => {
          if (!gone()) setError(errorText(failure));
        },
      );
    },
    [api],
  );

  useEffect(() => {
    let gone = false;
    const again = () => load(() => gone);
    again();
    window.addEventListener('focus', again);
    return () => {
      gone = true;
      window.removeEventListener('focus', again);
    };
  }, [load]);

  if (!api || !alerts) return null;

  const save = (change: AlertChange) => {
    setError('');
    api.setAlerts(change).then(setAlerts, failed);
  };

  const allow = () => {
    setError('');
    api.allow().then(() => load(), failed);
  };

  const openSettings = () => {
    setError('');
    api.openSettings('calendars').catch(failed);
  };

  const choose = (id: string, on: boolean) => {
    if (!calendars) return;
    setError('');
    const next = toggleCalendar(calendars.calendars, calendars.chosen, id, on);
    api
      .choose(next)
      .then(({ chosen }) => setCalendars({ ...calendars, chosen }), failed);
  };

  const access = calendars?.access ?? alerts.access;
  const permission = calendarAccessRow(access);
  const { on, minutes, menuBar } = alerts.settings;
  const listed = access === 'allowed' ? (calendars?.calendars ?? []) : [];

  return (
    <Section
      title={LAUNCHER_AGENDA.name}
      anchor={LAUNCHER_AGENDA.id}
      detail="Your next event, from the calendars on this Mac"
    >
      <Row label={permission.label} note={permission.note}>
        {permission.button === 'allow' && (
          <button type="button" onClick={allow} className={softButton}>
            Allow Calendar
          </button>
        )}
        {permission.button === 'settings' && (
          <button type="button" onClick={openSettings} className={softButton}>
            Open System Settings
          </button>
        )}
      </Row>
      <Row
        label="Notify Me Before Each Event"
        note="One notification, with Join where the event has a call, and Record This Meeting, which opens the recorder without starting it."
      >
        <Switch
          label="Notify me before each event"
          checked={on}
          onChange={(next) => save({ on: next })}
        />
      </Row>
      <Row label="When" note="How long before the event starts.">
        <Select
          label="Notify before"
          value={String(minutes)}
          options={MINUTE_CHOICES}
          onChange={(value) =>
            save({ minutes: Number(value) as AlertChange['minutes'] })
          }
        />
      </Row>
      <Row
        label="Show the Next Event in the Menu Bar"
        note="Its title and how long until it starts, beside Offlane’s icon, when it is within six hours."
      >
        <Switch
          label="Show the next event in the menu bar"
          checked={menuBar}
          onChange={(next) => save({ menuBar: next })}
        />
      </Row>
      {menuBar && alerts.menuBar && (
        <p aria-live="polite" className="text-xs text-ink-soft">
          Now: {alerts.menuBar}
        </p>
      )}
      {listed.length > 0 && (
        <fieldset className="space-y-3">
          <legend className="mb-2 text-xs font-medium text-ink-soft">
            Calendars Read
          </legend>
          {listed.map((calendar) => (
            <Row
              key={calendar.id}
              label={calendar.title}
              note={calendar.account}
            >
              <Switch
                label={`Read ${calendar.title}, ${calendar.account}`}
                checked={isChosen(calendars?.chosen ?? null, calendar.id)}
                onChange={(next) => choose(calendar.id, next)}
              />
            </Row>
          ))}
        </fieldset>
      )}
      {error && (
        <p role="alert" className="text-xs text-red-600">
          {error}
        </p>
      )}
    </Section>
  );
}
