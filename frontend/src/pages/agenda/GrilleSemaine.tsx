import { useEffect, useState, type ReactNode } from "react";
import { Link } from "react-router";
import type { Agenda, Evenement, TacheDatee } from "../../api/agenda";
import { dateLongue, heure, jourDe, jourSemaineCourt, numeroDuJour, plage } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { useClicPanneau } from "./PanneauEvenement";
import { AgendaEvent, type TailleEvenement } from "../../ui/AgendaEvent";
import { poleFromKey } from "../../ui/PoleChip";
import { enTete, joursDe, minutesDe, placer, plageHoraire } from "./placement";
import { messageSemaineVide, semaineVide } from "./vide";

// The week view of the Agenda as an hourly grid (#381, maquette « Agenda · vue Semaine »): seven columns, one line
// per hour from 8 h to 19 h (widened when an event falls outside), each event at its start and as tall as it lasts,
// events that overlap side by side. All-day and multi-day events, school holidays, birthdays and dated tasks sit in
// a row above the hours. Times are read in Brussels. The phone keeps the list by day (Agenda.tsx).

// One hour of the grid, in rem (48 px at the default size, as in the mockup).
const HEURE_REM = 3;
// From this height the event shows its faces (DESIGN.md: avatars from 68 px); under the compact one, one line.
const GRAND_REM = 4.25;
const COMPACT_REM = 2.25;

const colonnes = "grid grid-cols-[3.25rem_repeat(7,minmax(0,1fr))]";

type Props = {
  jours: string[];
  donnees: Agenda;
  evenements: Evenement[];
  taches: TacheDatee[];
  aujourdhui: string;
  nomDuHub: (id: number) => string | null;
};

// « 9:00 à 11:00 », or how the event looks on a day it does not start or end on.
export function horaireDuJour(e: Evenement, jour: string): string {
  const [du, au] = joursDe(e);
  if (e.all_day || (jour > du && jour < au)) return "journée";
  if (jour > du) return e.ends_at ? `jusqu'à ${heure(e.ends_at)}` : "suite";
  if (au > du) return `dès ${heure(e.starts_at)}`;
  return e.ends_at ? `${heure(e.starts_at)} à ${heure(e.ends_at)}` : heure(e.starts_at);
}

// A video link given as the place reads « visio », as in the mockup.
export function lieuLisible(e: Evenement): string | null {
  if (!e.location) return null;
  return /^https?:\/\//i.test(e.location.trim()) ? "visio" : e.location;
}

// The accessible name of an event: title, day and hours first, then what the colour, the ring and the faces say.
export function nomAccessible(e: Evenement, jour: string, nomDuHub: (id: number) => string | null, pole: string | undefined, maintenant: Date): string {
  const passe = estPasse(e, maintenant);
  return [
    e.cancelled ? `Annulé : ${e.title}` : e.title,
    dateLongue(jour).toLowerCase(),
    horaireDuJour(e, jour),
    lieuLisible(e),
    e.project,
    e.archived ? "projet archivé" : null,
    e.organizers.length > 0 ? `organisé par ${e.organizers.join(", ")}` : null,
    e.participants > 0 ? (e.participants === 1 ? "1 participant" : `${e.participants} participants`) : null,
    nomDuHub(e.hub_id),
    pole ? `pôle ${pole}` : null,
    e.en_cours && !e.cancelled ? "en cours" : null,
    passe && !e.cancelled ? "passé" : null,
    e.mine ? "tu y participes" : e.organizes ? "tu organises" : null,
    !e.openable && e.website_url ? "page de l'activité, nouvel onglet" : null,
  ]
    .filter(Boolean)
    .join(", ");
}

function estPasse(e: Evenement, maintenant: Date): boolean {
  const fin = new Date(e.ends_at ?? e.starts_at).getTime();
  return fin < maintenant.getTime() && !e.en_cours;
}

// Where a click on an event leads: its page, else the public page of the activity (a showcase Academy session).
function lien(e: Evenement): { href?: string; target?: string } {
  if (e.openable) return { href: ouvrirRecording(e.id) };
  if (e.website_url) return { href: e.website_url, target: "_blank" };
  return {};
}

function useMaintenant(): Date {
  const [maintenant, setMaintenant] = useState(() => new Date());
  useEffect(() => {
    const t = window.setInterval(() => setMaintenant(new Date()), 60_000);
    return () => window.clearInterval(t);
  }, []);
  return maintenant;
}

