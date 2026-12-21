import type { RefObject } from "react";
import type { Agenda as AgendaData, Conge, Evenement } from "../../api/agenda";
import { ajouterJours, ajouterMois, jourDe } from "../../lib/dates";
import { LienEvenement } from "./LienEvenement";

// The « Année » view (asked for at the Semisto Day of 18/12/2026: « une vue d'ensemble de l'année, accessible à tous »).
// One continuous list on a single sheet, January to December, the month in the margin. The API serves the whole
// civil year without the meetings that come back every month or more often (`periode=annee`), so what remains are
// the year's highlights: Semisto Days, fest, fairs, sessions. Several dates of the same event in one month
// (a session's séances) fold into one line.

const NOMS = ["Janvier", "Février", "Mars", "Avril", "Mai", "Juin", "Juillet", "Août", "Septembre", "Octobre", "Novembre", "Décembre"];
const NOMS_COURTS = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."];
// Beyond a weekly event (five dates in a month), the line counts its dates instead of listing them.
const MAX_DATES = 5;

type Ligne = { cle: string; e: Evenement; jours: [string, string][] };

function joursDe(e: Evenement): [string, string] {
  const du = jourDe(e.starts_at);
  const au = e.ends_at ? jourDe(e.ends_at) : du;
  return [du, au < du ? du : au];
}

// « 5 », « 11 au 19 », « 28 févr. au 3 mars » (an event spilling over a month names both months).
function date(iso: string, mois: string, avecMois: boolean): string {
  const jour = String(Number(iso.slice(8, 10)));
  // No-break spaces: in the narrow date column, a day never leaves its month (« 30 déc. / au 2 janv. »).
  return avecMois || iso.slice(0, 7) !== mois ? `${jour}\u00a0${NOMS_COURTS[Number(iso.slice(5, 7)) - 1]}` : jour;
}

export function libelleDates(jours: [string, string][], mois: string): string {
  if (jours.length > MAX_DATES) return `${jours.length} dates`;
  return jours
    .map(([du, au]) => {
      if (du === au) return date(du, mois, false);
      const deborde = du.slice(0, 7) !== mois || au.slice(0, 7) !== mois;
      return `${date(du, mois, deborde)} au\u00a0${date(au, mois, deborde)}`;
    })
    .join(", ");
}

// The month's lines: the events starting in the month, grouped by title, project and pole (a session's séances).
// An event spilling over two months is listed once, where it starts; January also takes what began the year before.
// The line opens its next date still to come (today included), or the first one once all are past.
export function lignesDuMois(evenements: Evenement[], mois: string, aujourdhui: string): Ligne[] {
  const debut = `${mois}-01`;
  const fin = ajouterJours(ajouterMois(debut, 1), -1);
  const groupes = new Map<string, Ligne>();
  const parDate = [...evenements].sort((a, b) => a.starts_at.localeCompare(b.starts_at) || a.id - b.id);
  for (const e of parDate) {
    const [du, au] = joursDe(e);
    const commenceAvant = du < debut && !mois.endsWith("-01");
    if (du > fin || au < debut || commenceAvant) continue;
    const cle = `${e.project_id}|${e.pole}|${e.title}|${e.cancelled ? "x" : ""}`;
    const ligne = groupes.get(cle);
    if (ligne) {
      if (joursDe(ligne.e)[1] < aujourdhui && au >= aujourdhui) ligne.e = e;
      ligne.jours.push([du, au]);
    } else groupes.set(cle, { cle, e, jours: [[du, au]] });
  }
  // A Map keeps insertion order: the lines stay sorted by their first date.
  return [...groupes.values()];
}

function congesDuMois(conges: Conge[], mois: string): Conge[] {
  const debut = `${mois}-01`;
  const fin = ajouterJours(ajouterMois(debut, 1), -1);
  const vus = new Set<string>();
  return conges.filter((c) => {
    const cle = `${c.du}|${c.au}|${c.label ?? ""}`;
    if (c.du > fin || c.au < debut || vus.has(cle)) return false;
    vus.add(cle);
    return true;
  });
}

