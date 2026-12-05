import type {
  LauncherSettingsApi,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import { Row, Section, softButton } from './settingsParts';

/** "videos", "images": the kind of file an action is pinned for. */
const KIND_WORDS: Record<string, string> = {
  video: 'videos',
  audio: 'sound files',
  image: 'images',
  pdf: 'PDFs',
};

/**
 * Settings › Launcher › Pinned and Hidden: what is kept at the top of the
 * launcher, and what it no longer lists; each can be let go of here, and a
 * hidden one brought back.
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
    <Section title="Pinned and Hidden">
      {state.pins.length === 0 ? (
        <Row
          label="None Yet"
          note="In the launcher, press ⌘K on an app, tool, command or an action for files to pin it to the top, or to hide it."
        />
      ) : (
        state.pins.map(({ id, title, what, kind }) => (
          <Row
            key={id}
            label={title}
            note={
              what === 'hidden'
                ? 'Hidden from the launcher'
                : kind
                  ? `Pinned for ${KIND_WORDS[kind] ?? 'files'}`
                  : 'Pinned'
            }
          >
            <button
              type="button"
              aria-label={`${what === 'hidden' ? 'Show' : 'Unpin'} ${title}`}
              onClick={() => api.removePin(id).then(onState, onError)}
              className={softButton}
            >
              {what === 'hidden' ? 'Show' : 'Unpin'}
            </button>
          </Row>
        ))
      )}
    </Section>
  );
}
