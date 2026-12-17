// How the side pane of a list draws the selected row's picture. No
// Electron, Node or React imports, so the page and the unit tests load it.
import type { LauncherItem } from 'offlane-core/shared/launcher/types';

/**
 * A code to be scanned, drawn whole, square and with sharp edges, so a
 * phone's camera can read it off the screen; or a sample of a copied
 * picture or colour, which may be cut to fit.
 */
export type DetailPicture =
  | { kind: 'code'; image: string; label: string }
  | { kind: 'sample' };

/** Only a picture main sent as PNG data is drawn as a code. */
const PNG_DATA = 'data:image/png;base64,';

/**
 * The picture the pane draws for `item`, or null for none. A QR code's row
 * is drawn as a code, named for VoiceOver by what it holds, as the picture
 * alone says nothing to someone who can't see it.
 */
export function detailPictureOf(
  item: Pick<LauncherItem, 'source' | 'title' | 'detail'>,
): DetailPicture | null {
  const { image, colour } = item.detail ?? {};
  if (item.source === 'qr-code' && image?.startsWith(PNG_DATA)) {
    return { kind: 'code', image, label: `QR Code: ${item.title}` };
  }
  return image || colour ? { kind: 'sample' } : null;
}
