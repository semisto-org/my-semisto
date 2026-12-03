import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MarketplaceSettings, SemosOutlet, SemosOutletsSettings, SemosRedemption } from "../../api/hubReglages";
import { repondreSommaireVide } from "../../test/sommaireVide";

// The members' space in hub settings (C8): Semos outlets and vouchers, the
// marketplace. Fictional people, fictional hub. Amounts and labels come from
// the server, formatted by `Semos.amount`, as the fixtures here.

const me = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const FRAME = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [
    {
      cle: "semos",
      libelle: "Semos et Marketplace",
      entrees: [
        { cle: "debouches", libelle: "Débouchés Semos", url: "/app/hub/reglages/semos-outlets" },
        { cle: "marketplace", libelle: "Marketplace", url: "/app/hub/reglages/marketplace" },
      ],
    },
  ],
};

const outlet = (id: number, title: string, extra: Partial<SemosOutlet> = {}): SemosOutlet => ({
  id, pole_id: 1, title, description: "", price_cents: 150, price_label: "1,5 Semos", price_text: "1,5",
  promo_amount_cents: null, promo_amount_text: null, member_yearly_cap: 30, pole_wide_cap: true, stock: null,
  cap_label: "30 par membre et par an, communs au pôle", stock_label: "Stock libre", available_from: null, available_until: null,
  active: true, sale: "on_sale", sale_label: "En vente", training_type_id: null, training_type: null, ...extra,
});

const voucher = (id: number, code: string, extra: Partial<SemosRedemption> = {}): SemosRedemption => ({
  id, code, status: "pending", quantity: 2, title: "Godet", pole: "Pépinière-école", member: "Jeanne Dupont",
  created_on: "20 octobre 2026", amount_cents: 300, amount_label: "3 Semos",
  cancel_confirm: "Annuler ce bon ? 3 Semos sont rendus à Jeanne Dupont, et le mouvement inverse apparaît dans son historique.",
  closed_label: null, ...extra,
});

const SEMOS: SemosOutletsSettings = {
  ...FRAME,
  open: true,
  poles: [{ id: 1, label: "Pépinière-école" }, { id: 2, label: "Academy" }],
  training_types: [{ id: 7, name: "Taille fruitière" }, { id: 8, name: "Greffage" }],
  catalogue: [{ pole: { id: 1, label: "Pépinière-école" }, outlets: [outlet(10, "Godet")] }],
  pending: [voucher(50, "K7M2PQ"), voucher(51, "B3T9XZ", { quantity: 1, amount_label: "1,5 Semos" })],
  closed: [voucher(40, "A2B3C4", { status: "honored", cancel_confirm: null, closed_label: "Remis le 18 octobre 2026" })],
};

const MARKET: MarketplaceSettings = {
  ...FRAME,
  candidates: [
    { id: 3, name: "Jeanne Dupont", email: "jeanne@exemple.org" },
    { id: 4, name: "Éloi Martin", email: "eloi@exemple.org" },
  ],
  moderator_ids: [3],
  monthly_reward_cap: 5,
  pending_rewards: 0,
  pending_rewards_label: null,
};

type Call = { url: string; method: string; body?: unknown };
type Replies<E> = Record<string, [unknown, number, ((e: E) => void)?]>;

