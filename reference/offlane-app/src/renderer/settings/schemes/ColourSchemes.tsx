import { useEffect, useState } from 'react';

import {
  hexOf,
  MAX_SCHEME_NAME,
  rgbaOf,
  SCHEME_MODES,
  SCHEME_TOKENS,
  type SchemeBody,
  type SchemeMode,
  schemeProblems,
  type SchemeToken,
  withAlpha,
} from 'offlane-core/shared/launcher/scheme';
import {
  copyName,
  type ListedScheme,
  type SchemesView,
} from 'offlane-core/shared/launcher/schemeList';
import { Row, Section, softButton } from '../../components/settingsParts';
import { goButton } from '../../toolkit/styles';
import { SchemePreview } from './SchemePreview';
import { APPEARANCE_OPTIONS, MODE_LABELS, TOKEN_LABELS } from './words';

const errorText = (error: unknown) =>
  error instanceof Error ? error.message : String(error);

/** One of the person's schemes as it is being changed, not yet saved. */
type Draft = { id: string; body: SchemeBody };

/**
 * Settings › Launcher's colour schemes: which the launcher is drawn by,
 * whether by its light or its dark set, and the person's own, made by
 * duplicating one and changing its colours beside a picture of the result.
 * A scheme goes out as a file or a link, and comes in from a file. Shown
 * only where `window.launcherSchemes` exists.
 */
export function ColourSchemes() {
  const api = window.launcherSchemes;
  const [view, setView] = useState<SchemesView | null>(null);
  const [draft, setDraft] = useState<Draft | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [note, setNote] = useState('');

  useEffect(() => {
    if (!api) return undefined;
    void api.view().then(setView, (failure) => setError(errorText(failure)));
    // A link may add one while this is open.
    return api.onChanged(setView);
  }, [api]);

  if (!api || !view) return null;

  const chosen =
    view.schemes.find((scheme) => scheme.id === view.chosen) ?? view.schemes[0];

  /** Does one thing at a time, showing why it failed if it did. */
  const doing = async (work: () => Promise<string | void>) => {
    setError('');
    setNote('');
    setBusy(true);
    try {
      const said = await work();
      if (said) setNote(said);
    } catch (failure) {
      setError(errorText(failure));
    } finally {
      setBusy(false);
    }
  };

  const edit = ({ id, name, light, dark }: ListedScheme) =>
    setDraft({ id, body: { name, light, dark } });

  const duplicate = () =>
    doing(async () => {
      const { name, light, dark } = chosen;
      const taken = view.schemes.map((scheme) => scheme.name);
      const added = await api.add({
        name: copyName(taken, name),
        light,
        dark,
      });
      setView(added.view);
      const copy = added.view.schemes.find((one) => one.id === added.id);
      if (copy) edit(copy);
    });

  const save = () =>
    doing(async () => {
      if (!draft) return;
      setView(await api.change(draft.id, draft.body));
      setDraft(null);
    });

  return (
    <Section
      title="Colour Schemes"
      detail="The launcher’s colours, with a light and a dark set each."
    >
      <Row
        label="Appearance"
        note="Which of a scheme’s two sets the launcher uses. The panel’s glass follows the next time Offlane opens."
      >
        <Segments
          label="Appearance"
          value={view.appearance}
          options={APPEARANCE_OPTIONS}
          disabled={busy}
          onChange={(value) =>
            void doing(async () => setView(await api.setAppearance(value)))
          }
        />
      </Row>
      <div className="flex flex-col gap-3">
        <div
          role="radiogroup"
          aria-label="Colour Scheme"
          className="grid grid-cols-2 gap-2"
        >
          {view.schemes.map((scheme) => (
            <button
              key={scheme.id}
              type="button"
              role="radio"
              aria-checked={scheme.id === view.chosen}
              disabled={busy || draft !== null}
              onClick={() =>
                void doing(async () => setView(await api.choose(scheme.id)))
              }
              className={`flex cursor-pointer flex-col gap-1.5 rounded-xl border p-2 text-left disabled:cursor-default ${
                scheme.id === view.chosen
                  ? 'border-accent bg-canvas shadow-float'
                  : 'border-line hover:bg-ink/5'
              }`}
            >
              <span className="flex gap-1.5">
                {SCHEME_MODES.map((mode) => (
                  <SchemePreview
                    key={mode}
                    colours={scheme[mode]}
                    mode={mode}
                    label={`${scheme.name}, ${MODE_LABELS[mode]}`}
                    className="min-w-0 flex-1"
                  />
                ))}
              </span>
              <span className="flex items-baseline gap-2 px-0.5">
                <span className="min-w-0 flex-1 truncate text-[13px] font-medium text-ink">
                  {scheme.name}
                </span>
                {!scheme.builtIn && (
                  <span className="shrink-0 text-xs text-ink-soft">Yours</span>
                )}
              </span>
            </button>
          ))}
        </div>
        {!draft && (
          <div className="flex flex-wrap items-center gap-1">
            <button
              type="button"
              disabled={busy}
              onClick={() => void duplicate()}
              className={softButton}
            >
              Duplicate and Edit
            </button>
            {!chosen.builtIn && (
              <>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => edit(chosen)}
                  className={softButton}
                >
                  Edit
                </button>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() =>
                    void doing(async () => {
                      setView(await api.remove(chosen.id));
                      return `Removed “${chosen.name}”.`;
                    })
                  }
                  className={softButton}
                >
                  Remove
                </button>
              </>
            )}
            <span className="flex-1" />
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void doing(async () => {
                  const added = await api.importFile();
                  if (!added) return undefined;
                  setView(added.view);
                  const name = added.view.schemes.find(
                    (one) => one.id === added.id,
                  )?.name;
                  return `Added “${name ?? 'Colour Scheme'}”. Choose it to use it.`;
                })
              }
              className={softButton}
            >
              Import…
            </button>
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void doing(async () =>
                  (await api.exportFile(chosen.id))
                    ? `Exported “${chosen.name}”.`
                    : undefined,
                )
              }
              className={softButton}
            >
              Export…
            </button>
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void doing(async () => {
                  await api.copyLink(chosen.id);
                  return 'Link copied. Opening it on a Mac with Offlane offers to add the scheme.';
                })
              }
              className={softButton}
            >
              Copy Link
            </button>
          </div>
        )}
        {note && (
          <p role="status" className="px-1 text-xs text-ink-soft">
            {note}
          </p>
        )}
        {error && (
          <p role="alert" className="px-1 text-xs text-red-600">
            {error}
          </p>
        )}
      </div>
      {draft && (
        <SchemeEditor
          draft={draft.body}
          busy={busy}
          onChange={(body) => setDraft({ id: draft.id, body })}
          onSave={() => void save()}
          onCancel={() => {
            setDraft(null);
            setError('');
          }}
        />
      )}
    </Section>
  );
}

