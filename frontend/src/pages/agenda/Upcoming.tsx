import type { Agenda as AgendaData, UpcomingEvent } from "../../api/agenda";
import { openRecording } from "../../lib/v1";
import { hour, shortWeekDay, shortMonth, dayNumber } from "../../lib/dates";

// La colonne « À venir » de la v1 : cette semaine, la suivante, puis quatre plus tard. Elle part d'aujourd'hui,
// pas de la période affichée, obéit aux mêmes filtres que l'écran et n'annonce jamais un événement annulé.
// Dessous, « Dans ton agenda » : le flux iCal de chaque hub, filtres compris.

const GROUPS = [
  ["cette_semaine", "Cette semaine"],
  ["semaine_prochaine", "Semaine prochaine"],
  ["plus_tard", "Plus tard"],
] as const;

function Entry({ e, couleur: color, hub }: { e: UpcomingEvent; couleur: string; hub: string | null }) {
  const content = (
    <>
      <span className="w-10 flex-none text-center leading-tight" aria-hidden="true">
        <span className="block text-xs font-bold uppercase text-texte-discret">{shortWeekDay(e.jour)}</span>
        <span className="block text-base font-black text-encre-douce">{dayNumber(e.jour)}</span>
        <span className="block text-xs text-texte-discret">{shortMonth(e.jour)}</span>
      </span>
      <span className="min-w-0 flex-1">
        <span className="block line-clamp-2 text-sm font-bold leading-snug text-encre">{e.title}</span>
        <span className="mt-0.5 flex min-w-0 items-center gap-1.5 text-xs text-texte-discret">
          <span className="h-2 w-2 flex-none rounded-full" style={{ background: color }} aria-hidden="true" />
          <span className="flex-none font-bold">{e.all_day ? "Toute la journée" : hour(e.starts_at)}</span>
          <span className="min-w-0 truncate">{e.project}</span>
          {hub && <span className="flex-none rounded-full bg-tuile-lavande px-1.5 py-px font-bold">{hub}</span>}
        </span>
      </span>
    </>
  );
  const classe = "flex min-h-11 gap-3 rounded-lg px-1.5 py-1.5 text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune";
  const date = `${shortWeekDay(e.jour)} ${dayNumber(e.jour)} ${shortMonth(e.jour)}`;
  if (e.openable)
    return (
      <a href={openRecording(e.id)} className={classe} aria-label={`${date}, ${e.title}`}>
        {content}
      </a>
    );
  if (e.website_url)
    return (
      <a href={e.website_url} className={classe} target="_blank" rel="noreferrer noopener" aria-label={`${date}, ${e.title} (page de l'activité, nouvel onglet)`}>
        {content}
      </a>
    );
  if (e.mail_url)
    return (
      <a href={e.mail_url} className={classe} aria-label={`${date}, ${e.title} (ouvrir l'email)`}>
        {content}
      </a>
    );
  return <div className={classe}>{content}</div>;
}

export function Upcoming({
  data,
  colorOf,
  hubName,
  polesBeds,
  hubsOff,
}: {
  data: AgendaData;
  colorOf: (key: string) => string;
  hubName: (id: number) => string | null;
  polesBeds: string[] | null;
  hubsOff: Set<number>;
}) {
  // Un flux plus large que l'écran n'est pas proposé : jamais pour un hub éteint, ni pour un hub où aucune des
  // pastilles de pôle allumées n'existe (le lien n'aurait alors aucun filtre de pôle et rendrait tous les pôles).
  const subscriptions = data.abonnements.filter((a) => !hubsOff.has(a.hub_id) && (polesBeds === null || polesBeds.some((k) => a.poles[k])));
  const link = (a: AgendaData["abonnements"][number]) => {
    const url = new URL(a.url, window.location.origin);
    if (polesBeds) for (const k of polesBeds) if (a.poles[k]) url.searchParams.append("poles[]", a.poles[k]);
    return url.toString();
  };
  return (
    <section className="flex flex-col gap-4" data-testid="agenda-a-venir">
      <div className="grid grid-cols-1 items-start gap-x-8 gap-y-5 md:grid-cols-2 xl:grid-cols-4">
        {GROUPS.map(([key, title]) => (
          <section key={key} aria-labelledby={`a-venir-${key}`} data-testid={`a-venir-${key}`}>
            <h3 id={`a-venir-${key}`} className="m-0 mb-1.5 text-xs font-bold uppercase text-texte-discret">
              {title}
            </h3>
            {data.a_venir[key].length === 0 ? (
              <p className="m-0 text-sm text-texte-discret">Rien de prévu.</p>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-0.5 p-0">
                {data.a_venir[key].map((e) => (
                  <li key={e.id}>
                    <Entry e={e} couleur={colorOf(e.pole)} hub={hubName(e.hub_id)} />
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
          {subscriptions.length === 0 ? (
            <p className="m-0 text-xs text-texte-discret">Aucun calendrier à suivre avec ces filtres.</p>
          ) : (
            <ul className="m-0 flex list-none flex-col p-0">
              {subscriptions.map((a) => (
                <li key={a.hub_id}>
                  <a href={link(a)} className="inline-flex min-h-11 items-center text-sm font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
                    S'abonner…
                    {subscriptions.length > 1 && <span className="sr-only"> : {a.hub}</span>}
                    {subscriptions.length > 1 && (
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