function stub<E>(screenPath: string, key: string, state: E, { role = "admin", replies = {} as Replies<E> } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const summary = repondreSommaireVide(url);
      if (summary) return summary;
      const r = replies[`${method} ${url}`];
      if (r) {
        if (r[1] < 300) r[2]?.(state);
        return ok(r[0], r[1]);
      }
      if (url === `/api/v1/my/hub/reglages/${screenPath}`) return ok({ [key]: state });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

// A frame may be served before the render that brings the target back: an
// immediate requestAnimationFrame plays that case. Only a post-commit effect
// finds the target then.
const immediateFrames = () => vi.stubGlobal("requestAnimationFrame", (f: FrameRequestCallback) => (f(0), 0));
const announcement = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;
const item = (name: string | RegExp) => screen.getByRole("listitem", { name });

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Hub settings: Semos outlets", () => {
  it("a member who is not admin sees the reserved access", async () => {
    stub("semos-outlets", "hub_reglages_semos_outlets", structuredClone(SEMOS), { role: "member" });
    renderPage("/hub/reglages/semos-outlets");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });

  it("the vouchers to hand over, the catalogue with the server's labels, the closed vouchers", async () => {
    stub("semos-outlets", "hub_reglages_semos_outlets", structuredClone(SEMOS));
    renderPage("/hub/reglages/semos-outlets");
    await screen.findByRole("heading", { level: 2, name: "Bons à remettre (2)" });
    const bon = item(/K7M2PQ/);
    expect(bon).toHaveTextContent("2 × Godet · Pépinière-école");
    expect(bon).toHaveTextContent("Jeanne Dupont · 20 octobre 2026 · 3 Semos");
    const godet = item("Godet");
    expect(godet).toHaveTextContent("1,5 Semos");
    expect(godet).toHaveTextContent("30 par membre et par an, communs au pôle · Stock libre");
    expect(godet).toHaveTextContent("En vente");
    expect(screen.getByText("Remis le 18 octobre 2026")).toBeInTheDocument();
    expect(screen.queryByText(/pas encore ouverts/)).toBeNull();
  });

  it("honor a voucher: it leaves the list, the next voucher takes the focus", async () => {
    const calls = stub("semos-outlets", "hub_reglages_semos_outlets", structuredClone(SEMOS), {
      replies: { "PATCH /api/v1/hub_settings/semos_redemptions/50/honor": [{}, 200, (s) => s.pending.splice(0, 1)] },
    });
    renderPage("/hub/reglages/semos-outlets");
    await screen.findByRole("heading", { level: 2, name: "Bons à remettre (2)" });
    fireEvent.click(screen.getByRole("button", { name: "Marquer remis le bon K7M2PQ" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: /B3T9XZ/ })).toHaveFocus());
    expect(calls.some((c) => c.method === "PATCH" && c.url.endsWith("/50/honor"))).toBe(true);
    expect(announcement()).toHaveTextContent("Bon K7M2PQ marqué remis.");
  });

  it("cancel a voucher is confirmed with its amount and member; keeping it brings the focus back", async () => {
    immediateFrames();
    const calls = stub("semos-outlets", "hub_reglages_semos_outlets", structuredClone(SEMOS), {
      replies: { "PATCH /api/v1/hub_settings/semos_redemptions/50/cancel": [{}, 200, (s) => s.pending.splice(0, 1)] },
    });
    renderPage("/hub/reglages/semos-outlets");
    await screen.findByRole("heading", { level: 2, name: "Bons à remettre (2)" });
    fireEvent.click(screen.getByRole("button", { name: "Annuler le bon K7M2PQ" }));
    const question = await screen.findByText(/3 Semos sont rendus à Jeanne Dupont/);
    await waitFor(() => expect(question).toHaveFocus());
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Garder le bon" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Annuler le bon K7M2PQ" })).toHaveFocus());

    fireEvent.click(screen.getByRole("button", { name: "Annuler le bon K7M2PQ" }));
    fireEvent.click(within(item(/K7M2PQ/)).getByRole("button", { name: "Annuler le bon" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: /B3T9XZ/ })).toHaveFocus());
    expect(announcement()).toHaveTextContent("Bon K7M2PQ annulé : ses Semos sont rendus.");
  });

  it("a refused cancel says the model's reason in an alert that takes the focus", async () => {
    stub("semos-outlets", "hub_reglages_semos_outlets", structuredClone(SEMOS), {
      replies: {
        "PATCH /api/v1/hub_settings/semos_redemptions/50/cancel": [
          { error: { code: "not_pending", messages: ["Un code promo de ce bon a déjà servi."] } },
          422,
        ],
      },
    });
    renderPage("/hub/reglages/semos-outlets");
    await screen.findByRole("heading", { level: 2, name: "Bons à remettre (2)" });
    fireEvent.click(screen.getByRole("button", { name: "Annuler le bon K7M2PQ" }));
    fireEvent.click(within(item(/K7M2PQ/)).getByRole("button", { name: "Annuler le bon" }));
    const alert = await within(item(/K7M2PQ/)).findByRole("alert");
    expect(alert).toHaveTextContent("Pas annulé : Un code promo de ce bon a déjà servi.");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("edit an outlet: the price is checked on its field, sent as typed, and the model's refusal comes back on it", async () => {
    immediateFrames();
    const calls = stub("semos-outlets", "hub_reglages_semos_outlets", structuredClone(SEMOS), {
      replies: {
        "PATCH /api/v1/hub_settings/semos_outlets/10": [
          { error: { code: "invalid", messages: ["Prix en Semos doit être inférieur ou égal à 2147483647"], fields: ["price_cents"] } },
          422,
        ],
      },
    });
    renderPage("/hub/reglages/semos-outlets");
    await screen.findByRole("heading", { level: 4, name: "Godet" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier Godet" }));
    const form = screen.getByRole("form", { name: "Modifier Godet" });
    await waitFor(() => expect(within(form).getByLabelText("Débouché")).toHaveFocus());
    const price = within(form).getByLabelText("Prix en Semos");
    expect(price).toHaveValue("1,5");
    expect(price).toHaveAttribute("inputmode", "decimal");

    // What the server's reader (`MontantSaisi`) refuses is refused here first, on the field.
    for (const typed of ["1,555", "1.234", "1e9", "Infinity", "0", "-2", "deux"]) {
      fireEvent.change(price, { target: { value: typed } });
      fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
      await waitFor(() => expect(price).toHaveAccessibleDescription("Prix en Semos : un nombre plus grand que 0, comme 1,5, avec deux décimales au plus."));
      expect(price).toHaveFocus();
      expect(price).toHaveAttribute("aria-invalid", "true");
      price.blur();
    }
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);

    // Above the column's bound: the model's refusal comes back on the field.
    fireEvent.change(price, { target: { value: "21474837" } });
    price.blur();
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(price).toHaveAccessibleDescription("Pas enregistré : Prix en Semos doit être inférieur ou égal à 2147483647"));
    await waitFor(() => expect(price).toHaveFocus());
    expect(calls.find((c) => c.method === "PATCH")?.body).toEqual({
      semos_outlet: {
        title: "Godet", description: "", price: "21474837", stock: "", member_yearly_cap: "30", pole_wide_cap: true,
        available_from: "", available_until: "", training_type_id: "", promo_amount: "", active: true,
      },
    });
  });

  it("edit an outlet: saved, the focus comes back on « Modifier » after the render", async () => {
    immediateFrames();
    const calls = stub("semos-outlets", "hub_reglages_semos_outlets", structuredClone(SEMOS), {
      replies: {
        "PATCH /api/v1/hub_settings/semos_outlets/10": [
          {}, 200,
          (s) => (s.catalogue[0]!.outlets[0] = outlet(10, "Godet", { price_cents: 250, price_label: "2,5 Semos", price_text: "2,5", training_type_id: 8, training_type: "Greffage", promo_amount_cents: 1250, promo_amount_text: "12,50" })),
        ],
      },
    });
    renderPage("/hub/reglages/semos-outlets");
    await screen.findByRole("heading", { level: 4, name: "Godet" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier Godet" }));
    const form = screen.getByRole("form", { name: "Modifier Godet" });
    fireEvent.change(within(form).getByLabelText("Prix en Semos"), { target: { value: "2,5" } });
    const activity = within(form).getByRole("combobox", { name: "Bon pour une activité (code promo)" });
    fireEvent.change(activity, { target: { value: "greff" } });
    fireEvent.click(within(form).getByRole("option", { name: "Greffage" }));
    fireEvent.change(within(form).getByLabelText("Réduction en euros"), { target: { value: "12,50" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Modifier Godet" })).toHaveFocus());
    expect(calls.find((c) => c.method === "PATCH")?.body).toMatchObject({ semos_outlet: { price: "2,5", training_type_id: "8", promo_amount: "12,50" } });
    expect(item("Godet")).toHaveTextContent("2,5 Semos");
    expect(item("Godet")).toHaveTextContent("Bon pour « Greffage »");
    expect(announcement()).toHaveTextContent("Débouché « Godet » enregistré.");
  });

  it("add an outlet to a pole: the new one takes the focus", async () => {
    const calls = stub("semos-outlets", "hub_reglages_semos_outlets", structuredClone(SEMOS), {
      replies: {
        "POST /api/v1/hub_settings/semos_outlets": [
          { semos_outlet: { id: 11 } }, 201,
          (s) => s.catalogue.push({ pole: { id: 2, label: "Academy" }, outlets: [outlet(11, "Visite", { pole_id: 2, price_label: "2 Semos" })] }),
        ],
      },
    });
    renderPage("/hub/reglages/semos-outlets");
    await screen.findByRole("heading", { level: 4, name: "Godet" });
    fireEvent.click(screen.getByRole("button", { name: "+ Ajouter un débouché" }));
    const pole = screen.getByLabelText("Pôle");
    await waitFor(() => expect(pole).toHaveFocus());
    fireEvent.change(pole, { target: { value: "2" } });
    const form = screen.getByRole("form", { name: "Nouveau débouché" });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(within(form).getByLabelText("Débouché")).toHaveFocus());
    fireEvent.change(within(form).getByLabelText("Débouché"), { target: { value: "Visite" } });
    fireEvent.change(within(form).getByLabelText("Prix en Semos"), { target: { value: "2" } });
    fireEvent.change(within(form).getByLabelText("Stock (nombre de bons)"), { target: { value: "3" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 4, name: "Visite" })).toHaveFocus());
    expect(calls.find((c) => c.method === "POST")?.body).toMatchObject({ semos_outlet: { pole_id: 2, title: "Visite", price: "2", stock: "3", active: true } });
    expect(announcement()).toHaveTextContent("Débouché « Visite » ajouté.");
  });

  it("an empty catalogue offers the ratified one; the hub not open yet says so", async () => {
    const calls = stub("semos-outlets", "hub_reglages_semos_outlets", { ...structuredClone(SEMOS), open: false, catalogue: [], pending: [], closed: [] }, {
      replies: { "POST /api/v1/hub_settings/semos_outlets/seed_ratified": [{ semos_outlets: [{}, {}] }, 201] },
    });
    renderPage("/hub/reglages/semos-outlets");
    expect(await screen.findByText(/Les Semos ne sont pas encore ouverts dans ce hub/)).toBeInTheDocument();
    expect(screen.getByText("Aucun bon en attente.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Poser le catalogue ratifié" }));
    await waitFor(() => expect(announcement()).toHaveTextContent("2 débouchés posés, retirés de la vente : relis-les avant de les ouvrir."));
    expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/seed_ratified"))).toBe(true);
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "Le catalogue" })).toHaveFocus());
  });
});

