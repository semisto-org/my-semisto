import type { Remaining } from "../../../api/academyPreview";
import { Avatar } from "../../../ui/Avatar";
import { Card } from "../../../ui/Card";
import { FOCUS } from "../../../ui/Button";
import { CardHead, homeCard, line, muted, plural } from "../../home/parts";
import { euros, AppLink } from "../SessionHeader";
import { longDay } from "./days";

// « Ce qu'il reste à faire pour cette étape »: one line per gesture that is missing, with the page where it is made.
// The lines come from the session itself (`Academio::SessionRemaining`): they go away once the thing is done.

type Sentence = { title: string; detail: string; action: string };

function sentence(r: Remaining): Sentence {
  const n = r.count ?? 0;
  const day = r.date ? longDay(r.date) : "";
  switch (r.kind) {
    case "price":
      return { title: "Fixer le prix", detail: "Aucun tarif pour l'instant", action: "Fixer" };
    case "place":
      return { title: "Choisir le lieu", detail: "Pas encore renseigné", action: "Choisir" };
    case "seance":
      return { title: "Ajouter une première séance", detail: "Aucune date au programme", action: "Ajouter" };
    case "opening":
      return { title: "Ouvrir les inscriptions", detail: "Personne ne peut encore s'inscrire en ligne", action: "Ouvrir" };
    case "confirm_session":
      return { title: "Confirmer la session", detail: `Elle commence le ${day}`, action: "Confirmer" };
    case "confirm_registrations":
      return { title: `Confirmer ${n} ${plural(n, "inscription", "inscriptions")}`, detail: n > 1 ? `La plus ancienne date du ${day}` : `Reçue le ${day}`, action: "Confirmer" };
    case "stale_registrations":
      return { title: `Traiter ${n} ${plural(n, "inscription", "inscriptions")} sans paiement`, detail: "Rien reçu depuis plus d'un mois", action: "Traiter" };
    case "late_payments":
      return { title: `Relancer ${n} ${plural(n, "paiement", "paiements")} en retard`, detail: `${euros(r.cents ?? 0)} à recevoir`, action: "Relancer" };
    case "refunds":
      return { title: `Rembourser ${n} ${plural(n, "personne", "personnes")}`, detail: `${euros(r.cents ?? 0)} reçus avant l'annulation`, action: "Rembourser" };
    case "attendance":
      return n > 1
        ? { title: `Encoder les présences de ${n} séances`, detail: `La dernière a eu lieu le ${day}`, action: "Encoder" }
        : { title: `Encoder les présences : ${r.title}`, detail: `Séance du ${day}`, action: "Encoder" };
    case "program":
      return { title: `Écrire le déroulé : ${r.title}`, detail: `Le ${day}, dans le Programme`, action: "Écrire" };
    case "closing":
      return { title: "Clôturer le bilan", detail: "La session est terminée", action: "Clôturer" };
    case "task":
      return { title: r.title ?? "Tâche", detail: `${r.late ? "En retard, pour" : "Pour"} le ${day}`, action: "Ouvrir" };
  }
}

export function RemainingCard({ lines, otherTasks, tasksUrl }: { lines: Remaining[]; otherTasks: number; tasksUrl: string | undefined }) {
  const more = otherTasks > 0 && tasksUrl && (
    <AppLink url={tasksUrl} className={`inline-flex min-h-11 items-center text-courant font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`}>
      {lines.length ? `Et ${otherTasks} ${plural(otherTasks, "autre tâche", "autres tâches")}` : `${otherTasks} ${plural(otherTasks, "tâche", "tâches")} pour plus tard`}
    </AppLink>
  );
  // Nothing left: said in one line, without the title of an empty list.
  if (lines.length === 0) {
    return (
      <Card className="flex flex-wrap items-center justify-between gap-x-4 px-4! py-3! md:px-[26px]!" data-testid="remaining">
        <p className="m-0 flex min-h-11 items-center gap-3 font-bold text-encre">
          <span aria-hidden="true" className="size-2.5 flex-none rounded-full bg-vert-action" />
          Tout est fait pour cette étape.
        </p>
        {more}
      </Card>
    );
  }
  return (
    <Card className={homeCard} aria-labelledby="remaining-title" data-testid="remaining">
      <CardHead id="remaining-title" title="Ce qu'il reste à faire pour cette étape" />
      <ul className="m-0 list-none p-0">
        {lines.map((r, i) => {
          const s = sentence(r);
          return (
            <li key={`${r.kind}-${r.url}-${i}`} className={`flex items-center gap-3 py-3 ${line}`} data-testid={`remaining-${r.kind}`}>
              <span aria-hidden="true" className={`size-2.5 flex-none rounded-full ${r.late ? "bg-ton-erreur" : "bg-point-miel"}`} />
              <span className="min-w-0 flex-1">
                <span className="block text-base font-bold leading-snug text-encre [overflow-wrap:anywhere]">{s.title}</span>
                <span className={`flex flex-wrap items-center gap-x-1.5 ${muted}`}>
                  {s.detail}
                  {r.people.map((name) => (
                    <span key={name} className="inline-flex items-center gap-1">
                      <Avatar name={name} size={20} />
                      {name}
                    </span>
                  ))}
                </span>
              </span>
              <AppLink
                url={r.url}
                aria-label={`${s.action} : ${s.title}`}
                className={`inline-flex min-h-11 flex-none items-center rounded-full border border-encre/18 bg-white px-4 text-courant font-bold text-encre no-underline hover:bg-canevas md:min-h-[38px] ${FOCUS}`}
              >
                {s.action}
              </AppLink>
            </li>
          );
        })}
      </ul>
      {more && <div className={line}>{more}</div>}
    </Card>
  );
}
