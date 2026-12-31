import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { projectHomeKey, type ProjectHome, type HomeTool } from "../../api/projectHome";
import { textInHtml, type ProjectMessage } from "../../api/projectMessage";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 3, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};

const JULIE = { id: 2, name: "Julie Exemple" };

const DATA: ProjectMessage = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true },
  tableau: { id: 72, title: "Tableau de messages", premier: true },
  message: {
    id: 101, title: "Plantation samedi", status: "active", category: { id: 10, label: "📢 Annonce" }, author: JULIE,
    created_at: "2026-11-20T10:00:00Z",
    body_html: '<div class="trix-content"><p>On commence à 9 h. <a href="https://exemple.org/plan">Le plan</a></p></div>',
    pinned: false, voice_note: null,
  },
  commentaires: [
    { id: 201, author: JULIE, created_at: "2026-11-21T08:30:00Z", body_html: "<p>J'apporte les <strong>bêches</strong>.</p>", nature: "internal", voice_note: null },
    { id: 202, author: JULIE, created_at: "2026-11-21T08:40:00Z", body_html: null, nature: "internal", voice_note: { url: "/rails/active_storage/blobs/note.webm", type: "audio/webm", taille: 2048 } },
  ],
  boosts: [{ id: 5, content: "👏", author: JULIE }],
  subscribers: [JULIE],
  abonne: false,
  edit: null,
};

type Call = { url: string; method: string; body?: string; hub?: string };

type Options = {
  writingRefusal?: { status: number; code: string } | null;
  // Ce que le serveur sait après le refus (projet passé en lecture seule…).
  afterRefusal?: (state: ProjectMessage) => void;
};

function stub(departure: ProjectMessage | number = DATA, { writingRefusal = null, afterRefusal }: Options = {}) {
  const check = { getFailed: false };
  const calls: Call[] = [];
  const state = typeof departure === "number" ? null : structuredClone(departure);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      calls.push({ url, method, body: init.body as string | undefined, hub: headers["X-Hub-Id"] });
      const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (method !== "GET" && writingRefusal) {
        if (state && afterRefusal) afterRefusal(state);
        return json({ error: { code: writingRefusal.code } }, writingRefusal.status);
      }
      if (method === "GET" && check.getFailed && url.includes("/my/projects/")) return json({ error: { code: "boom" } }, 500);
      if (url.endsWith("/comments") && state) {
        const text = JSON.parse(init.body as string).body as string;
        state.commentaires.push({ id: 300 + state.commentaires.length, author: { id: 1, name: "Léa Martin" }, created_at: "2026-11-22T09:00:00Z", body_html: text, nature: "internal", voice_note: null });
        return json({ id: 300 }, 201);
      }
      if (url.endsWith("/subscription") && state) {
        state.abonne = method === "POST";
        state.subscribers = state.abonne ? [JULIE, { id: 1, name: "Léa Martin" }] : [JULIE];
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (typeof departure === "number") return json({ error: { code: "not_found" } }, departure);
      return json({ project_message: structuredClone(state) });
    }),
  );
  return Object.assign(calls, { controle: check });
}

function renderPage(entry: string, client = makeQueryClient()) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={client}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const statusValue = () => document.querySelector('p.sr-only[role="status"]');

function set(field: HTMLElement, html: string) {
  field.innerHTML = html;
  fireEvent.input(field);
}

