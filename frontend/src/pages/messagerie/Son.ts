import { useEffect, useRef, useSyncExternalStore } from "react";

// The sound of a new message (Mohammad's wish, v1 had none): a short soft
// two-note chime, drawn with Web Audio so no file ships. It plays when the
// unread count grows (a message from someone else, outside muted
// conversations), at most once every 2 s. On by default, switched off per
// browser from the Messagerie list header.

const CLE = "messagerie-son";
const ecouteurs = new Set<() => void>();

export function sonActive(): boolean {
  try {
    return localStorage.getItem(CLE) !== "off";
  } catch {
    return true;
  }
}

export function basculerSon() {
  try {
    localStorage.setItem(CLE, sonActive() ? "off" : "on");
  } catch {
    // Private browsing: nothing to remember.
  }
  for (const f of ecouteurs) f();
}

export function useSonActive(): boolean {
  return useSyncExternalStore(
    (f) => {
      ecouteurs.add(f);
      const ailleurs = (e: StorageEvent) => e.key === CLE && f();
      window.addEventListener("storage", ailleurs);
      return () => {
        ecouteurs.delete(f);
        window.removeEventListener("storage", ailleurs);
      };
    },
    sonActive,
    () => true,
  );
}

let contexte: AudioContext | null = null;

export function jouerSon() {
  const Ctor = typeof window !== "undefined" ? (window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext) : undefined;
  if (!Ctor) return;
  try {
    contexte ??= new Ctor();
    if (contexte.state === "suspended") void contexte.resume();
    const t = contexte.currentTime;
    // E5 then A5, sine, each with a quick attack and a soft tail.
    [
      [659.25, 0],
      [880, 0.11],
    ].forEach(([frequence, decalage]) => {
      const osc = contexte!.createOscillator();
      const gain = contexte!.createGain();
      osc.type = "sine";
      osc.frequency.value = frequence!;
      gain.gain.setValueAtTime(0, t + decalage!);
      gain.gain.linearRampToValueAtTime(0.09, t + decalage! + 0.015);
      gain.gain.exponentialRampToValueAtTime(0.0001, t + decalage! + 0.42);
      osc.connect(gain).connect(contexte!.destination);
      osc.start(t + decalage!);
      osc.stop(t + decalage! + 0.45);
    });
  } catch {
    // No audio device, or blocked before any interaction: stay silent.
  }
}

const ECART = 2_000;

// Plays when `total` grows after the first reading (no sound on page load).
export function useSonDesNouveaux(total: number | null, jouer: () => void = jouerSon) {
  const avant = useRef<number | null>(null);
  const dernier = useRef(0);
  useEffect(() => {
    if (total === null) return;
    const precedent = avant.current;
    avant.current = total;
    if (precedent === null || total <= precedent || !sonActive()) return;
    const maintenant = Date.now();
    if (maintenant - dernier.current < ECART) return;
    dernier.current = maintenant;
    jouer();
  }, [total, jouer]);
}
