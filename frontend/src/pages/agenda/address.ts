import type { Poster, AgendaFilters } from "../../api/agenda";

// L'état de l'Agenda vit dans l'adresse : on peut partager « le mois de décembre, la semaine de Louis, les
// pôles Academy et Design ». Rien n'est lu sans être borné.

export type View = "semaine" | "mois" | "annee";

const MAX_PROJECTS = 300;
const POSTERS: Poster[] = ["events", "tasks", "events_tasks"];

export type AddressState = {
  vue: View;
  date: string | null;
  filtres: AgendaFilters;
  // Les pôles allumés ; null = tous (aucune pastille éteinte).
  poles: string[] | null;
};

export function readAddress(p: URLSearchParams): AddressState {
  const date = /^\d{4}-\d{2}-\d{2}$/.test(p.get("date") ?? "") ? p.get("date")! : null;
  const show = p.get("show") as Poster | null;
  const person = /^\d{1,12}$/.test(p.get("person") ?? "") ? p.get("person") : null;
  const projects = (p.get("projects") ?? "")
    .split(",")
    .filter((i) => /^\d{1,12}$/.test(i))
    .slice(0, MAX_PROJECTS)
    .map(Number);
  const poles = (p.get("poles") ?? "")
    .split(",")
    .filter((k) => /^[a-z0-9-]{1,40}$/.test(k));
  return {
    // La semaine est la vue par défaut (décision du 14/12, #381, comme la maquette v2) ; le mois se choisit (`vue=mois`).
    vue: p.get("view") === "mois" ? "mois" : p.get("view") === "annee" ? "annee" : "semaine",
    date,
    filtres: {
      // Une personne choisie remplace « Ce qui me concerne » : un seul filtre, deux portes.
      scope: p.get("scope") === "moi" && !person ? "moi" : "tout",
      // null = omit from the API call; AgendaPersonnel defaults to events_tasks (or the remembered preference).
      show: show && POSTERS.includes(show) ? show : null,
      personne: person,
      q: (p.get("q") ?? "").trim().slice(0, 100) || null,
      projets: projects,
      favoris: p.get("favorites") === "1" && projects.length === 0,
    },
    poles: poles.length > 0 ? poles : null,
  };
}
