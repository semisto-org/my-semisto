import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { SemosOutlet, SemosVoucher } from "../../api/mySemosOutlet";
import { waitFocus } from "../../test/waitFor";
import { stubSemos, type Answer } from "../../test/semosStub";

// Débouché, montants et codes fictifs.
const OUTLET: SemosOutlet = {
  id: 7, hub_id: 1, title: "Godet de pommier", description: "Un pommier en godet, prêt à planter.", pole: "Pépinière", price_cents: 150,
  promo_offer: null,
  details: [{ kind: "cap", text: "Plafond : 5 par an · il t'en reste 3" }, { kind: "stock", text: "Plus que 4 en Semos" }],
  wallet: { status: "active", balance_cents: 1000, spendable_cents: 1500 },
  purchase: { state: "open", message: null, max_quantity: 3, confirm: "Je confirme l'achat : son prix (1,5 Semos l'unité) est retiré tout de suite de mon portefeuille et versé à Pépinière." },
  vouchers: [],
};

const VOUCHER: SemosVoucher = {
  code: "AB12CD", title: "Godet de pommier", quantity: 2, pole: "Pépinière", outlet_id: 7, created_on: "2026-10-20", date_text: "20 octobre 2026",
  amount_cents: 300, status: "pending", status_label: "À retirer", promo_codes: [],
};

const BOUGHT: Answer = {
  status: 201,
  body: {
    my_semos_outlet: { ...OUTLET, details: [{ kind: "cap", text: "Plafond : 5 par an · il t'en reste 1" }], purchase: { ...OUTLET.purchase, max_quantity: 1 }, vouchers: [VOUCHER] },
    purchase: { code: "AB12CD", message: "C'est fait. Ton bon AB12CD t'attend ci-dessous : présente-le à Pépinière." },
  },
};

function stub(page: Answer = { status: 200, body: { my_semos_outlet: structuredClone(OUTLET) } }, purchases: Answer[] = [BOUGHT]) {
  const answers = [...purchases];
  // Après un achat, la page relue montre le bon, comme le serveur.
  let reread = page;
  return stubSemos((url, method) => {
    if (url.endsWith("/my/semos/outlets/7/purchases") && method === "POST") {
      const r = answers.shift() ?? BOUGHT;
      if (r.status === 201) reread = { status: 200, body: { my_semos_outlet: (r.body as { my_semos_outlet: SemosOutlet }).my_semos_outlet } };
      return r;
    }
    if (url.endsWith("/my/semos/outlets/7")) return reread;
  });
}

