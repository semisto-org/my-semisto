import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectHome, HomeTool } from "../../api/projectHome";
import { dayOf } from "../../lib/dates";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tool = (id: number, kind: string, name: string, extra: Partial<HomeTool> = {}): HomeTool => ({
  id, kind, name, description: null, racine: id * 10, url: null, apercu: [], ...extra,
});

const DATA: ProjectHome = {
  projet: {
    id: 7, name: "Forêt comestible d'Erpent", hub_id: 1, kind: "Cercle",
    pole: { key: "heroes", label: "Food Forest Heroes", color: "#2f7d4f" },
    description: "Plantation participative au printemps.", archived: false, read_only: false, access: "invite_only", demande_acces: null, gerer: true,
    etoile: false, membre: true, moi: 1, peut_quitter: true, peut_modele: true, hq: false,
  },
  chat: { offert: true, actif: true, peut_gerer: true, salons: [{ id: 500, nom: "Général", non_lus: 3 }] },
  outils: [
    tool(1, "message_board", "Messages", { apercu: [{ id: 101, title: "Plantation samedi", detail: "Odile" }] }),
    tool(2, "todoset", "Tâches", { apercu: [{ id: 201, title: "Préparer le terrain", faites: 1, total: 3 }] }),
    tool(3, "vault", "Docs et fichiers"),
    tool(4, "card_table", "Suivi", { apercu: [{ id: 401, title: "À faire", total: 2 }] }),
    tool(5, "external_link", "Carte du terrain", { racine: null, url: "https://exemple.org/carte" }),
    tool(6, "message_board", "Annonces"),
    tool(8, "questionnaire", "Questions"),
    tool(9, "reporting", "Reporting", { racine: null }),
    tool(10, "retrospective", "Rétrospectives"),
    tool(11, "inbox", "Transferts d'e-mails"),
  ],
  mis_en_avant: [{ id: 300, title: "Règles du chantier", type: "Message" }],
  membres: [{ id: 2, name: "Odile" }, { id: 3, name: "Tom" }],
};

