// The sums of video work: frames and timecode, sizes and bitrates, and
// aspect ratios. Text in, text out, without the maths engine. No Electron,
// Node or React imports.
import { tidy, write } from './format';
import type { NumberStyle } from 'offlane-core/shared/launcher/calc/numbers';
import type { CalcOutcome } from 'offlane-core/shared/launcher/calc/types';
import { unitOf } from 'offlane-core/shared/launcher/calc/units';

const NUMBER = String.raw`\d+(?:\.\d+)?`;
const FPS = String.raw`(${NUMBER})\s*(?:fps|frames per second|frames\/s)`;
const TIMECODE = String.raw`(\d{1,2}):(\d{2}):(\d{2}):(\d{2,3})`;
const CLOCK = String.raw`\d+:\d{2}(?::\d{2})?(?:\.\d+)?`;
const AMOUNT = String.raw`${NUMBER}\s*(?:hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)(?![a-z])`;
/** "2:30", "1h 20m", "90 s". */
const DURATION = String.raw`(${CLOCK}|${AMOUNT}(?:\s*${AMOUNT})*)`;
/** "8 Mbps", "1.5 MB/s". */
const RATE = String.raw`(${NUMBER})\s*([a-z]+(?:\/s(?:ec)?)?|[a-z]+ per second)`;
const SIZE = String.raw`(${NUMBER})\s*([a-z]+)`;
const TIMES = String.raw`\s*(?:at|@|for|x|\*|×)\s*`;

const exactly = (pattern: string) => new RegExp(`^${pattern}$`, 'i');

const PATTERNS = {
  durationAtFps: exactly(
    `${DURATION}${TIMES}${FPS}(?:\\s+(?:in|to)?\\s*frames)?`,
  ),
  fpsForDuration: exactly(
    `${FPS}${TIMES.replace('for', 'for| ')}${DURATION}(?:\\s+(?:in|to)?\\s*frames)?`,
  ),
  framesAtFps: exactly(
    `(\\d+)\\s*frames${TIMES}${FPS}(\\s+(?:in|to)\\s+(?:s|secs?|seconds?))?`,
  ),
  timecodeAtFps: exactly(
    `${TIMECODE}${TIMES}${FPS}(?:\\s+(?:in|to)\\s+(frames|s|secs?|seconds?))?`,
  ),
  rateForDuration: exactly(`${RATE}${TIMES}${DURATION}`),
  durationAtRate: exactly(`${DURATION}${TIMES}${RATE}`),
  sizeInDuration: exactly(`${SIZE}\\s+(?:in|over|for)\\s+${DURATION}`),
  sizeAtRate: exactly(`${SIZE}\\s*(?:at|@)\\s*${RATE}`),
  clockIn: exactly(
    `(${CLOCK})\\s+(?:in|to)\\s+(s|secs?|seconds?|min|mins|minutes?|h|hrs?|hours?)`,
  ),
  ratioOf: exactly(`(${NUMBER})\\s*:\\s*(${NUMBER})\\s+(?:of|at)\\s+(\\d+)p?`),
  ratioWide: exactly(
    `(${NUMBER})\\s*:\\s*(${NUMBER})\\s+(?:of|at)\\s+(\\d+)\\s*(?:px\\s*)?(wide|width|tall|high|height)`,
  ),
  wideRatio: exactly(
    `(\\d+)\\s*(?:px\\s*)?(wide|width|tall|high|height)\\s+(?:at|in|of)\\s+(${NUMBER})\\s*:\\s*(${NUMBER})`,
  ),
  ratioOfSize: exactly(
    `(?:aspect ratio|aspect|ratio)\\s+(?:of\\s+)?(\\d+)\\s*[x×*]\\s*(\\d+)`,
  ),
  sizeRatio: exactly(
    `(\\d+)\\s*[x×*]\\s*(\\d+)\\s+(?:in |as |as an? )?(?:aspect ratio|aspect|ratio)`,
  ),
};

