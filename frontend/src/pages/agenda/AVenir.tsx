import type { Agenda as AgendaData, EvenementAVenir } from "../../api/agenda";
import { ouvrirRecording } from "../../lib/v1";
import { heure, jourSemaineCourt, moisCourt, numeroDuJour } from "../../lib/dates";

// La colonne « À venir » de la v1 : cette semaine, la suivante, puis quatre plus tard. Elle part d'aujourd'hui,
// pas de la période affichée, obéit aux mêmes filtres que l'écran et n'annonce jamais un événement annulé.
// Dessous, « Dans ton agenda » : le flux iCal de chaque hub, filtres compris.

const GROUPES = [
  ["cette_semaine", "Cette semaine"],
  ["semaine_prochaine", "Semaine prochaine"],
  ["plus_tard", "Plus tard"],
] as const;

function Entree({ e, couleur, hub }: { e: EvenementAVenir; couleur: string; hub: string | null }) {
  const contenu = (
    <>
      <span className="w-10 flex-none text-center leading-tight" aria-hidden="true">
        <span className="block text-xs font-bold uppercase text-texte-discret">{jourSemaineCourt(e.jour)}</span>
        <span className="block text-base font-black text-encre-douce">{numeroDuJour(e.jour)}</span>
        <span className="block text-xs text-texte-discret">{moisCourt(e.jour)}</span>
      </span>
      <span className="min-w-0 flex-1">
        <span className="block line-clamp-2 text-sm font-bold leading-snug text-encre">{e.title}</span>
        <span className="mt-0.5 flex min-w-0 items-center gap-1.5 text-xs text-texte-discret">
          <span className="h-2 w-2 flex-none rounded-full" style={{ background: couleur }} aria-hidden="true" />
          <span className="flex-none font-bold">{e.all_day ? "Toute la journée" : heure(e.starts_at)}</span>
          <span className="min-w-0 truncate">{e.project}</span>
          {hub && <span className="flex-none rounded-full bg-tuile-lavande px-1.5 py-px font-bold">{hub}</span>}
        </span>
      </span>
    </>
  );
  const classe = "flex min-h-11 gap-3 rounded-lg px-1.5 py-1.5 text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune";
  const date = `${jourSemaineCourt(e.jour)} ${numeroDuJour(e.jour)} ${moisCourt(e.jour)}`;
  if (e.openable)
    return (
      <a href={ouvrirRecording(e.id)} className={classe} aria-label={`${date}, ${e.title}`}>
        {contenu}
      </a>
    );
  if (e.website_url)
    return (
      <a href={e.website_url} className={classe} target="_blank" rel="noreferrer noopener" aria-label={`${date}, ${e.title} (page de l'activité, nouvel onglet)`}>
        {contenu}
      </a>
    );
  return <div className={classe}>{contenu}</div>;
}

export function AVenir({
  donnees,
  couleurDe,
  nomDuHub,
  polesLits,
  hubsEteints,
}: {
  donnees: AgendaData;
  couleurDe: (cle: string) => string;
  nomDuHub: (id: number) => string | null;
  polesLits: string[] | null;
  hubsEteints: Set<number>;
}) {
  // Un flux plus large que l'écran n'est pas proposé : jamais pour un hub éteint, ni pour un hub où aucune des
  // pastilles de pôle allumées n'existe (le lien n'aurait alors aucun filtre de pôle et rendrait tous les pôles).
  const abonnements = donnees.abonnements.filter((a) => !hubsEteints.has(a.hub_id) && (polesLits === null || polesLits.some((k) => a.poles[k])));
  const lien = (a: AgendaData["abonnements"][number]) => {
    const url = new URL(a.url, window.location.origin);
    if (polesLits) for (const k of polesLits) if (a.poles[k]) url.searchParams.append("poles[]", a.poles[k]);
    return url.toString();
  };
  return (
    <section aria-labelledby="agenda-a-venir" className="flex flex-col gap-4" data-testid="agenda-a-venir">
      <h2 id="agenda-a-venir" className="m-0 text-pastille font-bold uppercase tracking-[.12em] text-texte-discret">
        À venir
      </h2>
      <div className="grid grid-cols-1 items-start gap-x-8 gap-y-5 md:grid-cols-2 xl:grid-cols-4">
        {GROUPES.map(([cle, titre]) => (
          <section key={cle} aria-labelledby={`a-venir-${cle}`} data-testid={`a-venir-${cle}`}>
            <h3 id={`a-venir-${cle}`} className="m-0 mb-1.5 text-xs font-bold uppercase text-texte-discret">
              {titre}
            </h3>
            {donnees.a_venir[cle].length === 0 ? (
              <p className="m-0 text-sm text-texte-discret">Rien de prévu.</p>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-0.5 p-0">
                {donnees.a_venir[cle].map((e) => (
                  <li key={e.id}>
                    <Entree e={e} couleur={couleurDe(e.pole)} hub={nomDuHub(e.hub_id)} />
                  </li>
                ))}
              </ul>
            )}
          </section>
        ))}
        <section aria-labelledby="agenda-abonnement" className="rounded-vide bg-surface p-4 ring-1 ring-inset ring-encre/8" data-testid="agenda-abonnement">
          <h3 id="agenda-abonnement" className="m-0 text-sm font-bold text-encre">
            Dans ton agenda
          </h3>
          <p className="mb-2 mt-1 text-xs text-texte-discret">Abonne ton agenda (Google, Apple, Outlook) à ce calendrier : il suit les filtres de l'écran.</p>
          {abonnements.length === 0 ? (
            <p className="m-0 text-xs text-texte-discret">Aucun calendrier à suivre avec ces filtres.</p>
          ) : (
            <ul className="m-0 flex list-none flex-col p-0">
              {abonnements.map((a) => (
                <li key={a.hub_id}>
                  <a href={lien(a)} className="inline-flex min-h-11 items-center text-sm font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
                    S'abonner…
                    {abonnements.length > 1 && <span className="sr-only"> : {a.hub}</span>}
                    {abonnements.length > 1 && (
                      <span aria-hidden="true" className="ml-1 font-normal">
                        ({a.hub})
                      </span>
                    )}
                  </a>
                </li>
              ))}
            </ul>
          )}
        </section>
      </div>
    </section>
  );
}