function stub(answer: ProjectHome | number = DATA) {
  const calls: string[] = [];
  // Only the project home URL burns retry budget, parallel shell fetches must not exhaust it.
  let failures = typeof answer === "number" ? 3 : 0;
  const data = typeof answer === "number" ? structuredClone(DATA) : structuredClone(answer);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      calls.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (typeof answer === "number" && url.includes("/my/projects/7/home")) {
        if (answer < 500 || failures-- > 0) {
          return Promise.resolve(new Response(JSON.stringify({ error: { code: "x" } }), { status: answer }));
        }
      }
      if (url.includes("/my/projects/") && url.includes("/home")) {
        return Promise.resolve(new Response(JSON.stringify({ project_home: data }), { status: 200 }));
      }
      return Promise.resolve(new Response("{}", { status: 200 }));
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const card = (name: string) =>
  within(screen.getByRole("region", { name: "Outils" })).getByRole("link", { name: new RegExp(`^${name}`) }).closest("li") as HTMLElement;

describe("Accueil d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("en-tête, description, pôle, retour aux projets, lien vers la v1", async () => {
    const calls = stub();
    renderPage("/projects/7");
    const title = await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    expect(calls.some((u) => u.endsWith("/api/v1/my/projects/7/home"))).toBe(true);
    expect(screen.getByText("Plantation participative au printemps.")).toBeInTheDocument();
    expect(screen.getByText("Food Forest Heroes")).toBeInTheDocument();
    expect(within(title.closest("header")!).getByRole("link", { name: "Projets" })).toHaveAttribute("href", "/projects");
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
    const tools = await screen.findByRole("region", { name: "Outils" });
    const link = (name: string) => within(tools).getByRole("link", { name: new RegExp(`^${name}`) });
    expect(link("Messages")).toHaveAttribute("href", "/projects/7/messages");
    expect(link("Annonces")).toHaveAttribute("href", "/projects/7/messages?board=60");
    expect(link("Tâches")).toHaveAttribute("href", "/projects/7/tasks");
    expect(link("Docs et fichiers")).toHaveAttribute("href", "/projects/7/documents");
    expect(link("Suivi")).toHaveAttribute("href", "/projects/7/card-tables/40");
    expect(link("Questions")).toHaveAttribute("href", "/open/recording/80");
    expect(link("Reporting")).toHaveAttribute("href", "/projects/7/reporting");
    expect(link("Rétrospectives")).toHaveAttribute("href", "/projects/7/retrospectives");
    expect(link("Transferts d'e-mails")).toHaveAttribute("href", "/projects/7/inboxes/110");
    expect(within(tools).getByTestId("grille-outils")).toHaveClass("grid-cols-1");
    const external = link("Carte du terrain");
    expect(within(external).getByText("↗")).toHaveAttribute("aria-hidden", "true");
    expect(external).toHaveAttribute("href", "https://exemple.org/carte");
    expect(external).toHaveAttribute("target", "_blank");
    expect(external).toHaveAttribute("rel", "noopener noreferrer");

    expect(within(card("Messages")).getByText("Plantation samedi")).toBeInTheDocument();
    expect(within(card("Messages")).getByText("Odile")).toBeInTheDocument();
    expect(within(card("Tâches")).getByRole("link", { name: "Préparer le terrain, 1 sur 3 faite" })).toHaveAttribute("href", "/projects/7/todolists/201");
    expect(within(card("Docs et fichiers")).getByText("Aucun document pour l'instant.")).toBeInTheDocument();
    expect(within(card("Suivi")).getByText("2 cartes")).toBeInTheDocument();
  });

  it("la carte Messages : avatar, « nouveau » pour un message non lu, extrait, commentaires et « + Nouveau message »", async () => {
    const data = structuredClone(DATA);
    data.outils[0] = tool(1, "message_board", "Messages", {
      apercu: [
        { id: 101, title: "Programme de samedi", detail: "Odile", author: { id: 2, name: "Odile" }, excerpt: "Rendez-vous 9h au parking.", comments_count: 4, read: false },
        { id: 102, title: "Bilan de la journée", detail: "Tom", author: { id: 3, name: "Tom" }, excerpt: "430 arbres en terre.", comments_count: 1, read: true },
      ],
    });
    stub(data);
    renderPage("/projects/7");
    await screen.findByRole("region", { name: "Outils" });
    const messages = card("Messages");
    const program = within(messages).getByRole("link", { name: /Programme de samedi/ });
    expect(program).toHaveAttribute("href", "/projects/7/messages/101");
    expect(within(program).getByText("nouveau")).toBeInTheDocument();
    expect(within(program).getByTitle("Odile")).toHaveTextContent("OD");
    expect(within(program).getByText(/Rendez-vous 9h au parking\./)).toBeInTheDocument();
    expect(within(program).getByText("4 commentaires")).toBeInTheDocument();
    const summary = within(messages).getByRole("link", { name: /Bilan de la journée/ });
    expect(within(summary).queryByText("nouveau")).toBeNull();
    expect(within(summary).getByText("1 commentaire")).toBeInTheDocument();
    const fresh = within(messages).getByRole("link", { name: "Nouveau message" });
    expect(fresh).toHaveAttribute("href", "/projects/7/messages/new");
    expect(fresh).toHaveClass("bg-vert-action", "rounded-icone");
    // 29 px to look at, 45 px to hit.
    expect(fresh).toHaveClass("after:-inset-y-2");
    // Un second tableau compose dans le sien.
    expect(within(card("Annonces")).getByRole("link", { name: "Nouveau message" })).toHaveAttribute("href", "/projects/7/messages/new?board=60");
  });

  it("la carte Tâches : listes avec progression, « Pour toi » avec l'échéance, « + Nouvelle tâche »", async () => {
    const yesterday = dayOf(new Date(Date.now() - 86_400_000));
    const tomorrow = dayOf(new Date(Date.now() + 86_400_000));
    const data = structuredClone(DATA);
    data.outils[1] = tool(2, "todoset", "Tâches", {
      apercu: [{ id: 201, title: "Logistique", faites: 6, total: 9 }],
      for_me: [
        { id: 211, title: "Confirmer les outils", due_on: yesterday },
        { id: 212, title: "Arroser", due_on: tomorrow },
        { id: 213, title: "Pailler", due_on: null },
      ],
    });
    stub(data);
    renderPage("/projects/7");
    await screen.findByRole("region", { name: "Outils" });
    const tasks = card("Tâches");
    // The link says the count; the « 6 / 9 » and the bar are hidden pictures of it.
    const list = within(tasks).getByRole("link", { name: "Logistique, 6 sur 9 faites" });
    expect(list).toHaveAttribute("href", "/projects/7/todolists/201");
    expect(within(list).getByText("6 / 9")).toHaveAttribute("aria-hidden", "true");
    expect(within(list).getByTestId("todolist-progress")).toHaveAttribute("aria-hidden", "true");
    expect(within(tasks).queryByRole("progressbar")).toBeNull();
    const forYou = within(tasks).getByRole("region", { name: "Pour toi" });
    const overdue = within(forYou).getByText("En retard d'un jour");
    expect(overdue).toHaveClass("text-alerte");
    expect(within(forYou).getByRole("link", { name: /Confirmer les outils/ })).toHaveAttribute("href", "/projects/7/todos/211");
    expect(within(forYou).getByText("Pour demain")).not.toHaveClass("text-alerte");
    expect(within(forYou).getByRole("link", { name: "Pailler" })).toBeInTheDocument();
    expect(within(tasks).getByRole("link", { name: "Nouvelle tâche" })).toHaveAttribute("href", "/projects/7/tasks");
  });

  it("la carte Documents : tuiles typées sur les pastels dans l'ordre, qui et quand, « + Nouveau document »", async () => {
    const yesterday = dayOf(new Date(Date.now() - 86_400_000));
    const data = structuredClone(DATA);
    data.outils[2] = tool(3, "vault", "Docs et fichiers", {
      apercu: [
        { id: 301, title: "Plan de plantation", type: "Document", updated_at: `${yesterday}T12:00:00+01:00`, edited_by: "Odile" },
        { id: 302, title: "Liste des plants", type: "Upload", file_kind: "pdf", updated_at: `${yesterday}T12:00:00+01:00`, edited_by: null },
        { id: 303, title: "Journée du 21", type: "Upload", file_kind: "image", updated_at: `${yesterday}T12:00:00+01:00`, edited_by: "Tom" },
        { id: 304, title: "Communication", type: "Vault", items_count: 7, updated_at: `${yesterday}T12:00:00+01:00`, edited_by: "Tom" },
        { id: 305, title: "Carte en ligne", type: "CloudLink", updated_at: `${yesterday}T12:00:00+01:00`, edited_by: "Tom" },
      ],
    });
    stub(data);
    renderPage("/projects/7");
    await screen.findByRole("region", { name: "Outils" });
    const docs = card("Docs et fichiers");
    const tile = (name: string) => within(docs).getByRole("link", { name: new RegExp(name) });
    expect(tile("Plan de plantation")).toHaveAttribute("href", "/projects/7/documents/document/301");
    expect(within(tile("Plan de plantation")).getByText("Document")).toBeInTheDocument();
    expect(within(tile("Plan de plantation")).getByText("Modifié hier par Odile")).toBeInTheDocument();
    expect(tile("Plan de plantation")).toHaveClass("bg-tuile-lavande");
    expect(tile("Liste des plants")).toHaveAttribute("href", "/projects/7/documents/file/302");
    expect(within(tile("Liste des plants")).getByText("PDF")).toBeInTheDocument();
    expect(within(tile("Liste des plants")).getByText("Hier")).toBeInTheDocument();
    expect(tile("Liste des plants")).toHaveClass("bg-tuile-ble");
    expect(within(tile("Journée du 21")).getByText("Photo")).toBeInTheDocument();
    expect(tile("Journée du 21")).toHaveClass("bg-tuile-rose");
    expect(tile("Communication")).toHaveAttribute("href", "/projects/7/documents/304");
    expect(within(tile("Communication")).getByText("Dossier")).toBeInTheDocument();
    expect(within(tile("Communication")).getByText("7 fichiers")).toBeInTheDocument();
    expect(tile("Communication")).toHaveClass("bg-tuile-pousse");
    expect(tile("Carte en ligne")).toHaveClass("bg-tuile-lavande");
    expect(tile("Carte en ligne")).toHaveAttribute("href", "/projects/7/documents/link/305");
    expect(within(docs).getByRole("link", { name: "Nouveau document" })).toHaveAttribute("href", "/projects/7/documents/new?folder=30");
    expect(docs).toHaveClass("md:col-span-2");
  });

  it("la carte Rétrospective : une invitation à préparer la rétrospective", async () => {
    stub();
    renderPage("/projects/7");
    await screen.findByRole("region", { name: "Outils" });
    const retro = card("Rétrospectives");
    expect(within(retro).getByText(/Prépare la rétrospective du projet/)).toBeInTheDocument();
    expect(within(retro).getByRole("link", { name: "Préparer la rétrospective" })).toHaveAttribute("href", "/projects/7/retrospectives/new");
    expect(retro).toHaveClass("bg-tuile-pousse");
  });

  it("en lecture seule, les cartes n'offrent aucun geste de création", async () => {
    const data = structuredClone(DATA);
    data.projet = { ...data.projet, read_only: true };
    stub(data);
    renderPage("/projects/7");
    const tools = await screen.findByRole("region", { name: "Outils" });
    for (const name of ["Nouveau message", "Nouvelle tâche", "Nouveau document", "Préparer la rétrospective"]) {
      expect(within(tools).queryByRole("link", { name: name })).toBeNull();
    }
  });

  it("la carte d'un outil Participants mène à son écran quand le serveur donne son chemin, à la v1 sinon", async () => {
    const data = structuredClone(DATA);
    data.outils.push(tool(12, "participant_list", "Participants", { chemin: "/projects/7/participants/120" }));
    data.outils.push(tool(13, "participant_list", "Participants d'un gabarit", { chemin: null }));
    stub(data);
    renderPage("/projects/7");
    const tools = await screen.findByRole("region", { name: "Outils" });
    expect(within(tools).getByRole("link", { name: /^Participants$/ })).toHaveAttribute("href", "/projects/7/participants/120");
    expect(within(tools).getByRole("link", { name: /^Participants d'un gabarit/ })).toHaveAttribute("href", "/open/recording/130");
  });

  it("Mis en avant et les personnes du projet", async () => {
    const data = structuredClone(DATA);
    data.mis_en_avant.push({ id: 301, title: null, type: "Fichier" });
    stub(data);
    renderPage("/projects/7");
    const before = await screen.findByRole("region", { name: "Mis en avant" });
    expect(within(before).getByRole("link", { name: /Règles du chantier/ })).toHaveAttribute("href", "/open/recording/300");
    expect(within(before).getByRole("link", { name: "Fichier" })).toHaveAttribute("href", "/open/recording/301");
    const people = screen.getByRole("region", { name: "Personnes du projet" });
    expect(within(people).getByText("Sur invitation")).toBeInTheDocument();
    expect(within(people).getByText("Odile")).toBeInTheDocument();
    expect(within(people).getByText("Tom")).toBeInTheDocument();
    expect(within(people).getByRole("link", { name: "Voir et gérer les personnes" })).toHaveAttribute("href", "/projects/7/people");
  });

  it("lecture seule et archivé : pastilles et bandeau, rien à écrire", async () => {
    const data = structuredClone(DATA);
    data.projet = {
      ...data.projet, read_only: true, archived: true, access: "all_access", gerer: false,
      demande_acces: "mailto:odile@exemple.org?subject=Acc%C3%A8s",
      peut_modele: false, peut_quitter: false,
    };
    data.chat = { ...data.chat, peut_gerer: false };
    data.mis_en_avant = [];
    stub(data);
    renderPage("/projects/7");
    await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    expect(screen.getByText("Lecture seule")).toBeInTheDocument();
    expect(screen.getByText("Archivé")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Réglages du projet" })).not.toBeInTheDocument();
    expect(screen.getByText("Tu consultes ce projet en lecture seule")).toBeInTheDocument();
    // La barre du projet et la section « Personnes du projet » le disent chacune.
    expect(screen.getAllByText("Tout le hub")).toHaveLength(2);
    expect(screen.getByRole("link", { name: "Demander l'accès" })).toHaveAttribute("href", "mailto:odile@exemple.org?subject=Acc%C3%A8s");
    expect(screen.getByRole("link", { name: "Tous les projets" })).toHaveAttribute("href", "/projects?view=tous");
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
    const button = await screen.findByRole("button", { name: "Plus d'actions" });
    expect(button).toHaveAttribute("aria-expanded", "false");
    expect(screen.queryByRole("link", { name: "Corbeille" })).not.toBeInTheDocument();
    fireEvent.click(button);
    expect(button).toHaveAttribute("aria-expanded", "true");
    const menu = within(screen.getByRole("menu", { name: "Plus d'actions" }));
    expect(menu.getByRole("menuitem", { name: "Corbeille" })).toHaveAttribute("href", "/projects/7/trash");
    expect(menu.getByRole("menuitem", { name: "Éléments archivés" })).toHaveAttribute("href", "/projects/7/archived-items");
    expect(menu.getByRole("menuitem", { name: "Copier le lien" })).toBeInTheDocument();
    fireEvent.keyDown(screen.getByRole("menu", { name: "Plus d'actions" }), { key: "Escape" });
    expect(screen.queryByRole("menu", { name: "Plus d'actions" })).not.toBeInTheDocument();
    expect(button).toHaveFocus();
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
    const retry = await screen.findByRole("button", { name: "Réessayer" }, { timeout: 5000 });
    fireEvent.click(retry);
    const title = await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    await waitFor(() => expect(title).toHaveFocus());
  });
});