/** A few choices side by side, one of them taken. */
function Segments<T extends string>({
  label,
  value,
  options,
  disabled = false,
  onChange,
}: {
  label: string;
  value: T;
  options: readonly { value: T; label: string }[];
  disabled?: boolean;
  onChange: (value: T) => void;
}) {
  return (
    <div
      role="radiogroup"
      aria-label={label}
      className="flex shrink-0 gap-0.5 rounded-lg bg-group p-0.5"
    >
      {options.map((option) => (
        <button
          key={option.value}
          type="button"
          role="radio"
          aria-checked={value === option.value}
          disabled={disabled}
          onClick={() => onChange(option.value)}
          className={`h-7 cursor-pointer rounded-md px-2.5 text-[12px] font-medium disabled:cursor-default ${
            value === option.value
              ? 'bg-canvas text-ink shadow-float'
              : 'text-ink-soft hover:text-ink'
          }`}
        >
          {option.label}
        </button>
      ))}
    </div>
  );
}

/** A whole number of hundredths, for an opacity typed or stepped. */
const percentOf = (alpha: number) => Math.round(alpha * 100);

/**
 * A scheme's name and colours, to change: one set at a time, each colour
 * with its opacity, beside a picture of the launcher drawn by them as they
 * stand. Text that would be too hard to read is said as soon as it is, and
 * the scheme can't be saved until it isn't.
 */
