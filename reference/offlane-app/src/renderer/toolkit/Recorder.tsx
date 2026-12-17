import {
  type ReactNode,
  useCallback,
  useEffect,
  useRef,
  useState,
} from 'react';

import {
  NO_SYSTEM_AUDIO,
  recordSources,
} from 'offlane-core/shared/media/recordInputs';
import type {
  Options,
  SelectSetting,
  SettingValue,
} from 'offlane-core/shared/tools';
import type { SavedFile } from 'offlane-core/shared/types';
import { ChevronDown, Mic, Play, Square } from '../components/icons';
import type { RecordInput } from './inputs';
import { leftoverQuestion } from './leftover';
import { Pause } from './playerIcons';
import { SelectMenu } from './SelectMenu';
import { smallButton, tile, zone } from './styles';
import { WavRecorder } from './wavRecorder';

export type RecordState =
  | 'idle'
  | 'starting'
  | 'recording'
  | 'paused'
  | 'saving'
  | 'done';

/** A recording the app didn't finish when it last ran (see `useRecording`). */
type LeftoverRecording = { id: string; when: number };

/** What `useRecording` gives a page. */
export type Recording = ReturnType<typeof useRecording>;

/** Why the microphone couldn't be used, in words a person can act on. */
export function micError(error: unknown) {
  const name = error instanceof DOMException ? error.name : '';
  if (name === 'NotAllowedError' || name === 'SecurityError') {
    return navigator.userAgent.includes('Mac')
      ? 'Offlane isn’t allowed to use the microphone. Allow it in System Settings › Privacy & Security › Microphone, then try again.'
      : 'Offlane isn’t allowed to use the microphone.';
  }
  if (name === 'NotFoundError') return 'No microphone was found.';
  // The microphone asked for by name went between being listed and used;
  // Chromium says so with an error that isn't a DOMException.
  if ((error as { name?: unknown } | null)?.name === 'OverconstrainedError') {
    return 'That microphone isn’t connected. Choose another, then try again.';
  }
  if (name === 'NotReadableError') {
    return 'The microphone is in use by another app.';
  }
  return error instanceof Error ? error.message : String(error);
}

/** Stops every track of `streams`: the microphone and the Mac's sound are
 *  let go. */
export const stopTracks = (streams: readonly MediaStream[]) => {
  for (const stream of streams) {
    for (const track of stream.getTracks()) track.stop();
  }
};

/**
 * The Mac's own sound, as main gives it to Record Audio and Record Meeting
 * (see main/media/systemAudio.ts): getDisplayMedia must ask for a picture
 * too, which is of this page only and is stopped at once, unkept.
 */
export async function systemSound(): Promise<MediaStream> {
  let display: MediaStream;
  try {
    display = await navigator.mediaDevices.getDisplayMedia({
      video: true,
      audio: true,
    });
  } catch {
    throw new Error(NO_SYSTEM_AUDIO);
  }
  for (const track of display.getVideoTracks()) {
    track.stop();
    display.removeTrack(track);
  }
  if (display.getAudioTracks().length === 0) {
    stopTracks([display]);
    throw new Error(NO_SYSTEM_AUDIO);
  }
  return display;
}

/**
 * Records from the microphone, the Mac's own sound, or both mixed into one
 * take, as `start`'s Input choice says, as WAV: the one kind of file both
 * engines read. The microphone is taken as it is:
 * no echo cancelling, noise suppression or volume levelling (Clean Up
 * Audio does that, if wanted). `pause` holds the take, clock and all, and
 * `resume` goes on with it in the same file.
 * Each second's piece is written to disk by the main process as it comes,
 * so a crash or a closed window keeps the recording; on stop it is
 * finished and `file` is set, and a tool then runs on it like a dropped
 * file. Leaving the page throws away a recording in progress. `meter` is a
 * bar whose width follows the input level, drawn without re-rendering the
 * page.
 *
 * `leftover` is a recording the app didn't finish when it last ran, offered
 * once (see `Recorder`): `keepLeftover` makes it this page's file,
 * `deleteLeftover` throws it away.
 *
 * With `save`, a finished take (or one left from before) is handed to it
 * in place of being made this page's file: the Recordings Library keeps
 * its takes itself, and answers null, as there is then no file to run on.
 */
