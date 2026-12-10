import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ComposeurMessage, MessageDuProjet } from "../../api/projectMessage";
import type { MessagesDuProjet } from "../../api/projectMessages";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { attendreFocus } from "../../test/attentes";
import { simulerMicro } from "../../test/noteVocale";
import { ApiError } from "../../api/client";
import { refusDeLaNote, refusServeur } from "./ecriture";

// L'envoi direct (MD5, PUT XHR) a ses propres tests : ici, la note vocale rend un signed_id.
vi.mock("../../api/envoiDirect", async (original) => ({
  ...(await original<typeof import("../../api/envoiDirect")>()),
  envoyerFichier: vi.fn(async (file: File) => `signe-${file.name}`),
}));

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [
      { id: 1, name: "Semisto Wallonie", role: "member", default: true },
      { id: 3, name: "Semisto Catalunya", role: "member", default: false },
    ],
    grants: [],
  },
};

const JULIE = { id: 2, name: "Julie Exemple" };
const TOM = { id: 3, name: "Tom Exemple" };

const COMPOSEUR: ComposeurMessage = {
  project: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3 },
  board: { id: 72, title: "Tableau de messages" },
  categories: [
    { id: 10, label: "📢 Annonce", news: false },
    { id: 11, label: "📰 Nouvelles du mois", news: true },
  ],
  subscribers: [JULIE, TOM],
  people: [JULIE, TOM],
};

const MESSAGE: MessageDuProjet = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true },
  tableau: { id: 72, title: "Tableau de messages", premier: true },
  message: {
    id: 101,
    title: "Plantation samedi",
    status: "active",
    category: { id: 10, label: "📢 Annonce" },
    auteur: { id: 1, name: "Léa Martin" },
    created_at: "2026-11-20T10:00:00Z",
    body_html: "<p>On commence à 9 h.</p>",
    epingle: false,
    note_vocale: null,
  },
  commentaires: [],
  commentaires_clos: false,
  boosts: [],
  abonnes: [],
  abonne: true,
  edit: { body_editable: true, body_source_html: "<p>On commence à 9 h.</p>", categories: COMPOSEUR.categories },
};

const TABLEAU: MessagesDuProjet = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true },
  outils: { taches: null, documents: null },
  tableaux: [{ id: 72, title: "Tableau de messages" }],
  tableau: { id: 72, title: "Tableau de messages" },
  brouillons: [],
  categories: [],
  messages: [],
};

type Appel = { url: string; method: string; body?: Record<string, unknown>; hub?: string };
type Options = { composeur?: ComposeurMessage | number; message?: MessageDuProjet; refus?: Record<string, { status: number; code: string; field?: string }> };

function stub({ composeur = COMPOSEUR, message = MESSAGE, refus = {} }: Options = {}) {
  const appels: Appel[] = [];
  const etat = structuredClone(message);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      appels.push({ url, method, body: init.body ? JSON.parse(init.body as string) : undefined, hub: headers["X-Hub-Id"] });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      const vide = () => Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/me")) return json(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = refus[`${method} ${url.replace(/^.*\/api\/v1/, "")}`];
      if (r) return json({ error: { code: r.code, field: r.field } }, r.status);
      if (url.endsWith("/read")) return vide();
      if (url.includes("/messages/new"))
        return typeof composeur === "number" ? json({ error: { code: "read_only_project" } }, composeur) : json({ message_composer: composeur });
      if (method === "POST" && url.endsWith("/my/projects/7/messages")) {
        const corps = JSON.parse(init.body as string);
        return corps.commit_action === "publish" ? json({ message: { id: 101 } }, 201) : json({ draft: { id: 9, publish_at: null } }, 201);
      }
      if (method === "PATCH") {
        const corps = JSON.parse(init.body as string);
        etat.message.title = corps.title;
        return json({ project_message: etat });
      }
      if (url.endsWith("/pin")) {
        etat.message.epingle = method === "POST";
        return vide();
      }
      if (url.endsWith("/archive") || url.endsWith("/restore")) {
        etat.message.status = url.endsWith("/archive") ? "archived" : "active";
        return json({ id: 101 });
      }
      if (method === "DELETE") return json({ id: 101 });
      if (url.includes("/my/projects/7/messages/101")) return json({ project_message: structuredClone(etat) });
      if (url.includes("/my/projects/7/messages")) return json({ project_messages: TABLEAU });
      return json({ error: { code: "not_found" } }, 404);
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
  return router;
}

