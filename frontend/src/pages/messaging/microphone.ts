// Did the microphone really give something? A recorder whose microphone stays
// mute, or that is stopped at once, still hands over a file: the WebM header
// alone (110 bytes), which nobody can play. Seen on 2027-01-02.

// Under this size (less than a second of sound), the file is decoded to be sure.
const SMALL = 4096;
// Shorter than this, in seconds, it is a click on « Arrêter », not a message.
const SHORTEST = 0.3;
// Two seconds without a sound, and the composer says so.
const QUIET_MS = 2000;
// A microphone that works always gives a little noise; a dead one gives zero.
const NOISE = 0.001;

export async function isEmptyRecording(blob: Blob): Promise<boolean> {
  if (blob.size === 0) return true;
  if (blob.size > SMALL || typeof OfflineAudioContext === "undefined") return false;
  try {
    const sound = await new OfflineAudioContext(1, 1, 48000).decodeAudioData(await blob.arrayBuffer());
    return sound.duration < SHORTEST;
  } catch {
    return true;
  }
}

// Listens to the microphone while it records: `onChange(true)` after two seconds
// without a sound since the start, `onChange(false)` at the first sound. Then it
// stops listening: a silence in the middle of a note is only a pause.
export function watchMicrophone(stream: MediaStream, onChange: (mute: boolean) => void): () => void {
  if (typeof AudioContext === "undefined") return () => {};
  let context: AudioContext;
  try {
    context = new AudioContext();
  } catch {
    return () => {};
  }
  let timer: number | undefined;
  const close = () => {
    window.clearInterval(timer);
    if (context.state !== "closed") void context.close();
  };
  try {
    const analyser = context.createAnalyser();
    context.createMediaStreamSource(stream).connect(analyser);
    const samples = new Float32Array(analyser.fftSize);
    let quiet = 0;
    let told = false;
    timer = window.setInterval(() => {
      // A context the browser keeps asleep hears nothing: it proves nothing.
      if (context.state !== "running") return;
      analyser.getFloatTimeDomainData(samples);
      if (samples.some((s) => Math.abs(s) > NOISE)) {
        if (told) onChange(false);
        close();
        return;
      }
      quiet += 100;
      if (quiet >= QUIET_MS && !told) {
        told = true;
        onChange(true);
      }
    }, 100);
  } catch {
    close();
  }
  return close;
}
