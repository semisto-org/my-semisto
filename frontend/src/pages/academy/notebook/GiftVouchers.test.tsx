import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { GiftVouchers } from "../../../api/academyGiftVouchers";
import { answerEmptyTableOfContents } from "../../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const tab = (key: string, label: string, url: string) => ({ key: key, label: label, url });

const PAGE: GiftVouchers = {
  tabs: [tab("activities", "Activités", "/app/academy"), tab("settings", "Réglages", "/app/academy/settings/promo-codes")],
  subtabs: [tab("promo_codes", "Codes promo", "/app/academy/settings/promo-codes"), tab("gift_vouchers", "Bons-cadeaux", "/app/academy/gift-vouchers")],
  public_link: "https://my.exemple.org/gift-vouchers/wallonie",
  activity_types: [{ id: 5, name: "Semisto Experience" }, { id: 6, name: "Immersion jardin-forêt" }],
  vat_rate: ["0", "6", "21"],
  types: [{ id: 1, name: "Semisto Experience", description: "", activity_type_id: 5, activity_type: "Semisto Experience", price_cents: 5000, duo_price_cents: 9000, vat_rate: "21", duo: true, active: true, position: 0 }],
  totals: { sold: 2, amount_cents: 15000, places: 3, used_seats: 1 },
  vouchers: [
    { id: 10, code: "CADEAU-AAAA-BBBB", type: "Semisto Experience", places: 2, used_seats: 0, amount_cents: 10000, state: "scheduled", state_label: "Payé, envoi programmé",
      purchaser: "Léa Fictive", buyer_email: "lea@exemple.org", beneficiary: "Tom", beneficiary_email: "tom@exemple.org", sending: "scheduled",
      sending_on: "2026-12-24T08:00:00+01:00", delivered_on: null, expires_on: null, bought_on: "2026-12-09T15:00:00+01:00", order_id: null },
    { id: 11, code: "CADEAU-CCCC-DDDD", type: "Semisto Experience", places: 1, used_seats: 1, amount_cents: 5000, state: "used", state_label: "Utilisé",
      purchaser: "Max Fictif", buyer_email: "max@exemple.org", beneficiary: "Zoé", beneficiary_email: null, sending: "buyer",
      sending_on: null, delivered_on: "2026-12-01T10:00:00+01:00", expires_on: "2027-12-01", bought_on: "2026-12-01T10:00:00+01:00", order_id: null },
    { id: 12, code: "CADEAU-EEEE-FFFF", type: "Semisto Experience", places: 1, used_seats: 0, amount_cents: 4500, state: "pending", state_label: "En attente de paiement",
      purchaser: "Fictive SRL", buyer_email: "lina@exemple.org", beneficiary: "", beneficiary_email: null, sending: "buyer",
      sending_on: null, delivered_on: null, expires_on: null, bought_on: "2026-12-15T10:00:00+01:00", order_id: 7 },
    { id: 13, code: "CADEAU-GGGG-HHHH", type: "Semisto Experience", places: 1, used_seats: 0, amount_cents: 5000, state: "valid", state_label: "Livré, valable",
      purchaser: "Léa Fictive", buyer_email: "lea@exemple.org", beneficiary: "Tom", beneficiary_email: "tom@exemple.org", sending: "now",
      sending_on: null, delivered_on: "2026-12-28T10:00:00+01:00", expires_on: "2027-12-28", bought_on: "2026-12-28T10:00:00+01:00", order_id: null },
  ],
  companies_link: "https://my.exemple.org/gift-vouchers/wallonie/business",
  discount: { threshold: 10, percentage: 10 },
  orders: [
    { id: 7, company: "Fictive SRL", vat_number: null, contact: "Lina Fictive", contact_email: "lina@exemple.org", vouchers: 10, amount_cents: 45000,
      discount_percent: 10, state: "ordered", state_label: "Commandée, facture à émettre", invoice: { id: 3, number: null, sent: false },
      invoice_error: "Le compte IBAN de la structure manque.", ordered_on: "2026-12-15T10:00:00+01:00", paid_on: null,
      tracked_link: "https://my.exemple.org/gift-vouchers/orders/abc", logo: null,
      rows: [{ type: "Semisto Experience", places: 1, quantity: 10, price_cents: 4500 }] },
  ],
};

let calls: { url: string; method: string; body?: string }[] = [];

