import { useEffect, useState } from 'react';

import type { CaptureOptions } from 'offlane-core/shared/capture/types';
import { isCaptureDelay } from 'offlane-core/shared/capture/types';
import { Select } from './LauncherSettings';
import { Row, Section, Switch } from './settingsParts';
import { LAUNCHER_CAPTURES } from '../settings/launcher/group';

const errorText = (error: unknown) =>
  error instanceof Error ? error.message : String(error);

/** A wait, in words. */
const delayLabel = (seconds: number) =>
  seconds === 0 ? 'None' : `${seconds} Seconds`;

/**
 * Settings › Launcher › Captures: how long to wait before a capture taken
 * from the launcher or by hotkey, and whether a window keeps its shadow.
 * The core keeps both. Shown only where `window.captureOptions` exists.
 */
export function LauncherCaptures() {
  const api = window.captureOptions;
  const [options, setOptions] = useState<CaptureOptions | null>(null);
  const [delays, setDelays] = useState<number[]>([]);
  const [error, setError] = useState('');

  useEffect(() => {
    if (!api) return;
    let gone = false;
    api.get().then(
      (answer) => {
        if (gone) return;
        setOptions(answer.options);
        setDelays(answer.delays.filter(isCaptureDelay).sort((a, b) => a - b));
      },
      (failure: unknown) => {
        if (!gone) setError(errorText(failure));
      },
    );
    return () => {
      gone = true;
    };
  }, [api]);

  if (!api || !options) return null;

  const save = (patch: Partial<CaptureOptions>) => {
    setError('');
    api.set(patch).then(
      (answer) => setOptions(answer.options),
      (failure: unknown) => setError(errorText(failure)),
    );
  };

  return (
    <Section
      title={LAUNCHER_CAPTURES.name}
      anchor={LAUNCHER_CAPTURES.id}
      detail="For Capture Area, Window, Screen and the others, from the launcher or by hotkey"
    >
      <Row
        label="Wait Before Capturing"
        note="Time to open a menu or move the pointer before the picture is taken."
      >
        <Select
          label="Wait before capturing"
          value={String(options.delay)}
          options={delays.map((seconds) => ({
            value: String(seconds),
            label: delayLabel(seconds),
          }))}
          onChange={(value) => {
            const delay = Number(value);
            if (isCaptureDelay(delay)) save({ delay });
          }}
        />
      </Row>
      <Row
        label="Window Shadow"
        note="Capture Window keeps the shadow round the window, as macOS draws it."
      >
        <Switch
          label="Window Shadow"
          checked={options.shadow}
          onChange={(shadow) => save({ shadow })}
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
