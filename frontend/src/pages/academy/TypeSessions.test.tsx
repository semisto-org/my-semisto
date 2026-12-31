import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PageType } from "../../api/academyTypes";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const tab = (key: string, label: string, url: string) => ({ key: key, label: label, url });

const PAGE: PageType = {
  tabs: [tab("activities", "Activités", "/app/academy"), tab("tasks", "Tâches", "/app/academy/tasks")],
  subtabs: [tab("activities", "Prochainement", "/app/academy"), tab("types", "Types d'activité", "/app/academy/types")],
  type: {
    id: 4, name: "Concevoir sa forêt comestible", color: "#22C55E", description: "Trois jours pour dessiner sa forêt comestible.",
    site_web: "https://exemple.org/foret-comestible", notes_html: "<h3>Matériel</h3><p>Prévoir les <strong>bottes</strong>.</p>", steps: 9,
  },
  cost_model: { price_cents: 31000 },
  links: {
    catalogue: "/app/academy/types", record_sheet: "/app/academy/types/4", workflow: "/app/academy/types/4/workflow",
    cost_model: "/app/academy/types/4/costs", organize: "/app/academy/sessions/new?type=4",
  },
  upcoming: [
    {
      id: 10, name: "Forêt comestible, printemps", url: "/app/academy/sessions/3", type: { id: 4, name: "Concevoir sa forêt comestible" }, color: "#22C55E",
      from: "2027-03-15", until: "2027-03-17", status: "confirmed", canceled: false, location: "Les 4 Sources", registrants: 14, capacity: 16,
      workflow: { state: "en_cours", phase: "before", phase_label: "Avant", next_one: { title: "Envoyer le programme", due_date: "2027-03-08" }, to_process: 1 },
    },
  ],
  past: [
    {
      id: 9, name: "Forêt comestible, automne", url: "/app/academy/sessions/2", type: { id: 4, name: "Concevoir sa forêt comestible" }, color: "#22C55E",
      from: "2026-10-03", until: "2026-10-05", status: "done", canceled: false, location: "Erpent", registrants: 20, capacity: 20, workflow: null,
    },
    {
      id: 8, name: "Forêt comestible, été", url: "/app/academy/sessions/1", type: { id: 4, name: "Concevoir sa forêt comestible" }, color: "#22C55E",
      from: "2026-07-03", until: "2026-07-03", status: "cancelled", canceled: true, location: null, registrants: 0, capacity: null, workflow: null,
    },
  ],
  next_class_sessions: [
    { id: 31, title: "Jour 1, lecture du terrain", session: "Forêt comestible, printemps", url: "/app/academy/sessions/3", start: "2027-03-15T08:30:00Z", all_day: false },
    { id: 32, title: "Jour 2, plantation", session: "Forêt comestible, printemps", url: "/app/academy/sessions/3", start: "2027-03-16T00:00:00+01:00", all_day: true },
  ],
};

type Call = { url: string; method: string };

