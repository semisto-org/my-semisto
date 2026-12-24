import type { HelpArticle, TourStep } from "../types";

const SHELL_TOUR: TourStep[] = [
  {
    target: ["[data-rail]", '[data-help="mobile-nav"]'],
    title: "Les grandes sections",
    text: "Chaque icône ouvre une section : Accueil, Agenda, Projets, Bibliothèque, Tâches, Discussions… Survole-la pour lire son nom. Certaines (Academy, Administratif, Contacts) n'apparaissent que si ta fonction dans le hub les ouvre.",
  },
  {
    target: ['[data-rail] [aria-controls="recherche-spotlight"]'],
    title: "Tout retrouver",
    text: "La loupe ouvre la recherche, depuis n'importe quel écran. Au clavier : ⌘J sur Mac, Ctrl+J ailleurs.",
  },
  {
    target: ['[data-testid="my-bar"]'],
    title: "My Bar, ta barre à toi",
    text: "Tes tâches, ton agenda du jour, tes signets, tes notes et tes heures s'ouvrent ici, par-dessus la page, sans la quitter.",
  },
  {
    target: ['[data-testid="my-bar"] [data-entree-pour-toi]'],
    title: "Pour toi",
    text: "La cloche rassemble ce qui t'attend : une mention, une tâche qu'on t'assigne, un rappel de réunion.",
  },
  {
    target: ['[data-help="messaging-bubble"]'],
    title: "La Messagerie",
    text: "La bulle ronde ouvre les salons et les messages directs, à côté de la page où tu es.",
  },
  {
    target: ['[data-help-entry]:not([data-help-entry="menu"])'],
    title: "Cette aide",
    text: "Le « ? » ouvre l'aide de l'écran où tu es, et la touche ? aussi. Elle change quand tu changes d'écran.",
  },
];

export const GENERAL_ARTICLE: HelpArticle = {
  id: "general",
  title: "S'orienter dans My Semisto",
  matches: [],
  intro:
    "My Semisto rassemble le travail du collectif : les projets, l'agenda, les tâches, les documents et les conversations. Voici comment t'y retrouver.",
  sections: [
    {
      title: "Se déplacer",
      points: [
        "La barre de gauche (en bas sur téléphone) ouvre les grandes sections. Sur téléphone, « Plus » donne accès aux autres.",
        "La recherche (⌘J ou Ctrl+J) trouve un projet, une personne, un document ou un message.",
      ],
    },
    {
      title: "Ce qui te concerne",
      points: [
        "My Bar, en bas de l'écran, garde sous la main tes tâches, ton agenda du jour, tes notes et tes heures.",
        "« Pour toi » (la cloche) liste ce qui t'attend : mentions, assignations, rappels.",
      ],
    },
    {
      title: "Cette aide",
      points: [
        "Elle suit l'écran où tu es : ouvre-la sur une réunion, une session ou la Bibliothèque, elle t'explique cet écran-là.",
        "« Montre-moi » te fait faire le tour de l'écran, pas à pas, directement dessus.",
      ],
    },
  ],
  tour: SHELL_TOUR,
};