function SchemeEditor({
  draft,
  busy,
  onChange,
  onSave,
  onCancel,
}: {
  draft: SchemeBody;
  busy: boolean;
  onChange: (draft: SchemeBody) => void;
  onSave: () => void;
  onCancel: () => void;
}) {
  const [mode, setMode] = useState<SchemeMode>('dark');
  const colours = draft[mode];
  const problems = schemeProblems(draft);
  const named = draft.name.trim() !== '';

  const setColour = (token: SchemeToken, colour: string) =>
    onChange({ ...draft, [mode]: { ...colours, [token]: colour } });

  return (
    <div className="flex flex-col gap-3">
      <div className="flex items-center gap-3">
        <label className="flex min-w-0 flex-1 items-center gap-2">
          <span className="shrink-0 text-[13px] font-medium text-ink">
            Name
          </span>
          <input
            type="text"
            value={draft.name}
            maxLength={MAX_SCHEME_NAME}
            onChange={(event) =>
              onChange({ ...draft, name: event.target.value })
            }
            className="h-7.5 min-w-0 flex-1 rounded-lg bg-group px-2.5 text-[13px] outline-none select-text placeholder:text-ink-faint focus:ring-3 focus:ring-accent/50"
          />
        </label>
        <Segments
          label="Set to Edit"
          value={mode}
          options={SCHEME_MODES.map((value) => ({
            value,
            label: MODE_LABELS[value],
          }))}
          onChange={setMode}
        />
      </div>
      <div className="flex items-start gap-4">
        <ul className="flex min-w-0 flex-1 flex-col gap-1">
          {SCHEME_TOKENS.map((token) => {
            const label = TOKEN_LABELS[token];
            const colour = rgbaOf(colours[token]);
            return (
              <li key={token} className="flex items-center gap-2">
                <span className="min-w-0 flex-1 truncate text-[12px] text-ink">
                  {label}
                </span>
                <input
                  type="color"
                  aria-label={`${label}, Colour`}
                  value={hexOf({ ...colour, a: 1 })}
                  onChange={(event) =>
                    setColour(
                      token,
                      hexOf({ ...rgbaOf(event.target.value), a: colour.a }),
                    )
                  }
                  className="h-6.5 w-9 shrink-0 cursor-pointer rounded-md border border-line bg-transparent p-0.5"
                />
                <input
                  type="number"
                  aria-label={`${label}, Opacity in Percent`}
                  min={0}
                  max={100}
                  step={1}
                  value={percentOf(colour.a)}
                  onChange={(event) => {
                    const percent = Number(event.target.value);
                    if (!Number.isFinite(percent)) return;
                    setColour(
                      token,
                      withAlpha(
                        colours[token],
                        Math.min(100, Math.max(0, percent)) / 100,
                      ),
                    );
                  }}
                  className="h-6.5 w-14 shrink-0 rounded-md bg-group px-1.5 text-right text-[12px] tabular-nums outline-none select-text focus:ring-3 focus:ring-accent/50"
                />
                <span
                  aria-hidden
                  className="w-3 shrink-0 text-xs text-ink-soft"
                >
                  %
                </span>
              </li>
            );
          })}
        </ul>
        <div className="sticky top-2 flex w-64 shrink-0 flex-col gap-2">
          <SchemePreview
            colours={colours}
            mode={mode}
            label={`Preview, ${MODE_LABELS[mode]}`}
            className="w-full"
          />
          {problems.length > 0 && (
            <ul role="status" className="flex flex-col gap-1">
              {problems.slice(0, 4).map((problem) => (
                <li
                  key={`${problem.mode}-${problem.token}-${problem.message}`}
                  className="text-xs text-red-600"
                >
                  {problem.message}
                </li>
              ))}
              {problems.length > 4 && (
                <li className="text-xs text-ink-soft">
                  And {problems.length - 4} more.
                </li>
              )}
            </ul>
          )}
        </div>
      </div>
      <div className="flex items-center justify-end gap-2">
        <button type="button" onClick={onCancel} className={softButton}>
          Cancel
        </button>
        <button
          type="button"
          disabled={busy || !named || problems.length > 0}
          onClick={onSave}
          className={goButton}
        >
          Save
        </button>
      </div>
    </div>
  );
}
