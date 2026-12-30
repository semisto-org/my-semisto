import { useEffect, useRef, useSyncExternalStore } from "react";

// The sound of a new message (Mohammad's wish, v1 had none): a short soft
// two-note chime, drawn with Web Audio so no file ships. It plays when the
// unread count grows (a message from someone else, outside muted
// conversations), at most once every 2 s. On by default, switched off per
// browser from the Messagerie list header.

const KEY = "messagerie-son";
const listeners = new Set<() => void>();

export function sonActive(): boolean {
  try {
    return localStorage.getItem(KEY) !== "off";
  } catch {
    return true;
  }
}

export function toggleSon() {
  try {
    localStorage.setItem(KEY, sonActive() ? "off" : "on");
  } catch {
    // Private browsing: nothing to remember.
  }
  for (const f of listeners) f();
}

export function useSonActive(): boolean {
  return useSyncExternalStore(
    (f) => {
      listeners.add(f);
      const elsewhere = (e: StorageEvent) => e.key === KEY && f();
      window.addEventListener("storage", elsewhere);
      return () => {
        listeners.delete(f);
        window.removeEventListener("storage", elsewhere);
      };
    },
    sonActive,
    () => true,
  );
}

let context: AudioContext | null = null;

export function playSon() {
  const Ctor = typeof window !== "undefined" ? (window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext) : undefined;
  if (!Ctor) return;
  try {
    context ??= new Ctor();
    if (context.state === "suspended") void context.resume();
    const t = context.currentTime;
    // E5 then A5, sine, each with a quick attack and a soft tail.
    [
      [659.25, 0],
      [880, 0.11],
    ].forEach(([frequency, offset]) => {
      const osc = context!.createOscillator();
      const gain = context!.createGain();
      osc.type = "sine";
      osc.frequency.value = frequency!;
      gain.gain.setValueAtTime(0, t + offset!);
      gain.gain.linearRampToValueAtTime(0.09, t + offset! + 0.015);
      gain.gain.exponentialRampToValueAtTime(0.0001, t + offset! + 0.42);
      osc.connect(gain).connect(context!.destination);
      osc.start(t + offset!);
      osc.stop(t + offset! + 0.45);
    });
  } catch {
    // No audio device, or blocked before any interaction: stay silent.
  }
}

const GAP = 2_000;

// Plays when `total` grows after the first reading (no sound on page load).
export function useNewSon(total: number | null, play: () => void = playSon) {
  const before = useRef<number | null>(null);
  const last = useRef(0);
  useEffect(() => {
    if (total === null) return;
    const previous = before.current;
    before.current = total;
    if (previous === null || total <= previous || !sonActive()) return;
    const currentNow = Date.now();
    if (currentNow - last.current < GAP) return;
    last.current = currentNow;
    play();
  }, [total, play]);
}
