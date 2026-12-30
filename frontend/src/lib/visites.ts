import { useEffect } from "react";
import { useLocation } from "react-router";
import { currentAddressFor } from "../app/legacyPaths";

// « Les 2-3 dernières pages visitées » (demande de la coordination Academy) :
// un petit carnet de route gardé dans le navigateur, par personne. Le titre est
// celui que la page affiche (son h1), lu une fois qu'elle l'a rendu. Rien ne
// part au serveur : c'est un raccourci, pas un historique d'activité.

export type Visite = { chemin: string; titre: string; quand: number };

const MAX = 12;
const ATTENTE_TITRE = 3000;
const PAS = 250;
// Pages qui ont déjà leur entrée fixe : les proposer en « récent » serait du bruit.
const SANS_INTERET = new Set(["/", "/search", "/notifications"]);

const cle = (personne: number) => `my-semisto:visites:${personne}`;

export function lireVisites(personne: number): Visite[] {
  try {
    const brut = JSON.parse(window.localStorage.getItem(cle(personne)) ?? "[]");
    if (!Array.isArray(brut)) return [];
    // A page noted under its French address of before is read under its current one.
    return brut
      .filter((v): v is Visite => !!v && typeof v.chemin === "string" && v.chemin.startsWith("/") && typeof v.titre === "string" && typeof v.quand === "number")
      .map((v) => ({ ...v, chemin: currentAddressFor(v.chemin) }));
  } catch {
    return [];
  }
}

export function memoriserVisite(personne: number, chemin: string, titre: string, quand = Date.now()) {
  const propre = titre.replace(/\s+/g, " ").trim().slice(0, 140);
  if (!propre || SANS_INTERET.has(chemin)) return;
  const suite = [{ chemin, titre: propre, quand }, ...lireVisites(personne).filter((v) => v.chemin !== chemin)].slice(0, MAX);
  try {
    window.localStorage.setItem(cle(personne), JSON.stringify(suite));
  } catch {
    // Stockage plein ou refusé (navigation privée) : le raccourci se tait.
  }
}

export function visitesRecentes(personne: number | undefined, sauf: string, nombre = 3): Visite[] {
  if (!personne) return [];
  return lireVisites(personne)
    .filter((v) => v.chemin !== sauf)
    .slice(0, nombre);
}

const titreDeLaPage = () => document.querySelector("#contenu h1")?.textContent ?? "";

// Posé une fois dans la coquille : chaque page ouverte entre dans le carnet dès
// que son titre apparaît (les données arrivent après la navigation).
export function useMemoriserLesVisites(personne: number | undefined) {
  const { pathname, search } = useLocation();
  useEffect(() => {
    if (!personne || SANS_INTERET.has(pathname)) return;
    const chemin = `${pathname}${search}`;
    const depart = Date.now();
    let retenu = "";
    let minuteur = 0;
    // Un écran pose souvent un titre d'attente (« Projet ») avant ses données :
    // on relit le titre pendant quelques secondes et la dernière version gagne.
    const essayer = () => {
      const titre = titreDeLaPage().trim();
      if (titre && titre !== retenu) {
        retenu = titre;
        memoriserVisite(personne, chemin, titre);
      }
      if (Date.now() - depart < ATTENTE_TITRE) minuteur = window.setTimeout(essayer, PAS);
    };
    minuteur = window.setTimeout(essayer, PAS);
    return () => window.clearTimeout(minuteur);
  }, [personne, pathname, search]);
}

// La rubrique d'une page, d'après son adresse : distingue deux titres proches.
const RUBRIQUES: Record<string, string> = {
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
  projects: "Projet",
  reports: "Reporting",
  semos: "Semos",
  tasks: "Tâches",
};

export function rubriqueDe(chemin: string): string | null {
  if (/^\/my\/tasks(?=[/?#]|$)/.test(chemin)) return "Tâches";
  const segment = chemin.split(/[/?#]/)[1] ?? "";
  return RUBRIQUES[segment] ?? null;
}
