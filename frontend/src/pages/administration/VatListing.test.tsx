import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ListingClients } from "../../api/administrationVat";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["administratio"],
  },
};

const LISTING: ListingClients = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: { id: 1, nom: "Semisto ASBL" }, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" }, groupes: [], reglages: [] },
  year: 2026, years: [2026, 2025], structure: { id: 1, nom: "Semisto ASBL" }, structure_id: 1, due_on: "2027-03-31", nihil: false,
  turnover_sum_cents: 120_000, vat_sum_cents: 25_200,
  clients: [{ vat_number: "BE0123456749", name: "Ferme Exemple", contact_id: 3, turnover_cents: 120_000, vat_cents: 25_200, revenue_ids: [1, 2] }],
  below_threshold: [{ vat_number: "BE0987654321", name: "Atelier Exemple", contact_id: 4, turnover_cents: 10_000, vat_cents: 2_100, revenue_ids: [5] }],
  missing: [{ label: "Coopérative Exemple", contact_id: 8, turnover_cents: 30_000, revenue_ids: [6] }, { label: "Client de passage", contact_id: null, turnover_cents: 5_000, revenue_ids: [7] }],
  ready: false, blockers: ["structure_vat_number"], blocages: ["Le numéro de TVA de la structure manque."],
};

function stub(listing: ListingClients = LISTING) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      urls.push(url);
      const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/administration/vat/listing")) return ok({ tva_listing: listing });
      return ok({});
    }),
  );
  return urls;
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

describe("Administratif, listing annuel des clients de TVA", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la page : clients à déclarer, blocage dit en français, à compléter dans le tiroir des fournisseurs, aucun lien v1", async () => {
    stub();
    renderPage("/administration/vat/listing?structure_id=1&year=2026");
    await screen.findByTestId("listing-kpis");
    expect(screen.getByTestId("listing-nombre")).toHaveTextContent("1");
    expect(within(screen.getByTestId("listing-clients")).getByText("Ferme Exemple")).toBeInTheDocument();
    expect(screen.getByTestId("listing-blocages")).toHaveTextContent("Le numéro de TVA de la structure manque.");
    expect(screen.getByRole("link", { name: "Ajouter le n° de TVA" })).toHaveAttribute("href", "/administration/suppliers?contact=8");
    expect(screen.getByText("Sans contact : à rattacher à la recette")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: /Retour à la TVA/ })).toHaveAttribute("href", "/administration/vat?structure_id=1");
    for (const a of document.querySelectorAll("a[href]")) expect(a.getAttribute("href")).not.toContain("/administratio/");
  });

  it("le fichier Intervat n'est offert que lorsqu'il est prêt ; changer d'année relit le listing de cette année", async () => {
    const urls = stub({ ...LISTING, ready: true, blockers: [], blocages: [], fichier: "/api/v1/administratio/vat/listing/xml?structure_id=1&year=2026" });
    renderPage("/administration/vat/listing?structure_id=1&year=2026");
    expect(await screen.findByRole("link", { name: "Télécharger le fichier Intervat" })).toHaveAttribute("href", "/api/v1/administratio/vat/listing/xml?structure_id=1&year=2026");
    expect(screen.queryByTestId("listing-blocages")).toBeNull();
    fireEvent.change(screen.getByTestId("listing-annee"), { target: { value: "2025" } });
    await waitFor(() => expect(urls.some((u) => u.includes("/my/administration/vat/listing") && u.includes("year=2025"))).toBe(true));
  });
});
