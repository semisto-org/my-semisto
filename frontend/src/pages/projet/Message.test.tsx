import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { projectHomeKey, type AccueilDuProjet, type OutilAccueil } from "../../api/projectHome";
import { texteEnHtml, type MessageDuProjet } from "../../api/projectMessage";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 3, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};

const JULIE = { id: 2, name: "Julie Exemple" };

const DONNEES: MessageDuProjet = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true },
  tableau: { id: 72, title: "Tableau de messages", premier: true },
  message: {
    id: 101, title: "Plantation samedi", status: "active", category: { id: 10, label: "📢 Annonce" }, auteur: JULIE,
    created_at: "2026-11-20T10:00:00Z",
    body_html: '<div class="trix-content"><p>On commence à 9 h. <a href="https://exemple.org/plan">Le plan</a></p></div>',
    epingle: false, note_vocale: null,
  },
  commentaires: [
    { id: 201, auteur: JULIE, created_at: "2026-11-21T08:30:00Z", body_html: "<p>J'apporte les <strong>bêches</strong>.</p>", nature: "internal", note_vocale: null },
    { id: 202, auteur: JULIE, created_at: "2026-11-21T08:40:00Z", body_html: null, nature: "internal", note_vocale: { url: "/rails/active_storage/blobs/note.webm", type: "audio/webm", taille: 2048 } },
  ],
  commentaires_clos: false,
  boosts: [{ id: 5, content: "👏", auteur: JULIE }],
  abonnes: [JULIE],
  abonne: false,
  edit: null,
};

type Appel = { url: string; method: string; body?: string; hub?: string };

type Options = {
  refusEcriture?: { status: number; code: string } | null;
  // Ce que le serveur sait après le refus (projet passé en lecture seule…).
  apresRefus?: (etat: MessageDuProjet) => void;
};

function stub(depart: MessageDuProjet | number = DONNEES, { refusEcriture = null, apresRefus }: Options = {}) {
  const controle = { getEchoue: false };
  const appels: Appel[] = [];
  const etat = typeof depart === "number" ? null : structuredClone(depart);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      appels.push({ url, method, body: init.body as string | undefined, hub: headers["X-Hub-Id"] });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (method !== "GET" && refusEcriture) {
        if (etat && apresRefus) apresRefus(etat);
        return json({ error: { code: refusEcriture.code } }, refusEcriture.status);
      }
      if (method === "GET" && controle.getEchoue && url.includes("/my/projects/")) return json({ error: { code: "boom" } }, 500);
      if (url.endsWith("/comments") && etat) {
        const texte = JSON.parse(init.body as string).body as string;
        etat.commentaires.push({ id: 300 + etat.commentaires.length, auteur: { id: 1, name: "Léa Martin" }, created_at: "2026-11-22T09:00:00Z", body_html: texte, nature: "internal", note_vocale: null });
        return json({ id: 300 }, 201);
      }
      if (url.endsWith("/subscription") && etat) {
        etat.abonne = method === "POST";
        etat.abonnes = etat.abonne ? [JULIE, { id: 1, name: "Léa Martin" }] : [JULIE];
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (typeof depart === "number") return json({ error: { code: "not_found" } }, depart);
      return json({ project_message: structuredClone(etat) });
    }),
  );
  return Object.assign(appels, { controle });
}

function renderPage(entree: string, client = makeQueryClient()) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={client}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const statut = () => document.querySelector('p.sr-only[role="status"]');