/** Rates written short that are really a fraction: 29.97 is 30000/1001. */
const NTSC: Record<string, number> = {
  '23.976': 24000 / 1001,
  '23.98': 24000 / 1001,
  '29.97': 30000 / 1001,
  '47.952': 48000 / 1001,
  '59.94': 60000 / 1001,
  '119.88': 120000 / 1001,
};

const realFps = (text: string) =>
  Object.hasOwn(NTSC, text) ? NTSC[text] : Number(text);

const BITS: Record<string, number> = {
  b: 1,
  kb: 1e3,
  Mb: 1e6,
  Gb: 1e9,
  B: 8,
  kB: 8e3,
  MB: 8e6,
  GB: 8e9,
  TB: 8e12,
  KiB: 8 * 2 ** 10,
  MiB: 8 * 2 ** 20,
  GiB: 8 * 2 ** 30,
};

const RATES: Record<string, number> = { kbps: 1e3, mbps: 1e6, gbps: 1e9 };

function bitsOf(word: string): number | null {
  const unit = unitOf(word);
  return unit && Object.hasOwn(BITS, unit.name) ? BITS[unit.name] : null;
}

/** A rate's bits a second: "Mbps", "MB/s". */
function rateOf(word: string): number | null {
  const over = /^([a-z]+)(?:\/s(?:ec)?| per second)$/i.exec(word);
  if (over) return bitsOf(over[1]);
  if (/^[kmg]Bps$/i.test(word) && word[1] === 'B') return bitsOf(`${word[0]}B`);
  const name = unitOf(word)?.name ?? '';
  return Object.hasOwn(RATES, name) ? RATES[name] : null;
}

/** A duration's seconds; null if its minutes or seconds go past 59. */
function secondsOf(text: string): number | null {
  if (text.includes(':')) {
    const parts = text.split(':').map(Number);
    if (parts.slice(1).some((part) => part >= 60)) return null;
    return parts.reduce((total, part) => total * 60 + part, 0);
  }
  let total = 0;
  for (const [, amount, unit] of text.matchAll(
    new RegExp(`(${NUMBER})\\s*([a-z]+)`, 'gi'),
  )) {
    const scale = /^h/i.test(unit) ? 3600 : /^m/i.test(unit) ? 60 : 1;
    total += Number(amount) * scale;
  }
  return total;
}

const pad = (value: number) => String(value).padStart(2, '0');

/** Seconds as a clock shows them: "2:30", "1:02:30". */
function clock(seconds: number): string {
  const whole = Math.round(seconds);
  const hours = Math.floor(whole / 3600);
  const minutes = Math.floor((whole % 3600) / 60);
  return hours > 0
    ? `${hours}:${pad(minutes)}:${pad(whole % 60)}`
    : `${minutes}:${pad(whole % 60)}`;
}

const COMMON_RATIOS: [number, number][] = [
  [16, 9],
  [9, 16],
  [4, 3],
  [3, 4],
  [1, 1],
  [4, 5],
  [5, 4],
  [3, 2],
  [2, 3],
  [16, 10],
  [21, 9],
];

const gcd = (a: number, b: number): number => (b === 0 ? a : gcd(b, a % b));

/** Width and height, as the ratio asks, with one side given. Video sides are
 *  even, so one that comes out uneven is the nearest that is. */
function sized(known: number, scale: number): [number, boolean] {
  const exact = tidy(known * scale);
  return Number.isInteger(exact)
    ? [exact, true]
    : [2 * Math.round(exact / 2), false];
}

/** The answer to a question of video; `text` has its numbers made plain,
 *  and the answer's are written with the decimal sign chosen. */
