// Colour parsing and conversion for the generators: CSS colours (hex, rgb(),
// oklch(), color-mix() with transparent) to Display P3 and sRGB, and gradient
// stops interpolated in Oklab as Chromium draws Tailwind's gradients.

const srgbToLinear = (c) => (Math.abs(c) <= 0.04045 ? c / 12.92 : Math.sign(c) * ((Math.abs(c) + 0.055) / 1.055) ** 2.4);
const linearToSrgb = (c) => (Math.abs(c) <= 0.0031308 ? c * 12.92 : Math.sign(c) * (1.055 * Math.abs(c) ** (1 / 2.4) - 0.055));

/** Linear sRGB to linear Display P3 (both D65). */
const SRGB_TO_P3 = [
  [0.8224619687143623, 0.17753803128563775, 0],
  [0.033194198850967, 0.9668058011490331, 0],
  [0.017082630639651, 0.0723974406186874, 0.9105199287416616],
];
const mul = (m, [a, b, c]) => m.map((row) => row[0] * a + row[1] * b + row[2] * c);

export function oklabToLinearSrgb([L, a, b]) {
  const l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3;
  const m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3;
  const s = (L - 0.0894841775 * a - 1.291485548 * b) ** 3;
  return [
    4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s,
  ];
}

export function linearSrgbToOklab([r, g, b]) {
  const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return [
    0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s,
  ];
}

const num = (s) => {
  s = s.trim();
  if (s === 'none') return 0;
  if (s.endsWith('%')) return parseFloat(s) / 100;
  return parseFloat(s);
};

/** A colour as { lin: linear sRGB (unclipped), alpha }, or null if `text` is not one. */
export function parseColor(text) {
  const t = text.trim().toLowerCase();
  if (t === 'transparent') return { lin: [0, 0, 0], alpha: 0 };
  if (t === 'white') return { lin: [1, 1, 1], alpha: 1 };
  if (t === 'black') return { lin: [0, 0, 0], alpha: 1 };
  let m = t.match(/^#([0-9a-f]{3,8})$/);
  if (m) {
    let h = m[1];
    if (h.length === 3 || h.length === 4) h = [...h].map((c) => c + c).join('');
    const v = [0, 2, 4].map((i) => parseInt(h.slice(i, i + 2), 16) / 255);
    const alpha = h.length === 8 ? parseInt(h.slice(6, 8), 16) / 255 : 1;
    return { lin: v.map(srgbToLinear), alpha };
  }
  m = t.match(/^rgba?\((.*)\)$/);
  if (m) {
    const [rgb, a] = m[1].split('/');
    const parts = rgb.split(/[\s,]+/).filter(Boolean);
    let alpha = a !== undefined ? num(a) : parts.length === 4 ? num(parts.pop()) : 1;
    const v = parts.map((p) => (p.endsWith('%') ? parseFloat(p) / 100 : parseFloat(p) / 255));
    return { lin: v.map(srgbToLinear), alpha };
  }
  m = t.match(/^oklch\((.*)\)$/);
  if (m) {
    const [lch, a] = m[1].split('/');
    const [L, C, H] = lch.trim().split(/\s+/).map(num);
    const h = (H * Math.PI) / 180;
    const lab = [L, C * Math.cos(h), C * Math.sin(h)];
    return { lin: oklabToLinearSrgb(lab), alpha: a !== undefined ? num(a) : 1 };
  }
  // color-mix(in <space>, C p%, transparent): C at p of its alpha. Mixing with
  // transparent keeps the colour itself in any space (premultiplied).
  m = t.match(/^color-mix\(\s*in ([a-z0-9-]+),\s*(.*?)\s*\)$/s);
  if (m) {
    const args = splitTop(m[2], ',');
    if (args.length === 2 && args[1].trim() === 'transparent') {
      const pm = args[0].trim().match(/^(.*)\s+([\d.]+)%$/s);
      if (pm) {
        const c = parseColor(pm[1]);
        if (c) return { lin: c.lin, alpha: c.alpha * (parseFloat(pm[2]) / 100) };
      }
    }
    // color-mix(in srgb, A p%, B q%): two colours mixed in gamma-encoded
    // sRGB with premultiplied alpha (CSS Color 5); a missing percentage is
    // what the other leaves of 100%.
    if (args.length === 2 && m[1] === 'srgb') {
      const part = (arg) => {
        const pm = arg.trim().match(/^(.*?)(?:\s+([\d.]+)%)?$/s);
        return { c: parseColor(pm[1]), p: pm[2] === undefined ? null : parseFloat(pm[2]) / 100 };
      };
      const [a, b] = args.map(part);
      if (a.c && b.c) {
        let pa = a.p ?? (b.p === null ? 0.5 : 1 - b.p);
        let pb = b.p ?? 1 - pa;
        const sum = pa + pb;
        if (sum > 0) {
          pa /= sum;
          pb /= sum;
          const alpha = a.c.alpha * pa + b.c.alpha * pb;
          const ea = a.c.lin.map(linearToSrgb);
          const eb = b.c.lin.map(linearToSrgb);
          const mixed = ea.map((v, i) => (alpha === 0 ? 0 : (v * a.c.alpha * pa + eb[i] * b.c.alpha * pb) / alpha));
          // Percentages under 100% in all leave the rest transparent.
          return { lin: mixed.map(srgbToLinear), alpha: alpha * Math.min(1, sum) };
        }
      }
    }
  }
  return null;
}

/** Splits at `sep` outside brackets. */
export function splitTop(s, sep) {
  const out = [];
  let depth = 0;
  let cur = '';
  for (const ch of s) {
    if (ch === '(' || ch === '[') depth++;
    if (ch === ')' || ch === ']') depth--;
    if (ch === sep && depth === 0) {
      out.push(cur);
      cur = '';
    } else cur += ch;
  }
  out.push(cur);
  return out;
}

const round = (v, d = 6) => Number(v.toFixed(d)) + 0;
const clip = (v) => Math.min(1, Math.max(0, v));

/** Gamma-encoded Display P3 and sRGB values (sRGB clipped per channel). */
export function encode({ lin, alpha }) {
  const p3 = mul(SRGB_TO_P3, lin).map(linearToSrgb);
  const srgb = lin.map(linearToSrgb);
  const eps = 1e-4;
  const inSRGB = srgb.every((v) => v >= -eps && v <= 1 + eps);
  return {
    p3: [...p3.map((v) => round(clip(v))), round(alpha)],
    srgb: [...srgb.map((v) => round(clip(v))), round(alpha)],
    inSRGB,
  };
}

/** `count` stops from `a` to `b`, interpolated in Oklab with premultiplied
 *  alpha (CSS Color 4), as `linear-gradient(in oklab, a, b)` is drawn. */
export function oklabStops(a, b, count) {
  const A = linearSrgbToOklab(a.lin);
  const B = linearSrgbToOklab(b.lin);
  const stops = [];
  for (let i = 0; i < count; i++) {
    const t = i / (count - 1);
    const alpha = a.alpha + (b.alpha - a.alpha) * t;
    const lab = [0, 1, 2].map((k) => {
      const pa = A[k] * a.alpha;
      const pb = B[k] * b.alpha;
      const v = pa + (pb - pa) * t;
      return alpha === 0 ? 0 : v / alpha;
    });
    stops.push({ location: round(t, 4), ...encode({ lin: oklabToLinearSrgb(lab), alpha }) });
  }
  return stops;
}
