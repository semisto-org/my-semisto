import { useEffect, useState } from "react";

// The clocks of a running meeting, after the v1 `meeting-clock` controller: the
// time since the meeting started (« En réunion depuis 42 min ») and, on the
// current agenda point, the time spent against the time planned (« 35 min /
// 25 min »). They tick every 30 seconds, the display being to the minute. A
// second threshold comes BEFORE the limit: orange five minutes before the end,
// red once past it. A clock is not a live region: it never reads itself out.

export function minutesSince(iso: string, now: number = Date.now()): number {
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
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    setNow(Date.now());
    const timer = window.setInterval(() => setNow(Date.now()), 30000);
    return () => window.clearInterval(timer);
  }, [since]);
  return minutesSince(since, now);
}

const TON: Record<Tone, string> = {
  "": "",
  alerte: "text-ton-attention",
  depassement: "text-ton-erreur",
};

const TON_PILULE: Record<Tone, string> = {
  "": "border-encre/10 text-texte-discret",
  alerte: "border-ton-attention/30 text-ton-attention",
  depassement: "border-alerte/20 text-ton-erreur",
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

export function PointClock({ since, planned }: { since: string; planned: number | null | undefined }) {
  const elapsed = useElapsed(since);
  const tone = toneOf(elapsed, planned);
  return (
    <span
      className={`inline-flex items-center rounded-full border px-3 py-0.5 text-xs font-medium ${TON_PILULE[tone]}`}
      data-testid="agenda-item-duration"
      data-live="true"
      data-tone={tone || undefined}
    >
      {planned ? `${minutesLabel(elapsed)} / ${minutesLabel(planned, true)}` : minutesLabel(elapsed)}
      {tone === "depassement" && <span className="sr-only"> : temps prévu dépassé</span>}
      {tone === "alerte" && <span className="sr-only"> : bientôt la fin du temps prévu</span>}
    </span>
  );
}
