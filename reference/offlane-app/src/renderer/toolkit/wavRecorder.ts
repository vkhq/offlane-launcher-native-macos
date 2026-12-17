import { type WavFormat, pcm16, wavType } from 'offlane-core/shared/media/wav';

/** Samples taken from the graph at a time: about a tenth of a second. */
const BUFFER_FRAMES = 4096;

export type WavRecorderState = 'inactive' | 'recording' | 'paused';

/**
 * Records what a Web Audio node plays as WAV samples (16-bit PCM, the
 * format `mimeType` names), handing them on in pieces as MediaRecorder
 * does, so the page writes a take the same way whatever it is made of.
 * Only the samples are handed on; main writes the header (see
 * tools/recordings.ts). WAV is what both engines read: macOS's afconvert
 * can't read the WebM a browser records.
 *
 * It takes samples with a ScriptProcessorNode, which needs no module of
 * its own to load, as an AudioWorklet would; one channel, or two for a
 * take with the Mac's own sound in it.
 */
export class WavRecorder {
  state: WavRecorderState = 'inactive';
  readonly mimeType: string;
  /** Each piece, as MediaRecorder gives them. */
  ondataavailable: ((event: { data: Blob }) => void) | null = null;
  /** Called once, after the last piece, when the take is stopped. */
  onstop: (() => void) | null = null;

  private readonly node: ScriptProcessorNode;
  private readonly channels: number;
  /** Samples taken since the last piece. */
  private held: Uint8Array[] = [];
  private timer: ReturnType<typeof setInterval> | null = null;

  constructor(
    private readonly audio: AudioContext,
    private readonly source: AudioNode,
    channels: 1 | 2,
  ) {
    this.channels = channels;
    const format: WavFormat = { sampleRate: audio.sampleRate, channels };
    this.mimeType = wavType(format);
    this.node = audio.createScriptProcessor(BUFFER_FRAMES, channels, channels);
    // Its output is left silent: it is connected only so the graph runs
    // it, and nothing is heard twice.
    this.node.onaudioprocess = (event) => {
      if (this.state !== 'recording') return;
      const input = event.inputBuffer;
      const each: Float32Array[] = [];
      for (let channel = 0; channel < this.channels; channel++) {
        each.push(
          input.getChannelData(Math.min(channel, input.numberOfChannels - 1)),
        );
      }
      this.held.push(pcm16(each));
    };
  }

  /** Starts taking samples, handing them on every `timeslice` ms. */
  start(timeslice: number) {
    if (this.state !== 'inactive') return;
    this.source.connect(this.node);
    this.node.connect(this.audio.destination);
    this.state = 'recording';
    this.timer = setInterval(() => this.requestData(), timeslice);
  }

  /** Stops taking samples until `resume`; what is held stays. */
  pause() {
    if (this.state === 'recording') this.state = 'paused';
  }

  resume() {
    if (this.state === 'paused') this.state = 'recording';
  }

  /** Hands on what has been taken since the last piece, if anything. */
  requestData() {
    if (this.held.length === 0) return;
    const pieces = this.held;
    this.held = [];
    this.ondataavailable?.({ data: new Blob(pieces as BlobPart[]) });
  }

  /** Hands on the last piece, lets go of the graph, then calls onstop. */
  stop() {
    if (this.state === 'inactive') return;
    this.state = 'inactive';
    if (this.timer !== null) clearInterval(this.timer);
    this.timer = null;
    this.requestData();
    this.node.onaudioprocess = null;
    try {
      this.source.disconnect(this.node);
      this.node.disconnect();
    } catch {
      // Already let go of, with its graph.
    }
    // After this turn, as MediaRecorder's stop event comes.
    const done = this.onstop;
    queueMicrotask(() => done?.());
  }
}
