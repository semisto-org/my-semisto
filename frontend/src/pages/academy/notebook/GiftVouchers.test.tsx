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

const tab = (key: string, label: string, url: string) => ({ cle: key, libelle: label, url });

const PAGE: GiftVouchers = {
  onglets: [tab("activities", "Activités", "/app/academy"), tab("settings", "Réglages", "/app/academy/settings/promo-codes")],
  sous_onglets: [tab("promo_codes", "Codes promo", "/app/academy/settings/promo-codes"), tab("gift_vouchers", "Bons-cadeaux", "/app/academy/gift-vouchers")],
  lien_public: "https://my.exemple.org/gift-vouchers/wallonie",
  types_activite: [{ id: 5, nom: "Semisto Experience" }, { id: 6, nom: "Immersion jardin-forêt" }],
  taux_tva: ["0", "6", "21"],
  types: [{ id: 1, nom: "Semisto Experience", description: "", type_activite_id: 5, type_activite: "Semisto Experience", prix_cents: 5000, prix_duo_cents: 9000, taux_tva: "21", duo: true, actif: true, position: 0 }],
  totaux: { vendus: 2, montant_cents: 15000, places: 3, places_utilisees: 1 },
  bons: [
    { id: 10, code: "CADEAU-AAAA-BBBB", type: "Semisto Experience", places: 2, places_utilisees: 0, montant_cents: 10000, etat: "scheduled", etat_libelle: "Payé, envoi programmé",
      acheteur: "Léa Fictive", acheteur_email: "lea@exemple.org", beneficiaire: "Tom", beneficiaire_email: "tom@exemple.org", envoi: "scheduled",
      envoi_le: "2026-12-24T08:00:00+01:00", livre_le: null, expire_le: null, achete_le: "2026-12-09T15:00:00+01:00", commande_id: null },
    { id: 11, code: "CADEAU-CCCC-DDDD", type: "Semisto Experience", places: 1, places_utilisees: 1, montant_cents: 5000, etat: "used", etat_libelle: "Utilisé",
      acheteur: "Max Fictif", acheteur_email: "max@exemple.org", beneficiaire: "Zoé", beneficiaire_email: null, envoi: "buyer",
      envoi_le: null, livre_le: "2026-12-01T10:00:00+01:00", expire_le: "2027-12-01", achete_le: "2026-12-01T10:00:00+01:00", commande_id: null },
    { id: 12, code: "CADEAU-EEEE-FFFF", type: "Semisto Experience", places: 1, places_utilisees: 0, montant_cents: 4500, etat: "pending", etat_libelle: "En attente de paiement",
      acheteur: "Fictive SRL", acheteur_email: "lina@exemple.org", beneficiaire: "", beneficiaire_email: null, envoi: "buyer",
      envoi_le: null, livre_le: null, expire_le: null, achete_le: "2026-12-15T10:00:00+01:00", commande_id: 7 },
  ],
  lien_entreprises: "https://my.exemple.org/gift-vouchers/wallonie/business",
  remise: { seuil: 10, pourcentage: 10 },
  commandes: [
    { id: 7, entreprise: "Fictive SRL", numero_tva: null, contact: "Lina Fictive", contact_email: "lina@exemple.org", bons: 10, montant_cents: 45000,
      remise_pourcentage: 10, etat: "ordered", etat_libelle: "Commandée, facture à émettre", facture: { id: 3, numero: null, envoyee: false },
      erreur_facture: "Le compte IBAN de la structure manque.", commandee_le: "2026-12-15T10:00:00+01:00", payee_le: null,
      lien_suivi: "https://my.exemple.org/gift-vouchers/orders/abc", logo: null,
      lignes: [{ type: "Semisto Experience", places: 1, quantite: 10, prix_cents: 4500 }] },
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
      if (url.includes("/academio/gift_voucher_settings")) return ok({ remise: { seuil: 20, pourcentage: 15 } });
      if (url.includes("/academio/gift_voucher_orders/7/invoice")) return ok({ commande: {} });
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
