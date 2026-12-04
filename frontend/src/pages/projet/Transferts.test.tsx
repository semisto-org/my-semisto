import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { BoiteDuProjet, TransfertDuProjet } from "../../api/projectInbox";
import { repondreSommaireVide } from "../../test/sommaireVide";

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

const PROJET = { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true };
const JULIE = { id: 2, name: "Julie Exemple" };

const BOITE: BoiteDuProjet = {
  project: PROJET,
  inbox: { id: 50, title: "Transferts d'e-mails", address: "inbox-abc123@in.exemple.org" },
  forwards: [
    {
      id: 61,
      title: "Devis haie fruitière",
      from: "Client Fictif",
      created_at: "2026-11-20T10:00:00Z",
      snippet: "Bonjour, voici le devis.",
      forwarded_by: "Julie Exemple",
      comments_count: 2,
    },
  ],
};

const TRANSFERT: TransfertDuProjet = {
  project: PROJET,
  inbox: { id: 50, title: "Transferts d'e-mails" },
  forward: {
    id: 61,
    title: "Devis haie fruitière",
    status: "active",
    forwarded_by: JULIE,
    from_name: "Client Fictif",
    from_email: "client@exemple.org",
    created_at: "2026-11-20T10:00:00Z",
    body_html: "<p>Bonjour, voici le devis.</p>",
    attachments: [{ id: 9, name: "devis.pdf", size: 2048, url: "/rails/active_storage/blobs/redirect/xyz/devis.pdf?disposition=attachment" }],
  },
  can_reply: true,
  commentaires: [],
  commentaires_clos: false,
  boosts: [],
  abonnes: [JULIE],
  abonne: false,
};

type Appel = { url: string; method: string; body?: Record<string, unknown>; hub?: string };

