import { useEffect, useState } from "react";
import { labelTimer, minutesLabel, toneOf } from "../MeetingClock";
import { currentNow } from "../../../lib/clock";

// Le chrono du point en cours, en grand : minutes et secondes depuis qu'on y
// est, contre le temps prévu, avec sa barre. Trois tons : normal, miel à cinq
// minutes de la fin, vermillon au-delà (il affiche alors « +4:12 », le temps de
// trop). Dès le miel, les organisateurs ont « +5 min » (le point s'allonge) et,
// une fois dépassé, « Point suivant ». Ce n'est pas une région vivante : on lit
// la phrase entière, pas chaque seconde.

export function useNow(not = 1000): number {
  const [now, setNow] = useState(() => currentNow());
  useEffect(() => {
    const t = window.setInterval(() => setNow(currentNow()), not);
    return () => window.clearInterval(t);
  }, [not]);
  return now;
}

export function Timer({
  since,
  planned,
  organized,
  onMore5,
  onNext,
  compact = false,
  debut: start = false,
}: {
  since: string;
  planned: number | null;
  organized: boolean;
  onMore5: () => void;
  onNext: () => void;
  compact?: boolean;
  // Phone: aligned left under the title, without « Point suivant » (the
  // footer's « Traité » does it).
  debut?: boolean;
}) {
  const now = useNow();
  const seconds = Math.max(0, (now - new Date(since).getTime()) / 1000);
  const elapsed = Math.floor(seconds / 60);
  const your = toneOf(elapsed, planned);
  const exceeded = your === "depassement" && planned != null;
  const remainder = planned ? Math.max(0, planned - elapsed) : null;
  const part = planned ? Math.min(100, (seconds / (planned * 60)) * 100) : 0;
  const card =
    your === "depassement" ? "bg-[#fbe4dc] shadow-[inset_0_0_0_1.5px_#c2410c]" : your === "alerte" ? "bg-tuile-ble shadow-[inset_0_0_0_1.5px_#e8b93a]" : "bg-white shadow-carte-douce";
  const figure = your === "depassement" ? "text-alerte" : your === "alerte" ? "text-ton-attention" : "text-encre";
  const bar = your === "depassement" ? "bg-alerte" : your === "alerte" ? "bg-point-miel" : "bg-vert-action";
  const subtitle = !planned
    ? `depuis ${minutesLabel(elapsed)}`
    : exceeded
      ? `dépassé · prévu ${minutesLabel(planned, true)}`
      : `sur ${minutesLabel(planned, true)} · reste ${minutesLabel(remainder ?? 0)}`;
  const display = exceeded ? `+${labelTimer(seconds - planned * 60)}` : labelTimer(seconds);

  return (
    <div className={`flex ${compact ? "flex-nowrap" : "flex-wrap"} items-center gap-2 ${start ? "justify-start" : "justify-end"}`} data-testid="focus-chrono" data-tone={your || undefined}>
      <div className={`flex items-center gap-3 rounded-2xl px-4 py-2 ${card}`}>
        <span className={`font-black tabular-nums leading-none ${compact ? "text-2xl" : "text-[30px]"} ${figure}`} aria-hidden="true">
          {display}
        </span>
        <span className={`flex flex-col gap-1 ${compact ? "min-w-[100px]" : "min-w-[118px]"}`}>
          <span className={`text-xs ${exceeded ? "font-bold text-ton-erreur" : "text-texte-discret"}`} aria-hidden="true">
            {subtitle}
          </span>
          {planned ? (
            <span className="block h-1 w-full overflow-hidden rounded-full bg-encre/[0.08]" aria-hidden="true">
              <span className={`block h-full rounded-full ${bar}`} style={{ width: `${exceeded ? 100 : part}%` }} />
            </span>
          ) : null}
        </span>
        <span className="sr-only">
          {planned ? `${minutesLabel(elapsed)} sur ${minutesLabel(planned, true)}` : `Depuis ${minutesLabel(elapsed)}`}
          {exceeded && " : temps prévu dépassé"}
          {your === "alerte" && " : bientôt la fin du temps prévu"}
        </span>
      </div>
      {organized && planned != null && your !== "" && (
        <button
          type="button"
          onClick={onMore5}
          className="h-10 rounded-full border-[1.5px] border-encre/20 bg-white px-3.5 text-sm font-bold text-encre hover:border-prune focus-visible:outline-2 focus-visible:outline-prune"
          data-testid="focus-plus5"
        >
          +5 min
        </button>
      )}
      {organized && exceeded && !start && (
        <button
          type="button"
          onClick={onNext}
          className="h-10 rounded-full bg-encre px-4 text-sm font-bold text-white hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-prune"
          data-testid="focus-next"
        >
          Point suivant
        </button>
      )}
    </div>
  );
}