export function GrilleSemaine({ jours, donnees, evenements, taches, aujourdhui, nomDuHub }: Props) {
  const maintenant = useMaintenant();
  const clic = useClicPanneau();
  const lundi = jours[0]!;
  const dimanche = jours[jours.length - 1]!;
  const libelleDuPole = (cle: string) => donnees.poles.find((p) => p.key === cle)?.label;

  const enHaut = evenements.filter(enTete);
  const horaires = evenements.filter((e) => !enTete(e));
  const parJour = new Map(jours.map((j) => [j, placer(horaires.filter((e) => jourDe(e.starts_at) === j))]));
  const [debutH, finH] = plageHoraire([...parJour.values()].flat());
  const heures = Array.from({ length: finH - debutH }, (_, k) => debutH + k);
  const rem = (minutes: number) => ((minutes - debutH * 60) / 60) * HEURE_REM;
  const hauteurTotale = (finH - debutH) * HEURE_REM;

  const colonneDuJour = jours.indexOf(jourDe(maintenant));
  const minuteCourante = minutesDe(maintenant);
  const ligneMaintenant = colonneDuJour >= 0 && minuteCourante >= debutH * 60 && minuteCourante <= finH * 60;

  // The row above the hours: one item per span, laid out by the grid. The DOM (and so the Tab order) follows the
  // columns, left to right; on one day, holidays first, then events, birthdays and tasks.
  const colonneDe = (du: string, au: string) => {
    const a = jours.indexOf(du < lundi ? lundi : du);
    const b = jours.indexOf(au > dimanche ? dimanche : au);
    return `${a + 2} / ${b + 3}`;
  };
  const rangee: { cle: string; colonne: string; contenu: ReactNode }[] = ([
    ...donnees.conges
      .filter((c) => c.au >= lundi && c.du <= dimanche)
      .map((c) => ({
        cle: `c${c.hub_id}-${c.du}`,
        colonne: colonneDe(c.du, c.au),
        contenu: (
          <span className="block truncate rounded-icone bg-bande-conge px-2 py-0.5 text-pastille text-encre-douce" data-testid="grille-conge">
            {c.label ?? "Congé scolaire"}
            {nomDuHub(c.hub_id) && ` (${nomDuHub(c.hub_id)})`}
          </span>
        ),
      })),
    ...enHaut.map((e) => {
      const [du, au] = joursDe(e);
      const jour = du < lundi ? lundi : du;
      return {
        cle: `e${e.id}`,
        colonne: colonneDe(du, au),
        contenu: (
          <span className="block h-7">
            <AgendaEvent
              titre={e.title}
              heure={e.all_day ? "journée" : horaireDuJour(e, jour)}
              pole={poleFromKey(e.pole)}
              taille="compact"
              ongoing={e.en_cours}
              past={estPasse(e, maintenant)}
              cancelled={e.cancelled}
              archived={e.archived}
              label={nomAccessible(e, jour, nomDuHub, libelleDuPole(e.pole), maintenant)}
              {...lien(e)}
              onClick={clic(e)}
            />
          </span>
        ),
      };
    }),
    ...donnees.anniversaires
      .filter((a) => jours.includes(a.date))
      .map((a) => ({
        cle: `a${a.date}-${a.name}`,
        colonne: colonneDe(a.date, a.date),
        contenu: <span className="block truncate px-1 text-pastille text-texte-discret">Anniversaire de {a.name}</span>,
      })),
    ...taches.map((t) => ({
      cle: `t${t.id}`,
      colonne: colonneDe(t.due_on, t.due_on),
      contenu: (
        <a
          href={ouvrirRecording(t.id)}
          data-testid="agenda-tache"
          className="block truncate rounded-icone bg-tuile-pousse px-2 py-0.5 text-pastille font-bold text-ton-succes no-underline hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
        >
          <span aria-hidden="true">✓ </span>
          <span className="sr-only">Tâche : </span>
          {t.title}
          {nomDuHub(t.hub_id) && <span className="sr-only">{`, ${nomDuHub(t.hub_id)}`}</span>}
        </a>
      ),
    })),
  ] as { cle: string; colonne: string; contenu: ReactNode }[])
    .map((r, ordre) => ({ ...r, ordre }))
    .sort((a, b) => parseInt(a.colonne, 10) - parseInt(b.colonne, 10) || a.ordre - b.ordre);

  const taille = (hauteur: number): TailleEvenement => (hauteur >= GRAND_REM ? "grand" : hauteur < COMPACT_REM ? "compact" : "normal");

  return (
    <section aria-label={`Semaine du ${plage(lundi, dimanche)}`} className="overflow-hidden rounded-carte bg-surface shadow-carte-douce" data-testid="agenda-grille-semaine">
      {semaineVide(donnees, evenements, taches) && <p className="m-0 bg-fond-vide px-6 py-4 text-texte-discret">{messageSemaineVide(donnees)}</p>}
      <div className="overflow-x-auto">
        <div className="min-w-[45rem]">
          <div className={`${colonnes} border-b border-encre/10 bg-fond-vide`}>
            <span aria-hidden="true" />
            {jours.map((j) => {
              const estAujourdhui = j === aujourdhui;
              return (
                <div key={j} className={`flex items-center justify-between gap-1 px-2 py-2 ${estAujourdhui ? "bg-prune/7" : ""}`}>
                  <span className="text-courant font-bold text-encre-douce" aria-current={estAujourdhui ? "date" : undefined}>
                    <span className="sr-only">{dateLongue(j)}</span>
                    <span aria-hidden="true" className={estAujourdhui ? "rounded-icone bg-encre-douce px-2 py-0.5 text-surface" : ""}>
                      {jourSemaineCourt(j)} {numeroDuJour(j)}
                    </span>
                  </span>
                  <Link
                    to={`/events/new?date=${j}`}
                    className="inline-flex size-7 flex-none items-center justify-center rounded-full text-secondaire font-bold text-prune no-underline hover:bg-surface focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
                  >
                    <span aria-hidden="true">+</span>
                    <span className="sr-only">Ajouter un événement le {dateLongue(j).toLowerCase()}</span>
                  </Link>
                </div>
              );
            })}
          </div>

          {rangee.length > 0 && (
            <ul aria-label="Journées, congés et tâches" className={`${colonnes} m-0 list-none gap-y-1 border-b border-encre/10 p-0 py-1 [grid-auto-flow:row_dense]`}>
              {rangee.map((r) => (
                <li key={r.cle} className="min-w-0 px-0.5" style={{ gridColumn: r.colonne }}>
                  {r.contenu}
                </li>
              ))}
            </ul>
          )}

          <div className={`${colonnes} relative`} style={{ height: `${hauteurTotale}rem` }}>
            <div aria-hidden="true" className="relative">
              {heures.map((h) => (
                <span key={h} className="absolute left-0 w-full border-t border-encre/7 pl-1 text-pastille text-texte-discret" style={{ top: `${rem(h * 60)}rem` }}>
                  {h}h
                </span>
              ))}
            </div>
            {jours.map((j, i) => {
              const places = parJour.get(j)!;
              return (
                <div key={j} className={`relative border-l border-encre/7 ${j === aujourdhui ? "bg-prune/7" : ""}`} style={{ gridColumn: i + 2 }}>
                  {heures.map((h) => (
                    <span key={h} aria-hidden="true" className="pointer-events-none absolute inset-x-0 border-t border-encre/7" style={{ top: `${rem(h * 60)}rem` }} />
                  ))}
                  <ul aria-label={dateLongue(j)} className="m-0 list-none p-0">
                    {places.map((p) => {
                      const hauteur = Math.max(rem(p.fin) - Math.max(0, rem(p.debut)), (30 / 60) * HEURE_REM);
                      const haut = Math.min(Math.max(0, rem(p.debut)), hauteurTotale - hauteur);
                      const largeur = 100 / p.colonnes;
                      const e = p.e;
                      return (
                        <li
                          key={e.id}
                          className="absolute z-[1] px-0.5 py-px"
                          style={{ top: `${haut}rem`, height: `${hauteur}rem`, left: `${largeur * p.colonne}%`, width: `${largeur}%` }}
                          data-testid="grille-evenement"
                        >
                          <AgendaEvent
                            titre={e.title}
                            heure={e.ends_at && taille(hauteur) !== "compact" ? `${heure(e.starts_at)} à ${heure(e.ends_at)}` : heure(e.starts_at)}
                            lieu={lieuLisible(e)}
                            pole={poleFromKey(e.pole)}
                            taille={taille(hauteur)}
                            personnes={e.organizers}
                            total={e.people_count}
                            ongoing={e.en_cours}
                            past={estPasse(e, maintenant)}
                            cancelled={e.cancelled}
                            archived={e.archived}
                            label={nomAccessible(e, j, nomDuHub, libelleDuPole(e.pole), maintenant)}
                            {...lien(e)}
              onClick={clic(e)}
                          />
                        </li>
                      );
                    })}
                  </ul>
                </div>
              );
            })}
            {ligneMaintenant && (
              <span
                aria-hidden="true"
                data-testid="grille-maintenant"
                className="pointer-events-none absolute z-[2] h-0.5 bg-point-miel ring-1 ring-encre"
                style={{ top: `${rem(minuteCourante)}rem`, left: `calc(3.25rem + (100% - 3.25rem) / 7 * ${colonneDuJour})`, width: "calc((100% - 3.25rem) / 7)" }}
              />
            )}
          </div>
        </div>
      </div>
    </section>
  );
}
