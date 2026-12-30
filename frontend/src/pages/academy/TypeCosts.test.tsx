import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TypeCosts } from "../../api/academyTypeCosts";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const COSTS: TypeCosts = {
  type: { id: 4, nom: "Concevoir sa forêt comestible", couleur: "#22C55E", url: "/app/academy/types/4" },
  calcul: {
    estimation: {
      lines: [
        { kind: "trainer", label: "Animation", per: "session", quantity: "2", unit_cents: 40000 },
        { kind: "meals", label: "Repas", per: "participant", quantity: "2", unit_cents: 1500 },
      ],
      participants: 10,
      margin_percent: 20,
      practiced_price_incl_vat_cents: 17000,
      source: "type",
      vat_rate: 21,
      price_incl_vat_cents: 16500,
    },
    source: "Pré-rempli depuis le modèle de coûts de « Concevoir sa forêt comestible ». Rien n'est enregistré tant que tu n'enregistres pas.",
    repartir: false,
    taux_pot_commun: null,
    genres: { trainer: { libelle: "Animation", unite: "jours" }, meals: { libelle: "Repas", unite: "repas" }, other: { libelle: "Autre coût", unite: "×" } },
  },
  liens: { catalogue: "/app/academy/types", fiche: "/app/academy/types/4", activite: "/app/academy/types/4/sessions" },
};

type Writing = { methode: string; url: string; corps: unknown };

function stub({ grants = ["academio"], statut: status = 200, ecriture: writing = [{}, 200] as [unknown, number] } = {}) {
  const writings: Writing[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") {
        writings.push({ methode: init.method, url: url.replace(/^\/api\/v1/, ""), corps: init.body ? JSON.parse(String(init.body)) : null });
        return ok(writing[0], writing[1]);
      }
      if (status !== 200) return ok({ error: { code: status === 403 ? "insufficient_scope" : "not_found" } }, status);
      if (url.endsWith("/my/academy/types/4/costs")) return ok({ academy_type_couts: COSTS });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { writings };
}

function renderPage(entry = "/academy/types/4/costs") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const block = () => screen.getByRole("region", { name: "Coûts habituels et prix conseillé" });

describe("Academy, le modèle de coûts d'un type d'activité", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("lit le calculateur du type : coûts, participant·es visé·es, marge, prix pratiqué, sans « appliquer » ni pot commun", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Modèle de coûts" })).toBeInTheDocument();
    const thread = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(thread).getByRole("link", { name: "Types d'activité" })).toHaveAttribute("href", "/academy/types");
    expect(within(thread).getByRole("link", { name: "Concevoir sa forêt comestible" })).toHaveAttribute("href", "/academy/types/4");

    const b = block();
    const session = within(b).getByRole("group", { name: "Coûts de la session" });
    expect(within(session).getByRole("textbox", { name: "Montant unitaire HTVA (€), Animation" })).toHaveValue("400,00");
    expect(within(b).getByLabelText("Participant·es visé·es")).toHaveValue("10");
    expect(within(b).getByLabelText("Marge visée (%)")).toHaveValue("20");
    expect(within(b).getByLabelText("Prix pratiqué TVAC (€)")).toHaveValue("170");
    expect(within(b).queryByRole("button", { name: "Appliquer ce prix" })).toBeNull();
    expect(within(b).queryByText(/Dont pot commun/)).toBeNull();
    expect(within(b).queryByText(/Prix actuel de la session/)).toBeNull();
    expect(within(b).queryByRole("button", { name: "Repartir du modèle du type" })).toBeNull();
    expect(within(screen.getByRole("list", { name: "Autour du modèle de coûts" })).getByRole("link", { name: "Voir les sessions de ce type d'activités" })).toHaveAttribute("href", "/academy/types/4/sessions");
  });

  it("enregistre tout le modèle à son bouton (PATCH /academio/types/4/cost_model), avec des points, et le dit", async () => {
    const { writings } = stub();
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Modèle de coûts" });
    const b = block();
    fireEvent.change(within(b).getByLabelText("Marge visée (%)"), { target: { value: "22,5" } });
    fireEvent.click(within(b).getByRole("button", { name: "Enregistrer le modèle de coûts" }));
    await waitFor(() =>
      expect(writings).toEqual([
        {
          methode: "PATCH",
          url: "/academio/types/4/cost_model",
          corps: {
            participants: "10",
            margin_percent: "22.5",
            practiced_price_euros: "170",
            lines: [
              { kind: "trainer", per: "session", label: "Animation", quantity: "2", unit_euros: "400.00" },
              { kind: "meals", per: "participant", label: "Repas", quantity: "2", unit_euros: "15.00" },
            ],
          },
        },
      ]),
    );
    expect(await within(b).findByText("Modèle de coûts enregistré.")).toHaveAttribute("role", "status");
  });

  it("une saisie invalide n'est pas envoyée : le champ est marqué et reçoit le focus", async () => {
    const { writings } = stub();
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Modèle de coûts" });
    const b = block();
    const margin = within(b).getByLabelText("Marge visée (%)");
    fireEvent.change(margin, { target: { value: "120" } });
    fireEvent.click(within(b).getByRole("button", { name: "Enregistrer le modèle de coûts" }));
    await waitFor(() => expect(document.activeElement).toBe(margin));
    expect(margin).toHaveAttribute("aria-invalid", "true");
    expect(writings).toEqual([]);
  });

  it("un refus du serveur se lit près du bouton", async () => {
    stub({ ecriture: [{ error: { code: "invalid", messages: ["Marge invalide"] } }, 422] });
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Modèle de coûts" });
    const b = block();
    fireEvent.click(within(b).getByRole("button", { name: "Enregistrer le modèle de coûts" }));
    expect(await within(b).findByRole("alert")).toHaveTextContent("Pas enregistré");
  });

  it("sans le grant academio : accès réservé ; un type d'un autre hub : introuvable", async () => {
    stub({ grants: [] });
    renderPage();
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    cleanup();
    stub({ statut: 404 });
    renderPage();
    expect(await screen.findByRole("heading", { name: "Type d'activité introuvable" })).toBeInTheDocument();
  });
});
