import type { Agenda as AgendaData, Conge, Evenement } from "../../api/agenda";
import { ajouterJours, ajouterMois, jourDe } from "../../lib/dates";
import { LienEvenement } from "./LienEvenement";

// The « Année » view (Semisto Day 18/12/2026, Chris: « une vue d'ensemble de l'année, accessible à tous »).
// Twelve month cards, each listing its events in date order. The API serves the whole civil year without the
// occurrences of recurring meetings (`periode=annee`), so what remains are the year's highlights: Semisto Days,
// fest, fairs, sessions. Several dates of the same event in one month (a session's séances) fold into one line.

const NOMS = ["Janvier", "Février", "Mars", "Avril", "Mai", "Juin", "Juillet", "Août", "Septembre", "Octobre", "Novembre", "Décembre"];
const NOMS_COURTS = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."];
export const MAX_PAR_MOIS = 10;

type Ligne = { cle: string; e: Evenement; jours: [string, string][] };

function joursDe(e: Evenement): [string, string] {
  const du = jourDe(e.starts_at);
  const au = e.ends_at ? jourDe(e.ends_at) : du;
  return [du, au < du ? du : au];
}

// « 5 », « 11 au 19 », « 28 févr. au 3 mars » (an event spilling over a month names both months).
function date(iso: string, mois: string, avecMois: boolean): string {
  const jour = String(Number(iso.slice(8, 10)));
  return avecMois || iso.slice(0, 7) !== mois ? `${jour} ${NOMS_COURTS[Number(iso.slice(5, 7)) - 1]}` : jour;
}

export function libelleDates(jours: [string, string][], mois: string): string {
  if (jours.length > 4) return `${jours.length} dates`;
  return jours
    .map(([du, au]) => {
      if (du === au) return date(du, mois, false);
      const deborde = du.slice(0, 7) !== mois || au.slice(0, 7) !== mois;
      return `${date(du, mois, deborde)} au ${date(au, mois, deborde)}`;
    })
    .join(", ");
}

// The month's lines: an event overlapping the month, grouped by title and project (a session's séances).
export function lignesDuMois(evenements: Evenement[], mois: string): Ligne[] {
  const debut = `${mois}-01`;
  const fin = ajouterJours(ajouterMois(debut, 1), -1);
  const groupes = new Map<string, Ligne>();
  for (const e of evenements) {
    const [du, au] = joursDe(e);
    if (du > fin || au < debut) continue;
    const cle = `${e.project_id}|${e.title}|${e.cancelled ? "x" : ""}`;
    const ligne = groupes.get(cle);
    if (ligne) ligne.jours.push([du, au]);
    else groupes.set(cle, { cle, e, jours: [[du, au]] });
  }
  return [...groupes.values()].sort((a, b) => a.e.starts_at.localeCompare(b.e.starts_at) || a.e.id - b.e.id);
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
  onOuvrirMois,
}: {
  annee: string;
  donnees: AgendaData;
  evenements: Evenement[];
  aujourdhui: string;
  onOuvrirMois: (premierJour: string) => void;
}) {
  const couleur = (e: Evenement) => donnees.poles.find((p) => p.key === e.pole)?.color ?? "#5b5781";
  // The legend names only the poles met this year (a dot is never read by its colour alone: each title names its event).
  const presents = new Set(evenements.map((e) => e.pole));
  const legende = donnees.poles.filter((p) => presents.has(p.key));
  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-2">
        <p className="m-0 text-sm text-texte-discret">Les temps forts de l'année, sans les réunions qui reviennent chaque semaine ou chaque mois.</p>
        {legende.length > 1 && (
          <ul aria-label="Pôles" className="m-0 flex list-none flex-wrap gap-x-4 gap-y-1 p-0 text-xs font-bold text-encre-douce">
            {legende.map((p) => (
              <li key={p.key} className="flex items-center gap-1.5">
                <span aria-hidden="true" className="h-2 w-2 rounded-full" style={{ background: p.color }} />
                {p.label}
              </li>
            ))}
          </ul>
        )}
      </div>
      <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3" data-testid="agenda-annee">
        {NOMS.map((nom, i) => {
          const mois = `${annee}-${String(i + 1).padStart(2, "0")}`;
          const lignes = lignesDuMois(evenements, mois);
          const conges = congesDuMois(donnees.conges, mois);
          const courant = aujourdhui.slice(0, 7) === mois;
          const passe = mois < aujourdhui.slice(0, 7);
          const total = lignes.length;
          return (
            <section key={mois} aria-label={`${nom} ${annee}`} className={`flex flex-col gap-2 rounded-carte bg-surface px-5 py-4 shadow-carte-douce ${courant ? "ring-2 ring-prune" : ""}`}>
              <div className="flex items-baseline justify-between gap-2">
                <h2 className="m-0 flex items-baseline gap-2 text-h2 font-black text-encre">
                  <button
                    type="button"
                    onClick={() => onOuvrirMois(`${mois}-01`)}
                    className="rounded text-left hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
                  >
                    {nom}
                    <span className="sr-only"> {annee}, ouvrir le mois</span>
                  </button>
                  {courant && <span className="rounded-full bg-prune px-2 py-px text-pastille font-bold text-white">Ce mois-ci</span>}
                </h2>
                <span className="flex-none text-xs font-bold text-texte-discret">{total === 0 ? "" : total === 1 ? "1 événement" : `${total} événements`}</span>
              </div>
              {conges.map((c) => (
                <p key={`${c.du}${c.au}`} className="m-0 rounded-md bg-bande-conge px-2 py-1 text-xs text-encre-douce">
                  {c.label ?? "Congé scolaire"} · {libelleDates([[c.du, c.au]], mois)}
                </p>
              ))}
              {total === 0 ? (
                <p className="m-0 text-sm text-texte-discret">Rien de prévu.</p>
              ) : (
                <ul className="m-0 flex list-none flex-col p-0">
                  {lignes.slice(0, MAX_PAR_MOIS).map((l) => (
                    <li key={l.cle} className="flex items-start gap-2.5 border-t border-encre/8 py-1.5 first:border-t-0">
                      <span className="w-[4.75rem] flex-none pt-px text-sm font-bold leading-snug text-texte-discret tabular-nums">{libelleDates(l.jours, mois)}</span>
                      <span aria-hidden="true" className={`mt-1.5 h-2 w-2 flex-none rounded-full ${passe ? "opacity-50" : ""}`} style={{ background: couleur(l.e) }} />
                      <span className={`min-w-0 flex-1 text-sm font-bold leading-snug [overflow-wrap:anywhere] ${l.e.cancelled ? "line-through" : ""}`}>
                        {l.e.cancelled && <span className="sr-only">Annulé : </span>}
                        <LienEvenement e={l.e} className={`${l.e.cancelled ? "text-texte-discret" : "text-encre"} no-underline hover:underline`}>
                          {l.e.title}
                        </LienEvenement>
                      </span>
                    </li>
                  ))}
                </ul>
              )}
              {total > MAX_PAR_MOIS && (
                <button
                  type="button"
                  onClick={() => onOuvrirMois(`${mois}-01`)}
                  className="mt-auto inline-flex min-h-11 items-center self-start text-sm font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune md:min-h-0"
                >
                  {total - MAX_PAR_MOIS === 1 ? "1 autre" : `${total - MAX_PAR_MOIS} autres`}, voir {i === 3 || i === 7 || i === 9 ? "le mois d'" : "le mois de "}
                  {nom.toLowerCase()}
                </button>
              )}
            </section>
          );
        })}
      </div>
    </div>
  );
}
