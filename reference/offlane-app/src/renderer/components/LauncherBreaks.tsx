import { useEffect, useState } from 'react';

import {
  type BreakChange,
  type BreaksState,
  choicesWith,
  LATER_CHOICES,
  minutesLabel,
  WORK_CHOICES,
} from '../../shared/breakNudges';
import { Select } from './LauncherSettings';
import { Row, Section, Switch } from './settingsParts';
import { LAUNCHER_BREAKS } from '../settings/launcher/group';

const errorText = (error: unknown) =>
  error instanceof Error ? error.message : String(error);

/**
 * Settings › Launcher › Break Nudges: a gentle note after a stretch of
 * work, off until turned on; after how long it comes, and how long its
 * Later waits. The core keeps them, watches the clock and shows the note.
 * Shown only where `window.breakNudges` exists.
 */
export function LauncherBreaks() {
  const api = window.breakNudges;
  const [state, setState] = useState<BreaksState | null>(null);
  const [error, setError] = useState('');

  useEffect(() => {
    if (!api) return;
    let gone = false;
    api.state().then(
      (fresh) => {
        if (!gone) setState(fresh);
      },
      (failure: unknown) => {
        if (!gone) setError(errorText(failure));
      },
    );
    return () => {
      gone = true;
    };
  }, [api]);

  if (!api || !state) return null;

  const save = (change: BreakChange) => {
    setError('');
    api
      .set(change)
      .then(setState, (failure: unknown) => setError(errorText(failure)));
  };

  const { on, workMinutes, laterMinutes } = state.settings;
  return (
    <Section
      title={LAUNCHER_BREAKS.name}
      anchor={LAUNCHER_BREAKS.id}
      detail="A gentle note after a stretch of work"
    >
      <Row
        label="Nudge Me to Take a Break"
        note="A notification after the time below at the Mac, with Later and Skip. Never during a call or a recording, and time away from the Mac counts as a break."
      >
        <Switch
          label="Nudge me to take a break"
          checked={on}
          onChange={(next) => save({ on: next })}
        />
      </Row>
      <Row label="After" note="How long a stretch of work goes on first.">
        <Select
          label="Nudge after"
          value={String(workMinutes)}
          options={choicesWith(WORK_CHOICES, workMinutes, 'workMinutes').map(
            (minutes) => ({
              value: String(minutes),
              label: minutesLabel(minutes),
            }),
          )}
          onChange={(value) => save({ workMinutes: Number(value) })}
        />
      </Row>
      <Row
        label="Later Waits"
        note="How long Later puts the next nudge off, and how long one left unanswered waits."
      >
        <Select
          label="Later waits"
          value={String(laterMinutes)}
          options={choicesWith(LATER_CHOICES, laterMinutes, 'laterMinutes').map(
            (minutes) => ({
              value: String(minutes),
              label: minutesLabel(minutes),
            }),
          )}
          onChange={(value) => save({ laterMinutes: Number(value) })}
        />
      </Row>
      {error && (
        <p role="alert" className="text-xs text-red-600">
          {error}
        </p>
      )}
    </Section>
  );
}