function renderPage(entry = "/marketplace/semisto/7") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Un débouché de Semisto", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("comme la v1 : le prix, ce qui reste, le solde, la confirmation ; acheter rend le bon et le focus va aux bons", async () => {
    const calls = stub();
    renderPage();
    await waitFocus("heading", { level: 1, name: "Godet de pommier" });
    expect(screen.getByRole("link", { name: "Proposé par Semisto" })).toHaveAttribute("href", "/marketplace?filter=semisto");
    expect(screen.getByTestId("marketplace-price")).toHaveTextContent("1,5 Semos l'unité");
    expect(screen.getByTestId("semos-outlet-cap")).toHaveTextContent("Plafond : 5 par an · il t'en reste 3");
    expect(screen.getByTestId("semos-outlets-spendable")).toHaveTextContent("Ton solde : 10 Semos. Avec le découvert, tu peux dépenser jusqu'à 15 Semos.");
    expect(screen.getByRole("heading", { name: "Description" })).toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Mes bons pour ce débouché" })).toBeNull();

    // Sans la case, rien ne part.
    fireEvent.change(screen.getByRole("spinbutton", { name: "Quantité" }), { target: { value: "2" } });
    fireEvent.click(screen.getByRole("button", { name: "Acheter" }));
    const confirmedCheckbox = screen.getByRole("checkbox", { name: /Je confirme l'achat/ });
    await waitFor(() => expect(confirmedCheckbox).toHaveFocus());
    expect(confirmedCheckbox).toHaveAccessibleDescription("Coche la case de confirmation avant d'acheter.");
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    fireEvent.click(confirmedCheckbox);
    fireEvent.click(screen.getByRole("button", { name: "Acheter" }));
    await waitFocus("heading", { level: 2, name: "Mes bons pour ce débouché" });
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.body).toEqual({ quantity: 2, confirm: true });
    expect(post.key).toMatch(/^[A-Za-z0-9_-]{16,100}$/);
    expect(screen.getByTestId("semos-outlet-bought")).toHaveTextContent("C'est fait. Ton bon AB12CD t'attend ci-dessous : présente-le à Pépinière.");
    const voucher = within(screen.getByTestId("semos-redemptions")).getByTestId("semos-redemption");
    expect(voucher).toHaveTextContent("2 × Godet de pommier");
    expect(voucher).toHaveTextContent("Pépinière · 20 octobre 2026 · 3 Semos");
    expect(within(voucher).getByTestId("semos-redemption-code")).toHaveTextContent("Code du bon : AB12CD");
    expect(voucher).toHaveTextContent("À retirer");
  });

  it("une quantité hors des bornes est refusée avant d'envoyer", async () => {
    const calls = stub();
    renderPage();
    await waitFocus("heading", { level: 1, name: "Godet de pommier" });
    fireEvent.click(screen.getByRole("checkbox", { name: /Je confirme l'achat/ }));
    const quantity = screen.getByRole("spinbutton", { name: "Quantité" });
    fireEvent.change(quantity, { target: { value: "4" } });
    fireEvent.click(screen.getByRole("button", { name: "Acheter" }));
    await waitFor(() => expect(quantity).toHaveFocus());
    expect(quantity).toHaveAttribute("aria-invalid", "true");
    expect(quantity).toHaveAccessibleDescription("Choisis une quantité entre 1 et 3.");
    expect(calls.some((a) => a.method === "POST")).toBe(false);
  });

  it("une réponse perdue : le nouvel essai renvoie la même clé ; un refus dit le message du serveur", async () => {
    const calls = stub(undefined, [
      { status: 502, body: {} },
      { status: 422, body: { error: { code: "purchase_refused", message: "Ce débouché n'est plus en vente." } } },
    ]);
    renderPage();
    await waitFocus("heading", { level: 1, name: "Godet de pommier" });
    fireEvent.click(screen.getByRole("checkbox", { name: /Je confirme l'achat/ }));
    fireEvent.click(screen.getByRole("button", { name: "Acheter" }));
    const lost = await screen.findByText(/L'achat n'a pas abouti, ou sa réponse s'est perdue/);
    await waitFor(() => expect(lost).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Acheter" }));
    const refusal = await screen.findByText("Ce débouché n'est plus en vente.");
    expect(refusal).toHaveAttribute("role", "alert");
    const keys = calls.filter((a) => a.method === "POST").map((a) => a.key);
    expect(keys).toHaveLength(2);
    expect(keys[0]).toBe(keys[1]);
  });

  it("chaque état du cadre d'achat dit sa phrase, sans formulaire", async () => {
    stub({ status: 200, body: { my_semos_outlet: { ...structuredClone(OUTLET), wallet: null, purchase: { state: "no_wallet", message: "Pour dépenser des Semos, active d'abord ton portefeuille.", max_quantity: null, confirm: null } } } });
    renderPage();
    await waitFocus("heading", { level: 1, name: "Godet de pommier" });
    expect(screen.getByText("Pour dépenser des Semos, active d'abord ton portefeuille.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Activer mon portefeuille" })).toHaveAttribute("href", "/semos/charter");
    expect(screen.queryByRole("button", { name: "Acheter" })).toBeNull();
    cleanup();
    vi.unstubAllGlobals();

    stub({ status: 200, body: { my_semos_outlet: { ...structuredClone(OUTLET), purchase: { state: "cap_reached", message: "Tu as atteint ton plafond pour cette année.", max_quantity: null, confirm: null }, vouchers: [VOUCHER] } } });
    renderPage();
    await waitFocus("heading", { level: 1, name: "Godet de pommier" });
    expect(screen.getByTestId("semos-outlet-unavailable")).toHaveTextContent("Tu as atteint ton plafond pour cette année.");
    expect(screen.getByTestId("semos-outlets-spendable")).toBeInTheDocument();
    expect(screen.getByRole("region", { name: "Mes bons pour ce débouché" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Acheter" })).toBeNull();
  });

  it("introuvable : le titre le dit et prend le focus", async () => {
    stub({ status: 404, body: { error: { code: "not_found" } } });
    renderPage();
    await waitFocus("heading", { level: 1, name: "Débouché introuvable" });
  });
});