describe("Page d'un message", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("montre le message, ses commentaires et abonnés, et le marque lu dans le hub du projet", async () => {
    const calls = stub();
    renderPage("/projects/7/messages/101");
    const title = await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(calls.some((a) => a.url.endsWith("/api/v1/my/projects/7/messages/101"))).toBe(true);
    // Ouvert par un lien, sans annonce : le titre prend quand même le focus.
    await waitFor(() => expect(title).toHaveFocus());
    const article = title.closest("article")!;
    expect(within(article).getByText("📢 Annonce")).toBeInTheDocument();
    expect(within(title.nextElementSibling as HTMLElement).getByText("Julie Exemple")).toBeInTheDocument();
    expect(within(article).getByText("20 nov. 2026 à 11:00")).toBeInTheDocument();
    expect(within(article).getByRole("link", { name: "Le plan" })).toHaveAttribute("href", "https://exemple.org/plan");
    expect(within(article).getByText("1 personne sera prévenue quand quelqu'un commentera.")).toBeInTheDocument();
    expect(within(article).getByRole("button", { name: "Suivre ce message" })).toHaveAttribute("aria-pressed", "false");

    expect(screen.getByRole("link", { name: /Tableau de messages/ })).toHaveAttribute("href", "/projects/7/messages");
    // La note vocale se pose depuis le fil (FilDuRecording) : plus de lien « ancienne version » qui bouclerait.
    expect(screen.queryByRole("link", { name: /enregistrer une note vocale sur ce message/ })).toBeNull();

    const thread = screen.getByRole("region", { name: "Commentaires" });
    expect(within(thread).getByText("bêches").tagName).toBe("STRONG");
    expect(within(thread).getByText("21 nov. 2026 à 09:30")).toBeInTheDocument();

    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/recordings/101/read") && a.method === "POST" && a.hub === "3")).toBe(true));
  });

  it("l'accueil du projet déjà lu perd la pastille « nouveau » du message ouvert, sans attendre de se relire", async () => {
    const calls = stub();
    const client = makeQueryClient();
    const row = (id: number, read: boolean) => ({ id, title: `Message ${id}`, read });
    const tool = (id: number, kind: string, preview: HomeTool["apercu"]): HomeTool =>
      ({ id, kind, name: kind, description: null, racine: id, url: null, apercu: preview });
    const home = {
      outils: [tool(72, "message_board", [row(101, false), row(102, false)]), tool(73, "todoset", [row(101, false)])],
    } as unknown as ProjectHome;
    client.setQueryData(projectHomeKey(7), home);

    renderPage("/projects/7/messages/101", client);
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/recordings/101/read") && a.method === "POST")).toBe(true));
    await waitFor(() => expect(client.getQueryData<ProjectHome>(projectHomeKey(7))?.outils[0]?.apercu[0]?.read).toBe(true));
    const after = client.getQueryData<ProjectHome>(projectHomeKey(7))!;
    // Only the opened message, only in a Messages card; the home is due for a re-read.
    expect(after.outils[0]!.apercu[1]!.read).toBe(false);
    expect(after.outils[1]!.apercu[0]!.read).toBe(false);
    expect(client.getQueryState(projectHomeKey(7))?.isInvalidated).toBe(true);
  });

  it("commenter : le HTML de l'éditeur part tel quel, hub du projet, le commentaire publié prend le focus", async () => {
    const calls = stub();
    renderPage("/projects/7/messages/101");
    const field = await screen.findByLabelText("Ajouter un commentaire");
    expect(field).toHaveAttribute("contenteditable", "true");
    expect(screen.getByRole("toolbar", { name: "Mise en forme" })).toBeInTheDocument();
    set(field, "<p>Je viens <strong>aussi</strong>, @julie.</p><script>alert(1)</script>");
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));

    await waitFor(() => expect(statusValue()).toHaveTextContent("Commentaire publié."));
    const sending = calls.find((a) => a.url.endsWith("/recordings/101/comments"))!;
    expect(sending.method).toBe("POST");
    expect(sending.hub).toBe("3");
    expect(JSON.parse(sending.body!).body).toBe("<p>Je viens <strong>aussi</strong>, @julie.</p>");
    const thread = screen.getByRole("region", { name: "Commentaires" });
    await waitFor(() => expect(within(thread).getAllByRole("listitem")).toHaveLength(3));
    await waitFor(() => expect(document.activeElement).toBe(within(thread).getAllByRole("listitem")[2]));
    expect(field.textContent).toBe("");
  });

  it("un refus garde le texte et le dit", async () => {
    stub(DATA, { writingRefusal: { status: 403, code: "read_only_project" } });
    renderPage("/projects/7/messages/101");
    const field = await screen.findByLabelText("Ajouter un commentaire");
    set(field, "<p>Bonjour</p>");
    const button = screen.getByRole("button", { name: "Commenter" });
    button.focus();
    fireEvent.click(button);
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    expect(field).toHaveTextContent("Bonjour");
    expect(document.activeElement).toBe(button);
  });

  it("un commentaire vide n'est pas envoyé", async () => {
    const calls = stub();
    renderPage("/projects/7/messages/101");
    await screen.findByLabelText("Ajouter un commentaire");
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Écris ton commentaire ou enregistre une note vocale avant de le publier.");
    expect(calls.some((a) => a.url.endsWith("/comments"))).toBe(false);
  });

  it("suivre puis ne plus suivre, dans le hub du projet", async () => {
    const calls = stub();
    renderPage("/projects/7/messages/101");
    const followed = await screen.findByRole("button", { name: "Suivre ce message" });
    fireEvent.click(followed);
    await waitFor(() => expect(followed).toHaveAttribute("aria-pressed", "true"));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Tu suis ce message."));
    expect(screen.getByText("2 personnes seront prévenues quand quelqu'un commentera.")).toBeInTheDocument();
    expect(calls.find((a) => a.url.endsWith("/subscription"))).toMatchObject({ method: "POST", hub: "3" });

    fireEvent.click(followed);
    await waitFor(() => expect(followed).toHaveAttribute("aria-pressed", "false"));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Tu ne suis plus ce message."));
    expect(calls.filter((a) => a.url.endsWith("/subscription")).map((a) => a.method)).toEqual(["POST", "DELETE"]);
  });

  it("projet en lecture seule : ni composeur, ni Suivre, mais tout se lit", async () => {
    stub({ ...structuredClone(DATA), projet: { ...DATA.projet, writable: false } });
    renderPage("/projects/7/messages/101");
    await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(screen.queryByLabelText("Ajouter un commentaire")).toBeNull();
    expect(screen.queryByRole("button", { name: "Suivre ce message" })).toBeNull();
    expect(screen.getByText("bêches")).toBeInTheDocument();
  });

  it("second tableau : le retour mène à son onglet", async () => {
    stub({ ...structuredClone(DATA), tableau: { id: 73, title: "Annonces", premier: false } });
    renderPage("/projects/7/messages/101");
    expect(await screen.findByRole("link", { name: /Annonces/ })).toHaveAttribute("href", "/projects/7/messages?board=73");
  });

  it("404 : introuvable, sans réessayer", async () => {
    stub(404);
    renderPage("/projects/7/messages/999");
    expect(await screen.findByText(/Ce message est introuvable/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir les messages du projet" })).toHaveAttribute("href", "/projects/7/messages");
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });

  it("refus pendant la saisie, projet passé en lecture seule : annoncé, focus sur le titre du fil", async () => {
    stub(DATA, { writingRefusal: { status: 403, code: "read_only_project" }, afterRefusal: (e) => { e.projet.writable = false; } });
    renderPage("/projects/7/messages/101");
    set(await screen.findByLabelText("Ajouter un commentaire"), "<p>Bonjour</p>");
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire."));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 2, name: "Commentaires" })));
    expect(screen.queryByLabelText("Ajouter un commentaire")).toBeNull();
  });

  it("Suivre refusé, projet passé en lecture seule : annoncé, focus sur la phrase des abonnés", async () => {
    stub(DATA, { writingRefusal: { status: 403, code: "read_only_project" }, afterRefusal: (e) => { e.projet.writable = false; } });
    renderPage("/projects/7/messages/101");
    fireEvent.click(await screen.findByRole("button", { name: "Suivre ce message" }));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire."));
    await waitFor(() => expect(document.activeElement).toHaveTextContent("1 personne sera prévenue quand quelqu'un commentera."));
    expect(screen.queryByRole("button", { name: "Suivre ce message" })).toBeNull();
  });

  it("un rechargement raté garde la page et le texte en cours", { timeout: 10000 }, async () => {
    const calls = stub();
    renderPage("/projects/7/messages/101");
    const field = await screen.findByLabelText("Ajouter un commentaire");
    set(field, "<p>Brouillon</p>");
    calls.controle.getFailed = true;
    fireEvent.click(screen.getByRole("button", { name: "Suivre ce message" }));
    await waitFor(() => expect(calls.filter((a) => a.url.endsWith("/messages/101")).length).toBeGreaterThan(1));
    // Le rechargement échoue après ses deux reprises (environ 3 s).
    await waitFor(() => expect(statusValue()).toHaveTextContent("Tu suis ce message."), { timeout: 6000 });
    expect(screen.queryByText("Impossible de charger le message.")).toBeNull();
    expect(screen.getByLabelText("Ajouter un commentaire")).toHaveTextContent("Brouillon");
  });

  it("note vocale d'un commentaire : un lecteur audio accessible, sans lien vers la v1", async () => {
    stub();
    renderPage("/projects/7/messages/101");
    const thread = await screen.findByRole("region", { name: "Commentaires" });
    const reader = within(thread).getByLabelText("Note vocale");
    expect(reader.tagName).toBe("AUDIO");
    expect(reader).toHaveAttribute("controls");
    expect(reader).toHaveAttribute("src", "/rails/active_storage/blobs/note.webm");
    expect(screen.queryByText(/écoute-la dans l'ancienne version/)).toBeNull();
  });

  it("note vocale du message : un lecteur audio sous le corps, pas de lecteur sans note", async () => {
    stub({ ...structuredClone(DATA), message: { ...DATA.message, voice_note: { url: "/rails/active_storage/blobs/message.webm", type: "audio/webm", taille: 4096 } } });
    renderPage("/projects/7/messages/101");
    const title = await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    const reader = within(title.closest("article")!).getByLabelText("Note vocale");
    expect(reader.tagName).toBe("AUDIO");
    expect(reader).toHaveAttribute("controls");
    expect(reader).toHaveAttribute("src", "/rails/active_storage/blobs/message.webm");
    cleanup();
    stub();
    renderPage("/projects/7/messages/101");
    const without = await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(within(without.closest("article")!).queryByLabelText("Note vocale")).toBeNull();
  });

  it("les gestes du message : épingler, archiver, corbeille ; « Modifier » seulement quand le serveur donne `edit`", async () => {
    stub();
    renderPage("/projects/7/messages/101");
    const actions = await screen.findByRole("list", { name: "Gestes sur le message" });
    for (const name of ["Épingler", "Archiver", "Mettre à la corbeille"]) {
      expect(within(actions).getByRole("button", { name: name })).toBeInTheDocument();
    }
    expect(within(actions).queryByRole("link", { name: "Modifier" })).toBeNull();
    cleanup();

    stub({ ...structuredClone(DATA), edit: { body_editable: true, body_source_html: "<p>On commence à 9 h.</p>", categories: [] } });
    renderPage("/projects/7/messages/101");
    const link = await screen.findByRole("link", { name: "Modifier" });
    expect(link).toHaveAttribute("href", "/projects/7/messages/101/edit");
  });

  it("projet en lecture seule : aucun geste du message, ni « Modifier », ni composeur", async () => {
    stub({ ...structuredClone(DATA), projet: { ...DATA.projet, writable: false } });
    renderPage("/projects/7/messages/101");
    await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(screen.queryByRole("list", { name: "Gestes sur le message" })).toBeNull();
    expect(screen.queryByRole("link", { name: "Modifier" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Mettre à la corbeille" })).toBeNull();
    expect(screen.queryByLabelText("Ajouter un commentaire")).toBeNull();
  });

  it("404 avec des ids valides : retour aux messages et corbeille, jamais la v1", async () => {
    stub(404);
    renderPage("/projects/7/messages/999");
    expect(await screen.findByRole("link", { name: "la corbeille du projet" })).toHaveAttribute("href", "/projects/7/trash");
    expect(screen.getByRole("link", { name: "Voir les messages du projet" })).toHaveAttribute("href", "/projects/7/messages");
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
  });
});

describe("texteEnHtml", () => {
  it("échappe, coupe en paragraphes et lie les adresses", () => {
    expect(textInHtml("a & b\nc")).toBe("<p>a &amp; b<br>c</p>");
    expect(textInHtml('<script>x</script>"')).toBe("<p>&lt;script&gt;x&lt;/script&gt;&quot;</p>");
    expect(textInHtml("(voir https://exemple.org/a?b=1&c=2)")).toBe('<p>(voir <a href="https://exemple.org/a?b=1&amp;c=2">https://exemple.org/a?b=1&amp;c=2</a>)</p>');
    expect(textInHtml("javascript:alert(1)")).toBe("<p>javascript:alert(1)</p>");
  });
});