export function readMedia(
  text: string,
  numbers: NumberStyle,
): CalcOutcome | null {
  const number = (value: number) => write(tidy(value), numbers, false);
  /** To three figures, which is plenty for a bitrate. */
  const about = (value: number) => {
    const rounded =
      value >= 1000 ? Math.round(value) : Number(value.toPrecision(3));
    return { text: number(rounded), exact: tidy(value) === rounded };
  };
  const answer = (
    amount: number,
    unit: string,
    expression: string,
    extra: { exact?: boolean; tool?: CalcOutcome['tool'] } = {},
  ): CalcOutcome => ({
    result: `${extra.exact === false ? '≈' : ''}${write(tidy(amount), numbers, true)} ${unit}`,
    copy: `${number(amount)} ${unit}`,
    expression,
    ...(extra.tool && { tool: extra.tool }),
  });
  const said = (duration: string, seconds: number) =>
    duration.includes(':') ? duration : clock(seconds);

  const framesIn = (duration: string, fps: string) => {
    const seconds = secondsOf(duration);
    const rate = realFps(fps);
    if (seconds === null || rate <= 0) return null;
    const frames = seconds * rate;
    const whole = Math.round(frames);
    return answer(
      whole,
      whole === 1 ? 'frame' : 'frames',
      `${said(duration, seconds)} at ${number(Number(fps))} fps`,
      { exact: Math.abs(frames - whole) < 1e-6 },
    );
  };

  let match = PATTERNS.durationAtFps.exec(text);
  if (match) return framesIn(match[1], match[2]);
  match = PATTERNS.fpsForDuration.exec(text);
  if (match) return framesIn(match[2], match[1]);

  match = PATTERNS.framesAtFps.exec(text);
  if (match) {
    const frames = Number(match[1]);
    const rate = realFps(match[2]);
    if (rate <= 0) return null;
    const expression = `${number(frames)} frames at ${number(Number(match[2]))} fps`;
    if (match[3]) return answer(frames / rate, 's', expression);
    // Timecode counts whole frames a second, whatever the real rate.
    const base = Math.round(rate);
    if (base < 1) return null;
    const seconds = Math.floor(frames / base);
    const code = [
      Math.floor(seconds / 3600),
      Math.floor((seconds % 3600) / 60),
      seconds % 60,
      frames % base,
    ]
      .map(pad)
      .join(':');
    return { result: code, copy: code, expression };
  }

  match = PATTERNS.timecodeAtFps.exec(text);
  if (match) {
    const [hours, minutes, seconds, extra] = match.slice(1, 5).map(Number);
    const rate = realFps(match[5]);
    const base = Math.round(rate);
    if (minutes >= 60 || seconds >= 60 || extra >= base) return null;
    const frames = (hours * 3600 + minutes * 60 + seconds) * base + extra;
    const expression = `${match.slice(1, 5).join(':')} at ${number(Number(match[5]))} fps`;
    return /^s/i.test(match[6] ?? '')
      ? answer(frames / rate, 's', expression)
      : answer(frames, 'frames', expression);
  }

  const sizeOf = (rate: number, value: string, unit: string, dur: string) => {
    const seconds = secondsOf(dur);
    if (seconds === null) return null;
    const bytes = (rate * Number(value) * seconds) / 8;
    const [scale, label] =
      bytes >= 1e9 ? [1e9, 'GB'] : bytes >= 1e6 ? [1e6, 'MB'] : [1e3, 'KB'];
    const named = unitOf(unit)?.label ?? unit.replace(/ per second/i, '/s');
    return answer(
      bytes / scale,
      label,
      `${number(Number(value))} ${named} for ${said(dur, seconds)}`,
      { tool: 'compress-video' },
    );
  };

  match = PATTERNS.rateForDuration.exec(text);
  const rate = match && rateOf(match[2]);
  if (match && rate) return sizeOf(rate, match[1], match[2], match[3]);
  match = PATTERNS.durationAtRate.exec(text);
  const atRate = match && rateOf(match[3]);
  if (match && atRate) return sizeOf(atRate, match[2], match[3], match[1]);

  match = PATTERNS.sizeInDuration.exec(text);
  const size = match && bitsOf(match[2]);
  if (match && size) {
    const seconds = secondsOf(match[3]);
    if (!seconds) return null;
    const bits = (size * Number(match[1])) / seconds;
    const [scale, label] =
      bits >= 1e9 ? [1e9, 'Gbps'] : bits >= 1e6 ? [1e6, 'Mbps'] : [1e3, 'Kbps'];
    const { text: value, exact } = about(bits / scale);
    return {
      result: `${exact ? '' : '≈'}${value} ${label}`,
      copy: `${value} ${label}`,
      expression: `${number(Number(match[1]))} ${unitOf(match[2])?.label} over ${said(match[3], seconds)}`,
      tool: 'compress-video',
    };
  }

  match = PATTERNS.sizeAtRate.exec(text);
  const whole = match && bitsOf(match[2]);
  const pace = match && rateOf(match[4]);
  if (match && whole && pace && Number(match[3]) > 0) {
    const seconds = (whole * Number(match[1])) / (pace * Number(match[3]));
    const time = clock(seconds);
    return {
      result: `${Math.abs(seconds - Math.round(seconds)) < 1e-6 ? '' : '≈'}${time}`,
      copy: time,
      expression: `${number(Number(match[1]))} ${unitOf(match[2])?.label} at ${number(Number(match[3]))} ${unitOf(match[4])?.label ?? match[4]}`,
      tool: 'compress-video',
    };
  }

  match = PATTERNS.clockIn.exec(text);
  if (match) {
    const seconds = secondsOf(match[1]);
    if (seconds === null) return null;
    const [scale, label] = /^h/i.test(match[2])
      ? [3600, 'h']
      : /^m/i.test(match[2])
        ? [60, 'min']
        : [1, 's'];
    return answer(seconds / scale, label, `${match[1]} → ${label}`);
  }

  const frame = (
    a: string,
    b: string,
    side: number,
    given: 'width' | 'height' | 'short',
  ): CalcOutcome | null => {
    const ratio = Number(a) / Number(b);
    if (!Number.isFinite(ratio) || ratio <= 0 || side < 1 || side > 1e6) {
      return null;
    }
    // Of 1080, as in 1080p: the shorter side.
    const byWidth = given === 'short' ? ratio < 1 : given === 'width';
    const [other, exact] = sized(side, byWidth ? 1 / ratio : ratio);
    const shown = byWidth ? `${side}×${other}` : `${other}×${side}`;
    const label = { width: 'wide', height: 'tall', short: '' }[given];
    return {
      result: (exact ? '' : '≈') + shown,
      copy: shown.replace('×', 'x'),
      expression: `${a}:${b} of ${side}${label && ` ${label}`}`,
      tool: 'change-aspect-ratio',
    };
  };
  const sideOf = (word: string) => (/^w/i.test(word) ? 'width' : 'height');

  match = PATTERNS.ratioOf.exec(text);
  if (match) return frame(match[1], match[2], Number(match[3]), 'short');
  match = PATTERNS.ratioWide.exec(text);
  if (match)
    return frame(match[1], match[2], Number(match[3]), sideOf(match[4]));
  match = PATTERNS.wideRatio.exec(text);
  if (match)
    return frame(match[3], match[4], Number(match[1]), sideOf(match[2]));

  match = PATTERNS.sizeRatio.exec(text) ?? PATTERNS.ratioOfSize.exec(text);
  if (match) {
    const [width, height] = [Number(match[1]), Number(match[2])];
    const common = gcd(width, height);
    if (width < 1 || height < 1) return null;
    const ratio = `${width / common}:${height / common}`;
    // 1366×768 is 683:384, which tells nobody that it's 16:9.
    const near =
      Math.max(width, height) / common > 21
        ? COMMON_RATIOS.find(
            ([a, b]) => Math.abs(width / height / (a / b) - 1) < 0.01,
          )
        : undefined;
    return {
      result: near ? `${ratio} (≈${near.join(':')})` : ratio,
      copy: ratio,
      expression: `${width}×${height}`,
      tool: 'change-aspect-ratio',
    };
  }
  return null;
}
