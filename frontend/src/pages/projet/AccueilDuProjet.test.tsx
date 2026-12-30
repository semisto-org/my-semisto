import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AccueilDuProjet, OutilAccueil } from "../../api/projectHome";
import { jourDe } from "../../lib/dates";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const outil = (id: number, kind: string, name: string, extra: Partial<OutilAccueil> = {}): OutilAccueil => ({
  id, kind, name, description: null, racine: id * 10, url: null, apercu: [], ...extra,
});

const DONNEES: AccueilDuProjet = {
  projet: {
    id: 7, name: "Forêt comestible d'Erpent", hub_id: 1, kind: "Cercle",
    pole: { key: "heroes", label: "Food Forest Heroes", color: "#2f7d4f" },
    description: "Plantation participative au printemps.", archived: false, read_only: false, access: "invite_only", demande_acces: null, gerer: true,
    etoile: false, membre: true, moi: 1, peut_quitter: true, peut_modele: true, hq: false,
  },
  chat: { offert: true, actif: true, peut_gerer: true, salons: [{ id: 500, nom: "Général", non_lus: 3 }] },
  outils: [
    outil(1, "message_board", "Messages", { apercu: [{ id: 101, title: "Plantation samedi", detail: "Odile" }] }),
    outil(2, "todoset", "Tâches", { apercu: [{ id: 201, title: "Préparer le terrain", faites: 1, total: 3 }] }),
    outil(3, "vault", "Docs et fichiers"),
    outil(4, "card_table", "Suivi", { apercu: [{ id: 401, title: "À faire", total: 2 }] }),
    outil(5, "external_link", "Carte du terrain", { racine: null, url: "https://exemple.org/carte" }),
    outil(6, "message_board", "Annonces"),
    outil(8, "questionnaire", "Questions"),
    outil(9, "reporting", "Reporting", { racine: null }),
    outil(10, "retrospective", "Rétrospectives"),
    outil(11, "inbox", "Transferts d'e-mails"),
  ],
  mis_en_avant: [{ id: 300, title: "Règles du chantier", type: "Message" }],
  membres: [{ id: 2, name: "Odile" }, { id: 3, name: "Tom" }],
};

function stub(reponse: AccueilDuProjet | number = DONNEES) {
  const appels: string[] = [];
  // Only the project home URL burns retry budget, parallel shell fetches must not exhaust it.
  let echecs = typeof reponse === "number" ? 3 : 0;
  const donnees = typeof reponse === "number" ? structuredClone(DONNEES) : structuredClone(reponse);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (typeof reponse === "number" && url.includes("/my/projects/7/home")) {
        if (reponse < 500 || echecs-- > 0) {
          return Promise.resolve(new Response(JSON.stringify({ error: { code: "x" } }), { status: reponse }));
        }
      }
      if (url.includes("/my/projects/") && url.includes("/home")) {
        return Promise.resolve(new Response(JSON.stringify({ project_home: donnees }), { status: 200 }));
      }
      return Promise.resolve(new Response("{}", { status: 200 }));
    }),
  );
  return appels;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const carte = (nom: string) =>
  within(screen.getByRole("region", { name: "Outils" })).getByRole("link", { name: new RegExp(`^${nom}`) }).closest("li") as HTMLElement;