function stub({
  boite = BOITE,
  transfert = TRANSFERT,
  statut = 200,
  echecs = 0,
}: { boite?: BoiteDuProjet; transfert?: TransfertDuProjet; statut?: number; echecs?: number } = {}) {
  const appels: Appel[] = [];
  let restants = echecs;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      const body = init.body ? JSON.parse(init.body as string) : undefined;
      appels.push({ url, method, body, hub: headers["X-Hub-Id"] });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return json(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (statut !== 200) return json({ error: { code: "not_found" } }, statut);
      if (url.includes("/my/projects/7/inboxes/50")) return json({ project_inbox: boite });
      if (url.includes("/my/projects/7/inbox_forwards/61")) {
        if (restants > 0) {
          restants -= 1;
          return json({ error: { code: "invalid" } }, 422);
        }
        return json({ project_inbox_forward: transfert });
      }
      if (method === "POST" && url.endsWith("/recordings/61/comments")) return json({ id: 99 }, 201);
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

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Les transferts d'e-mails d'un projet", () => {
  it("la boîte : le titre prend le focus, l'adresse se copie, chaque e-mail mène à son lecteur", async () => {
    stub();
    const ecrire = vi.fn().mockResolvedValue(undefined);
    vi.stubGlobal("navigator", { ...navigator, clipboard: { writeText: ecrire } });
    const router = renderPage("/projets/7/inboxes/50");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Transferts d'e-mails" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(screen.getByRole("textbox", { name: "Adresse de transfert du projet" })).toHaveValue("inbox-abc123@in.exemple.org");
    fireEvent.click(screen.getByRole("button", { name: "Copier" }));
    await waitFor(() => expect(ecrire).toHaveBeenCalledWith("inbox-abc123@in.exemple.org"));
    await waitFor(() => expect(statut()).toHaveTextContent("Adresse copiée."));
    expect(screen.getByRole("button", { name: "Copiée" })).toBeInTheDocument();

    const liste = screen.getByRole("list", { name: "E-mails transférés" });
    const lien = within(liste).getByRole("link", { name: /Devis haie fruitière/ });
    expect(lien).toHaveTextContent("De Client Fictif");
    expect(lien).toHaveTextContent("Transféré par Julie Exemple");
    expect(lien).toHaveTextContent("2 commentaires");
    fireEvent.click(lien);
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/forwards/61"));
  });

  it("une boîte vide le dit", async () => {
    stub({ boite: { ...BOITE, forwards: [] } });
    renderPage("/projets/7/inboxes/50");
    expect(await screen.findByText("Aucun e-mail transféré pour l'instant.")).toBeInTheDocument();
  });

  it("le lecteur : transféré par, l'expéditeur, le corps, les pièces jointes, le retour à la boîte", async () => {
    stub();
    renderPage("/projets/7/forwards/61");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(screen.getByText("Transféré par Julie Exemple")).toBeInTheDocument();
    expect(screen.getByTestId("forward-from")).toHaveTextContent("Client Fictif <client@exemple.org>");
    expect(screen.getByTestId("forward-body")).toHaveTextContent("Bonjour, voici le devis.");
    const piece = screen.getByRole("link", { name: /devis\.pdf/ });
    expect(piece).toHaveAttribute("href", TRANSFERT.forward.attachments[0]!.url);
    expect(piece).toHaveTextContent("2 Ko");
    expect(screen.getByRole("link", { name: "Transferts d'e-mails" })).toHaveAttribute("href", "/projets/7/inboxes/50");
    expect(screen.getByRole("button", { name: "Suivre cet e-mail" })).toBeInTheDocument();
  });

  it("répondre à l'expéditeur : le commentaire part avec kind reply, dans le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/forwards/61");
    await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    const groupe = screen.getByRole("group", { name: "Ce commentaire" });
    expect(within(groupe).getByRole("radio", { name: "Reste interne à l'équipe" })).toBeChecked();
    fireEvent.click(within(groupe).getByRole("radio", { name: "Part aussi en réponse à client@exemple.org" }));
    fireEvent.change(screen.getByRole("textbox", { name: "Ajouter un commentaire" }), { target: { value: "Voici le devis corrigé." } });
    fireEvent.click(screen.getByRole("button", { name: "Envoyer la réponse" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST")).toBeDefined());
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/recordings/61/comments");
    expect(post.hub).toBe("3");
    expect(post.body).toEqual({ body: "<p>Voici le devis corrigé.</p>", kind: "reply" });
    await waitFor(() => expect(statut()).toHaveTextContent("Réponse envoyée à client@exemple.org."));
    expect(screen.getByRole("radio", { name: "Reste interne à l'équipe" })).toBeChecked();
  });

  it("sans expéditeur connu, ou en lecture seule, pas de réponse : un commentaire interne", async () => {
    const appels = stub({ transfert: { ...TRANSFERT, can_reply: false } });
    renderPage("/projets/7/forwards/61");
    await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    expect(screen.queryByRole("group", { name: "Ce commentaire" })).toBeNull();
    fireEvent.change(screen.getByRole("textbox", { name: "Ajouter un commentaire" }), { target: { value: "Vu." } });
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST")?.body).toEqual({ body: "<p>Vu.</p>" }));
  });

  it("un échec de chargement : « Réessayer » garde le focus pendant l'essai, puis le titre le prend quand l'e-mail arrive", async () => {
    stub({ echecs: 1 });
    renderPage("/projets/7/forwards/61");
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger l'e-mail.");
    const reessayer = screen.getByRole("button", { name: "Réessayer" });
    reessayer.focus();
    fireEvent.click(reessayer);
    const h1 = await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    await waitFor(() => expect(h1).toHaveFocus());
  });

  it("introuvable : le titre le dit et prend le focus", async () => {
    stub({ statut: 404 });
    renderPage("/projets/7/forwards/61");
    const h1 = await screen.findByRole("heading", { level: 1, name: "E-mail introuvable" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(screen.getByRole("link", { name: "Revenir au projet" })).toHaveAttribute("href", "/projets/7");
  });
});
