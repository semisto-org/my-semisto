import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { RecordingActions } from "../../api/recordingActions";
import type { ProjectBox, ProjectTransfer } from "../../api/projectInbox";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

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

const PROJECT = { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true };
const JULIE = { id: 2, name: "Julie Exemple" };

const BOX: ProjectBox = {
  project: PROJECT,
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

const TRANSFER: ProjectTransfer = {
  project: PROJECT,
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
  comments: [],
  boosts: [],
  subscribers: [JULIE],
  subscriber: false,
};

const ACTIONS: RecordingActions = {
  recording_id: 61,
  writable: true,
  movable: true,
  copyable: true,
  spotlightable: true,
  spotlighted: false,
  unspotlightable: false,
  shareable: false,
  minutes_only: false,
  bookmarked: false,
  public_link: null,
  destinations: [{ id: 8, name: "Verger d'Erpent", hq: false }],
  notified: [],
  events: [{ id: 1, action: "forwarded", actor: "Julie Exemple", created_at: "2026-11-20T10:00:00Z" }],
};

type Call = { url: string; method: string; body?: Record<string, unknown>; hub?: string };

function stub({
  box = BOX,
  transfer: transfer = TRANSFER,
  status: statusValue = 200,
  failures: failures = 0,
  gestures: actions = ACTIONS,
}: { box?: ProjectBox; transfer?: ProjectTransfer; status?: number; failures?: number; gestures?: RecordingActions } = {}) {
  const calls: Call[] = [];
  let remaining = failures;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      const body = init.body ? JSON.parse(init.body as string) : undefined;
      calls.push({ url, method, body, hub: headers["X-Hub-Id"] });
      const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return json(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (statusValue !== 200) return json({ error: { code: "not_found" } }, statusValue);
      if (url.includes("/my/projects/7/inboxes/50")) return json({ project_inbox: box });
      if (url.includes("/my/projects/7/inbox_forwards/61")) {
        if (remaining > 0) {
          remaining -= 1;
          return json({ error: { code: "invalid" } }, 422);
        }
        return json({ project_inbox_forward: transfer });
      }
      if (method === "POST" && url.endsWith("/recordings/61/comments")) return json({ id: 99 }, 201);
      if (method === "GET" && url.endsWith("/recordings/61/gestures")) return json(actions);
      if (method === "POST" && /\/recordings\/61\/(archive|restore|bookmark)$/.test(url)) return json({ id: 61 });
      if (method === "DELETE" && url.endsWith("/recordings/61")) return json({ id: 61 });
      return json({ error: { code: "not_found" } }, 404);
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
  return router;
}

const statusValue = () => document.querySelector('p.sr-only[role="status"]');

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Les transferts d'e-mails d'un projet", () => {
  it("la boîte : le titre prend le focus, l'adresse se copie, chaque e-mail mène à son lecteur", async () => {
    stub();
    const write = vi.fn().mockResolvedValue(undefined);
    vi.stubGlobal("navigator", { ...navigator, clipboard: { writeText: write } });
    const router = renderPage("/projects/7/inboxes/50");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Transferts d'e-mails" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(screen.getByRole("textbox", { name: "Adresse de transfert du projet" })).toHaveValue("inbox-abc123@in.exemple.org");
    fireEvent.click(screen.getByRole("button", { name: "Copier" }));
    await waitFor(() => expect(write).toHaveBeenCalledWith("inbox-abc123@in.exemple.org"));
    await waitFor(() => expect(statusValue()).toHaveTextContent("Adresse copiée."));
    expect(screen.getByRole("button", { name: "Copiée" })).toBeInTheDocument();

    const list = screen.getByRole("list", { name: "E-mails transférés" });
    const link = within(list).getByRole("link", { name: /Devis haie fruitière/ });
    expect(link).toHaveTextContent("De Client Fictif");
    expect(link).toHaveTextContent("Transféré par Julie Exemple");
    expect(link).toHaveTextContent("2 commentaires");
    fireEvent.click(link);
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/7/forwards/61"));
  });

  it("une boîte vide le dit", async () => {
    stub({ box: { ...BOX, forwards: [] } });
    renderPage("/projects/7/inboxes/50");
    expect(await screen.findByText("Aucun e-mail transféré pour l'instant.")).toBeInTheDocument();
  });

  it("le lecteur : transféré par, l'expéditeur, le corps, les pièces jointes, le retour à la boîte", async () => {
    stub();
    renderPage("/projects/7/forwards/61");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(screen.getByText("Transféré par Julie Exemple")).toBeInTheDocument();
    expect(screen.getByTestId("forward-from")).toHaveTextContent("Client Fictif <client@exemple.org>");
    expect(screen.getByTestId("forward-body")).toHaveTextContent("Bonjour, voici le devis.");
    const record = screen.getByRole("link", { name: /devis\.pdf/ });
    expect(record).toHaveAttribute("href", TRANSFER.forward.attachments[0]!.url);
    expect(record).toHaveTextContent("2 Ko");
    expect(screen.getByRole("link", { name: "Transferts d'e-mails" })).toHaveAttribute("href", "/projects/7/inboxes/50");
    expect(screen.getByRole("button", { name: "Suivre cet e-mail" })).toBeInTheDocument();
  });

  it("répondre à l'expéditeur : le commentaire part avec kind reply, dans le hub du projet", async () => {
    const calls = stub();
    renderPage("/projects/7/forwards/61");
    await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    const group = screen.getByRole("group", { name: "Ce commentaire" });
    expect(within(group).getByRole("radio", { name: "Reste interne à l'équipe" })).toBeChecked();
    fireEvent.click(within(group).getByRole("radio", { name: "Part aussi en réponse à client@exemple.org" }));
    const field = screen.getByRole("textbox", { name: "Ajouter un commentaire" });
    field.innerHTML = "<p>Voici le devis corrigé.</p>";
    fireEvent.input(field);
    fireEvent.click(screen.getByRole("button", { name: "Envoyer la réponse" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST")).toBeDefined());
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/recordings/61/comments");
    expect(post.hub).toBe("3");
    expect(post.body).toEqual({ body: "<p>Voici le devis corrigé.</p>", kind: "reply" });
    await waitFor(() => expect(statusValue()).toHaveTextContent("Réponse envoyée à client@exemple.org."));
    expect(screen.getByRole("radio", { name: "Reste interne à l'équipe" })).toBeChecked();
  });

  it("sans expéditeur connu, ou en lecture seule, pas de réponse : un commentaire interne", async () => {
    const calls = stub({ transfer: { ...TRANSFER, can_reply: false } });
    renderPage("/projects/7/forwards/61");
    await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    expect(screen.queryByRole("group", { name: "Ce commentaire" })).toBeNull();
    const field = screen.getByRole("textbox", { name: "Ajouter un commentaire" });
    field.innerHTML = "<p>Vu.</p>";
    fireEvent.input(field);
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST")?.body).toEqual({ body: "<p>Vu.</p>" }));
  });

  it("un échec de chargement : « Réessayer » garde le focus pendant l'essai, puis le titre le prend quand l'e-mail arrive", async () => {
    stub({ failures: 1 });
    renderPage("/projects/7/forwards/61");
    expect(await screen.findByRole("alert")).toHaveTextContent("Impossible de charger l'e-mail.");
    const retry = screen.getByRole("button", { name: "Réessayer" });
    retry.focus();
    fireEvent.click(retry);
    const h1 = await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    await waitFor(() => expect(h1).toHaveFocus());
  });

  it("introuvable : le titre le dit et prend le focus", async () => {
    stub({ status: 404 });
    renderPage("/projects/7/forwards/61");
    const h1 = await screen.findByRole("heading", { level: 1, name: "E-mail introuvable" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(screen.getByRole("link", { name: "Revenir au projet" })).toHaveAttribute("href", "/projects/7");
  });

  it("les gestes de la v1 sont portés : signet, copier le lien, historique, mise en avant, déplacer, copier", async () => {
    const calls = stub();
    renderPage("/projects/7/forwards/61");
    await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    fireEvent.click(await screen.findByRole("button", { name: "Mettre un signet" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/recordings/61/bookmark"))).toBe(true));
    expect(calls.find((a) => a.url.endsWith("/recordings/61/gestures"))?.hub).toBe("3");
    expect(screen.getByRole("button", { name: "Copier le lien" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Historique des modifications" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Mettre en avant" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Déplacer vers un autre projet" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Copier vers un autre projet" })).toBeInTheDocument();
  });

  it("archiver puis mettre l'e-mail à la corbeille : /recordings/61/archive, puis DELETE et retour à la boîte", async () => {
    const calls = stub();
    const router = renderPage("/projects/7/forwards/61");
    await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    fireEvent.click(screen.getByRole("button", { name: "Archiver cet e-mail" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/recordings/61/archive"))?.hub).toBe("3"));
    await waitFor(() => expect(statusValue()).toHaveTextContent("E-mail archivé."));

    fireEvent.click(screen.getByRole("button", { name: "Mettre cet e-mail à la corbeille" }));
    const confirmation = await screen.findByRole("group", { name: "Mettre cet e-mail à la corbeille ?" });
    fireEvent.click(within(confirmation).getByRole("button", { name: "Mettre cet e-mail à la corbeille" }));
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/recordings/61"))).toBe(true));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/7/inboxes/50"));
  });

  it("un e-mail archivé propose « Restaurer cet e-mail »", async () => {
    const calls = stub({ transfer: { ...TRANSFER, forward: { ...TRANSFER.forward, status: "archived" } } });
    renderPage("/projects/7/forwards/61");
    await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    fireEvent.click(screen.getByRole("button", { name: "Restaurer cet e-mail" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/recordings/61/restore"))).toBe(true));
    await waitFor(() => expect(statusValue()).toHaveTextContent("E-mail restauré."));
  });

  it("en lecture seule : ni archiver ni corbeille, mais le signet, le lien et l'historique restent", async () => {
    stub({
      transfer: { ...TRANSFER, project: { ...PROJECT, writable: false }, can_reply: false },
      gestures: { ...ACTIONS, writable: false, movable: false, copyable: false, spotlightable: false, notified: null, bookmarked: true },
    });
    renderPage("/projects/7/forwards/61");
    await screen.findByRole("heading", { level: 1, name: "Devis haie fruitière" });
    expect(await screen.findByRole("button", { name: "Retirer le signet" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Copier le lien" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Archiver cet e-mail" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Mettre cet e-mail à la corbeille" })).toBeNull();
  });
});