const statut = () => document.querySelector('p.sr-only[role="status"]');

function ecrire(html: string) {
  const champ = screen.getByRole("textbox", { name: "Message" });
  champ.innerHTML = html;
  fireEvent.input(champ);
}

describe("Nouveau message", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("publie avec catégorie et personnes précises, puis ouvre le message et l'annonce", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/messages/nouveau");
    await screen.findByRole("textbox", { name: "Titre" });
    expect(screen.getByRole("link", { name: /Tableau de messages/ })).toHaveAttribute("href", "/projets/7/messages");
    expect(screen.getByRole("radio", { name: /Les 2 personnes abonnées à ce projet/ })).toBeChecked();

    fireEvent.change(screen.getByRole("textbox", { name: "Titre" }), { target: { value: "  Plantation samedi " } });
    fireEvent.change(screen.getByRole("combobox", { name: "Catégorie" }), { target: { value: "10" } });
    ecrire("<p>On commence à <strong>9 h</strong>.</p>");
    fireEvent.click(screen.getByRole("radio", { name: "Des personnes précises" }));
    const champ = screen.getByRole("searchbox", { name: /Ajouter quelqu'un/ });
    fireEvent.change(champ, { target: { value: "tom" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter Tom Exemple" }));
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));

    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/messages/101"));
    const envoi = appels.find((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/messages"))!;
    expect(envoi.body).toMatchObject({
      board_id: 72,
      title: "Plantation samedi",
      category_id: 10,
      notify: "selected",
      notify_user_ids: [3],
      commit_action: "publish",
    });
    expect(envoi.body?.body).toContain("<strong>9 h</strong>");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    await waitFor(() => expect(h1).toHaveFocus());
    await waitFor(() => expect(statut()).toHaveTextContent("Message publié."));
    expect(router.state.location.state).toBeNull();
  });

  it("reprendre un brouillon : le formulaire en repart, et la publication le désigne", async () => {
    const draft = { id: 9, title: "Compte rendu", body: "<p>Premier jet</p>", publish_at: null, message_category_id: 10, notify_mode: "selected" as const, notify_user_ids: [3] };
    const appels = stub({ composeur: { ...COMPOSEUR, draft } });
    const router = renderPage("/projets/7/messages/nouveau?tableau=72&brouillon=9");
    await screen.findByRole("heading", { level: 1, name: "Reprendre le brouillon" });
    expect(appels.find((a) => a.url.includes("/messages/new"))?.url).toContain("draft_id=9");
    expect(screen.getByRole("textbox", { name: "Titre" })).toHaveValue("Compte rendu");
    expect(screen.getByRole("combobox", { name: "Catégorie" })).toHaveValue("10");
    expect(screen.getByRole("radio", { name: "Des personnes précises" })).toBeChecked();
    expect(screen.getByRole("textbox", { name: "Message" })).toHaveTextContent("Premier jet");

    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/messages/101"));
    const envoi = appels.find((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/messages"))!;
    expect(envoi.body).toMatchObject({ draft_id: 9, title: "Compte rendu", category_id: 10, notify: "selected", notify_user_ids: [3], commit_action: "publish" });
  });

  it("un brouillon introuvable se dit tel quel", async () => {
    stub({ refus: { "GET /my/projects/7/messages/new?board_id=72&draft_id=99": { status: 404, code: "not_found" } } });
    renderPage("/projets/7/messages/nouveau?tableau=72&brouillon=99");
    expect(await screen.findByText(/Ce brouillon est introuvable/)).toBeInTheDocument();
  });

  it("sans titre : rien ne part, le champ le dit et prend le focus", async () => {
    const appels = stub();
    renderPage("/projets/7/messages/nouveau");
    await screen.findByRole("textbox", { name: "Titre" });
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    const titre = screen.getByRole("textbox", { name: "Titre" });
    await waitFor(() => expect(titre).toHaveFocus());
    expect(titre).toHaveAttribute("aria-invalid", "true");
    expect(titre).toHaveAccessibleDescription("Donne un titre à ton message.");
    // L'erreur du champ est une alerte, redite à chaque tentative (clic ou Entrée).
    const alerte = screen.getByRole("alert");
    expect(alerte).toHaveTextContent("Donne un titre à ton message.");
    fireEvent.submit(titre.closest("form")!);
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(alerte));
    expect(screen.getByRole("alert")).toHaveTextContent("Donne un titre à ton message.");
    expect(titre).toHaveAccessibleDescription("Donne un titre à ton message.");
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });

  it("le titre de l'écran prend le focus à l'arrivée ; les choix de notification font 44 px", async () => {
    stub();
    renderPage("/projets/7/messages/nouveau");
    await screen.findByRole("textbox", { name: "Titre" });
    expect(screen.getByRole("heading", { level: 1, name: "Nouveau message" })).toHaveFocus();
    for (const nom of [/Les 2 personnes abonnées/, "Des personnes précises", "Ne prévenir personne"]) {
      expect(screen.getByRole("radio", { name: nom }).closest("label")).toHaveClass("min-h-11");
    }
  });

  it("une date passée, refusée par le serveur, se dit sur le champ", async () => {
    stub({ refus: { "POST /my/projects/7/messages": { status: 422, code: "publish_at_past" } } });
    renderPage("/projets/7/messages/nouveau");
    await screen.findByRole("textbox", { name: "Titre" });
    ecrire("<p>Hier</p>");
    const date = screen.getByLabelText("Date et heure de publication");
    fireEvent.change(date, { target: { value: "2020-01-01T09:00" } });
    fireEvent.click(screen.getByRole("button", { name: "Programmer la publication" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Cette date est déjà passée");
    await waitFor(() => expect(date).toHaveFocus());
    expect(date).toHaveAttribute("aria-invalid", "true");
  });

  it("enregistrer le brouillon : un corps est exigé, puis retour au tableau avec l'annonce", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/messages/nouveau");
    await screen.findByRole("textbox", { name: "Titre" });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer le brouillon" }));
    await attendreFocus("textbox", { name: "Message" });
    expect(screen.getByRole("textbox", { name: "Message" })).toHaveAccessibleDescription("Écris ton message avant de l'enregistrer.");

    ecrire("<p>Premier jet</p>");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer le brouillon" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/messages"));
    expect(appels.find((a) => a.method === "POST")?.body).toMatchObject({ commit_action: "draft", notify: "subscribers", notify_user_ids: [] });
    await waitFor(() => expect(statut()).toHaveTextContent("Brouillon enregistré."));
    await attendreFocus("heading", { level: 1 });
  });

  it("programmer : la date est exigée, puis l'heure est dite à l'arrivée", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/messages/nouveau");
    await screen.findByRole("textbox", { name: "Titre" });
    ecrire("<p>Demain</p>");
    fireEvent.click(screen.getByRole("button", { name: "Programmer la publication" }));
    const date = screen.getByLabelText("Date et heure de publication");
    await waitFor(() => expect(date).toHaveFocus());
    expect(date).toHaveAttribute("aria-invalid", "true");
    expect(date).toHaveAccessibleDescription(/Choisis une date et une heure/);
    expect(screen.getByRole("alert")).toHaveTextContent("Choisis une date et une heure pour programmer la publication.");

    fireEvent.change(date, { target: { value: "2026-12-04T09:00" } });
    fireEvent.click(screen.getByRole("button", { name: "Programmer la publication" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/messages"));
    expect(appels.find((a) => a.method === "POST")?.body).toMatchObject({ commit_action: "schedule", publish_at: "2026-12-04T09:00" });
    await waitFor(() => expect(statut()).toHaveTextContent("Publication programmée pour le 4 déc. 2026 à 09:00."));
  });

  it("« Nouvelles du mois » : le bandeau prévient ; un refus répété se redit", async () => {
    stub({ refus: { "POST /my/projects/7/messages": { status: 403, code: "category_reserved" } } });
    renderPage("/projets/7/messages/nouveau?tableau=72");
    await screen.findByRole("textbox", { name: "Titre" });
    const select = screen.getByRole("combobox", { name: "Catégorie" });
    fireEvent.change(select, { target: { value: "11" } });
    expect(screen.getByRole("note")).toHaveTextContent("Une nouvelle pour tous les membres");
    expect(select).toHaveAccessibleDescription(/affiché sur l'accueil de tous les membres/);

    // D'abord sans titre : l'erreur du champ, puis titre corrigé et refus du
    // serveur : seule l'alerte du serveur reste, le titre n'est plus redit.
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Donne un titre à ton message.");
    fireEvent.change(screen.getByRole("textbox", { name: "Titre" }), { target: { value: "Novembre" } });
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("La catégorie « Nouvelles du mois » est réservée aux admins du hub."));
    const alerte = screen.getByRole("alert");
    expect(screen.getAllByRole("alert")).toHaveLength(1);
    expect(screen.getByRole("textbox", { name: "Titre" })).not.toHaveAttribute("aria-invalid");
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(alerte));
    expect(screen.getByRole("textbox", { name: "Titre" })).toHaveValue("Novembre");
  });

  it("projet en lecture seule : pas de composeur", async () => {
    stub({ composeur: 403 });
    renderPage("/projets/7/messages/nouveau");
    await screen.findByRole("heading", { level: 1, name: "Écriture impossible" });
    expect(screen.getByText(/Tu lis ce projet sans pouvoir y écrire/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Publier" })).not.toBeInTheDocument();
  });
});

describe("Modifier un message", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("reprend titre, catégorie et corps, enregistre et revient au message", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/messages/101/modifier");
    await screen.findByRole("textbox", { name: "Titre" });
    expect(screen.getByRole("textbox", { name: "Titre" })).toHaveValue("Plantation samedi");
    expect(screen.getByRole("combobox", { name: "Catégorie" })).toHaveValue("10");
    expect(screen.getByRole("textbox", { name: "Message" }).innerHTML).toContain("On commence à 9 h.");

    fireEvent.change(screen.getByRole("textbox", { name: "Titre" }), { target: { value: "Plantation dimanche" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Catégorie" }), { target: { value: "" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/messages/101"));
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/my\/projects\/7\/messages\/101$/);
    expect(patch.body).toMatchObject({ title: "Plantation dimanche", category_id: null });
    expect(patch.body?.body).toContain("On commence à 9 h.");
    await waitFor(() => expect(statut()).toHaveTextContent("Message mis à jour."));
  });

  it("un message avec un fichier joint : le fichier se reprend, se retire, et l'enregistrement renvoie le texte sans lui", async () => {
    const message = structuredClone(MESSAGE);
    message.edit = {
      body_editable: true,
      body_source_html: `<p>Voici le plan.</p><action-text-attachment sgid="SG1" filename="plan.png" content-type="image/png" filesize="2048"></action-text-attachment>`,
      categories: COMPOSEUR.categories,
    };
    const appels = stub({ message });
    renderPage("/projets/7/messages/101/modifier");
    await screen.findByRole("textbox", { name: "Titre" });
    expect(screen.getByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Retirer le fichier plan.png" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const corps = appels.find((a) => a.method === "PATCH")?.body?.body as string;
    expect(corps).toContain("Voici le plan.");
    expect(corps).not.toContain("action-text-attachment");
  });

  it("le fichier gardé repart avec son sgid", async () => {
    const message = structuredClone(MESSAGE);
    message.edit = {
      body_editable: true,
      body_source_html: `<p>Texte</p><action-text-attachment sgid="SG1" filename="plan.png" content-type="image/png"></action-text-attachment>`,
      categories: COMPOSEUR.categories,
    };
    const appels = stub({ message });
    renderPage("/projets/7/messages/101/modifier");
    await screen.findByRole("textbox", { name: "Titre" });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    expect(appels.find((a) => a.method === "PATCH")?.body?.body).toContain(`sgid="SG1"`);
  });

  it("un contenu que l'éditeur ne sait pas garder reste hors de l'éditeur : seul le titre part", async () => {
    const message = structuredClone(MESSAGE);
    message.edit = { body_editable: false, body_source_html: null, categories: COMPOSEUR.categories };
    const appels = stub({ message });
    renderPage("/projets/7/messages/101/modifier");
    await screen.findByRole("textbox", { name: "Titre" });
    expect(screen.queryByRole("textbox", { name: "Message" })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Modifier le texte dans l'ancienne version" })).toHaveAttribute("href", "/messages/101/edit");
    // Le contour de focus est celui du design system (et non `window.focus` sérialisé).
    expect(screen.getByRole("link", { name: "Modifier le texte dans l'ancienne version" })).toHaveClass("focus-visible:outline-2");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    expect(appels.find((a) => a.method === "PATCH")?.body).not.toHaveProperty("body");
  });

  it("titre vidé : alerte redite à chaque tentative ; le titre de l'écran a le focus à l'arrivée", async () => {
    const appels = stub();
    renderPage("/projets/7/messages/101/modifier");
    const titre = await screen.findByRole("textbox", { name: "Titre" });
    expect(screen.getByRole("heading", { level: 1, name: "Modifier le message" })).toHaveFocus();
    fireEvent.change(titre, { target: { value: " " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Donne un titre à ton message.");
    await waitFor(() => expect(titre).toHaveFocus());
    expect(titre).toHaveAccessibleDescription("Donne un titre à ton message.");
    fireEvent.submit(titre.closest("form")!);
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(alerte));
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("sans droit de modifier : le dit, sans formulaire", async () => {
    stub({ message: { ...structuredClone(MESSAGE), edit: null } });
    renderPage("/projets/7/messages/101/modifier");
    await screen.findByText(/Seul·e l'auteur·rice du message/);
    expect(screen.queryByRole("button", { name: "Enregistrer" })).not.toBeInTheDocument();
  });
});

describe("Gestes sur un message", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("épingler puis désépingler, archiver puis restaurer, chacun annoncé", async () => {
    const appels = stub();
    renderPage("/projets/7/messages/101");
    await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    const gestes = screen.getByRole("list", { name: "Gestes sur le message" });
    expect(within(gestes).getByRole("link", { name: "Modifier" })).toHaveAttribute("href", "/projets/7/messages/101/modifier");

    fireEvent.click(within(gestes).getByRole("button", { name: "Épingler" }));
    await within(gestes).findByRole("button", { name: "Désépingler" });
    await waitFor(() => expect(statut()).toHaveTextContent("Message épinglé en tête du tableau."));
    expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/messages/101/pin"))).toBe(true);
    fireEvent.click(within(gestes).getByRole("button", { name: "Désépingler" }));
    await within(gestes).findByRole("button", { name: "Épingler" });
    await waitFor(() => expect(statut()).toHaveTextContent("Message désépinglé."));

    fireEvent.click(within(gestes).getByRole("button", { name: "Archiver" }));
    await within(gestes).findByRole("button", { name: "Restaurer" });
    expect(appels.find((a) => a.url.endsWith("/recordings/101/archive"))?.hub).toBe("3");
    await waitFor(() => expect(statut()).toHaveTextContent("Message archivé."));
    expect(screen.getByText("Archivé")).toBeInTheDocument();
    fireEvent.click(within(gestes).getByRole("button", { name: "Restaurer" }));
    await within(gestes).findByRole("button", { name: "Archiver" });
    await waitFor(() => expect(statut()).toHaveTextContent("Message restauré."));
  });

  it("dix épinglés : le plafond est dit", async () => {
    stub({ refus: { "POST /my/projects/7/messages/101/pin": { status: 422, code: "pin_cap" } } });
    renderPage("/projets/7/messages/101");
    await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    fireEvent.click(screen.getByRole("button", { name: "Épingler" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Dix messages épinglés au maximum par tableau : désépingle d'abord.");
  });

  it("corbeille : confirmer, puis retour au tableau avec l'annonce ; Annuler rend le focus", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/messages/101");
    await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    const declencheur = screen.getByRole("button", { name: "Mettre à la corbeille" });
    fireEvent.click(declencheur);
    const groupe = screen.getByRole("group", { name: "Mettre ce message à la corbeille ?" });
    expect(groupe).toHaveTextContent("Mettre ce message à la corbeille ?");
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(declencheur).toHaveFocus());
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);

    fireEvent.click(declencheur);
    fireEvent.click(within(screen.getByRole("group", { name: "Mettre ce message à la corbeille ?" })).getByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/messages"));
    expect(appels.find((a) => a.method === "DELETE")).toMatchObject({ hub: "3" });
    await waitFor(() => expect(statut()).toHaveTextContent("Message mis à la corbeille."));
  });

  it("lecteur : aucun geste", async () => {
    const message = structuredClone(MESSAGE);
    message.projet.writable = false;
    message.edit = null;
    stub({ message });
    renderPage("/projets/7/messages/101");
    await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(screen.queryByRole("list", { name: "Gestes sur le message" })).not.toBeInTheDocument();
  });
});

describe("La note vocale du message", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("nouveau message : enregistrer, réécouter, publier avec la note ; un brouillon ne la garde pas", async () => {
    simulerMicro();
    const appels = stub();
    const router = renderPage("/projets/7/messages/nouveau");
    await screen.findByRole("textbox", { name: "Titre" });
    fireEvent.change(screen.getByRole("textbox", { name: "Titre" }), { target: { value: "Parlé" } });
    ecrire("<p>Écoute la note.</p>");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    // Pendant l'enregistrement, le focus est sur « Arrêter » ; publier attend.
    await screen.findByRole("button", { name: "Arrêter l'enregistrement" });
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    expect(await screen.findByText("Arrête d'abord l'enregistrement.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Arrêter l'enregistrement" }));
    const lecteur = await screen.findByLabelText("Ta note vocale");
    expect(lecteur.tagName).toBe("AUDIO");
    await screen.findByRole("button", { name: "Retirer la note" });
    expect(document.activeElement).not.toBe(document.body);
    // Un brouillon ne garde pas la note : on le dit, rien ne part.
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer le brouillon" }));
    expect(await screen.findByText("Une note vocale ne se garde pas dans un brouillon : publie le message, ou retire la note.")).toBeInTheDocument();
    expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/messages"))).toBe(false);

    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/messages/101"));
    const post = appels.find((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/messages"))!;
    expect(post.body).toMatchObject({ title: "Parlé", voice_note: "signe-voice-note.webm" });
  });

  it.each([
    ["invalid_voice_note", undefined, "Cette note vocale n'est pas un son que l'on sait lire. Enregistre-la de nouveau."],
    ["voice_note_too_large", undefined, "Cette note vocale est trop longue (25 Mo au plus). Enregistre-en une plus courte."],
    ["invalid_signed_id", "voice_note", "Cette note vocale n'est pas arrivée en entier. Enregistre-la de nouveau."],
  ])("un refus %s sur la note : dit sur le champ de la note, qui prend le focus, pas dans l'alerte du formulaire", async (code, field, phrase) => {
    simulerMicro();
    const appels = stub({ refus: { "POST /my/projects/7/messages": { status: 422, code, field: field ?? "voice_note" } } });
    renderPage("/projets/7/messages/nouveau");
    await screen.findByRole("textbox", { name: "Titre" });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    fireEvent.click(await screen.findByRole("button", { name: "Arrêter l'enregistrement" }));
    await screen.findByLabelText("Ta note vocale");
    fireEvent.change(screen.getByRole("textbox", { name: "Titre" }), { target: { value: "Parlé" } });
    ecrire("<p>Écoute.</p>");
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    const note = within(screen.getByRole("region", { name: "Note vocale" }));
    const alerte = await note.findByRole("alert");
    expect(alerte).toHaveTextContent(phrase);
    expect(alerte).toHaveFocus();
    expect(screen.getByRole("region", { name: "Note vocale" })).toHaveAccessibleDescription(phrase);
    expect(screen.queryByText("Le message n'a pas pu être publié. Ton texte est gardé.")).not.toBeInTheDocument();
    expect(appels.filter((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/messages"))).toHaveLength(1);
  });

  it("un invalid_signed_id sur le corps (pas sur la note) garde sa phrase de fichier joint", () => {
    const e = new ApiError(422, "invalid_signed_id", { error: { code: "invalid_signed_id", field: "body" } });
    expect(refusDeLaNote(e)).toBe(false);
    expect(refusServeur(e, "défaut", "message")).toBe("Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.");
    const brouillon = new ApiError(422, "voice_note_publish_only", { error: { code: "voice_note_publish_only", field: "voice_note" } });
    expect(refusDeLaNote(brouillon)).toBe(true);
    expect(refusServeur(brouillon, "défaut", "document")).toBe("Une note vocale ne se garde pas dans un brouillon : publie le document, ou retire la note.");
  });

  it("un upload_incomplete sur la note va au champ de la note, sur le corps à la phrase de fichier joint", () => {
    const note = new ApiError(422, "upload_incomplete", { error: { code: "upload_incomplete", field: "voice_note" } });
    expect(refusDeLaNote(note)).toBe(true);
    expect(refusServeur(note, "défaut", "message")).toBe("Cette note vocale n'est pas arrivée en entier. Enregistre-la de nouveau.");
    const corps = new ApiError(422, "upload_incomplete", { error: { code: "upload_incomplete", field: "body" } });
    expect(refusDeLaNote(corps)).toBe(false);
    expect(refusServeur(corps, "défaut", "message")).toBe("Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.");
  });

  it("nouveau message : retirer la note la jette, et le micro revient", async () => {
    simulerMicro();
    const appels = stub();
    renderPage("/projets/7/messages/nouveau");
    await screen.findByRole("textbox", { name: "Titre" });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    fireEvent.click(await screen.findByRole("button", { name: "Arrêter l'enregistrement" }));
    await screen.findByLabelText("Ta note vocale");
    fireEvent.click(screen.getByRole("button", { name: "Retirer la note" }));
    await screen.findByRole("button", { name: "Enregistrer une note vocale" });
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
    fireEvent.change(screen.getByRole("textbox", { name: "Titre" }), { target: { value: "Sans son" } });
    ecrire("<p>Texte seul.</p>");
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/messages"))).toBe(true));
    expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/messages"))?.body).not.toHaveProperty("voice_note");
  });

  it("corriger : la note actuelle se réécoute, se remplace par une nouvelle, ou se retire (annulable)", async () => {
    simulerMicro();
    const message = structuredClone(MESSAGE);
    message.message.note_vocale = { url: "https://app.exemple.org/rails/active_storage/blobs/note.webm", type: "audio/webm", taille: 4096 };
    const appels = stub({ message });
    renderPage("/projets/7/messages/101/modifier");
    await screen.findByRole("textbox", { name: "Titre" });
    expect(screen.getByLabelText("Note vocale", { selector: "audio" }).tagName).toBe("AUDIO");
    // Retirer, changer d'avis, retirer.
    fireEvent.click(screen.getByRole("button", { name: "Retirer la note actuelle" }));
    expect(screen.getByText("La note actuelle sera retirée à l'enregistrement.")).toBeInTheDocument();
    await waitFor(() => expect(screen.getByRole("button", { name: "Garder la note" })).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Garder la note" }));
    expect(screen.getByLabelText("Note vocale", { selector: "audio" })).toBeInTheDocument();
    await waitFor(() => expect(screen.getByRole("button", { name: "Retirer la note actuelle" })).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Retirer la note actuelle" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Garder la note" })).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const retrait = appels.find((a) => a.method === "PATCH")!;
    expect(retrait.body).toMatchObject({ remove_voice_note: true });
    expect(retrait.body).not.toHaveProperty("voice_note");
  });

  it("corriger : une nouvelle note remplace l'ancienne et part avec son signed_id", async () => {
    simulerMicro();
    const message = structuredClone(MESSAGE);
    message.message.note_vocale = { url: "https://app.exemple.org/rails/active_storage/blobs/note.webm", type: "audio/webm", taille: 4096 };
    const appels = stub({ message });
    renderPage("/projets/7/messages/101/modifier");
    await screen.findByRole("textbox", { name: "Titre" });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer une nouvelle note vocale" }));
    fireEvent.click(await screen.findByRole("button", { name: "Arrêter l'enregistrement" }));
    await screen.findByLabelText("Ta note vocale");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    expect(appels.find((a) => a.method === "PATCH")?.body).toMatchObject({ voice_note: "signe-voice-note.webm" });
  });
});