function stub({ grants = ["academio"], status: status = 200, page = PAGE }: { grants?: string[]; status?: number; page?: PageType } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET" });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (status !== 200) return ok({ error: { code: status === 403 ? "insufficient_scope" : "not_found" } }, status);
      if (url.endsWith("/my/academy/types/4/sessions")) return ok({ academy_type_sessions: page });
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

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Academy › la page d'un type d'activité", () => {
  it("dit le type, ses liens et « Organiser une session », comme la v1", async () => {
    stub();
    renderPage("/academy/types/4/sessions");
    expect(await screen.findByRole("heading", { level: 1, name: "Concevoir sa forêt comestible" })).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy" })).toHaveAttribute("href", "/academy");
    expect(within(ariane).getByRole("link", { name: "Types d'activité" })).toHaveAttribute("href", "/academy/types");
    expect(within(ariane).getByText("Concevoir sa forêt comestible")).toHaveAttribute("aria-current", "page");
    expect(screen.getByText("Trois jours pour dessiner sa forêt comestible.")).toBeInTheDocument();

    const around = screen.getByRole("list", { name: "Autour du type d'activité" });
    const site = within(around).getByRole("link", { name: "Page sur le site (nouvel onglet)" });
    expect(site).toHaveAttribute("href", "https://exemple.org/foret-comestible");
    expect(site).toHaveAttribute("target", "_blank");
    expect(within(around).getByRole("link", { name: "Modifier la fiche" })).toHaveAttribute("href", "/academy/types/4?return_to=activity");
    expect(within(around).getByRole("link", { name: "Workflow, 9 étapes" })).toHaveAttribute("href", "/academy/types/4/workflow");
    const costs = within(around).getByRole("link", { name: /Modèle de coûts/ });
    expect(costs).toHaveAttribute("href", "/academy/types/4/costs");
    expect(costs.textContent).toMatch(/^Modèle de coûts, 310\s€ TVAC$/);
    expect(costs.children).toHaveLength(1);

    const organize = screen.getByRole("link", { name: "Organiser une session" });
    expect(organize).toHaveAttribute("href", "/academy/sessions/new?type=4");
    expect(organize).toHaveClass("bg-vert-action", "rounded-icone");
    expect(organize).not.toHaveClass("bg-encre");

    // Les onglets de la lentille : « Activités › Types d'activité ».
    const under = screen.getByRole("navigation", { name: "Activités" });
    expect(within(under).getByRole("link", { name: "Types d'activité" })).toHaveAttribute("aria-current", "page");
  });

  it("liste les sessions à venir, replie les passées", async () => {
    stub();
    renderPage("/academy/types/4/sessions");
    const sessions = await screen.findByRole("region", { name: /Sessions/ });
    const rows = within(sessions).getAllByTestId("session");
    expect(rows[0]).toHaveTextContent("Forêt comestible, printemps");
    expect(rows[0]).toHaveAttribute("href", "/academy/sessions/3");
    expect(rows[0]).toHaveTextContent("Les 4 Sources");
    expect(rows[0]).toHaveTextContent("1 à traiter");

    const past = screen.getByTestId("sessions-passees");
    expect(past).not.toHaveAttribute("open");
    expect(within(past).getByText("Voir les 2 sessions passées")).toBeInTheDocument();
    expect(within(past).getByText("Annulée")).toBeInTheDocument();
    fireEvent.click(within(past).getByText("Voir les 2 sessions passées"));
    expect(past).toHaveAttribute("open");
  });

  it("montre les prochaines séances et les notes de l'équipe", async () => {
    stub();
    renderPage("/academy/types/4/sessions");
    const next = await screen.findByRole("region", { name: "Prochaines sessions" });
    const [first, second] = within(next).getAllByTestId("prochaine");
    expect(first).toHaveAttribute("href", "/academy/sessions/3");
    expect(first).toHaveTextContent("Jour 1, lecture du terrain");
    expect(first).toHaveTextContent("Forêt comestible, printemps");
    expect(first).toHaveTextContent("15 mars");
    expect(first).toHaveTextContent("09:30");
    // Une séance d'une journée entière ne dit pas d'heure (v1).
    expect(second).toHaveTextContent("16 mars");
    expect(second!.textContent).not.toMatch(/\d\d:\d\d/);

    const notes = screen.getByRole("region", { name: "Notes" });
    expect(within(notes).getByRole("heading", { level: 3, name: "Matériel" })).toBeInTheDocument();
    expect(notes).toHaveTextContent("Prévoir les bottes.");
  });

  it("sans session : l'état vide propose d'organiser la première", async () => {
    stub({ page: { ...PAGE, upcoming: [], past: [], next_class_sessions: [], type: { ...PAGE.type, site_web: null, notes_html: null, steps: 0 }, cost_model: { price_cents: null } } });
    renderPage("/academy/types/4/sessions");
    expect(await screen.findByRole("heading", { level: 2, name: "Aucune session pour l'instant" })).toBeInTheDocument();
    const organisers = screen.getAllByRole("link", { name: "Organiser une session" });
    expect(organisers).toHaveLength(2);
    for (const link of organisers) {
      expect(link).toHaveClass("bg-vert-action", "rounded-icone");
      expect(link).not.toHaveClass("bg-encre");
    }
    expect(screen.queryByRole("link", { name: /Page sur le site/ })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Workflow à définir" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Modèle de coûts" })).toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Prochaines sessions" })).not.toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Notes" })).not.toBeInTheDocument();
  });

  it("un type d'un autre hub est introuvable", async () => {
    stub({ status: 404 });
    renderPage("/academy/types/4/sessions");
    expect(await screen.findByRole("heading", { name: "Type d'activité introuvable" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Revenir aux types d'activité" })).toHaveAttribute("href", "/academy/types");
  });

  it("sans la lentille : accès réservé, aucune requête", async () => {
    const calls = stub({ grants: [] });
    renderPage("/academy/types/4/sessions");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/academy/types"))).toBe(false);
  });

  it("un refus du serveur (403) dit l'accès réservé", async () => {
    stub({ status: 403 });
    renderPage("/academy/types/4/sessions");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });
});
