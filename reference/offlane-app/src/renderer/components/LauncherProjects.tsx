import { useEffect, useState } from 'react';

import { allowedBrowsers } from '../../shared/projects';
import { Row, Section, Switch } from './settingsParts';
import { LAUNCHER_PROJECTS } from '../settings/launcher/group';

const errorText = (error: unknown) =>
  error instanceof Error ? error.message : String(error);

/**
 * Settings › Launcher › Save as Project: the browsers whose open tabs Save
 * as Project may read, each of which can be turned off here. A browser is
 * allowed only in Save as Project itself, where what it reads is listed to
 * untick; private windows are never read. Shown only where
 * `window.projects` exists.
 */
export function LauncherProjects() {
  const api = window.projects;
  const [browsers, setBrowsers] = useState<
    { bundleId: string; name: string }[] | null
  >(null);
  const [error, setError] = useState('');

  useEffect(() => {
    if (!api) return;
    let gone = false;
    api.browsers().then(
      (answer) => {
        if (!gone) setBrowsers(allowedBrowsers(answer));
      },
      (failure: unknown) => {
        if (!gone) setError(errorText(failure));
      },
    );
    return () => {
      gone = true;
    };
  }, [api]);

  if (!api || !browsers) return null;

  const stop = (bundleId: string) => {
    setError('');
    api.stopReading(bundleId).then(
      (answer) => setBrowsers(allowedBrowsers(answer)),
      (failure: unknown) => setError(errorText(failure)),
    );
  };

  return (
    <Section
      title={LAUNCHER_PROJECTS.name}
      anchor={LAUNCHER_PROJECTS.id}
      detail="The browsers whose open tabs it may read"
    >
      {browsers.length === 0 ? (
        <Row
          label="No Browsers Read"
          note="Save as Project asks before it reads a browser’s tabs. Private windows are never read."
        />
      ) : (
        browsers.map(({ bundleId, name }) => (
          <Row
            key={bundleId}
            label={name}
            note="Save as Project lists its open tabs, to untick before saving. Private windows are never read."
          >
            <Switch
              label={`Read tabs in ${name}`}
              checked
              onChange={() => stop(bundleId)}
            />
          </Row>
        ))
      )}
      {error && (
        <p role="alert" className="text-xs text-red-600">
          {error}
        </p>
      )}
    </Section>
  );
}