describe("Page d'un message", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("montre le message, ses commentaires, boosts et abonnés, et le marque lu dans le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/messages/101");
    const titre = await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(appels.some((a) => a.url.endsWith("/api/v1/my/projects/7/messages/101"))).toBe(true);
    // Ouvert par un lien, sans annonce : le titre prend quand même le focus.
    await waitFor(() => expect(titre).toHaveFocus());
    const article = titre.closest("article")!;
    expect(within(article).getByText("📢 Annonce")).toBeInTheDocument();
    expect(within(titre.nextElementSibling as HTMLElement).getByText("Julie Exemple")).toBeInTheDocument();
    expect(within(article).getByText("20 nov. 2026 à 11:00")).toBeInTheDocument();
    expect(within(article).getByRole("link", { name: "Le plan" })).toHaveAttribute("href", "https://exemple.org/plan");
    expect(within(within(article).getByRole("list", { name: "Boosts" })).getByText("👏")).toBeInTheDocument();
    expect(within(article).getByText("1 personne sera prévenue quand quelqu'un commentera.")).toBeInTheDocument();
    expect(within(article).getByRole("button", { name: "Suivre ce message" })).toHaveAttribute("aria-pressed", "false");

    expect(screen.getByRole("link", { name: /Tableau de messages/ })).toHaveAttribute("href", "/projets/7/messages");
    // La note vocale se pose depuis le fil (FilDuRecording) : plus de lien « ancienne version » qui bouclerait.
    expect(screen.queryByRole("link", { name: /enregistrer une note vocale sur ce message/ })).toBeNull();

    const fil = screen.getByRole("region", { name: "Commentaires" });
    expect(within(fil).getByText("bêches").tagName).toBe("STRONG");
    expect(within(fil).getByText("21 nov. 2026 à 09:30")).toBeInTheDocument();

    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/recordings/101/read") && a.method === "POST" && a.hub === "3")).toBe(true));
  });

  it("l'accueil du projet déjà lu perd la pastille « nouveau » du message ouvert, sans attendre de se relire", async () => {
    const appels = stub();
    const client = makeQueryClient();
    const ligne = (id: number, read: boolean) => ({ id, title: `Message ${id}`, read });
    const outil = (id: number, kind: string, apercu: OutilAccueil["apercu"]): OutilAccueil =>
      ({ id, kind, name: kind, description: null, racine: id, url: null, apercu });
    const accueil = {
      outils: [outil(72, "message_board", [ligne(101, false), ligne(102, false)]), outil(73, "todoset", [ligne(101, false)])],
    } as unknown as AccueilDuProjet;
    client.setQueryData(projectHomeKey(7), accueil);

    renderPage("/projets/7/messages/101", client);
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/recordings/101/read") && a.method === "POST")).toBe(true));
    await waitFor(() => expect(client.getQueryData<AccueilDuProjet>(projectHomeKey(7))?.outils[0]?.apercu[0]?.read).toBe(true));
    const apres = client.getQueryData<AccueilDuProjet>(projectHomeKey(7))!;
    // Only the opened message, only in a Messages card; the home is due for a re-read.
    expect(apres.outils[0]!.apercu[1]!.read).toBe(false);
    expect(apres.outils[1]!.apercu[0]!.read).toBe(false);
    expect(client.getQueryState(projectHomeKey(7))?.isInvalidated).toBe(true);
  });

  it("commenter : HTML échappé, hub du projet, le commentaire publié prend le focus", async () => {
    const appels = stub();
    renderPage("/projets/7/messages/101");
    const champ = await screen.findByLabelText("Ajouter un commentaire");
    fireEvent.change(champ, { target: { value: "Je viens <b>aussi</b>.\n\nVoir https://exemple.org/x." } });
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));

    await waitFor(() => expect(statut()).toHaveTextContent("Commentaire publié."));
    const envoi = appels.find((a) => a.url.endsWith("/recordings/101/comments"))!;
    expect(envoi.method).toBe("POST");
    expect(envoi.hub).toBe("3");
    expect(JSON.parse(envoi.body!).body).toBe('<p>Je viens &lt;b&gt;aussi&lt;/b&gt;.</p><p>Voir <a href="https://exemple.org/x">https://exemple.org/x</a>.</p>');
    const fil = screen.getByRole("region", { name: "Commentaires" });
    await waitFor(() => expect(within(fil).getAllByRole("listitem")).toHaveLength(3));
    await waitFor(() => expect(document.activeElement).toBe(within(fil).getAllByRole("listitem")[2]));
    expect(champ).toHaveValue("");
  });

  it("un refus garde le texte et le dit", async () => {
    stub(DONNEES, { refusEcriture: { status: 403, code: "read_only_project" } });
    renderPage("/projets/7/messages/101");
    const champ = await screen.findByLabelText("Ajouter un commentaire");
    fireEvent.change(champ, { target: { value: "Bonjour" } });
    const bouton = screen.getByRole("button", { name: "Commenter" });
    bouton.focus();
    fireEvent.click(bouton);
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    expect(champ).toHaveValue("Bonjour");
    expect(document.activeElement).toBe(bouton);
  });

  it("un commentaire vide n'est pas envoyé", async () => {
    const appels = stub();
    renderPage("/projets/7/messages/101");
    await screen.findByLabelText("Ajouter un commentaire");
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Écris ton commentaire ou enregistre une note vocale avant de le publier.");
    expect(appels.some((a) => a.url.endsWith("/comments"))).toBe(false);
  });

  it("suivre puis ne plus suivre, dans le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/messages/101");
    const suivi = await screen.findByRole("button", { name: "Suivre ce message" });
    fireEvent.click(suivi);
    await waitFor(() => expect(suivi).toHaveAttribute("aria-pressed", "true"));
    await waitFor(() => expect(statut()).toHaveTextContent("Tu suis ce message."));
    expect(screen.getByText("2 personnes seront prévenues quand quelqu'un commentera.")).toBeInTheDocument();
    expect(appels.find((a) => a.url.endsWith("/subscription"))).toMatchObject({ method: "POST", hub: "3" });

    fireEvent.click(suivi);
    await waitFor(() => expect(suivi).toHaveAttribute("aria-pressed", "false"));
    await waitFor(() => expect(statut()).toHaveTextContent("Tu ne suis plus ce message."));
    expect(appels.filter((a) => a.url.endsWith("/subscription")).map((a) => a.method)).toEqual(["POST", "DELETE"]);
  });

  it("projet en lecture seule : ni composeur, ni Suivre, mais tout se lit", async () => {
    stub({ ...structuredClone(DONNEES), projet: { ...DONNEES.projet, writable: false } });
    renderPage("/projets/7/messages/101");
    await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(screen.queryByLabelText("Ajouter un commentaire")).toBeNull();
    expect(screen.queryByRole("button", { name: "Suivre ce message" })).toBeNull();
    expect(screen.getByText("bêches")).toBeInTheDocument();
  });

  it("commentaires clos : le fil se lit, le composeur est remplacé", async () => {
    stub({ ...structuredClone(DONNEES), commentaires_clos: true });
    renderPage("/projets/7/messages/101");
    expect(await screen.findByText("Les commentaires sont clos.")).toBeInTheDocument();
    expect(screen.queryByLabelText("Ajouter un commentaire")).toBeNull();
  });

  it("second tableau : le retour mène à son onglet", async () => {
    stub({ ...structuredClone(DONNEES), tableau: { id: 73, title: "Annonces", premier: false } });
    renderPage("/projets/7/messages/101");
    expect(await screen.findByRole("link", { name: /Annonces/ })).toHaveAttribute("href", "/projets/7/messages?tableau=73");
  });

  it("404 : introuvable, sans réessayer", async () => {
    stub(404);
    renderPage("/projets/7/messages/999");
    expect(await screen.findByText(/Ce message est introuvable/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir les messages du projet" })).toHaveAttribute("href", "/projets/7/messages");
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });

  it("refus pendant la saisie, projet passé en lecture seule : annoncé, focus sur le titre du fil", async () => {
    stub(DONNEES, { refusEcriture: { status: 403, code: "read_only_project" }, apresRefus: (e) => { e.projet.writable = false; } });
    renderPage("/projets/7/messages/101");
    fireEvent.change(await screen.findByLabelText("Ajouter un commentaire"), { target: { value: "Bonjour" } });
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire."));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 2, name: "Commentaires" })));
    expect(screen.queryByLabelText("Ajouter un commentaire")).toBeNull();
  });

  it("fil clos pendant la saisie : focus sur « Les commentaires sont clos. »", async () => {
    stub(DONNEES, { refusEcriture: { status: 422, code: "invalid" }, apresRefus: (e) => { e.commentaires_clos = true; } });
    renderPage("/projets/7/messages/101");
    fireEvent.change(await screen.findByLabelText("Ajouter un commentaire"), { target: { value: "Bonjour" } });
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Les commentaires sont clos."));
    await waitFor(() => expect(statut()).toHaveTextContent("Les commentaires sont clos."));
  });

  it("Suivre refusé, projet passé en lecture seule : annoncé, focus sur la phrase des abonnés", async () => {
    stub(DONNEES, { refusEcriture: { status: 403, code: "read_only_project" }, apresRefus: (e) => { e.projet.writable = false; } });
    renderPage("/projets/7/messages/101");
    fireEvent.click(await screen.findByRole("button", { name: "Suivre ce message" }));
    await waitFor(() => expect(statut()).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire."));
    await waitFor(() => expect(document.activeElement).toHaveTextContent("1 personne sera prévenue quand quelqu'un commentera."));
    expect(screen.queryByRole("button", { name: "Suivre ce message" })).toBeNull();
  });

  it("un rechargement raté garde la page et le texte en cours", { timeout: 10000 }, async () => {
    const appels = stub();
    renderPage("/projets/7/messages/101");
    const champ = await screen.findByLabelText("Ajouter un commentaire");
    fireEvent.change(champ, { target: { value: "Brouillon" } });
    appels.controle.getEchoue = true;
    fireEvent.click(screen.getByRole("button", { name: "Suivre ce message" }));
    await waitFor(() => expect(appels.filter((a) => a.url.endsWith("/messages/101")).length).toBeGreaterThan(1));
    // Le rechargement échoue après ses deux reprises (environ 3 s).
    await waitFor(() => expect(statut()).toHaveTextContent("Tu suis ce message."), { timeout: 6000 });
    expect(screen.queryByText("Impossible de charger le message.")).toBeNull();
    expect(screen.getByLabelText("Ajouter un commentaire")).toHaveValue("Brouillon");
  });

  it("note vocale d'un commentaire : un lecteur audio accessible, sans lien vers la v1", async () => {
    stub();
    renderPage("/projets/7/messages/101");
    const fil = await screen.findByRole("region", { name: "Commentaires" });
    const lecteur = within(fil).getByLabelText("Note vocale");
    expect(lecteur.tagName).toBe("AUDIO");
    expect(lecteur).toHaveAttribute("controls");
    expect(lecteur).toHaveAttribute("src", "/rails/active_storage/blobs/note.webm");
    expect(screen.queryByText(/écoute-la dans l'ancienne version/)).toBeNull();
  });

  it("note vocale du message : un lecteur audio sous le corps, pas de lecteur sans note", async () => {
    stub({ ...structuredClone(DONNEES), message: { ...DONNEES.message, note_vocale: { url: "/rails/active_storage/blobs/message.webm", type: "audio/webm", taille: 4096 } } });
    renderPage("/projets/7/messages/101");
    const titre = await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    const lecteur = within(titre.closest("article")!).getByLabelText("Note vocale");
    expect(lecteur.tagName).toBe("AUDIO");
    expect(lecteur).toHaveAttribute("controls");
    expect(lecteur).toHaveAttribute("src", "/rails/active_storage/blobs/message.webm");
    cleanup();
    stub();
    renderPage("/projets/7/messages/101");
    const sans = await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(within(sans.closest("article")!).queryByLabelText("Note vocale")).toBeNull();
  });

  it("les gestes du message : épingler, archiver, corbeille ; « Modifier » seulement quand le serveur donne `edit`", async () => {
    stub();
    renderPage("/projets/7/messages/101");
    const gestes = await screen.findByRole("list", { name: "Gestes sur le message" });
    for (const nom of ["Épingler", "Archiver", "Mettre à la corbeille"]) {
      expect(within(gestes).getByRole("button", { name: nom })).toBeInTheDocument();
    }
    expect(within(gestes).queryByRole("link", { name: "Modifier" })).toBeNull();
    cleanup();

    stub({ ...structuredClone(DONNEES), edit: { body_editable: true, body_source_html: "<p>On commence à 9 h.</p>", categories: [] } });
    renderPage("/projets/7/messages/101");
    const lien = await screen.findByRole("link", { name: "Modifier" });
    expect(lien).toHaveAttribute("href", "/projets/7/messages/101/modifier");
  });

  it("projet en lecture seule : aucun geste du message, ni « Modifier », ni composeur", async () => {
    stub({ ...structuredClone(DONNEES), projet: { ...DONNEES.projet, writable: false } });
    renderPage("/projets/7/messages/101");
    await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(screen.queryByRole("list", { name: "Gestes sur le message" })).toBeNull();
    expect(screen.queryByRole("link", { name: "Modifier" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Mettre à la corbeille" })).toBeNull();
    expect(screen.queryByLabelText("Ajouter un commentaire")).toBeNull();
  });

  it("404 avec des ids valides : retour aux messages et corbeille, jamais la v1", async () => {
    stub(404);
    renderPage("/projets/7/messages/999");
    expect(await screen.findByRole("link", { name: "la corbeille du projet" })).toHaveAttribute("href", "/projets/7/corbeille");
    expect(screen.getByRole("link", { name: "Voir les messages du projet" })).toHaveAttribute("href", "/projets/7/messages");
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
  });
});

describe("texteEnHtml", () => {
  it("échappe, coupe en paragraphes et lie les adresses", () => {
    expect(texteEnHtml("a & b\nc")).toBe("<p>a &amp; b<br>c</p>");
    expect(texteEnHtml('<script>x</script>"')).toBe("<p>&lt;script&gt;x&lt;/script&gt;&quot;</p>");
    expect(texteEnHtml("(voir https://exemple.org/a?b=1&c=2)")).toBe('<p>(voir <a href="https://exemple.org/a?b=1&amp;c=2">https://exemple.org/a?b=1&amp;c=2</a>)</p>');
    expect(texteEnHtml("javascript:alert(1)")).toBe("<p>javascript:alert(1)</p>");
  });
});
