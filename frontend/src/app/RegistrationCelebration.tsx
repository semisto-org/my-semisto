import { useEffect, useMemo, useState, type CSSProperties } from "react";
import { useForYou, type NotifRow } from "../api/myNotifications";
import { openRecording } from "../lib/v1";

// Weekly Academy 2026-12-16: every new Academy registration is a small party.
// When My Semisto opens (or comes back into focus, as « Pour toi » refetches)
// and a registration arrived since the last party on this device, fruit falls
// from the top of the screen and a toast names the person and the session.
// The notification itself lives in « Pour toi » (kind `registration`); this
// only celebrates it once. Under prefers-reduced-motion, the toast alone.

const KEY = (userId: number) => `semisto:inscriptions-fetees:${userId}`;
// First visit on a device: only what arrived in the last day is celebrated.
const FIRST_TIME_MS = 24 * 60 * 60 * 1000;
const RAIN_DURATION_MS = 5200;
const ANNOUNCEMENT_DURATION_MS = 9000;
export const FRUITS = ["🍎", "🍐", "🍒", "🍓", "🫐", "🍑", "🍊", "🍋", "🍇", "🥝", "🍏", "🌰"];

type Celebration = { lignes: NotifRow[] };

function news(rows: NotifRow[], already: number | null, currentNow: number) {
  return rows.filter((l) => {
    const id = Math.max(...l.ids);
    if (already === null) return currentNow - new Date(l.created_at).getTime() < FIRST_TIME_MS;
    return id > already;
  });
}

function read(userId: number): number | null {
  try {
    const v = window.localStorage.getItem(KEY(userId));
    return v === null ? null : Number(v);
  } catch {
    return null;
  }
}

function write(userId: number, id: number) {
  try {
    window.localStorage.setItem(KEY(userId), String(id));
  } catch {
    // Private mode: the party may happen again, nothing breaks.
  }
}

const reducedTransaction = () =>
  typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

export function RegistrationCelebration({ userId, actif: active }: { userId: number | undefined; actif: boolean }) {
  const forYou = useForYou(active);
  const [celebration, setCelebration] = useState<Celebration | null>(null);
  const [rain, setRain] = useState(false);

  const registrations = useMemo(
    () => [...(forYou.data?.is_yours ?? []), ...(forYou.data?.has_news ?? [])].filter((l) => l.kind === "registration"),
    [forYou.data],
  );

  useEffect(() => {
    if (!active || userId === undefined || registrations.length === 0) return;
    const already = read(userId);
    const to_celebrate = news(registrations, already, Date.now());
    const max = Math.max(already ?? 0, ...registrations.flatMap((l) => l.ids));
    write(userId, max);
    if (to_celebrate.length === 0) return;
    setCelebration({ lignes: to_celebrate });
    if (!reducedTransaction()) setRain(true);
  }, [active, userId, registrations]);

  useEffect(() => {
    if (!rain) return;
    const t = window.setTimeout(() => setRain(false), RAIN_DURATION_MS);
    return () => window.clearTimeout(t);
  }, [rain]);

  if (!celebration) return null;
  return (
    <>
      {rain && <FruitRain />}
      <Announcement lignes={celebration.lignes} onEnd={() => setCelebration(null)} />
    </>
  );
}

// ~40 fruits, each with its own column, size, delay, speed, sway and spin.
// Seeded once per party, so a re-render never reshuffles them mid-fall.
export function FruitRain({ nombre: number = 40 }: { nombre?: number }) {
  const fruits = useMemo(
    () =>
      Array.from({ length: number }, (_, i) => ({
        fruit: FRUITS[i % FRUITS.length]!,
        left: Math.random() * 100,
        taille: 22 + Math.random() * 18,
        retard: Math.random() * 1400,
        duration: 2600 + Math.random() * 1800,
        drift: (Math.random() - 0.5) * 120,
        tour: (Math.random() - 0.5) * 720,
      })),
    [number],
  );
  return (
    <div aria-hidden="true" data-fruit-rain="" className="pointer-events-none fixed inset-0 z-[70] overflow-hidden">
      {fruits.map((f, i) => (
        <span
          key={i}
          className="fruit-qui-tombe absolute top-0 select-none leading-none"
          style={
            {
              left: `${f.left}%`,
              fontSize: `${f.taille}px`,
              animationDelay: `${f.retard}ms`,
              animationDuration: `${f.duration}ms`,
              "--derive": `${f.drift}px`,
              "--tour": `${f.tour}deg`,
            } as CSSProperties
          }
        >
          {f.fruit}
        </span>
      ))}
    </div>
  );
}

export function Announcement({ lignes: rows, onEnd }: { lignes: NotifRow[]; onEnd: () => void }) {
  const [pause, setPause] = useState(false);
  useEffect(() => {
    if (pause) return;
    const t = window.setTimeout(onEnd, ANNOUNCEMENT_DURATION_MS);
    return () => window.clearTimeout(t);
  }, [pause, onEnd]);

  const a = rows.length === 1 ? rows[0]! : null;
  const title = a ? "Nouvelle inscription" : `${rows.length} nouvelles inscriptions`;
  const detail = a ? [a.title, a.project].filter(Boolean).join(" · ") : [...new Set(rows.map((l) => l.project).filter(Boolean))].join(", ");

  return (
    <div role="status" aria-live="polite" className="pointer-events-none fixed inset-x-0 bottom-24 z-[71] flex justify-center px-4 lg:bottom-8">
      <div
        onMouseEnter={() => setPause(true)}
        onMouseLeave={() => setPause(false)}
        onFocus={() => setPause(true)}
        onBlur={() => setPause(false)}
        data-registration-notice=""
        className="sur-encre annonce-inscription pointer-events-auto flex w-full min-w-0 max-w-md items-center gap-3 rounded-menu bg-encre py-3 pl-3 pr-2 text-white shadow-toast"
      >
        <span aria-hidden="true" className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-white/10 text-xl">
          🍓
        </span>
        <span className="min-w-0 flex-1">
          <span className="block text-bouton font-black">{title}</span>
          {detail && <span className="line-clamp-2 block text-sm text-texte-sur-encre">{detail}</span>}
        </span>
        {a?.recording_id && (
          <a
            href={openRecording(a.recording_id)}
            className="shrink-0 rounded-full px-2 py-1 text-bouton font-black text-bourgeon no-underline hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon"
          >
            Voir
          </a>
        )}
        <button
          type="button"
          onClick={onEnd}
          aria-label="Fermer"
          className="inline-flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-texte-sur-encre hover:text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon"
        >
          <span aria-hidden="true">×</span>
        </button>
      </div>
    </div>
  );
}