function stub(grants = ["academio"]) {
  calls = [];
  vi.stubGlobal(
    "fetch",
    vi.fn((input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input);
      calls.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/academy/gift-vouchers")) return ok({ academy_gift_vouchers: PAGE });
      if (url.includes("/academio/gift_voucher_kinds")) return ok({ gift_voucher_kind: {} }, 201);
      if (url.includes("/academio/gift_vouchers/10/deliver")) return ok({ gift_voucher: {} });
      if (url.includes("/academio/gift_voucher_settings")) return ok({ discount: { threshold: 20, percentage: 15 } });
      if (url.includes("/academio/gift_voucher_orders/7/invoice")) return ok({ order: {} });
      return ok({});
    }),
  );
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Academy, Bons-cadeaux", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("sous-onglet actif, lien public, totaux, bons en vente et bons vendus", async () => {
    stub();
    renderPage("/academy/gift-vouchers");
    const vouchers = await screen.findAllByTestId("bon");
    const settings = screen.getByRole("navigation", { name: "Réglages" });
    expect(within(settings).getByRole("link", { name: "Bons-cadeaux" })).toHaveAttribute("aria-current", "page");
    expect(within(settings).queryByRole("link", { name: "Lieux" })).toBeNull();
    expect(screen.getByTestId("voir-page-achat")).toHaveAttribute("href", "https://my.exemple.org/gift-vouchers/wallonie");
    expect(screen.getByTestId("totaux")).toHaveTextContent("Places utilisées1");
    expect(screen.getByTestId("type")).toHaveTextContent("Semisto Experience");
    expect(screen.getByTestId("type")).toHaveTextContent("Duo possible");
    expect(vouchers[0]!).toHaveTextContent("CADEAU-AAAA-BBBB");
    expect(within(vouchers[0]!).getByTestId("bon-etat")).toHaveTextContent("Payé, envoi programmé");
    expect(vouchers[1]!).toHaveTextContent("Remis par l'acheteur·euse");
    expect(within(vouchers[1]!).queryByRole("button", { name: "Annuler le bon" })).toBeNull();

    fireEvent.click(within(vouchers[0]!).getByRole("button", { name: "Envoyer maintenant" }));
    await waitFor(() => expect(calls.some((a) => a.url.includes("/academio/gift_vouchers/10/deliver") && a.method === "POST")).toBe(true));
  });

  it("renvoyer un bon valable, après confirmation des adresses", async () => {
    stub();
    renderPage("/academy/gift-vouchers");
    const vouchers = await screen.findAllByTestId("bon");
    expect(within(vouchers[1]!).queryByRole("button", { name: "Renvoyer le bon" })).toBeNull();
    fireEvent.click(within(vouchers[3]!).getByRole("button", { name: "Renvoyer le bon" }));
    expect(vouchers[3]!).toHaveTextContent("Renvoyer le bon à tom@exemple.org, et sa copie à lea@exemple.org ?");
    expect(calls.some((a) => a.url.includes("/resend"))).toBe(false);
    fireEvent.click(within(vouchers[3]!).getByRole("button", { name: "Renvoyer" }));
    await waitFor(() => expect(calls.some((a) => a.url.includes("/academio/gift_vouchers/13/resend") && a.method === "POST")).toBe(true));
    expect(await screen.findByText("Bon CADEAU-GGGG-HHHH renvoyé à Tom.")).toBeInTheDocument();
  });

  it("nouveau type de bon : le type d'activité se cherche, le prix part en euros", async () => {
    stub();
    renderPage("/academy/gift-vouchers");
    fireEvent.click(await screen.findByTestId("nouveau-type"));
    const form = screen.getByTestId("formulaire-type");
    fireEvent.change(within(form).getByLabelText("Nom du bon"), { target: { value: "Immersion de 2 jours" } });
    fireEvent.change(within(form).getByLabelText("Prix d'une place, TVA comprise (€)"), { target: { value: "260,5" } });
    fireEvent.change(within(form).getByLabelText("Prix du duo, deux places, TVA comprise (€)"), { target: { value: "480" } });
    const choice = within(form).getByRole("combobox", { name: "Valable pour le type d'activité" });
    fireEvent.focus(choice);
    fireEvent.change(choice, { target: { value: "immersion" } });
    fireEvent.click(await screen.findByRole("option", { name: "Immersion jardin-forêt" }));
    fireEvent.click(within(form).getByRole("button", { name: "Créer le bon" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/academio/gift_voucher_kinds") && a.method === "POST")).toBe(true));
    const sending = JSON.parse(calls.find((a) => a.url.endsWith("/academio/gift_voucher_kinds"))!.body!);
    expect(sending).toMatchObject({ name: "Immersion de 2 jours", training_type_id: "6", price_euros: "260.5", duo_price_euros: "480", vat_rate: "21", duo: true, active: true });
  });

  it("offre entreprises : lien, palier de remise, commandes et relance de la facture", async () => {
    stub();
    renderPage("/academy/gift-vouchers");
    const command = await screen.findByTestId("commande");
    expect(screen.getByTestId("voir-page-entreprises")).toHaveAttribute("href", "https://my.exemple.org/gift-vouchers/wallonie/business");
    expect(command).toHaveTextContent("Fictive SRL");
    expect(command).toHaveTextContent("10 × Semisto Experience");
    expect(command).toHaveTextContent("remise 10 %");
    expect(within(command).getByTestId("erreur-facture")).toHaveTextContent("IBAN");

    // Un bon d'entreprise en attente ne s'annule pas seul.
    const companyVoucher = screen.getAllByTestId("bon")[2]!;
    expect(companyVoucher).toHaveTextContent("Commande entreprise");
    expect(within(companyVoucher).queryByRole("button", { name: "Annuler le bon" })).toBeNull();

    fireEvent.click(within(command).getByTestId("emettre-facture"));
    await waitFor(() => expect(calls.some((a) => a.url.includes("/academio/gift_voucher_orders/7/invoice") && a.method === "POST")).toBe(true));

    const discount = screen.getByTestId("formulaire-remise");
    fireEvent.change(within(discount).getByTestId("remise-seuil"), { target: { value: "20" } });
    fireEvent.change(within(discount).getByTestId("remise-pourcentage"), { target: { value: "15" } });
    fireEvent.click(within(discount).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.some((a) => a.url.includes("/academio/gift_voucher_settings") && a.method === "PATCH")).toBe(true));
    const sending = JSON.parse(calls.find((a) => a.url.includes("/academio/gift_voucher_settings"))!.body!);
    expect(sending).toEqual({ discount_threshold: "20", discount_percent: "15" });
  });
});