describe("Accueil d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("en-tête, description, pôle, retour aux projets, lien vers la v1", async () => {
    const appels = stub();
    renderPage("/projects/7");
    const titre = await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    expect(appels.some((u) => u.endsWith("/api/v1/my/projects/7/home"))).toBe(true);
    expect(screen.getByText("Plantation participative au printemps.")).toBeInTheDocument();
    expect(screen.getByText("Food Forest Heroes")).toBeInTheDocument();
    expect(within(titre.closest("header")!).getByRole("link", { name: "Projets" })).toHaveAttribute("href", "/projects");
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    expect(screen.queryByRole("link", { name: "Réglages du projet" })).not.toBeInTheDocument();
    fireEvent.click(await screen.findByRole("button", { name: "Plus d'actions" }));
    expect(within(screen.getByRole("menu", { name: "Plus d'actions" })).getByRole("menuitem", { name: "Réglages du projet" })).toHaveAttribute(
      "href",
      "/projects/7/settings",
    );
    expect(screen.queryByText("Lecture seule")).not.toBeInTheDocument();
    expect(screen.queryByText("Archivé")).not.toBeInTheDocument();

    const nav = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(within(nav).getByRole("link", { name: "Accueil du projet" })).toHaveAttribute("aria-current", "page");
    expect(within(nav).getByRole("link", { name: "Messages" })).toHaveAttribute("href", "/projects/7/messages");
    expect(within(nav).getByRole("link", { name: "Tâches" })).toHaveAttribute("href", "/projects/7/tasks");
    expect(within(nav).getByRole("link", { name: "Documents" })).toHaveAttribute("href", "/projects/7/documents");
    expect(within(nav).queryByRole("link", { name: "Activité" })).toBeNull();
    expect(within(nav).getAllByRole("link").map((l) => l.textContent).slice(0, 2)).toEqual(["Accueil du projet", "Messages"]);
  });

  it("les cartes d'outil : onglets React pour Messages, Tâches, Documents, Tableau de cartes, Rétrospectives ; la v1 pour le reste", async () => {
    stub();
    renderPage("/projects/7");
    const outils = await screen.findByRole("region", { name: "Outils" });
    const lien = (nom: string) => within(outils).getByRole("link", { name: new RegExp(`^${nom}`) });
    expect(lien("Messages")).toHaveAttribute("href", "/projects/7/messages");
    expect(lien("Annonces")).toHaveAttribute("href", "/projects/7/messages?tableau=60");
    expect(lien("Tâches")).toHaveAttribute("href", "/projects/7/tasks");
    expect(lien("Docs et fichiers")).toHaveAttribute("href", "/projects/7/documents");
    expect(lien("Suivi")).toHaveAttribute("href", "/projects/7/card-tables/40");
    expect(lien("Questions")).toHaveAttribute("href", "/ouvrir/recording/80");
    expect(lien("Reporting")).toHaveAttribute("href", "/projects/7/reporting");
    expect(lien("Rétrospectives")).toHaveAttribute("href", "/projects/7/retrospectives");
    expect(lien("Transferts d'e-mails")).toHaveAttribute("href", "/projects/7/inboxes/110");
    expect(within(outils).getByTestId("grille-outils")).toHaveClass("grid-cols-1");
    const externe = lien("Carte du terrain");
    expect(within(externe).getByText("↗")).toHaveAttribute("aria-hidden", "true");
    expect(externe).toHaveAttribute("href", "https://exemple.org/carte");
    expect(externe).toHaveAttribute("target", "_blank");
    expect(externe).toHaveAttribute("rel", "noopener noreferrer");

    expect(within(carte("Messages")).getByText("Plantation samedi")).toBeInTheDocument();
    expect(within(carte("Messages")).getByText("Odile")).toBeInTheDocument();
    expect(within(carte("Tâches")).getByRole("link", { name: "Préparer le terrain, 1 sur 3 faite" })).toHaveAttribute("href", "/projects/7/todolists/201");
    expect(within(carte("Docs et fichiers")).getByText("Aucun document pour l'instant.")).toBeInTheDocument();
    expect(within(carte("Suivi")).getByText("2 cartes")).toBeInTheDocument();
  });

  it("la carte Messages : avatar, « nouveau » pour un message non lu, extrait, commentaires et « + Nouveau message »", async () => {
    const donnees = structuredClone(DONNEES);
    donnees.outils[0] = outil(1, "message_board", "Messages", {
      apercu: [
        { id: 101, title: "Programme de samedi", detail: "Odile", author: { id: 2, name: "Odile" }, excerpt: "Rendez-vous 9h au parking.", comments_count: 4, read: false },
        { id: 102, title: "Bilan de la journée", detail: "Tom", author: { id: 3, name: "Tom" }, excerpt: "430 arbres en terre.", comments_count: 1, read: true },
      ],
    });
    stub(donnees);
    renderPage("/projects/7");
    await screen.findByRole("region", { name: "Outils" });
    const messages = carte("Messages");
    const programme = within(messages).getByRole("link", { name: /Programme de samedi/ });
    expect(programme).toHaveAttribute("href", "/projects/7/messages/101");
    expect(within(programme).getByText("nouveau")).toBeInTheDocument();
    expect(within(programme).getByTitle("Odile")).toHaveTextContent("OD");
    expect(within(programme).getByText(/Rendez-vous 9h au parking\./)).toBeInTheDocument();
    expect(within(programme).getByText("4 commentaires")).toBeInTheDocument();
    const bilan = within(messages).getByRole("link", { name: /Bilan de la journée/ });
    expect(within(bilan).queryByText("nouveau")).toBeNull();
    expect(within(bilan).getByText("1 commentaire")).toBeInTheDocument();
    const nouveau = within(messages).getByRole("link", { name: "Nouveau message" });
    expect(nouveau).toHaveAttribute("href", "/projects/7/messages/new");
    expect(nouveau).toHaveClass("bg-vert-action", "rounded-icone");
    // 29 px to look at, 45 px to hit.
    expect(nouveau).toHaveClass("after:-inset-y-2");
    // Un second tableau compose dans le sien.
    expect(within(carte("Annonces")).getByRole("link", { name: "Nouveau message" })).toHaveAttribute("href", "/projects/7/messages/new?tableau=60");
  });

  it("la carte Tâches : listes avec progression, « Pour toi » avec l'échéance, « + Nouvelle tâche »", async () => {
    const hier = jourDe(new Date(Date.now() - 86_400_000));
    const demain = jourDe(new Date(Date.now() + 86_400_000));
    const donnees = structuredClone(DONNEES);
    donnees.outils[1] = outil(2, "todoset", "Tâches", {
      apercu: [{ id: 201, title: "Logistique", faites: 6, total: 9 }],
      for_me: [
        { id: 211, title: "Confirmer les outils", due_on: hier },
        { id: 212, title: "Arroser", due_on: demain },
        { id: 213, title: "Pailler", due_on: null },
      ],
    });
    stub(donnees);
    renderPage("/projects/7");
    await screen.findByRole("region", { name: "Outils" });
    const taches = carte("Tâches");
    // The link says the count; the « 6 / 9 » and the bar are hidden pictures of it.
    const liste = within(taches).getByRole("link", { name: "Logistique, 6 sur 9 faites" });
    expect(liste).toHaveAttribute("href", "/projects/7/todolists/201");
    expect(within(liste).getByText("6 / 9")).toHaveAttribute("aria-hidden", "true");
    expect(within(liste).getByTestId("todolist-progress")).toHaveAttribute("aria-hidden", "true");
    expect(within(taches).queryByRole("progressbar")).toBeNull();
    const pourToi = within(taches).getByRole("region", { name: "Pour toi" });
    const enRetard = within(pourToi).getByText("En retard d'un jour");
    expect(enRetard).toHaveClass("text-alerte");
    expect(within(pourToi).getByRole("link", { name: /Confirmer les outils/ })).toHaveAttribute("href", "/projects/7/todos/211");
    expect(within(pourToi).getByText("Pour demain")).not.toHaveClass("text-alerte");
    expect(within(pourToi).getByRole("link", { name: "Pailler" })).toBeInTheDocument();
    expect(within(taches).getByRole("link", { name: "Nouvelle tâche" })).toHaveAttribute("href", "/projects/7/tasks");
  });

  it("la carte Documents : tuiles typées sur les pastels dans l'ordre, qui et quand, « + Nouveau document »", async () => {
    const hier = jourDe(new Date(Date.now() - 86_400_000));
    const donnees = structuredClone(DONNEES);
    donnees.outils[2] = outil(3, "vault", "Docs et fichiers", {
      apercu: [
        { id: 301, title: "Plan de plantation", type: "Document", updated_at: `${hier}T12:00:00+01:00`, edited_by: "Odile" },
        { id: 302, title: "Liste des plants", type: "Upload", file_kind: "pdf", updated_at: `${hier}T12:00:00+01:00`, edited_by: null },
        { id: 303, title: "Journée du 21", type: "Upload", file_kind: "image", updated_at: `${hier}T12:00:00+01:00`, edited_by: "Tom" },
        { id: 304, title: "Communication", type: "Vault", items_count: 7, updated_at: `${hier}T12:00:00+01:00`, edited_by: "Tom" },
        { id: 305, title: "Carte en ligne", type: "CloudLink", updated_at: `${hier}T12:00:00+01:00`, edited_by: "Tom" },
      ],
    });
    stub(donnees);
    renderPage("/projects/7");
    await screen.findByRole("region", { name: "Outils" });
    const docs = carte("Docs et fichiers");
    const tuile = (nom: string) => within(docs).getByRole("link", { name: new RegExp(nom) });
    expect(tuile("Plan de plantation")).toHaveAttribute("href", "/projects/7/documents/document/301");
    expect(within(tuile("Plan de plantation")).getByText("Document")).toBeInTheDocument();
    expect(within(tuile("Plan de plantation")).getByText("Modifié hier par Odile")).toBeInTheDocument();
    expect(tuile("Plan de plantation")).toHaveClass("bg-tuile-lavande");
    expect(tuile("Liste des plants")).toHaveAttribute("href", "/projects/7/documents/file/302");
    expect(within(tuile("Liste des plants")).getByText("PDF")).toBeInTheDocument();
    expect(within(tuile("Liste des plants")).getByText("Hier")).toBeInTheDocument();
    expect(tuile("Liste des plants")).toHaveClass("bg-tuile-ble");
    expect(within(tuile("Journée du 21")).getByText("Photo")).toBeInTheDocument();
    expect(tuile("Journée du 21")).toHaveClass("bg-tuile-rose");
    expect(tuile("Communication")).toHaveAttribute("href", "/projects/7/documents/304");
    expect(within(tuile("Communication")).getByText("Dossier")).toBeInTheDocument();
    expect(within(tuile("Communication")).getByText("7 fichiers")).toBeInTheDocument();
    expect(tuile("Communication")).toHaveClass("bg-tuile-pousse");
    expect(tuile("Carte en ligne")).toHaveClass("bg-tuile-lavande");
    expect(tuile("Carte en ligne")).toHaveAttribute("href", "/projects/7/documents/link/305");
    expect(within(docs).getByRole("link", { name: "Nouveau document" })).toHaveAttribute("href", "/projects/7/documents/new?dossier=30");
    expect(docs).toHaveClass("md:col-span-2");
  });

  it("la carte Rétrospective : une invitation à préparer la rétrospective", async () => {
    stub();
    renderPage("/projects/7");
    await screen.findByRole("region", { name: "Outils" });
    const retro = carte("Rétrospectives");
    expect(within(retro).getByText(/Prépare la rétrospective du projet/)).toBeInTheDocument();
    expect(within(retro).getByRole("link", { name: "Préparer la rétrospective" })).toHaveAttribute("href", "/projects/7/retrospectives/new");
    expect(retro).toHaveClass("bg-tuile-pousse");
  });

  it("en lecture seule, les cartes n'offrent aucun geste de création", async () => {
    const donnees = structuredClone(DONNEES);
    donnees.projet = { ...donnees.projet, read_only: true };
    stub(donnees);
    renderPage("/projects/7");
    const outils = await screen.findByRole("region", { name: "Outils" });
    for (const nom of ["Nouveau message", "Nouvelle tâche", "Nouveau document", "Préparer la rétrospective"]) {
      expect(within(outils).queryByRole("link", { name: nom })).toBeNull();
    }
  });

  it("la carte d'un outil Participants mène à son écran quand le serveur donne son chemin, à la v1 sinon", async () => {
    const donnees = structuredClone(DONNEES);
    donnees.outils.push(outil(12, "participant_list", "Participants", { chemin: "/projects/7/participants/120" }));
    donnees.outils.push(outil(13, "participant_list", "Participants d'un gabarit", { chemin: null }));
    stub(donnees);
    renderPage("/projects/7");
    const outils = await screen.findByRole("region", { name: "Outils" });
    expect(within(outils).getByRole("link", { name: /^Participants$/ })).toHaveAttribute("href", "/projects/7/participants/120");
    expect(within(outils).getByRole("link", { name: /^Participants d'un gabarit/ })).toHaveAttribute("href", "/ouvrir/recording/130");
  });

  it("Mis en avant et les personnes du projet", async () => {
    const donnees = structuredClone(DONNEES);
    donnees.mis_en_avant.push({ id: 301, title: null, type: "Fichier" });
    stub(donnees);
    renderPage("/projects/7");
    const avant = await screen.findByRole("region", { name: "Mis en avant" });
    expect(within(avant).getByRole("link", { name: /Règles du chantier/ })).toHaveAttribute("href", "/ouvrir/recording/300");
    expect(within(avant).getByRole("link", { name: "Fichier" })).toHaveAttribute("href", "/ouvrir/recording/301");
    const personnes = screen.getByRole("region", { name: "Personnes du projet" });
    expect(within(personnes).getByText("Sur invitation")).toBeInTheDocument();
    expect(within(personnes).getByText("Odile")).toBeInTheDocument();
    expect(within(personnes).getByText("Tom")).toBeInTheDocument();
    expect(within(personnes).getByRole("link", { name: "Voir et gérer les personnes" })).toHaveAttribute("href", "/projects/7/people");
  });

  it("lecture seule et archivé : pastilles et bandeau, rien à écrire", async () => {
    const donnees = structuredClone(DONNEES);
    donnees.projet = {
      ...donnees.projet, read_only: true, archived: true, access: "all_access", gerer: false,
      demande_acces: "mailto:odile@exemple.org?subject=Acc%C3%A8s",
      peut_modele: false, peut_quitter: false,
    };
    donnees.chat = { ...donnees.chat, peut_gerer: false };
    donnees.mis_en_avant = [];
    stub(donnees);
    renderPage("/projects/7");
    await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    expect(screen.getByText("Lecture seule")).toBeInTheDocument();
    expect(screen.getByText("Archivé")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Réglages du projet" })).not.toBeInTheDocument();
    expect(screen.getByText("Tu consultes ce projet en lecture seule")).toBeInTheDocument();
    // La barre du projet et la section « Personnes du projet » le disent chacune.
    expect(screen.getAllByText("Tout le hub")).toHaveLength(2);
    expect(screen.getByRole("link", { name: "Demander l'accès" })).toHaveAttribute("href", "mailto:odile@exemple.org?subject=Acc%C3%A8s");
    expect(screen.getByRole("link", { name: "Tous les projets" })).toHaveAttribute("href", "/projects?vue=tous");
    expect(screen.queryByRole("region", { name: "Mis en avant" })).not.toBeInTheDocument();
    // Nothing that writes: star, Chat on, Invite, add tool, template and leave are gone;
    // only « Copier le lien » remains in ···, as in v1.
    const main = within(screen.getByRole("main"));
    fireEvent.click(await main.findByRole("button", { name: "Plus d'actions" }));
    const menu = within(screen.getByRole("menu", { name: "Plus d'actions" }));
    expect(menu.getAllByRole("menuitem").map((i) => i.textContent)).toEqual(["Corbeille", "Éléments archivés", "Copier le lien"]);
    expect(main.queryByRole("link", { name: "Inviter des personnes" })).not.toBeInTheDocument();
    expect(main.queryByRole("button", { name: /favoris/ })).not.toBeInTheDocument();
  });

  it("le ··· regroupe les liens de gestion et les gestes du projet (desktop et téléphone)", async () => {
    stub();
    renderPage("/projects/7");
    const bouton = await screen.findByRole("button", { name: "Plus d'actions" });
    expect(bouton).toHaveAttribute("aria-expanded", "false");
    expect(screen.queryByRole("link", { name: "Corbeille" })).not.toBeInTheDocument();
    fireEvent.click(bouton);
    expect(bouton).toHaveAttribute("aria-expanded", "true");
    const menu = within(screen.getByRole("menu", { name: "Plus d'actions" }));
    expect(menu.getByRole("menuitem", { name: "Corbeille" })).toHaveAttribute("href", "/projects/7/trash");
    expect(menu.getByRole("menuitem", { name: "Éléments archivés" })).toHaveAttribute("href", "/projects/7/archived-items");
    expect(menu.getByRole("menuitem", { name: "Copier le lien" })).toBeInTheDocument();
    fireEvent.keyDown(screen.getByRole("menu", { name: "Plus d'actions" }), { key: "Escape" });
    expect(screen.queryByRole("menu", { name: "Plus d'actions" })).not.toBeInTheDocument();
    expect(bouton).toHaveFocus();
  });

  it("introuvable (404) : un message et le retour aux projets", async () => {
    stub(404);
    renderPage("/projects/7");
    expect(await screen.findByText(/Ce projet est introuvable/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir les projets" })).toHaveAttribute("href", "/projects");
  });

  it("une erreur serveur : Réessayer recharge et rend le focus au titre", async () => {
    stub(500);
    renderPage("/projects/7");
    const reessayer = await screen.findByRole("button", { name: "Réessayer" }, { timeout: 5000 });
    fireEvent.click(reessayer);
    const titre = await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    await waitFor(() => expect(titre).toHaveFocus());
  });
});
