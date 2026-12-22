import { useEffect, useState } from "react";
import { maintenant } from "../../lib/horloge";

// The clocks of a running meeting, after the v1 `meeting-clock` controller: the
// time since the meeting started (« En réunion depuis 42 min ») and, on the
// current agenda point, the time spent against the time planned (« 35 min /
// 25 min »). They tick every 30 seconds, the display being to the minute. A
// second threshold comes BEFORE the limit: orange five minutes before the end,
// red once past it. A clock is not a live region: it never reads itself out.

export function minutesSince(iso: string, now: number = maintenant()): number {
  return Math.max(0, Math.floor((now - new Date(iso).getTime()) / 60000));
}

// « 42 min », « 1 h 05 », and « 2 h » for a planned duration on the hour.
export function minutesLabel(total: number, planned = false): string {
  if (total < 60) return `${total} min`;
  const h = Math.floor(total / 60);
  const m = total % 60;
  if (planned && m === 0) return `${h} h`;
  return `${h} h ${String(m).padStart(2, "0")}`;
}

export type Tone = "" | "alerte" | "depassement";

export function toneOf(elapsed: number, planned: number | null | undefined): Tone {
  if (!planned || planned <= 0) return "";
  if (elapsed > planned) return "depassement";
  if (elapsed >= Math.max(planned - 5, 0)) return "alerte";
  return "";
}

function useElapsed(since: string): number {
  const [now, setNow] = useState(() => maintenant());
  useEffect(() => {
    setNow(maintenant());
    const timer = window.setInterval(() => setNow(maintenant()), 30000);
    return () => window.clearInterval(timer);
  }, [since]);
  return minutesSince(since, now);
}

const TON: Record<Tone, string> = {
  "": "",
  alerte: "text-ton-attention",
  depassement: "text-ton-erreur",
};

export function RunningSince({ since, planned }: { since: string; planned: number | null | undefined }) {
  const elapsed = useElapsed(since);
  const tone = toneOf(elapsed, planned);
  return (
    <span className={`text-sm font-semibold ${TON[tone] || "text-ton-succes"}`} data-testid="meeting-running-since" data-tone={tone || undefined}>
      En réunion depuis {minutesLabel(elapsed)}
      {tone === "depassement" && <span className="sr-only"> : la durée prévue est dépassée</span>}
      {tone === "alerte" && <span className="sr-only"> : la fin prévue approche</span>}
    </span>
  );
}

// The big chrono of the point in progress: minutes and seconds since the
// meeting moved to it, against the time planned, with a thin bar that fills
// and takes the tone (orange five minutes before the end, red past it). It
// ticks every second but is not a live region; the full sentence is read.
export function chronoLabel(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const r = String(s % 60).padStart(2, "0");
  return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${r}` : `${String(m).padStart(2, "0")}:${r}`;
}

const TON_CHRONO: Record<Tone, { texte: string; barre: string }> = {
  "": { texte: "text-encre", barre: "bg-prune" },
  alerte: { texte: "text-ton-attention", barre: "bg-point-miel" },
  depassement: { texte: "text-ton-erreur", barre: "bg-alerte" },
};

export function PointChrono({ since, planned }: { since: string; planned: number | null | undefined }) {
  const [now, setNow] = useState(() => maintenant());
  useEffect(() => {
    setNow(maintenant());
    const timer = window.setInterval(() => setNow(maintenant()), 1000);
    return () => window.clearInterval(timer);
  }, [since]);
  const seconds = Math.max(0, (now - new Date(since).getTime()) / 1000);
  const elapsed = Math.floor(seconds / 60);
  const tone = toneOf(elapsed, planned);
  const part = planned && planned > 0 ? Math.min(100, (seconds / (planned * 60)) * 100) : 0;
  return (
    <div className="flex w-full shrink-0 flex-wrap items-baseline gap-x-2 sm:w-36 sm:flex-col sm:flex-nowrap sm:items-end sm:gap-x-0 sm:text-right" data-testid="agenda-item-duration" data-live="true" data-tone={tone || undefined}>
      <span className={`text-[2rem] leading-none font-black tabular-nums ${TON_CHRONO[tone].texte}`} aria-hidden="true">
        {chronoLabel(seconds)}
      </span>
      <span className="sr-only">
        {planned ? `${minutesLabel(elapsed)} sur ${minutesLabel(planned, true)}` : `Depuis ${minutesLabel(elapsed)}`}
        {tone === "depassement" && " : temps prévu dépassé"}
        {tone === "alerte" && " : bientôt la fin du temps prévu"}
      </span>
      {planned ? (
        <>
          <span className="mt-1 text-[13px] text-texte-discret" aria-hidden="true">
            sur {minutesLabel(planned, true)}
          </span>
          <span className="mt-2 block h-1 w-full basis-full overflow-hidden rounded-full bg-encre/[0.07]" aria-hidden="true">
            <span className={`block h-full rounded-full ${TON_CHRONO[tone].barre}`} style={{ width: `${part}%` }} />
          </span>
        </>
      ) : null}
    </div>
  );
}
