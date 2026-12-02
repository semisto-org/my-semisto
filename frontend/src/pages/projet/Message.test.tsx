import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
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
    epingle: false, note_vocale: false,
  },
  commentaires: [
    { id: 201, auteur: JULIE, created_at: "2026-11-21T08:30:00Z", body_html: "<p>J'apporte les <strong>bêches</strong>.</p>", nature: "internal" },
  ],
  commentaires_clos: false,
  boosts: [{ id: 5, content: "👏", auteur: JULIE }],
  abonnes: [JULIE],
  abonne: false,
};

type Appel = { url: string; method: string; body?: string; hub?: string };

function stub(depart: MessageDuProjet | number = DONNEES, { refusEcriture = null as null | { status: number; code: string } } = {}) {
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
      if (method !== "GET" && refusEcriture) return json({ error: { code: refusEcriture.code } }, refusEcriture.status);
      if (url.endsWith("/comments") && etat) {
        const texte = JSON.parse(init.body as string).body as string;
        etat.commentaires.push({ id: 300 + etat.commentaires.length, auteur: { id: 1, name: "Léa Martin" }, created_at: "2026-11-22T09:00:00Z", body_html: texte, nature: "internal" });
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
    const article = titre.closest("article")!;
    expect(within(article).getByText("📢 Annonce")).toBeInTheDocument();
    expect(within(titre.nextElementSibling as HTMLElement).getByText("Julie Exemple")).toBeInTheDocument();
    expect(within(article).getByText("20 nov. 2026 à 11:00")).toBeInTheDocument();
    expect(within(article).getByRole("link", { name: "Le plan" })).toHaveAttribute("href", "https://exemple.org/plan");
    expect(within(within(article).getByRole("list", { name: "Boosts" })).getByText("👏")).toBeInTheDocument();
    expect(within(article).getByText("1 personne sera prévenue quand quelqu'un commentera.")).toBeInTheDocument();
    expect(within(article).getByRole("button", { name: "Suivre" })).toHaveAttribute("aria-pressed", "false");

    expect(screen.getByRole("link", { name: /Tableau de messages/ })).toHaveAttribute("href", "/projets/7/messages");
    expect(screen.getByRole("link", { name: "Ouvrir dans l'ancienne version" })).toHaveAttribute("href", "/ouvrir/recording/101");

    const fil = screen.getByRole("region", { name: "Commentaires" });
    expect(within(fil).getByText("bêches").tagName).toBe("STRONG");
    expect(within(fil).getByText("21 nov. 2026 à 09:30")).toBeInTheDocument();

    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/recordings/101/read") && a.method === "POST" && a.hub === "3")).toBe(true));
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
    await waitFor(() => expect(within(fil).getAllByRole("listitem")).toHaveLength(2));
    await waitFor(() => expect(document.activeElement).toBe(within(fil).getAllByRole("listitem")[1]));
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
    expect(await screen.findByRole("alert")).toHaveTextContent("Écris ton commentaire avant de le publier.");
    expect(appels.some((a) => a.url.endsWith("/comments"))).toBe(false);
  });

  it("suivre puis ne plus suivre, dans le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/messages/101");
    fireEvent.click(await screen.findByRole("button", { name: "Suivre" }));
    const suivi = await screen.findByRole("button", { name: "Suivi" });
    expect(suivi).toHaveAttribute("aria-pressed", "true");
    expect(statut()).toHaveTextContent("Tu suis ce message.");
    expect(screen.getByText("2 personnes seront prévenues quand quelqu'un commentera.")).toBeInTheDocument();
    expect(appels.find((a) => a.url.endsWith("/subscription"))).toMatchObject({ method: "POST", hub: "3" });

    fireEvent.click(suivi);
    await screen.findByRole("button", { name: "Suivre" });
    expect(statut()).toHaveTextContent("Tu ne suis plus ce message.");
    expect(appels.filter((a) => a.url.endsWith("/subscription")).map((a) => a.method)).toEqual(["POST", "DELETE"]);
  });

  it("projet en lecture seule : ni composeur, ni Suivre, mais tout se lit", async () => {
    stub({ ...structuredClone(DONNEES), projet: { ...DONNEES.projet, writable: false } });
    renderPage("/projets/7/messages/101");
    await screen.findByRole("heading", { level: 1, name: "Plantation samedi" });
    expect(screen.queryByLabelText("Ajouter un commentaire")).toBeNull();
    expect(screen.queryByRole("button", { name: /Suivre|Suivi/ })).toBeNull();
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
});

describe("texteEnHtml", () => {
  it("échappe, coupe en paragraphes et lie les adresses", () => {
    expect(texteEnHtml("a & b\nc")).toBe("<p>a &amp; b<br>c</p>");
    expect(texteEnHtml('<script>x</script>"')).toBe("<p>&lt;script&gt;x&lt;/script&gt;&quot;</p>");
    expect(texteEnHtml("(voir https://exemple.org/a?b=1&c=2)")).toBe('<p>(voir <a href="https://exemple.org/a?b=1&amp;c=2">https://exemple.org/a?b=1&amp;c=2</a>)</p>');
    expect(texteEnHtml("javascript:alert(1)")).toBe("<p>javascript:alert(1)</p>");
  });
});
