import { useEffect, useState } from "react";
import { chronoLabel, minutesLabel, toneOf } from "../MeetingClock";
import { maintenant } from "../../../lib/horloge";

// Le chrono du point en cours, en grand : minutes et secondes depuis qu'on y
// est, contre le temps prévu, avec sa barre. Trois tons : normal, miel à cinq
// minutes de la fin, vermillon au-delà (il affiche alors « +4:12 », le temps de
// trop). Dès le miel, les organisateurs ont « +5 min » (le point s'allonge) et,
// une fois dépassé, « Point suivant ». Ce n'est pas une région vivante : on lit
// la phrase entière, pas chaque seconde.

export function useMaintenant(pas = 1000): number {
  const [now, setNow] = useState(() => maintenant());
  useEffect(() => {
    const t = window.setInterval(() => setNow(maintenant()), pas);
    return () => window.clearInterval(t);
  }, [pas]);
  return now;
}

export function Chrono({
  since,
  planned,
  organise,
  onPlus5,
  onSuivant,
  compact = false,
  debut = false,
}: {
  since: string;
  planned: number | null;
  organise: boolean;
  onPlus5: () => void;
  onSuivant: () => void;
  compact?: boolean;
  // Phone: aligned left under the title, without « Point suivant » (the
  // footer's « Traité » does it).
  debut?: boolean;
}) {
  const now = useMaintenant();
  const secondes = Math.max(0, (now - new Date(since).getTime()) / 1000);
  const ecoule = Math.floor(secondes / 60);
  const ton = toneOf(ecoule, planned);
  const depasse = ton === "depassement" && planned != null;
  const reste = planned ? Math.max(0, planned - ecoule) : null;
  const part = planned ? Math.min(100, (secondes / (planned * 60)) * 100) : 0;
  const carte =
    ton === "depassement" ? "bg-[#fbe4dc] shadow-[inset_0_0_0_1.5px_#c2410c]" : ton === "alerte" ? "bg-tuile-ble shadow-[inset_0_0_0_1.5px_#e8b93a]" : "bg-white shadow-carte-douce";
  const chiffre = ton === "depassement" ? "text-alerte" : ton === "alerte" ? "text-ton-attention" : "text-encre";
  const barre = ton === "depassement" ? "bg-alerte" : ton === "alerte" ? "bg-point-miel" : "bg-vert-action";
  const sousTitre = !planned
    ? `depuis ${minutesLabel(ecoule)}`
    : depasse
      ? `dépassé · prévu ${minutesLabel(planned, true)}`
      : `sur ${minutesLabel(planned, true)} · reste ${minutesLabel(reste ?? 0)}`;
  const affichage = depasse ? `+${chronoLabel(secondes - planned * 60)}` : chronoLabel(secondes);

  return (
    <div className={`flex ${compact ? "flex-nowrap" : "flex-wrap"} items-center gap-2 ${debut ? "justify-start" : "justify-end"}`} data-testid="focus-chrono" data-tone={ton || undefined}>
      <div className={`flex items-center gap-3 rounded-2xl px-4 py-2 ${carte}`}>
        <span className={`font-black tabular-nums leading-none ${compact ? "text-2xl" : "text-[30px]"} ${chiffre}`} aria-hidden="true">
          {affichage}
        </span>
        <span className={`flex flex-col gap-1 ${compact ? "min-w-[100px]" : "min-w-[118px]"}`}>
          <span className={`text-xs ${depasse ? "font-bold text-ton-erreur" : "text-texte-discret"}`} aria-hidden="true">
            {sousTitre}
          </span>
          {planned ? (
            <span className="block h-1 w-full overflow-hidden rounded-full bg-encre/[0.08]" aria-hidden="true">
              <span className={`block h-full rounded-full ${barre}`} style={{ width: `${depasse ? 100 : part}%` }} />
            </span>
          ) : null}
        </span>
        <span className="sr-only">
          {planned ? `${minutesLabel(ecoule)} sur ${minutesLabel(planned, true)}` : `Depuis ${minutesLabel(ecoule)}`}
          {depasse && " : temps prévu dépassé"}
          {ton === "alerte" && " : bientôt la fin du temps prévu"}
        </span>
      </div>
      {organise && planned != null && ton !== "" && (
        <button
          type="button"
          onClick={onPlus5}
          className="h-10 rounded-full border-[1.5px] border-encre/20 bg-white px-3.5 text-sm font-bold text-encre hover:border-prune focus-visible:outline-2 focus-visible:outline-prune"
          data-testid="focus-plus5"
        >
          +5 min
        </button>
      )}
      {organise && depasse && !debut && (
        <button
          type="button"
          onClick={onSuivant}
          className="h-10 rounded-full bg-encre px-4 text-sm font-bold text-white hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-prune"
          data-testid="focus-next"
        >
          Point suivant
        </button>
      )}
    </div>
  );
}