export function useRecording(
  save: (id: string) => Promise<SavedFile | null> = (id) =>
    window.tools.recording.finish(id),
) {
  /** The latest, as a take outlasts the render it was started in. */
  const saving = useRef(save);
  saving.current = save;
  const [state, setState] = useState<RecordState>('idle');
  const [file, setFile] = useState<SavedFile | null>(null);
  const [error, setError] = useState('');
  const [leftover, setLeftover] = useState<LeftoverRecording | null>(null);
  /** Why the Mac's own sound can't be recorded here, null when it can, and
   *  undefined until main has said. */
  const [systemReason, setSystemReason] = useState<string | null>();
  /** Moves on at each take, so the clock starts again from nought. */
  const [take, setTake] = useState(0);
  const meter = useRef<HTMLSpanElement>(null);
  const live = useRef<{
    /** Everything taken from: the microphone, the Mac's sound, or both. */
    streams: MediaStream[];
    recorder: WavRecorder;
    audio: AudioContext;
    frame: number;
    /** The recording's id in main, which each piece is sent with. */
    id: string;
    /** The pieces sent so far, in order: finishing waits for them. */
    writes: Promise<void>;
    /** Thrown away: pieces still to come are dropped. */
    dropped: boolean;
  } | null>(null);
  /** Asked once for a recording left from before, however often the
   *  recorder is shown. */
  const askedLeftover = useRef(false);
  /** The offer has been answered, Keep or Delete: a second press of
   *  either, however quick, does nothing. */
  const answered = useRef(false);
  /** Moves on at each Start Over and when the page is left: what was on
   *  its way from before (a start, a save) then comes to nothing. */
  const epoch = useRef(0);
  /** A start, or an answer to the offer, is under way: a second press,
   *  however quick, waits. */
  const busy = useRef(false);
  const seconds = useStopwatch(state === 'recording', take);

  // Asked once: whether the Mac's own sound can be had, for the Input menu.
  useEffect(() => {
    let current = true;
    Promise.resolve()
      .then(() => window.tools.recording.systemAudio())
      .then(
        (reason) => current && setSystemReason(reason),
        () => {},
      );
    return () => {
      current = false;
    };
  }, []);

  /** Lets go of what it records from and stops the meter. */
  const release = () => {
    const current = live.current;
    if (!current) return;
    live.current = null;
    cancelAnimationFrame(current.frame);
    stopTracks(current.streams);
    void current.audio.close();
    if (meter.current) meter.current.style.transform = 'scaleX(0)';
  };

  /** Stops a recording in progress and throws it away, on disk too. */
  const drop = () => {
    const current = live.current;
    if (!current) return;
    current.dropped = true;
    current.recorder.onstop = null;
    if (current.recorder.state !== 'inactive') current.recorder.stop();
    release();
    // After the pieces already on their way, so none comes after it.
    void current.writes
      .then(() => window.tools.recording.discard(current.id))
      .catch(() => {});
  };

  // Leaving the page: what was recorded is thrown away.
  useEffect(
    () => () => {
      epoch.current += 1;
      drop();
    },
    [],
  );

  /** Starts a take from `choice`, the Input chosen ('Microphone' if none),
   *  on the microphone `microphone` names, or the Mac's own choice. */
  const start = async (choice?: string, microphone?: string) => {
    if (live.current || busy.current) return;
    if (state === 'starting' || state === 'recording' || state === 'paused') {
      return;
    }
    const sources = recordSources(choice ?? 'Microphone');
    // Known not to work here: said, and nothing is asked of macOS.
    if (sources.system && systemReason) {
      setError(systemReason);
      return;
    }
    busy.current = true;
    const started = epoch.current;
    setError('');
    setFile(null);
    setTake((count) => count + 1);
    setState('starting');
    try {
      await begin(started, sources, microphone);
    } finally {
      busy.current = false;
    }
  };

  const begin = async (
    started: number,
    sources: ReturnType<typeof recordSources>,
    microphone?: string,
  ) => {
    /** What has been taken so far, and the graph that reads it, let go
     *  of if starting fails. */
    const streams: MediaStream[] = [];
    let audio: AudioContext | null = null;
    const letGo = () => {
      stopTracks(streams);
      void audio?.close().catch(() => {});
    };
    try {
      // The Mac's sound first, while the click that asked for it still
      // counts as one: main gives it only at a click.
      if (sources.system) streams.push(await systemSound());
      // Left, or started over, meanwhile: the microphone isn't asked for.
      if (epoch.current !== started) {
        letGo();
        return;
      }
      if (sources.microphone) {
        streams.push(
          await navigator.mediaDevices.getUserMedia({
            audio: {
              echoCancellation: false,
              noiseSuppression: false,
              autoGainControl: false,
              ...(microphone && { deviceId: { exact: microphone } }),
            },
          }),
        );
      }
      // The level is read from the take, and Both is mixed into one, in
      // the same Web Audio graph.
      audio = new AudioContext();
      const analyser = audio.createAnalyser();
      analyser.fftSize = 1024;
      // Everything taken from meets in one node, which the take is
      // recorded from.
      const take = audio.createGain();
      take.connect(analyser);
      for (const each of streams) {
        audio.createMediaStreamSource(each).connect(take);
      }
      void audio.resume().catch(() => {});
      // The Mac's sound is stereo; a microphone, one voice.
      const recorder = new WavRecorder(audio, take, sources.system ? 2 : 1);
      const id = await window.tools.recording.begin(recorder.mimeType);
      // Left, or started over, while the microphone was being asked for:
      // nothing is recorded.
      if (epoch.current !== started) {
        letGo();
        void window.tools.recording.discard(id).catch(() => {});
        return;
      }
      recorder.ondataavailable = (event) => {
        const current = live.current;
        if (event.data.size === 0 || !current || current.dropped) return;
        const piece = event.data;
        current.writes = current.writes.then(async () =>
          window.tools.recording.append(id, await piece.arrayBuffer()),
        );
        // A piece that can't be written (the disk is full) ends the
        // recording there; what was written is kept.
        current.writes.catch((writeError: unknown) => {
          if (live.current !== current || current.dropped) return;
          setError(micError(writeError));
          if (recorder.state !== 'inactive') recorder.stop();
        });
      };
      recorder.onstop = async () => {
        const current = live.current;
        release();
        if (!current) return;
        setState('saving');
        // Every piece written that could be; one that failed has said so.
        await current.writes.catch(() => {});
        try {
          const saved = await saving.current(id);
          if (epoch.current !== started) return;
          setFile(saved);
          setState('done');
        } catch (saveError) {
          if (epoch.current !== started) return;
          setError(micError(saveError));
          setState('idle');
        }
      };

      // The level: the loudest sample of each frame.
      const samples = new Float32Array(analyser.fftSize);
      const current = {
        streams,
        recorder,
        audio,
        frame: 0,
        id,
        writes: Promise.resolve(),
        dropped: false,
      };
      const tick = () => {
        analyser.getFloatTimeDomainData(samples);
        let peak = 0;
        for (const sample of samples) peak = Math.max(peak, Math.abs(sample));
        if (meter.current) {
          meter.current.style.transform = `scaleX(${Math.min(1, peak)})`;
        }
        current.frame = requestAnimationFrame(tick);
      };
      current.frame = requestAnimationFrame(tick);
      live.current = current;

      // What it records from going away (the microphone unplugged, macOS
      // ending the Mac's sound) ends the take there, kept.
      for (const each of streams) {
        for (const track of each.getAudioTracks()) {
          track.addEventListener('ended', () => {
            if (live.current === current && recorder.state !== 'inactive') {
              recorder.stop();
            }
          });
        }
      }

      // In one-second pieces, each written as it comes, so a long recording
      // isn't held in memory and a crash loses at most the last second.
      recorder.start(1000);
      setState('recording');
    } catch (startError) {
      if (live.current?.streams === streams) release();
      else letGo();
      if (epoch.current !== started) return;
      setError(micError(startError));
      setState('idle');
    }
  };

  const stop = () => {
    const recorder = live.current?.recorder;
    if (recorder && recorder.state !== 'inactive') recorder.stop();
  };

  /** Holds the take: nothing is recorded, and the clock stops, until
   *  `resume`. What was recorded so far is written to disk now. */
  const pause = () => {
    const recorder = live.current?.recorder;
    if (!recorder || recorder.state !== 'recording') return;
    recorder.pause();
    recorder.requestData();
    setState('paused');
  };

  /** Goes on with a held take, in the same file. */
  const resume = () => {
    const recorder = live.current?.recorder;
    if (!recorder || recorder.state !== 'paused') return;
    recorder.resume();
    setState('recording');
  };

  /** Back to the start, as Start Over does. */
  const reset = () => {
    epoch.current += 1;
    drop();
    setFile(null);
    setError('');
    setState('idle');
  };

  /** Asks main, once, for a recording the app didn't finish last time. */
  const askLeftover = useCallback(() => {
    if (askedLeftover.current) return;
    askedLeftover.current = true;
    window.tools.recording
      .leftover()
      .then(setLeftover)
      .catch(() => {});
  }, []);

  /** Keeps the recording left from before: it becomes this page's file,
   *  as one just recorded would. */
  const keepLeftover = async () => {
    if (!leftover || state !== 'idle' || busy.current || answered.current) {
      return;
    }
    answered.current = true;
    busy.current = true;
    const started = epoch.current;
    setLeftover(null);
    setError('');
    setState('saving');
    try {
      const saved = await saving.current(leftover.id);
      if (epoch.current !== started) return;
      setFile(saved);
      setState('done');
    } catch (keepError) {
      if (epoch.current !== started) return;
      setError(micError(keepError));
      setState('idle');
    } finally {
      busy.current = false;
    }
  };

  /** Throws the recording left from before away. */
  const deleteLeftover = () => {
    if (!leftover || answered.current) return;
    answered.current = true;
    setLeftover(null);
    void window.tools.recording.discard(leftover.id).catch(() => {});
  };

  return {
    state,
    seconds,
    file,
    error,
    meter,
    systemReason,
    start,
    stop,
    pause,
    resume,
    reset,
    leftover,
    askLeftover,
    keepLeftover,
    deleteLeftover,
  };
}