export function Annee({
  annee,
  donnees,
  evenements,
  aujourdhui,
  nomDuHub,
  moisCourant,
  onOuvrirMois,
}: {
  annee: string;
  // null while the year loads: the twelve months are already there, with pale bars instead of their lines.
  donnees: AgendaData | null;
  evenements: Evenement[];
  aujourdhui: string;
  nomDuHub: (id: number) => string | null;
  // Set on the current month's section, for the page to open the year there.
  moisCourant: RefObject<HTMLElement | null>;
  onOuvrirMois: (premierJour: string) => void;
}) {
  const poleDe = (e: Evenement) => donnees?.poles.find((p) => p.key === e.pole);
  return (
    <div className="flex flex-col gap-3">
      <p role="status" className="sr-only">
        {donnees ? "" : "Chargement de l'agenda…"}
      </p>
      <p className="m-0 text-sm text-texte-discret">Les temps forts de l'année, sans les réunions qui reviennent chaque semaine ou chaque mois.</p>
      <div className="rounded-carte bg-surface px-4 shadow-carte-douce md:px-6" aria-busy={!donnees} data-testid="agenda-annee">
        {NOMS.map((nom, i) => {
          const mois = `${annee}-${String(i + 1).padStart(2, "0")}`;
          const lignes = lignesDuMois(evenements, mois, aujourdhui);
          const conges = congesDuMois(donnees?.conges ?? [], mois);
          const courant = aujourdhui.slice(0, 7) === mois;
          return (
            <section key={mois} ref={courant ? moisCourant : undefined} aria-label={`${nom} ${annee}`} className="grid scroll-mt-6 gap-x-6 gap-y-2.5 border-t border-encre/10 py-4 first:border-t-0 md:grid-cols-[13rem_minmax(0,1fr)]">
              <div className="flex flex-col items-start gap-1.5">
                <h2 tabIndex={courant ? -1 : undefined} className="m-0 flex items-center gap-2 text-h2 font-black text-encre focus:outline-none">
                  <button
                    type="button"
                    onClick={() => onOuvrirMois(`${mois}-01`)}
                    className="relative rounded text-left after:absolute after:-inset-x-2 after:-inset-y-2.5 hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
                  >
                    {nom}
                    <span className="sr-only"> {annee}, ouvrir le mois</span>
                  </button>
                  {courant && <span className="rounded-full bg-prune px-2 py-px text-pastille font-bold text-white">Ce mois-ci</span>}
                </h2>
                {conges.map((c) => (
                  <p key={`${c.du}${c.au}${c.label ?? ""}`} className="m-0 rounded-md bg-bande-conge px-2 py-1 text-xs text-encre-douce">
                    {c.label ?? "Congé scolaire"} · <span className="whitespace-nowrap">{libelleDates([[c.du, c.au]], mois)}</span>
                  </p>
                ))}
              </div>
              {!donnees ? (
                <div aria-hidden="true" className="flex flex-col gap-[9px] py-1.5">
                  {["60%", "45%"].map((l) => (
                    <i key={l} className="block h-3 rounded-ligne bg-squelette" style={{ width: l }} />
                  ))}
                </div>
              ) : lignes.length === 0 ? (
                <p className="m-0 py-1 text-sm text-texte-discret">Rien de prévu.</p>
              ) : (
                <ul className="m-0 flex list-none flex-col p-0">
                  {lignes.map((l) => {
                    const cliquable = l.e.openable || Boolean(l.e.website_url);
                    // A past event dims its dot only: DESIGN.md never dims text.
                    const passe = l.jours.every(([, au]) => au < aujourdhui);
                    const pole = poleDe(l.e);
                    const hub = nomDuHub(l.e.hub_id);
                    return (
                      // The whole line is the link's target (44 px on a phone).
                      <li key={l.cle} className="relative flex min-h-11 items-start gap-3 py-2.5 text-sm leading-snug md:min-h-0 md:py-1.5">
                        <span className="w-[5.5rem] flex-none font-bold text-texte-discret tabular-nums md:w-32">{libelleDates(l.jours, mois)}</span>
                        <span className="flex min-w-0 flex-1 flex-wrap items-center gap-x-3 gap-y-0.5 [overflow-wrap:anywhere]">
                          {/* The strike sits on the parent: `no-underline` on the link would cancel it. */}
                          <span className={`min-w-0 font-bold ${l.e.cancelled ? "line-through" : ""}`}>
                            {l.e.cancelled && <span className="sr-only">Annulé : </span>}
                            <LienEvenement
                              e={l.e}
                              className={`no-underline ${l.e.cancelled ? "text-texte-discret" : "text-encre"} ${cliquable ? "after:absolute after:-inset-x-2 after:inset-y-0 after:rounded-md hover:underline hover:after:bg-prune/5 focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune" : ""}`}
                            >
                              {l.e.title}
                            </LienEvenement>
                          </span>
                          {l.e.cancelled && (
                            <span aria-hidden="true" className="rounded-full bg-tuile-rose px-2 py-px text-xs font-bold text-ton-erreur">
                              Annulé
                            </span>
                          )}
                          {hub && <span className="rounded-full bg-encre/7 px-2 py-px text-xs font-bold text-encre-douce">{hub}</span>}
                          {pole && (
                            <span className="flex basis-full items-center gap-1.5 text-xs text-encre-douce md:basis-auto">
                              <span aria-hidden="true" className={`h-2 w-2 flex-none rounded-full ${passe ? "opacity-50" : ""}`} style={{ background: pole.color }} />
                              <span className="sr-only">Pôle </span>
                              {pole.label}
                            </span>
                          )}
                        </span>
                      </li>
                    );
                  })}
                </ul>
              )}
            </section>
          );
        })}
      </div>
    </div>
  );
}
