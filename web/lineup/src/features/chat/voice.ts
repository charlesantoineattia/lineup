/**
 * A voice message recorded from the microphone (MediaRecorder): what it records in (WebM
 * Opus where the browser has it, MP4 AAC on Safari), its level for the waveform, its
 * timer, and the reasons it cannot record, said in words.
 */

import { useCallback, useEffect, useRef, useState } from 'react';
import { chatCopy } from './copy';

/** The formats the hub transcribes, best first (§20.3). */
const FORMATS = ['audio/webm;codecs=opus', 'audio/ogg;codecs=opus', 'audio/mp4', 'audio/webm'];
const BARS = 28;
const MIN_MS = 600;

export type RecorderStatus = 'idle' | 'asking' | 'recording';

export interface Recording {
  blob: Blob;
  mimetype: string;
  seconds: number;
}

export function supported(): boolean {
  return (
    typeof window !== 'undefined' &&
    typeof window.MediaRecorder !== 'undefined' &&
    !!navigator.mediaDevices?.getUserMedia
  );
}

export function pickFormat(isSupported: (type: string) => boolean): string {
  return FORMATS.find((type) => isSupported(type)) ?? '';
}

export function problemOf(error: unknown): string {
  const name = (error as { name?: string } | null)?.name;
  if (name === 'NotAllowedError' || name === 'SecurityError') return chatCopy.voice.denied;
  if (name === 'NotFoundError' || name === 'OverconstrainedError') return chatCopy.voice.noDevice;
  return chatCopy.voice.failed;
}

export function useRecorder(maxSeconds: number) {
  const [status, setStatus] = useState<RecorderStatus>('idle');
  const [seconds, setSeconds] = useState(0);
  const [levels, setLevels] = useState<number[]>(() => Array(BARS).fill(0));
  const [problem, setProblem] = useState<string | null>(null);
  const parts = useRef<{
    recorder: MediaRecorder;
    stream: MediaStream;
    audio: AudioContext | null;
    started: number;
    frame: number;
    chunks: Blob[];
    finish: ((value: Recording | null) => void) | null;
    keep: boolean;
  } | null>(null);

  const release = useCallback(() => {
    const current = parts.current;
    if (!current) return;
    window.cancelAnimationFrame(current.frame);
    current.stream.getTracks().forEach((track) => track.stop());
    void current.audio?.close().catch(() => undefined);
    parts.current = null;
    setStatus('idle');
    setSeconds(0);
    setLevels(Array(BARS).fill(0));
  }, []);

  useEffect(() => release, [release]);

  /** `atLimit` receives the recording when it reaches `maxSeconds` by itself. */
  const start = useCallback(async (atLimit?: (recording: Recording | null) => void) => {
    if (parts.current || status !== 'idle') return;
    setProblem(null);
    if (!supported()) {
      setProblem(chatCopy.voice.unsupported);
      return;
    }
    setStatus('asking');
    let stream: MediaStream;
    try {
      stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true } });
    } catch (error) {
      setStatus('idle');
      setProblem(problemOf(error));
      return;
    }
    const mimetype = pickFormat((type) => MediaRecorder.isTypeSupported(type));
    const recorder = new MediaRecorder(stream, mimetype ? { mimeType: mimetype } : undefined);
    let audio: AudioContext | null = null;
    let analyser: AnalyserNode | null = null;
    try {
      audio = new AudioContext();
      analyser = audio.createAnalyser();
      analyser.fftSize = 256;
      audio.createMediaStreamSource(stream).connect(analyser);
    } catch {
      audio = null;
    }
    const state = {
      recorder,
      stream,
      audio,
      started: performance.now(),
      frame: 0,
      chunks: [] as Blob[],
      finish: (atLimit ?? null) as ((value: Recording | null) => void) | null,
      keep: true,
    };
    parts.current = state;
    recorder.ondataavailable = (event) => {
      if (event.data.size) state.chunks.push(event.data);
    };
    recorder.onstop = () => {
      const elapsed = (performance.now() - state.started) / 1000;
      const type = recorder.mimeType || mimetype || 'audio/webm';
      const done = state.finish;
      release();
      if (!state.keep) return done?.(null);
      if (elapsed * 1000 < MIN_MS) {
        setProblem(chatCopy.voice.tooShort);
        return done?.(null);
      }
      done?.({ blob: new Blob(state.chunks, { type }), mimetype: type.split(';')[0]!, seconds: elapsed });
    };
    const samples = analyser ? new Uint8Array(analyser.frequencyBinCount) : null;
    const tick = () => {
      const elapsed = (performance.now() - state.started) / 1000;
      setSeconds(elapsed);
      if (analyser && samples) {
        analyser.getByteTimeDomainData(samples);
        let peak = 0;
        for (const value of samples) peak = Math.max(peak, Math.abs(value - 128) / 128);
        setLevels((previous) => [...previous.slice(1), Math.min(1, peak * 1.6)]);
      }
      if (elapsed >= maxSeconds && recorder.state === 'recording') recorder.stop();
      else state.frame = window.requestAnimationFrame(tick);
    };
    recorder.start(250);
    setStatus('recording');
    state.frame = window.requestAnimationFrame(tick);
  }, [maxSeconds, release, status]);

  /** Ends the recording: the message to send, or null when cancelled or too short. */
  const stop = useCallback((keep = true): Promise<Recording | null> => {
    const current = parts.current;
    if (!current || current.recorder.state !== 'recording') return Promise.resolve(null);
    current.keep = keep;
    return new Promise((resolve) => {
      current.finish = resolve;
      current.recorder.stop();
    });
  }, []);

  return { status, seconds, levels, problem, start, stop, clearProblem: () => setProblem(null) };
}
