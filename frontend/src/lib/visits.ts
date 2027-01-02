import { useEffect } from "react";
import { useLocation } from "react-router";
import { currentAddressFor } from "../app/legacyPaths";

// « Les 2-3 dernières pages visitées » (demande de la coordination Academy) :
// un petit carnet de route gardé dans le navigateur, par personne. Le titre est
// celui que la page affiche (son h1), lu une fois qu'elle l'a rendu. Rien ne
// part au serveur : c'est un raccourci, pas un historique d'activité.

export type Visit = { path: string; title: string; at: number };

const MAX = 12;
const TITLE_WAITING = 3000;
const NOT = 250;
// Pages qui ont déjà leur entrée fixe : les proposer en « récent » serait du bruit.
const WITHOUT_INTERET = new Set(["/", "/search", "/notifications"]);

const key = (person: number) => `my-semisto:visites:${person}`;

export function readVisits(person: number): Visit[] {
  try {
    const raw = JSON.parse(window.localStorage.getItem(key(person)) ?? "[]");
    if (!Array.isArray(raw)) return [];
    // A visit noted before the names were in English keeps its place; its address is read under the current one.
    return raw
      .map((v) => ({ path: v?.path ?? v?.chemin, title: v?.title ?? v?.titre, at: v?.at ?? v?.quand }))
      .filter((v): v is Visit => typeof v.path === "string" && v.path.startsWith("/") && typeof v.title === "string" && typeof v.at === "number")
      .map((v) => ({ ...v, path: currentAddressFor(v.path) }));
  } catch {
    return [];
  }
}

export function rememberVisit(person: number, path: string, title: string, when = Date.now()) {
  const own = title.replace(/\s+/g, " ").trim().slice(0, 140);
  if (!own || WITHOUT_INTERET.has(path)) return;
  const continuation = [{ path, title: own, at: when }, ...readVisits(person).filter((v) => v.path !== path)].slice(0, MAX);
  try {
    window.localStorage.setItem(key(person), JSON.stringify(continuation));
  } catch {
    // Stockage plein ou refusé (navigation privée) : le raccourci se tait.
  }
}

export function recentVisits(person: number | undefined, except: string, number = 3): Visit[] {
  if (!person) return [];
  return readVisits(person)
    .filter((v) => v.path !== except)
    .slice(0, number);
}

const pageTitle = () => document.querySelector("#contenu h1")?.textContent ?? "";

// Posé une fois dans la coquille : chaque page ouverte entre dans le carnet dès
// que son titre apparaît (les données arrivent après la navigation).
export function useRememberVisits(person: number | undefined) {
  const { pathname, search } = useLocation();
  useEffect(() => {
    if (!person || WITHOUT_INTERET.has(pathname)) return;
    const path = `${pathname}${search}`;
    const departure = Date.now();
    let retained = "";
    let timer = 0;
    // Un écran pose souvent un titre d'attente (« Projet ») avant ses données :
    // on relit le titre pendant quelques secondes et la dernière version gagne.
    const attempt = () => {
      const title = pageTitle().trim();
      if (title && title !== retained) {
        retained = title;
        rememberVisit(person, path, title);
      }
      if (Date.now() - departure < TITLE_WAITING) timer = window.setTimeout(attempt, NOT);
    };
    timer = window.setTimeout(attempt, NOT);
    return () => window.clearTimeout(timer);
  }, [person, pathname, search]);
}

// La rubrique d'une page, d'après son adresse : distingue deux titres proches.
const SECTIONS: Record<string, string> = {
  academy: "Academy",
  administration: "Administratif",
  agenda: "Agenda",
  library: "Bibliothèque",
  contacts: "Contacts",
  events: "Agenda",
  finances: "Finances",
  marketplace: "Marketplace",
  meetings: "Réunion",
  messaging: "Messagerie",
  messages: "Discussions",
  tools: "Outils",
  projects: "Équipe ou activité",
  reports: "Reporting",
  semos: "Semos",
  tasks: "Tâches",
};

export function sectionOf(path: string): string | null {
  if (/^\/my\/tasks(?=[/?#]|$)/.test(path)) return "Tâches";
  const segment = path.split(/[/?#]/)[1] ?? "";
  return SECTIONS[segment] ?? null;
}
