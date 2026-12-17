import type {
  LauncherSettingsPatch,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import { gapChoices, readGap } from '../../shared/launcher/windowGaps';
import { Select } from './LauncherSettings';
import { Row, Section } from './settingsParts';
import { LAUNCHER_WINDOWS } from '../settings/launcher/group';

/**
 * Settings › Launcher › Window Layouts: the space left between windows the
 * layout commands place side by side, and between them and the display's
 * edges. Saved layouts and custom commands are made and removed in the
 * launcher itself.
 */
export function LauncherWindows({
  state,
  save,
}: {
  state: LauncherSettingsState;
  save: (patch: LauncherSettingsPatch) => void;
}) {
  return (
    <Section
      title={LAUNCHER_WINDOWS.name}
      anchor={LAUNCHER_WINDOWS.id}
      detail="Saved layouts and your own commands are made in the launcher, with Save Window Layout… and Create Window Command…, and deleted there with ⌘K."
    >
      <Row
        label="Gap Between Windows"
        note="Space left between windows placed side by side, such as two halves."
      >
        <Select
          label="Gap between windows"
          value={String(state.windowGap)}
          options={gapChoices(state.windowGap)}
          onChange={(value) => {
            const windowGap = readGap(value);
            if (windowGap !== null) save({ windowGap });
          }}
        />
      </Row>
      <Row
        label="Gap at Screen Edges"
        note="Space left between a placed window and the edges of the display, below the menu bar and beside the Dock."
      >
        <Select
          label="Gap at screen edges"
          value={String(state.screenEdgeGap)}
          options={gapChoices(state.screenEdgeGap)}
          onChange={(value) => {
            const screenEdgeGap = readGap(value);
            if (screenEdgeGap !== null) save({ screenEdgeGap });
          }}
        />
      </Row>
    </Section>
  );
}
