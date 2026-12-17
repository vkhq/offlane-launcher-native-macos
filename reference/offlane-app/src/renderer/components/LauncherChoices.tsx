import { useEffect, useRef } from 'react';

import { isDecimalSetting } from 'offlane-core/shared/launcher/calc/numbers';
import type {
  LauncherSettingsPatch,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import {
  LAUNCHER_FILES_RESULTS,
  SAVE_RESULTS_SECTION,
} from '../settings/launcher/group';
import { settingsSection } from '../settingsModal';
import { Select } from './LauncherSettings';
import { Row, Section, Switch } from './settingsParts';

/**
 * Settings › Launcher › Files and Results: what ↵ does on a file found,
 * where every tool's results are saved, whether a file made just now is
 * offered, how long the second ↵ may take, and the calculator's decimal
 * sign.
 */
export function LauncherChoices({
  state,
  save,
}: {
  state: LauncherSettingsState;
  save: (patch: LauncherSettingsPatch) => void;
}) {
  // Opened from the line by a Run button that says where its results go:
  // Save Results is brought into view, its menu ready to change.
  const saveResults = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (settingsSection(SAVE_RESULTS_SECTION)) {
      saveResults.current?.scrollIntoView({ block: 'center' });
      saveResults.current?.querySelector('select')?.focus();
    }
  }, []);

  return (
    <Section
      title={LAUNCHER_FILES_RESULTS.name}
      anchor={LAUNCHER_FILES_RESULTS.id}
    >
      <Row
        label="Return on a File"
        note="What ↵ does on a file the launcher finds. ⇥ always shows what can be done with it."
      >
        <Select
          label="Return on a file"
          value={state.returnOnFile}
          options={[
            { value: 'open', label: 'Open' },
            { value: 'actions', label: 'Show What Can Be Done' },
          ]}
          onChange={(value) =>
            save({ returnOnFile: value === 'actions' ? 'actions' : 'open' })
          }
        />
      </Row>
      <div ref={saveResults}>
        <Row
          label="Save Results"
          note="For every tool, from the launcher or a page. Beside the original, macOS may ask first for some folders; links, downloads, what was pasted, and captures and screen recordings, which Offlane deletes after a while, always go to the Download Folder, as does a file in a folder Offlane can't write to. ⌘K on an action saves the other way once."
        >
          <Select
            label="Save results"
            value={state.saveResults}
            options={[
              { value: 'folder', label: 'In the Download Folder' },
              { value: 'beside', label: 'Beside the Original' },
            ]}
            onChange={(value) =>
              save({ saveResults: value === 'beside' ? 'beside' : 'folder' })
            }
          />
        </Row>
      </div>
      <Row
        label="Just Now"
        note="As the launcher opens, offer a screenshot or download made in the last two minutes, one ⇥ away. It asks Spotlight, so no folder is opened, and never holds the launcher up."
      >
        <Switch
          label="Just Now"
          checked={state.justNow}
          onChange={(justNow) => save({ justNow })}
        />
      </Row>
      <Row
        label="Time to Confirm"
        note="How long you have to press ↵ again for something that asks twice, such as Move to Trash or a long run."
      >
        <Select
          label="Time to confirm"
          value={String(state.confirmSeconds)}
          options={[
            { value: '2', label: '2 Seconds' },
            { value: '5', label: '5 Seconds' },
          ]}
          onChange={(value) => save({ confirmSeconds: value === '5' ? 5 : 2 })}
        />
      </Row>
      <Row
        label="Decimal Separator"
        note="How the calculator reads what you type and writes its answers, copied ones too: 1,5 with a comma, 1.5 with a point."
      >
        <Select
          label="Decimal separator"
          value={state.decimalSeparator}
          options={[
            { value: 'system', label: 'Same as Region' },
            { value: 'comma', label: 'Comma' },
            { value: 'point', label: 'Point' },
          ]}
          onChange={(value) =>
            save({
              decimalSeparator: isDecimalSetting(value) ? value : 'system',
            })
          }
        />
      </Row>
    </Section>
  );
}
