import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { HubEmails, HubExports, HubTrash } from "../../api/hubData";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// v2 (C9) : Réglages du hub › Données (exports, corbeille, journal des e-mails).

const me = (role: string) => ({
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const FRAME = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [
    {
      cle: "data",
      libelle: "Données",
      entrees: [
        { cle: "exports", libelle: "Exports", url: "/app/hub/settings/exports" },
        { cle: "trash", libelle: "Corbeille", url: "/app/hub/settings/trash" },
        { cle: "emails", libelle: "E-mails envoyés", url: "/app/hub/settings/emails" },
      ],
    },
  ],
};

const EXPORTS: HubExports = {
  ...FRAME,
  running: false,
  retention_days: 7,
  exports: [
    {
      id: 30,
      status: "ready",
      label: "Prête",
      created_at: "2026-12-01T10:00:00Z",
      requested_by: "Léa Martin",
      recordings: 12,
      files: 3,
      expires_at: "2026-12-08T10:00:00Z",
      expired: false,
      downloadable: true,
    },
    {
      id: 29,
      status: "failed",
      label: "Échec",
      created_at: "2026-11-20T10:00:00Z",
      requested_by: "Léa Martin",
      recordings: null,
      files: null,
      expires_at: null,
      expired: false,
      downloadable: false,
    },
  ],
};

const TRASH: HubTrash = {
  ...FRAME,
  projects: [{ id: 40, name: "Mare Exemple", trashed_at: "2026-11-30T10:00:00Z", kept: true }],
  items: [{ id: 50, title: "Note jetée", type: "Message", project: { id: 41, name: "Haie Exemple" }, trashed_at: "2026-12-02T10:00:00Z", kept: null }],
  truncated: false,
  limit: 200,
};

const EMAILS: HubEmails = {
  ...FRAME,
  filters: { q: "", status: null, sign_in: false },
  statuses: [
    { key: "sent", label: "Envoyé" },
    { key: "failed", label: "Échec" },
    { key: "skipped", label: "Non envoyé" },
  ],
  retention_days: 180,
  page: 1,
  more: true,
  emails: [
    {
      id: 1,
      sent_at: "2026-12-02T09:00:00Z",
      recipient: "zoe@exemple.org",
      kind: "Academy : lien de paiement",
      sign_in: false,
      status: "failed",
      status_label: "Échec",
      reason: null,
      error: "554 refus",
    },
  ],
};

type Call = { url: string; method: string; body?: unknown };

function stub({ role = "admin", exports = EXPORTS, trash = TRASH }: { role?: string; exports?: HubExports; trash?: HubTrash } = {}) {
  const calls: Call[] = [];
  // The trash is stateful: a restore takes the project or item out of it.
  const restored = new Set<string>();
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return ok(me(role));
      const summary = answerEmptyTableOfContents(url);
      if (summary) return summary;
      if (url.endsWith("/my/hub/settings/exports") && method === "POST") return ok({ export: { ...EXPORTS.exports[0], id: 31, status: "pending" } }, 202);
      if (url.endsWith("/download_link")) return ok({ url: "http://localhost/api/v1/my/hub/settings/exports/30/archive?token=abc", expires_in: 300 }, 201);
      if (url.endsWith("/my/hub/settings/exports")) return ok({ hub_settings_exports: exports });
      const restoredProject = url.match(/\/hub_settings\/trash\/projects\/(\d+)\/restore$/);
      if (restoredProject && method === "POST") restored.add(`project-${restoredProject[1]}`);
      const restoredItem = url.match(/\/recordings\/(\d+)\/restore$/);
      if (restoredItem && method === "POST") restored.add(`item-${restoredItem[1]}`);
      if (url.endsWith("/my/hub/settings/trash"))
        return ok({
          hub_settings_trash: {
            ...trash,
            projects: trash.projects.filter((p) => !restored.has(`project-${p.id}`)),
            items: trash.items.filter((r) => !restored.has(`item-${r.id}`)),
          },
        });
      if (url.includes("/my/hub/settings/emails")) return ok({ hub_settings_emails: EMAILS });
      return ok({});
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

describe("Réglages du hub : Données", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("un membre non admin voit l'accès réservé, sans requête", async () => {
    const calls = stub({ role: "member" });
    renderPage("/hub/settings/exports");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(calls.some((c) => c.url.includes("/my/hub/settings/"))).toBe(false);
  });

  it("exports : la liste, lancer, puis le focus va à la liste", async () => {
    const calls = stub();
    renderPage("/hub/settings/exports");
    const rows = await screen.findAllByTestId("export");
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent("12 éléments · 3 fichiers");
    expect(rows[1]).toHaveTextContent("L'export a échoué.");
    expect(within(rows[1]!).queryByTestId("export-download")).not.toBeInTheDocument();
    expect(screen.getByTestId("entree-exports")).toHaveAttribute("aria-current", "page");

    fireEvent.click(screen.getByTestId("export-start"));
    await waitFor(() => expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/api/v1/my/hub/settings/exports"))).toBe(true));
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Derniers exports"));
    expect(screen.getByText(/Export lancé/)).toBeInTheDocument();
  });

  it("exports : un export en vol bloque le bouton et le dit, sans requête", async () => {
    const calls = stub({ exports: { ...EXPORTS, running: true } });
    renderPage("/hub/settings/exports");
    const button = await screen.findByTestId("export-start");
    expect(button).toHaveAttribute("aria-disabled", "true");
    expect(button).toHaveAccessibleDescription("Un export est en cours : un seul à la fois.");
    fireEvent.click(button);
    expect(await screen.findByRole("alert")).toHaveTextContent("Un export est déjà en cours");
    expect(calls.some((c) => c.method === "POST")).toBe(false);
  });

  it("exports : télécharger demande un lien signé puis l'ouvre", async () => {
    const open = vi.spyOn(window, "open").mockReturnValue(null);
    const calls = stub();
    renderPage("/hub/settings/exports");
    fireEvent.click(await screen.findByTestId("export-download"));
    await waitFor(() => expect(open).toHaveBeenCalledWith("http://localhost/api/v1/my/hub/settings/exports/30/archive?token=abc", "_self"));
    expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/my/hub/settings/exports/30/download_link"))).toBe(true);
  });

  it("corbeille : restaurer un projet et un élément par les gestes de l'API", async () => {
    const calls = stub();
    renderPage("/hub/settings/trash");
    expect(await screen.findByTestId("trash-project")).toHaveTextContent("Gardé : la purge ne le prendra pas");
    fireEvent.click(screen.getByRole("button", { name: "Restaurer le projet Mare Exemple" }));
    await waitFor(() => expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/api/v1/hub_settings/trash/projects/40/restore"))).toBe(true));
    // The last project is gone, « Projets entiers » unmounts: focus goes to « Éléments », never to BODY.
    await waitFor(() => expect(screen.queryByTestId("trash-project")).not.toBeInTheDocument());
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Éléments"));
    expect(screen.getByText("Projet « Mare Exemple » restauré.")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Restaurer Note jetée" }));
    await waitFor(() => expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/api/v1/recordings/50/restore"))).toBe(true));
    await waitFor(() => expect(screen.getByText("La corbeille est vide.")).toBeInTheDocument());
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Éléments"));
    expect(document.activeElement).not.toBe(document.body);
  });

  it("corbeille : un projet restauré quand d'autres restent, le focus va à « Projets entiers » avec le compte à jour", async () => {
    stub({ trash: { ...TRASH, projects: [...TRASH.projects, { id: 42, name: "Verger Exemple", trashed_at: null, kept: false }] } });
    renderPage("/hub/settings/trash");
    expect(await screen.findAllByTestId("trash-project")).toHaveLength(2);
    fireEvent.click(screen.getByRole("button", { name: "Restaurer le projet Mare Exemple" }));
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Projets entiers (1)"));
  });

  it("e-mails : filtrer met les filtres dans l'adresse ; un clic sur l'adresse filtre sur elle ; page suivante", async () => {
    const calls = stub();
    const router = renderPage("/hub/settings/emails");
    expect(await screen.findByTestId("email")).toHaveTextContent("554 refus");
    fireEvent.change(screen.getByLabelText("Statut"), { target: { value: "failed" } });
    fireEvent.change(screen.getByLabelText("Type"), { target: { value: "sign_in" } });
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(router.state.location.search).toBe("?kind=sign_in&status=failed"));
    await waitFor(() => expect(calls.some((c) => c.url.endsWith("/my/hub/settings/emails?kind=sign_in&status=failed"))).toBe(true));

    fireEvent.click(screen.getByRole("button", { name: "Voir tous les e-mails envoyés à zoe@exemple.org" }));
    await waitFor(() => expect(router.state.location.search).toBe("?q=zoe%40exemple.org"));
    expect(screen.getByLabelText("Adresse e-mail")).toHaveValue("zoe@exemple.org");

    fireEvent.click(screen.getByTestId("emails-older"));
    await waitFor(() => expect(router.state.location.search).toBe("?q=zoe%40exemple.org&page=2"));
  });
});
