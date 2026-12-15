import { useEffect, useRef, type ReactNode } from "react";
import { Link, NavLink } from "react-router";
import type { TravailAssigne } from "../../api/personTasks";
import { useAnnouncer } from "../../lib/announce";
import { Breadcrumb } from "../../ui/Navigation";
import { useFocusALArrivee } from "../projet/annonceDArrivee";

// Le cadre commun des rapports du hub (la barre `reports/_nav` de la v1) : un
// titre qui prend le focus à l'arrivée, la barre des rapports, puis le contenu.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const saisie = `min-h-11 min-w-0 rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
export const bouton = `inline-flex min-h-11 items-center justify-center rounded-full bg-encre px-4 text-[15px] font-bold text-white hover:bg-encre-douce ${focus}`;
const lien = `inline-flex min-h-11 items-center ${focus}`;

const ONGLETS: [string, string][] = [
  ["/rapports", "Synthèse"],
  ["/rapports/a-venir", "À venir"],
  ["/rapports/retards", "En retard"],
  ["/rapports/non-assignes", "Non assignés"],
  ["/rapports/taches", "Tâches d'une personne"],
  ["/rapports/activite", "Activité d'une personne"],
  ["/rapports/debit", "Débit"],
  ["/rapports/timesheets", "Feuilles de temps"],
  ["/rapports/frise", "Frise"],
  ["/rapports/finances", "Finances"],
  ["/rapports/collines", "Collines"],
];
const pastille = `inline-flex min-h-11 items-center rounded-full px-4 text-[15px] font-bold no-underline ${focus}`;

// Un échec : pas seulement le premier chargement. Après un changement de filtre
// (keepPreviousData), un échec ne doit jamais laisser les anciens chiffres sans
// un mot ; `isError` le couvre aussi quand des données précèdent l'échec.
// Pendant la relance (« Réessayer »), TanStack repasse la requête en « pending »
// et keepPreviousData réaffiche les anciennes données : `isError` retombe à
// false. On garde alors l'échec monté tant que la relance court, sinon le bouton
// disparaît sous le doigt et le focus tombe sur BODY.
export const enEchec = (requete: { isError: boolean; errorUpdateCount: number; data: unknown; isPlaceholderData: boolean; isFetching: boolean }) =>
  requete.isError || (requete.errorUpdateCount > 0 && (requete.data === undefined || requete.isPlaceholderData) && requete.isFetching);

export function CadreRapport({ titre, intro, pret, cle, occupe = false, children }: { titre: string; intro: string; pret: boolean; cle: string; occupe?: boolean; children: ReactNode }) {
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(pret ? cle : null, h1);
  // Pendant qu'un nouveau filtre charge, les anciens chiffres restent affichés :
  // on le dit (aria-busy) et on l'annonce, puis on annonce l'arrivée.
  const [annonce, annoncer] = useAnnouncer();
  const etait = useRef(false);
  useEffect(() => {
    if (occupe) annoncer("Mise à jour du rapport…");
    else if (etait.current) annoncer("Rapport mis à jour.");
    etait.current = occupe;
  }, [occupe, annoncer]);
  return (
    <div className="flex min-w-0 max-w-4xl flex-col gap-5 pb-10" aria-busy={occupe || undefined}>
      <p role="status" className="sr-only" data-testid="rapport-annonce">
        {annonce}
      </p>
      <Breadcrumb
        items={
          titre === "Rapports"
            ? [{ libelle: "Rapports" }]
            : [{ libelle: "Rapports", to: "/rapports" }, { libelle: titre }]
        }
      />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
        {titre}
      </h1>
      <p className="m-0 text-encre-douce">{intro}</p>
      <nav aria-label="Rapports du hub" className="flex flex-wrap gap-2" data-testid="rapports-nav">
        {ONGLETS.map(([to, label]) => (
          <NavLink
            key={to}
            to={to}
            end
            className={({ isActive }) => `${pastille} ${isActive ? "bg-encre text-white" : "text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"}`}
          >
            {label}
          </NavLink>
        ))}
      </nav>
      {children}
    </div>
  );
}

const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};
export const dateLongue = (iso: string) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { day: "numeric", month: "long", year: "numeric" });

// La liste de travail partagée (`reports/_work_items`) : to-dos ET cartes dans
// un même tableau de cartes, avec projet, personnes et échéance.
export function ListeTravail({ items, vide, nom }: { items: TravailAssigne[]; vide: string; nom: string }) {
  if (items.length === 0) {
    return (
      <p className={`m-0 ${carte} p-5 text-encre-douce`} data-testid="rapport-vide">
        {vide}
      </p>
    );
  }
  const today = aujourdhui();
  return (
    <ul className="m-0 flex min-w-0 list-none flex-col gap-3 p-0" aria-label={nom}>
      {items.map((t) => {
        const titre = t.title?.trim() || "Sans titre";
        const enRetard = t.due_on !== null && t.due_on < today;
        const classeTitre = `${lien} text-[16px] font-bold text-encre no-underline hover:underline [overflow-wrap:anywhere]`;
        return (
          <li key={t.id} className="flex min-w-0 flex-col gap-1 rounded-2xl bg-white px-4 py-3 ring-1 ring-inset ring-encre/10" data-testid="rapport-item">
            <div className="flex min-w-0 flex-wrap items-baseline gap-x-2">
              {t.kind === "todo" ? (
                <Link to={`/projets/${t.project.id}/todos/${t.id}`} className={classeTitre}>
                  {titre}
                </Link>
              ) : (
                <a href={`/ouvrir/recording/${t.id}`} className={classeTitre}>
                  {titre}
                </a>
              )}
              <span className="text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">{t.kind === "todo" ? "To-do" : "Carte"}</span>
            </div>
            <p className="m-0 text-sm text-encre-douce">
              <Link to={`/projets/${t.project.id}`} className={`${lien} text-encre-douce underline-offset-2 hover:underline [overflow-wrap:anywhere]`}>
                {t.project.name}
              </Link>
            </p>
            <p className="m-0 flex flex-wrap gap-x-3 text-sm">
              {t.due_on ? (
                <span className={enRetard ? "font-bold text-alerte" : "text-encre-douce"} data-testid="rapport-echeance">
                  {enRetard ? `En retard, pour le ${dateLongue(t.due_on)}` : `Pour le ${dateLongue(t.due_on)}`}
                </span>
              ) : (
                <span className="text-texte-discret">Sans échéance</span>
              )}
              <span className="text-texte-discret [overflow-wrap:anywhere]">
                {t.assignees.length > 0 ? t.assignees.map((a) => a.display_name).join(", ") : "Personne"}
              </span>
            </p>
          </li>
        );
      })}
    </ul>
  );
}
