import {
  FAVICON_SOURCES,
  type FaviconSource,
} from 'offlane-core/shared/launcher/favicons';
import {
  ESCAPE_KEY,
  type EscapeKey,
  INTERFACE_SIZES,
  type InterfaceSize,
  RETURN_AFTER,
  type ReturnAfter,
} from 'offlane-core/shared/launcher/panel';
import { STRICTNESS, type Strictness } from 'offlane-core/shared/launcher/rank';
import type {
  LauncherSettingsPatch,
  LauncherSettingsState,
} from 'offlane-core/shared/launcher/types';
import { hiddenWith, moveChange } from '../../shared/launcher/noMatch';
import { Select } from './LauncherSettings';
import { Row, Section, softButton, Switch } from './settingsParts';
import {
  LAUNCHER_FALLBACKS,
  LAUNCHER_PANEL,
  LAUNCHER_SEARCH,
} from '../settings/launcher/group';

const RETURN_LABEL: Record<ReturnAfter, string> = {
  0: 'At Once',
  30: 'After 30 Seconds',
  90: 'After 90 Seconds',
  never: 'Never',
};

const ESCAPE_LABEL: Record<EscapeKey, string> = {
  'clear-first': 'Clear What Is Typed First',
  close: 'Close the Launcher',
};

const SIZE_LABEL: Record<InterfaceSize, string> = {
  small: 'Small',
  default: 'Default',
  large: 'Large',
};

const STRICTNESS_LABEL: Record<Strictness, string> = {
  loose: 'Loose',
  default: 'Default',
  strict: 'Strict',
};

/** Where a site's icon may come from: nowhere, or the site itself. */
const SITE_ICON_LABEL: Record<FaviconSource, string> = {
  none: 'None',
  site: 'From the Site',
};

/** The one of `values` that `text` names, as a choice's value is text. */
const pick = <T extends string | number>(
  values: readonly T[],
  text: string,
): T | undefined => values.find((value) => String(value) === text);

const options = <T extends string | number>(
  values: readonly T[],
  labels: Record<T, string>,
) => values.map((value) => ({ value: String(value), label: labels[value] }));

/**
 * Settings › Launcher › Panel and Search: how long a hidden launcher keeps
 * its place, what Esc does, how large it is drawn and whether it starts as
 * the search field alone; how strictly it matches, where a saved link's
 * site icon comes from, the keyboard it opens with, and the rows offered
 * for whatever was typed. The core keeps each, for both launchers.
 */
export function LauncherPanel({
  state,
  save,
}: {
  state: LauncherSettingsState;
  save: (patch: LauncherSettingsPatch) => void;
}) {
  const { noMatchChoices: rows, inputSources } = state;
  return (
    <>
      <Section title={LAUNCHER_PANEL.name} anchor={LAUNCHER_PANEL.id}>
        <Row
          label="Return to Main Search"
          note="How long after closing the launcher opens empty again. Until then it opens with what you typed, and the view you were in."
        >
          <Select
            label="Return to main search"
            value={String(state.returnAfter)}
            options={options(RETURN_AFTER, RETURN_LABEL)}
            onChange={(value) => {
              const returnAfter = pick(RETURN_AFTER, value);
              if (returnAfter !== undefined) save({ returnAfter });
            }}
          />
        </Row>
        <Row
          label="Escape Key"
          note="What Esc does when something is typed. With nothing typed it goes back a step, then closes the launcher."
        >
          <Select
            label="Escape key"
            value={state.escapeKey}
            options={options(ESCAPE_KEY, ESCAPE_LABEL)}
            onChange={(value) => {
              const escapeKey = pick(ESCAPE_KEY, value);
              if (escapeKey) save({ escapeKey });
            }}
          />
        </Row>
        <Row
          label="Interface Size"
          note="How large the launcher and its text are drawn."
        >
          <Select
            label="Interface size"
            value={state.interfaceSize}
            options={options(INTERFACE_SIZES, SIZE_LABEL)}
            onChange={(value) => {
              const interfaceSize = pick(INTERFACE_SIZES, value);
              if (interfaceSize) save({ interfaceSize });
            }}
          />
        </Row>
        <Row
          label="Slim Start"
          note="The launcher opens as its search field alone. The rest shows as you type, or when there is something to see."
        >
          <Switch
            label="Slim Start"
            checked={state.slimStart}
            onChange={(slimStart) => save({ slimStart })}
          />
        </Row>
        <Row
          label="Keyboard on Open"
          note={
            inputSources.length === 0
              ? 'This Mac can’t list its input sources here, so the keyboard is left as it is.'
              : 'Switches to this input source as the launcher opens, and back as it closes.'
          }
        >
          {inputSources.length > 0 && (
            <Select
              label="Keyboard on open"
              value={state.inputSource ?? ''}
              placeholder="Leave As It Is"
              options={inputSources.map(({ id, name }) => ({
                value: id,
                label: name,
              }))}
              onChange={(value) => save({ inputSource: value || null })}
            />
          )}
        </Row>
      </Section>
      <Section title={LAUNCHER_SEARCH.name} anchor={LAUNCHER_SEARCH.id}>
        <Row
          label="Matching"
          note="Loose forgives more missing or mistyped letters. Strict lists only what starts with what you typed, word by word."
        >
          <Select
            label="Matching"
            value={state.matchStrictness}
            options={options(STRICTNESS, STRICTNESS_LABEL)}
            onChange={(value) => {
              const matchStrictness = pick(STRICTNESS, value);
              if (matchStrictness) save({ matchStrictness });
            }}
          />
        </Row>
        <Row
          label="Site Icons"
          note="A saved link can show its site’s own icon. None asks nothing over the network. From the Site asks each site, which tells it you have it saved."
        >
          <Select
            label="Site icons"
            value={pick(FAVICON_SOURCES, state.faviconSource) ?? 'none'}
            options={options(FAVICON_SOURCES, SITE_ICON_LABEL)}
            onChange={(value) => {
              const faviconSource = pick(FAVICON_SOURCES, value);
              if (faviconSource) save({ faviconSource });
            }}
          />
        </Row>
      </Section>
      <Section
        title={LAUNCHER_FALLBACKS.name}
        anchor={LAUNCHER_FALLBACKS.id}
        detail="The rows listed after every search, in this order."
      >
        {rows.map(({ id, title, shown }, at) => (
          <Row key={id} label={title}>
            <button
              type="button"
              aria-label={`Move ${title} Up`}
              disabled={at === 0}
              onClick={() => {
                const noMatchRows = moveChange(rows, id, -1);
                if (noMatchRows) save({ noMatchRows });
              }}
              className={softButton}
            >
              Move Up
            </button>
            <button
              type="button"
              aria-label={`Move ${title} Down`}
              disabled={at === rows.length - 1}
              onClick={() => {
                const noMatchRows = moveChange(rows, id, 1);
                if (noMatchRows) save({ noMatchRows });
              }}
              className={softButton}
            >
              Move Down
            </button>
            <Switch
              label={`Show ${title}`}
              checked={shown}
              onChange={(on) =>
                save({ noMatchRows: { hidden: hiddenWith(rows, id, on) } })
              }
            />
          </Row>
        ))}
      </Section>
    </>
  );
}