/** What `Recorder` takes as its `choice`: the tool's select option `key`,
 *  as it is set and how to set it; none without one. */
export function recordChoice<K extends string>(
  options: Options,
  key: K | undefined,
  values: Record<string, SettingValue>,
  set: (key: K, value: string) => void,
) {
  const setting = key === undefined ? undefined : options[key];
  if (key === undefined || setting?.kind !== 'select') return undefined;
  return {
    setting,
    value: String(values[key]),
    onChange: (value: string) => set(key, value),
  };
}

/** The Input menu's trigger: what is chosen, and a chevron. */
const inputTrigger = `${smallButton} mt-1 aria-expanded:bg-ink/5 aria-expanded:text-ink`;

/**
 * A record button, a running clock and the input level; while recording,
 * Pause (or Resume) and Stop. With `choice`, the tool's Input option, a
 * menu of what to record from, before a take: System Audio and Both are
 * dimmed, saying why, where the Mac's own sound can't be had.
 */
export function Recorder({
  input,
  recording,
  choice,
  locked = false,
  picker,
  onRecord,
}: {
  input: RecordInput;
  recording: Recording;
  /** The tool's option for what to record from, as it is set, and how to
   *  set it. */
  choice?: {
    setting: SelectSetting;
    value: string;
    onChange: (value: string) => void;
  };
  /** Once its recording has been run: no recording again. */
  locked?: boolean;
  /** A control of the page's own, shown before a take with the Input
   *  menu: the Recordings Library's microphone. */
  picker?: ReactNode;
  /** Starts a take, where the page has more to say than the Input: which
   *  microphone. `recording.start` with the Input chosen, without it. */
  onRecord?: () => void;
}) {
  const { state, seconds, meter, leftover, systemReason } = recording;
  const recordingNow = state === 'recording';
  const paused = state === 'paused';
  const taking = recordingNow || paused;
  const busy = state === 'starting' || state === 'saving';
  const offered = leftover !== null && state === 'idle' && !locked;
  // Chosen before a take; once there is one, Start Over goes back to it.
  const choosing = choice !== undefined && state === 'idle' && !locked;
  const needsSystem = (option: string) => recordSources(option).system;

  // Shown, it asks once whether a recording was left from before.
  const { askLeftover } = recording;
  useEffect(() => {
    if (!locked) askLeftover();
  }, [locked, askLeftover]);

  return (
    <div className={`${zone} border-line`}>
      <span className={tile}>
        <Mic size={18} />
      </span>
      <p className="pt-2 font-medium tabular-nums">
        {state === 'idle'
          ? input.title
          : state === 'starting'
            ? 'Starting…'
            : state === 'saving'
              ? 'Saving…'
              : formatClock(seconds)}
      </p>
      {recordingNow ? (
        <span
          aria-hidden
          className="mt-2 block h-1 w-40 overflow-hidden rounded-full bg-ink/10"
        >
          <span
            ref={meter}
            className="block h-full w-full origin-left scale-x-0 rounded-full bg-brand transition-transform duration-75 motion-reduce:transition-none"
          />
        </span>
      ) : paused ? (
        <p role="status" className="pt-0.5 text-ink-soft">
          Paused
        </p>
      ) : (
        <p className="pt-0.5 text-ink-soft">{input.note}</p>
      )}
      {choosing && (
        <SelectMenu
          label={choice.setting.label}
          hint={`${choice.setting.label}: ${choice.value}`}
          value={choice.value}
          choices={choice.setting.options.map((option) =>
            needsSystem(option) && systemReason
              ? [option, option, systemReason, true]
              : [option, option],
          )}
          onChange={choice.onChange}
          className={inputTrigger}
        >
          <span className="text-ink-soft">{choice.setting.label}:</span>
          {choice.value}
          <ChevronDown size={12} strokeWidth={2.25} />
        </SelectMenu>
      )}
      {state === 'idle' && !locked && picker}
      {!locked && (
        <div className="mt-2 flex gap-1">
          {taking && (
            <button
              type="button"
              onClick={paused ? recording.resume : recording.pause}
              className={smallButton}
            >
              {paused ? 'Resume' : 'Pause'}
              {paused ? <Play size={13} filled /> : <Pause size={13} />}
            </button>
          )}
          {/* Said to be off while busy, never made so: pressing Record
              or Stop would otherwise throw the focus out of the page. */}
          <button
            type="button"
            aria-disabled={busy}
            onClick={() => {
              if (busy) return;
              if (taking) recording.stop();
              else if (onRecord) onRecord();
              else void recording.start(choice?.value);
            }}
            className={`${smallButton} aria-disabled:opacity-40`}
          >
            {taking ? 'Stop' : state === 'done' ? 'Record Again' : 'Record'}
            {taking ? <Square size={13} /> : <Mic size={15} />}
          </button>
        </div>
      )}
      {offered && (
        <div className="mt-3 flex flex-col items-center gap-2 border-t border-line pt-3">
          <p role="status">{leftoverQuestion(leftover.when)}</p>
          <div className="flex gap-2">
            <button
              type="button"
              onClick={recording.deleteLeftover}
              className={smallButton}
            >
              Delete
            </button>
            <button
              type="button"
              onClick={() => void recording.keepLeftover()}
              className={smallButton}
            >
              Keep
            </button>
          </div>
        </div>
      )}
    </div>
  );
}

export const formatClock = (seconds: number) =>
  `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;

/**
 * Whole seconds counted while `running`: it holds when `running` turns
 * off and goes on from there when it turns on again, and starts from
 * nought each time `take` changes.
 */
export function useStopwatch(running: boolean, take = 0) {
  const [seconds, setSeconds] = useState(0);
  /** Milliseconds counted before `running` last turned on. */
  const banked = useRef(0);

  useEffect(() => {
    banked.current = 0;
    setSeconds(0);
  }, [take]);

  useEffect(() => {
    if (!running) return;
    const from = performance.now();
    const counted = () =>
      Math.floor((banked.current + performance.now() - from) / 1000);
    // Often, so a pause part way through a second isn't lost or rounded up.
    const timer = setInterval(() => setSeconds(counted()), 250);
    return () => {
      clearInterval(timer);
      banked.current += performance.now() - from;
      setSeconds(Math.floor(banked.current / 1000));
    };
  }, [running]);

  return seconds;
}
