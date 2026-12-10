import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ComposeurDocument, DocumentDuProjet } from "../../api/projectDocument";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { attendreFocus } from "../../test/attentes";
import { simulerMicro } from "../../test/noteVocale";

// L'envoi direct (MD5, PUT XHR) a ses propres tests : ici, la note vocale rend un signed_id.
vi.mock("../../api/envoiDirect", async (original) => ({
  ...(await original<typeof import("../../api/envoiDirect")>()),
  envoyerFichier: vi.fn(async (file: File) => `signe-${file.name}`),
}));

// La page d'un document, son composeur et sa modification. Chaque vue s'ouvre
// par son URL ; les gestes passent dans le hub du projet (3), jamais le mien (1).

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

const COMPOSEUR: ComposeurDocument = {
  project: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3 },
  vault: { id: 101, title: "Plans" },
  subscribers: [JULIE, TOM],
  people: [JULIE, TOM],
};

const DOCUMENT: DocumentDuProjet = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true },
  dossier: { id: 101, title: "Plans" },
  document: {
    id: 301,
    title: "Plan de plantation",
    status: "active",
    auteur: { id: 2, name: "Julie Exemple" },
    created_at: "2026-11-20T10:00:00Z",
    body_html: "<p>Les fruitiers au nord.</p>",
    note_vocale: null,
  },
  versions: [{ id: 401, auteur: { id: 2, name: "Julie Exemple" }, created_at: "2026-11-18T09:00:00Z", body_html: "<p>Premier jet du plan.</p>" }],
  commentaires: [],
  commentaires_clos: false,
  boosts: [],
  abonnes: [JULIE],
  abonne: false,
  edit: { body_editable: true, body_source_html: "<p>Les fruitiers au nord.</p>" },
};

type Appel = { url: string; method: string; body?: Record<string, unknown>; hub?: string };
type Options = { composeur?: ComposeurDocument | number; document?: DocumentDuProjet; refus?: Record<string, { status: number; code: string }> };