describe("Hub settings: Marketplace", () => {
  it("choose the moderators by searching, set the cap, save: one request, the focus stays", async () => {
    const calls = stub("marketplace", "hub_reglages_marketplace", structuredClone(MARKET), {
      replies: { "PATCH /api/v1/hub_settings/marketplace": [{}, 200, (s) => Object.assign(s, { moderator_ids: [3, 4], monthly_reward_cap: 3 })] },
    });
    renderPage("/hub/reglages/marketplace");
    await screen.findByRole("group", { name: "Modérateurs" });
    expect(screen.getByText("Retenus (1) : Jeanne Dupont.")).toBeInTheDocument();
    const count = () => screen.getAllByRole("status").find((n) => n.className === "sr-only")!;
    expect(count()).toBeEmptyDOMElement();
    fireEvent.change(screen.getByLabelText("Chercher un membre"), { target: { value: "zz" } });
    expect(count()).toHaveTextContent("Personne ne correspond.");
    fireEvent.change(screen.getByLabelText("Chercher un membre"), { target: { value: "exemple" } });
    expect(count()).toHaveTextContent("2 membres affichés.");
    fireEvent.change(screen.getByLabelText("Chercher un membre"), { target: { value: "eloi" } });
    expect(count()).toHaveTextContent("1 membre affiché.");
    expect(screen.queryByRole("checkbox", { name: /Jeanne Dupont/ })).toBeNull();
    fireEvent.click(screen.getByRole("checkbox", { name: /Éloi Martin/ }));
    const cap = screen.getByLabelText("Récompenses par membre et par mois");
    expect(cap).toHaveAttribute("inputmode", "numeric");

    fireEvent.change(cap, { target: { value: "trois" } });
    const save = screen.getByRole("button", { name: "Enregistrer" });
    fireEvent.click(save);
    await waitFor(() => expect(cap).toHaveFocus());
    expect(cap).toHaveAccessibleDescription("Le plafond doit être un nombre entier, 0 ou plus.");
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);

    fireEvent.change(cap, { target: { value: "3" } });
    save.focus();
    fireEvent.click(save);
    await waitFor(() => expect(announcement()).toHaveTextContent("Réglages de la marketplace enregistrés."));
    expect(calls.find((c) => c.method === "PATCH")?.body).toEqual({ moderator_ids: [3, 4], monthly_reward_cap: "3" });
    expect(save).toHaveFocus();
  });

  it("a cap refused by the server comes back on its field", async () => {
    stub("marketplace", "hub_reglages_marketplace", structuredClone(MARKET), {
      replies: {
        "PATCH /api/v1/hub_settings/marketplace": [
          { error: { code: "invalid", field: "monthly_reward_cap", messages: ["Le plafond doit être un nombre entier, 0 ou plus."] } },
          422,
        ],
      },
    });
    renderPage("/hub/reglages/marketplace");
    const cap = await screen.findByLabelText("Récompenses par membre et par mois");
    fireEvent.change(cap, { target: { value: "99999999999999999999" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(cap).toHaveFocus());
    expect(cap).toHaveAttribute("aria-invalid", "true");
  });
});
