// ⌘Q in the launcher's panel does nothing: only Esc puts the panel away,
// and nothing there quits. The panel swallows it before the app menu's
// hidden ⌘Q, which closes the app's windows, can take it. No Electron, Node
// or React imports, so the unit tests load it.

/** A key as the panel's window is told of it, before its page. */
export interface PanelKeyInput {
  key: string;
  meta: boolean;
}

/** Whether the panel swallows this key: ⌘Q, by the letter it types, so
 *  another layout's Q is swallowed and its other keys are not. */
export const swallowedInPanel = (input: PanelKeyInput): boolean =>
  input.meta && input.key.toLowerCase() === 'q';