function stub({ composeur = COMPOSEUR, document: doc = DOCUMENT, refus = {} }: Options = {}) {
  const appels: Appel[] = [];
  const etat = structuredClone(doc);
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
      if (r) return json({ error: { code: r.code } }, r.status);
      if (url.endsWith("/read")) return vide();
      if (url.endsWith("/subscription")) {
        etat.abonne = method === "POST";
        return vide();
      }
      if (url.includes("/documents/new"))
        return typeof composeur === "number" ? json({ error: { code: "read_only_project" } }, composeur) : json({ document_composer: composeur });
      if (method === "POST" && url.endsWith("/my/projects/7/documents")) {
        const corps = JSON.parse(init.body as string);
        return corps.commit_action === "publish" ? json({ document: { id: 301 } }, 201) : json({ draft: { id: 9, publish_at: null } }, 201);
      }
      if (method === "PATCH") {
        const corps = JSON.parse(init.body as string);
        etat.document.title = corps.title;
        return json({ project_document: etat });
      }
      if (url.endsWith("/archive") || url.endsWith("/restore")) {
        etat.document.status = url.endsWith("/archive") ? "archived" : "active";
        return json({ id: 301 });
      }
      if (method === "DELETE") return json({ id: 301 });
      if (url.includes("/my/projects/7/documents/301")) return json({ project_document: structuredClone(etat) });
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
  const champ = screen.getByRole("textbox", { name: "Document" });
  champ.innerHTML = html;
  fireEvent.input(champ);
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("La page d'un document", () => {
  it("montre le document, son dossier, son historique, et le marque lu dans le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/document/301");
    await screen.findByRole("heading", { level: 1, name: "Plan de plantation" });
    expect(screen.getByRole("link", { name: /Plans/ })).toHaveAttribute("href", "/projets/7/documents/101");
    expect(screen.getByText("Les fruitiers au nord.")).toBeInTheDocument();
    const historique = screen.getByRole("region", { name: "Historique (1)" });
    expect(within(historique).getByText(/Version de/)).toHaveTextContent("Julie Exemple");
    expect(within(historique).getByText("Premier jet du plan.")).toBeInTheDocument();
    // La note vocale se pose depuis le fil (FilDuRecording) : plus de lien « ancienne version » qui bouclerait.
    expect(screen.queryByRole("link", { name: /enregistrer une note vocale sur ce document/ })).toBeNull();
    expect(screen.queryByLabelText("Note vocale")).toBeNull();
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/recordings/301/read"))).toMatchObject({ method: "POST", hub: "3" }));
  });

  it("à l'impression : le fil d'Ariane et les gestes du document ne sortent pas", async () => {
    stub();
    renderPage("/projets/7/documents/document/301");
    await screen.findByRole("heading", { level: 1, name: "Plan de plantation" });
    expect(screen.getByRole("navigation", { name: "Fil d'Ariane" })).toHaveClass("print:hidden");
    expect(screen.getByRole("list", { name: "Gestes sur le document" })).toHaveClass("print:hidden");
  });

  it("un document à note vocale : la note se lit dans un lecteur audio", async () => {
    const vocal = structuredClone(DOCUMENT);
    vocal.document.note_vocale = { url: "/rails/active_storage/blobs/note.webm", type: "audio/webm", taille: 2048 };
    stub({ document: vocal });
    renderPage("/projets/7/documents/document/301");
    await screen.findByRole("heading", { level: 1, name: "Plan de plantation" });
    expect(screen.getByLabelText("Note vocale", { selector: "audio" })).toHaveAttribute("src", "/rails/active_storage/blobs/note.webm");
  });

  it("suivre le document : bouton nommé pour un document, annoncé, dans le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/document/301");
    const suivre = await screen.findByRole("button", { name: "Suivre ce document" });
    expect(suivre).toHaveAttribute("aria-pressed", "false");
    fireEvent.click(suivre);
    await waitFor(() => expect(statut()).toHaveTextContent("Tu suis ce document."));
    expect(appels.find((a) => a.url.endsWith("/recordings/301/subscription"))).toMatchObject({ method: "POST", hub: "3" });
  });

  it("ouvert par un lien, sans annonce : le titre du document prend le focus", async () => {
    stub();
    renderPage("/projets/7/documents/document/301");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Plan de plantation" });
    await waitFor(() => expect(h1).toHaveFocus());
  });

  it("commentaire vide : rien ne part, l'alerte se redit à chaque tentative et le champ prend le focus", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/document/301");
    await screen.findByRole("heading", { level: 1, name: "Plan de plantation" });
    const champ = screen.getByRole("textbox", { name: "Ajouter un commentaire" });
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Écris ton commentaire ou enregistre une note vocale avant de le publier.");
    await waitFor(() => expect(champ).toHaveFocus());
    expect(champ).toHaveAttribute("aria-invalid", "true");
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(alerte));
    expect(screen.getByRole("alert")).toHaveTextContent("Écris ton commentaire ou enregistre une note vocale avant de le publier.");
    expect(appels.some((a) => a.url.endsWith("/comments"))).toBe(false);
  });

  it("archiver puis restaurer, annoncés, dans le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/document/301");
    await screen.findByRole("heading", { level: 1, name: "Plan de plantation" });
    const gestes = screen.getByRole("list", { name: "Gestes sur le document" });
    expect(within(gestes).getByRole("link", { name: "Modifier" })).toHaveAttribute("href", "/projets/7/documents/document/301/modifier");
    fireEvent.click(within(gestes).getByRole("button", { name: "Archiver" }));
    await within(gestes).findByRole("button", { name: "Restaurer" });
    expect(appels.find((a) => a.url.endsWith("/recordings/301/archive"))?.hub).toBe("3");
    await waitFor(() => expect(statut()).toHaveTextContent("Document archivé."));
    expect(screen.getByText("Archivé")).toBeInTheDocument();
    fireEvent.click(within(gestes).getByRole("button", { name: "Restaurer" }));
    await within(gestes).findByRole("button", { name: "Archiver" });
    await waitFor(() => expect(statut()).toHaveTextContent("Document restauré."));
  });

  it("corbeille : la question nomme le groupe ; Annuler rend le focus ; confirmer revient au dossier", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/documents/document/301");
    await screen.findByRole("heading", { level: 1, name: "Plan de plantation" });
    const declencheur = screen.getByRole("button", { name: "Mettre à la corbeille" });
    fireEvent.click(declencheur);
    const groupe = screen.getByRole("group", { name: "Mettre ce document à la corbeille ?" });
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(declencheur).toHaveFocus());
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);

    fireEvent.click(declencheur);
    fireEvent.click(within(screen.getByRole("group", { name: "Mettre ce document à la corbeille ?" })).getByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/documents/101"));
    expect(appels.find((a) => a.method === "DELETE")).toMatchObject({ hub: "3" });
    expect(router.state.location.state).toMatchObject({ annonce: "Document mis à la corbeille." });
  });

  it("un refus d'archiver est dit, en alerte", async () => {
    stub({ refus: { "POST /recordings/301/archive": { status: 500, code: "internal" } } });
    renderPage("/projets/7/documents/document/301");
    await screen.findByRole("heading", { level: 1, name: "Plan de plantation" });
    fireEvent.click(screen.getByRole("button", { name: "Archiver" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Le document n'a pas pu être archivé.");
  });

  it("lecteur : tout se lit, aucun geste", async () => {
    const doc = structuredClone(DOCUMENT);
    doc.projet.writable = false;
    doc.edit = null;
    stub({ document: doc });
    renderPage("/projets/7/documents/document/301");
    await screen.findByRole("heading", { level: 1, name: "Plan de plantation" });
    expect(screen.queryByRole("list", { name: "Gestes sur le document" })).not.toBeInTheDocument();
    expect(screen.getByRole("region", { name: "Historique (1)" })).toBeInTheDocument();
  });

  it("404 : introuvable, avec la v1 en recours", async () => {
    stub();
    renderPage("/projets/7/documents/document/999");
    await screen.findByRole("heading", { level: 1, name: "Document introuvable" });
    expect(screen.getByRole("link", { name: "Voir les documents du projet" })).toHaveAttribute("href", "/projets/7/documents");
    expect(screen.getByRole("link", { name: "Ouvrir dans l'ancienne version" })).toHaveAttribute("href", "/ouvrir/recording/999");
  });
});

describe("Nouveau document", () => {
  it("publie dans le dossier choisi, prévient des personnes précises, puis ouvre le document et l'annonce", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/documents/nouveau?dossier=101");
    await screen.findByRole("textbox", { name: "Titre" });
    expect(screen.getByRole("heading", { level: 1, name: "Nouveau document" })).toHaveFocus();
    expect(screen.getByRole("link", { name: /Plans/ })).toHaveAttribute("href", "/projets/7/documents/101");
    expect(appels.find((a) => a.url.includes("/documents/new"))?.url).toMatch(/\/my\/projects\/7\/documents\/new\?vault_id=101$/);

    fireEvent.change(screen.getByRole("textbox", { name: "Titre" }), { target: { value: " Plan de plantation " } });
    ecrire("<p>Les fruitiers <strong>au nord</strong>.</p>");
    fireEvent.click(screen.getByRole("radio", { name: "Des personnes précises" }));
    fireEvent.change(screen.getByRole("searchbox", { name: /Ajouter quelqu'un/ }), { target: { value: "tom" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter Tom Exemple" }));
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));

    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/documents/document/301"));
    const envoi = appels.find((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/documents"))!;
    expect(envoi.body).toMatchObject({ vault_id: 101, title: "Plan de plantation", notify: "selected", notify_user_ids: [3], commit_action: "publish" });
    expect(envoi.body?.body).toContain("<strong>au nord</strong>");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Plan de plantation" });
    await waitFor(() => expect(h1).toHaveFocus());
    await waitFor(() => expect(statut()).toHaveTextContent("Document publié."));
  });

  it("sans titre : alerte redite à chaque tentative ; corrigé, un refus du serveur ne la redit pas", async () => {
    const appels = stub({ refus: { "POST /my/projects/7/documents": { status: 403, code: "read_only_project" } } });
    renderPage("/projets/7/documents/nouveau");
    const titre = await screen.findByRole("textbox", { name: "Titre" });
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() => expect(titre).toHaveFocus());
    expect(titre).toHaveAttribute("aria-invalid", "true");
    expect(titre).toHaveAccessibleDescription("Donne un titre à ton document.");
    const alerte = screen.getByRole("alert");
    fireEvent.submit(titre.closest("form")!);
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(alerte));
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(titre, { target: { value: "Plan" } });
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire."));
    expect(screen.getAllByRole("alert")).toHaveLength(1);
    expect(titre).not.toHaveAttribute("aria-invalid");
  });

  it("brouillon : un corps est exigé, puis retour au dossier avec l'annonce", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/documents/nouveau?dossier=101");
    await screen.findByRole("textbox", { name: "Titre" });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer le brouillon" }));
    await attendreFocus("textbox", { name: "Document" });
    expect(screen.getByRole("textbox", { name: "Document" })).toHaveAccessibleDescription("Écris ton document avant de l'enregistrer.");

    ecrire("<p>Premier jet</p>");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer le brouillon" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/documents/101"));
    expect(appels.find((a) => a.method === "POST")?.body).toMatchObject({ vault_id: 101, commit_action: "draft", notify: "subscribers" });
    expect(router.state.location.state).toMatchObject({ annonce: "Brouillon enregistré." });
  });

  it("programmer : la date est exigée ; une date passée se dit sur le champ", async () => {
    const appels = stub({ refus: { "POST /my/projects/7/documents": { status: 422, code: "publish_at_past" } } });
    renderPage("/projets/7/documents/nouveau");
    await screen.findByRole("textbox", { name: "Titre" });
    ecrire("<p>Demain</p>");
    fireEvent.click(screen.getByRole("button", { name: "Programmer la publication" }));
    const date = screen.getByLabelText("Date et heure de publication");
    await waitFor(() => expect(date).toHaveFocus());
    expect(screen.getByRole("alert")).toHaveTextContent("Choisis une date et une heure pour programmer la publication.");
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(date, { target: { value: "2020-01-01T09:00" } });
    fireEvent.click(screen.getByRole("button", { name: "Programmer la publication" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Cette date est déjà passée"));
    expect(date).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByText(/Le document reste un brouillon/)).toBeInTheDocument();
  });

  it("« prévenir » : les trois choix à 44 px, la phrase des abonnés dit 0, 1 ou N personnes, abonnés par défaut", async () => {
    // Le bloc de la v1 (`shared/_notify_chooser`, ISC-148) : jamais « 0 personne », jamais « la seule » au pluriel.
    const cas: [ComposeurDocument["subscribers"], RegExp][] = [
      [[], /Personne d'autre ne suit ce projet/],
      [[JULIE], /La seule autre personne abonnée à ce projet/],
      [[JULIE, TOM], /Les 2 personnes abonnées à ce projet/],
    ];
    for (const [abonnes, phrase] of cas) {
      stub({ composeur: { ...COMPOSEUR, subscribers: abonnes } });
      renderPage("/projets/7/documents/nouveau");
      await screen.findByRole("textbox", { name: "Titre" });
      expect(screen.getByRole("radio", { name: phrase })).toBeChecked();
      for (const nom of [phrase, "Des personnes précises", "Ne prévenir personne"]) {
        expect(screen.getByRole("radio", { name: nom }).closest("label")).toHaveClass("min-h-11");
      }
      expect(screen.queryByText(/\b0 personne/)).toBeNull();
      cleanup();
      vi.unstubAllGlobals();
    }
  });

  it("projet en lecture seule : pas de composeur", async () => {
    stub({ composeur: 403 });
    renderPage("/projets/7/documents/nouveau");
    await screen.findByRole("heading", { level: 1, name: "Écriture impossible" });
    expect(screen.getByText(/tu ne peux pas y publier de document/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Publier" })).not.toBeInTheDocument();
  });
});

describe("Modifier un document", () => {
  it("reprend titre et corps, enregistre et revient au document avec l'annonce", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/documents/document/301/modifier");
    const titre = await screen.findByRole("textbox", { name: "Titre" });
    expect(screen.getByRole("heading", { level: 1, name: "Modifier le document" })).toHaveFocus();
    expect(titre).toHaveValue("Plan de plantation");
    expect(screen.getByRole("textbox", { name: "Document" }).innerHTML).toContain("Les fruitiers au nord.");
    fireEvent.change(titre, { target: { value: "Plan corrigé" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/documents/document/301"));
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/my\/projects\/7\/documents\/301$/);
    expect(patch.body).toMatchObject({ title: "Plan corrigé" });
    expect(patch.body?.body).toContain("Les fruitiers au nord.");
    await waitFor(() => expect(statut()).toHaveTextContent("Document mis à jour."));
  });

  it("un corps avec pièces jointes reste hors de l'éditeur : seul le titre part", async () => {
    const doc = structuredClone(DOCUMENT);
    doc.edit = { body_editable: false, body_source_html: null };
    const appels = stub({ document: doc });
    renderPage("/projets/7/documents/document/301/modifier");
    await screen.findByRole("textbox", { name: "Titre" });
    expect(screen.queryByRole("textbox", { name: "Document" })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Modifier le texte dans l'ancienne version" })).toHaveAttribute("href", "/documents/301/edit");
    // Le contour de focus est celui du design system (et non `window.focus` sérialisé).
    expect(screen.getByRole("link", { name: "Modifier le texte dans l'ancienne version" })).toHaveClass("focus-visible:outline-2");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    expect(appels.find((a) => a.method === "PATCH")?.body).not.toHaveProperty("body");
  });

  it("titre vidé : rien ne part, l'alerte se redit", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/document/301/modifier");
    const titre = await screen.findByRole("textbox", { name: "Titre" });
    fireEvent.change(titre, { target: { value: " " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Donne un titre à ton document.");
    fireEvent.submit(titre.closest("form")!);
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(alerte));
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("lecteur : le dit, sans formulaire", async () => {
    const doc = structuredClone(DOCUMENT);
    doc.projet.writable = false;
    doc.edit = null;
    stub({ document: doc });
    renderPage("/projets/7/documents/document/301/modifier");
    await screen.findByText(/Tu lis ce projet sans pouvoir y écrire/);
    expect(screen.queryByRole("button", { name: "Enregistrer" })).not.toBeInTheDocument();
  });
});

describe("La note vocale du document", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("nouveau document : la note s'enregistre, se réécoute et part avec « Publier » ; pas dans un brouillon", async () => {
    simulerMicro();
    const appels = stub();
    const router = renderPage("/projets/7/documents/nouveau?dossier=101");
    await screen.findByRole("textbox", { name: "Titre" });
    fireEvent.change(screen.getByRole("textbox", { name: "Titre" }), { target: { value: "Consigne parlée" } });
    ecrire("<p>À écouter.</p>");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer une note vocale" }));
    fireEvent.click(await screen.findByRole("button", { name: "Arrêter l'enregistrement" }));
    await screen.findByLabelText("Ta note vocale");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer le brouillon" }));
    expect(await screen.findByText("Une note vocale ne se garde pas dans un brouillon : publie le document, ou retire la note.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Publier" }));
    await waitFor(() => expect(router.state.location.pathname).toMatch(/^\/projets\/7\/documents\/document\//));
    const post = appels.find((a) => a.method === "POST" && a.url.endsWith("/my/projects/7/documents"))!;
    expect(post.body).toMatchObject({ title: "Consigne parlée", voice_note: "signe-voice-note.webm" });
  });

  it("corriger : la note actuelle se réécoute et se retire ; la demande part avec remove_voice_note", async () => {
    simulerMicro();
    const doc = structuredClone(DOCUMENT);
    doc.document.note_vocale = { url: "https://app.exemple.org/rails/active_storage/blobs/note.webm", type: "audio/webm", taille: 4096 };
    const appels = stub({ document: doc });
    renderPage("/projets/7/documents/document/301/modifier");
    await screen.findByRole("textbox", { name: "Titre" });
    expect(screen.getByLabelText("Note vocale", { selector: "audio" }).tagName).toBe("AUDIO");
    fireEvent.click(screen.getByRole("button", { name: "Retirer la note actuelle" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    expect(appels.find((a) => a.method === "PATCH")?.body).toMatchObject({ remove_voice_note: true });
  });
});
