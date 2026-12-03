import { focusManager, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { OrderPage, OrderRow } from "../../api/myMarketplaceOrders";
import { repondreSommaireVide } from "../../test/sommaireVide";

// Fictitious people.
const ME = {
  me: {
    id: 1, name: "Léa Exemple", first_name: "Léa", last_name: "Exemple", email: "lea.exemple@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const ROW: OrderRow = {
  id: 77, role: "buyer", listing: { id: 5, title: "Figuier greffé" }, quantity: 2, period: null,
  other: { id: 9, name: "Camille Fictive" }, price: "2 Semos", status: "requested", status_label: "En attente du vendeur", created_on: "3 décembre 2026",
};

const NONE = { answer: null, receive: null, pay: null, cancel: false };

const BUYER: OrderPage = {
  ...ROW, heading: "Ta demande à Camille Fictive", next_step: "Camille doit d'abord accepter ta demande. Tu recevras un email.",
  payment_pending: null, payment_kind: "semos", message: { label: "Le mot de Léa Exemple", text: "Samedi ?" }, seller_note: null,
  gestures: { ...NONE, cancel: true },
};

const SELLER: OrderPage = {
  ...BUYER, role: "seller", heading: "Demande de Léa Exemple", other: { id: 1, name: "Léa Exemple" },
  next_step: "Léa attend ta réponse.", gestures: { ...NONE, answer: { note_label: "Un mot pour Léa (facultatif)" }, cancel: true },
};

const ACCEPTED: OrderPage = {
  ...BUYER, status: "accepted", status_label: "Acceptée", next_step: "Camille a accepté.",
  seller_note: { label: "Le mot de Camille Fictive", text: "Passe samedi." },
  gestures: { ...NONE, receive: { label: "Reçu : verser 2 Semos à Camille", confirm: "Tu as bien reçu ? 2 Semos partent tout de suite." }, cancel: true },
};

type Reply = { status: number; body: unknown };
type Call = { url: string; method: string; body?: unknown; key: string | null };

function stub({ refetched = null as OrderPage | null, page = BUYER, list = { incoming: [] as OrderRow[], outgoing: [ROW] }, gesture = [] as Reply[], pay = null as Reply | null } = {}) {
  const calls: Call[] = [];
  let current: OrderPage = structuredClone(page);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method, body: init.body ? JSON.parse(String(init.body)) : undefined, key: (init.headers as Record<string, string> | undefined)?.["Idempotency-Key"] ?? null });
      const reply = (r: Reply) => Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
      if (url.endsWith("/me")) return reply({ status: 200, body: ME });
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.endsWith("/my/marketplace/exchanges")) return reply({ status: 200, body: { marketplace_orders: list } });
      if (url.endsWith("/my/marketplace/exchanges/77/pay") && method === "POST")
        return reply(pay ?? { status: 200, body: { marketplace_order: { id: 77, checkout_url: "https://checkout.exemple.org/s/1" } } });
      const g = url.match(/\/my\/marketplace\/exchanges\/77\/(accept|refuse|cancel|receive)$/);
      if (g && method === "PATCH") {
        const next = gesture.shift();
        if (next) return reply(next);
        const verb = g[1] as "accept" | "refuse" | "cancel" | "receive";
        const status = ({ accept: "accepted", refuse: "refused", cancel: "cancelled", receive: "received" } as const)[verb];
        current = { ...current, status, status_label: status, gestures: NONE };
        return reply({ status: 200, body: { marketplace_order: { ...current, flash: `Fait : ${verb}.` } } });
      }
      if (/\/my\/marketplace\/exchanges\/77(\?paid=1)?$/.test(url)) {
        const served = current;
        if (refetched) current = refetched;
        return reply({ status: 200, body: { marketplace_order: served } });
      }
      return reply({ status: 404, body: { error: { code: "not_found" } } });
    }),
  );
  return calls;
}

function renderAt(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Mes échanges", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the list in two, as in v1: what I am asked, what I asked, each row opens the exchange", async () => {
    stub();
    renderAt("/marketplace/orders");
    const heading = await screen.findByRole("heading", { level: 1, name: "Mes échanges" });
    const incoming = await screen.findByRole("region", { name: "On me demande" });
    // Arriving on the page, the focus is on its title, never left on <body>.
    await waitFor(() => expect(heading).toHaveFocus());
    expect(incoming).toHaveTextContent("Personne ne t'a encore rien demandé.");
    const outgoing = screen.getByRole("region", { name: "J'ai demandé" });
    const row = within(outgoing).getByRole("link", { name: /2 × Figuier greffé/ });
    expect(row).toHaveAttribute("href", "/marketplace/orders/77");
    expect(row).toHaveTextContent("Camille Fictive · 2 Semos · 3 décembre 2026");
    expect(within(row).getByTestId("marketplace-order-status")).toHaveTextContent("En attente du vendeur");
  });

  it("arriving from « Je prends »: the exchange, the title takes the focus, the buyer's word", async () => {
    stub();
    renderAt({ pathname: "/marketplace/orders/77", state: { message: "Ta demande est envoyée à Camille Fictive." } } as unknown as string);
    const title = await screen.findByRole("heading", { level: 1, name: "2 × Figuier greffé" });
    await waitFor(() => expect(title).toHaveFocus());
    expect(within(title).getByRole("link", { name: "Figuier greffé" })).toHaveAttribute("href", "/marketplace/5");
    expect(screen.getByText("Ta demande à Camille Fictive")).toBeInTheDocument();
    expect(screen.getByTestId("marketplace-order-next")).toHaveTextContent("Camille doit d'abord accepter");
    expect(screen.getByTestId("marketplace-order-message")).toHaveTextContent("Samedi ?");
    expect(screen.queryByRole("button", { name: "Accepter" })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "‹ Mes échanges" })).toHaveAttribute("href", "/marketplace/orders");
  });

  it("opening an exchange from the list, without a message: the title takes the focus", async () => {
    stub();
    renderAt("/marketplace/orders");
    fireEvent.click(await screen.findByRole("link", { name: /2 × Figuier greffé/ }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "2 × Figuier greffé" })).toHaveFocus());
  });

  it("a refetch with changed data (the window coming back) leaves the focus where the person is typing", async () => {
    stub({ page: SELLER, refetched: { ...SELLER, next_step: "Léa attend toujours ta réponse." } });
    renderAt("/marketplace/orders/77");
    const note = await screen.findByRole("textbox", { name: "Un mot pour Léa (facultatif)" });
    await waitFor(() => expect(screen.getByRole("heading", { level: 1 })).toHaveFocus());
    note.focus();
    focusManager.setFocused(false);
    focusManager.setFocused(true);
    await waitFor(() => expect(screen.getByTestId("marketplace-order-next")).toHaveTextContent("Léa attend toujours ta réponse."));
    expect(note).toHaveFocus();
    focusManager.setFocused(undefined);
  });

  it("the seller accepts with a word: the v1 sentence is said and the focus goes to the title", async () => {
    const calls = stub({ page: SELLER });
    renderAt("/marketplace/orders/77");
    const note = await screen.findByRole("textbox", { name: "Un mot pour Léa (facultatif)" });
    fireEvent.change(note, { target: { value: "Passe samedi." } });
    fireEvent.click(screen.getByRole("button", { name: "Accepter" }));
    await waitFor(() => expect(screen.getByTestId("marketplace-order-flash")).toHaveTextContent("Fait : accept."));
    await waitFor(() => expect(screen.getByRole("heading", { level: 1 })).toHaveFocus());
    expect(screen.queryByRole("button", { name: "Accepter" })).not.toBeInTheDocument();
    expect(calls.find((c) => c.method === "PATCH")).toMatchObject({ url: expect.stringMatching(/\/accept$/), body: { seller_note: "Passe samedi." } });
  });

  it("« Reçu » asks first; a lost answer is retried under the same key, and the Semos leave once", async () => {
    const calls = stub({ page: ACCEPTED, gesture: [{ status: 500, body: { error: { code: "internal" } } }] });
    renderAt("/marketplace/orders/77");
    expect(await screen.findByTestId("marketplace-order-seller-note")).toHaveTextContent("Passe samedi.");
    const receive = screen.getByRole("button", { name: "Reçu : verser 2 Semos à Camille" });
    fireEvent.click(receive);
    const confirm = screen.getByTestId("marketplace-order-receive-confirm");
    expect(confirm).toHaveTextContent("Tu as bien reçu ? 2 Semos partent tout de suite.");
    const ok = within(confirm).getByRole("button", { name: "Confirmer « Reçu »" });
    await waitFor(() => expect(ok).toHaveFocus());
    fireEvent.click(ok);
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Le geste n'a pas pu aboutir. Réessaie.");
    await waitFor(() => expect(alert).toHaveFocus());

    fireEvent.click(screen.getByRole("button", { name: "Reçu : verser 2 Semos à Camille" }));
    fireEvent.click(within(screen.getByTestId("marketplace-order-receive-confirm")).getByRole("button", { name: "Confirmer « Reçu »" }));
    await waitFor(() => expect(screen.getByTestId("marketplace-order-flash")).toHaveTextContent("Fait : receive."));
    const keys = calls.filter((c) => c.method === "PATCH").map((c) => c.key);
    expect(keys).toHaveLength(2);
    expect(keys[0]).toMatch(/^[A-Za-z0-9_-]{16,100}$/);
    expect(keys[1]).toBe(keys[0]);
  });

  it("cancel asks first; « Garder l'échange » puts the focus back on the button", async () => {
    const calls = stub();
    renderAt("/marketplace/orders/77");
    const cancel = await screen.findByRole("button", { name: "Annuler l'échange" });
    fireEvent.click(cancel);
    const confirm = screen.getByTestId("marketplace-order-cancel-confirm");
    expect(confirm).toHaveTextContent("Annuler cet échange ? L'autre personne est prévenue par email.");
    fireEvent.click(within(confirm).getByRole("button", { name: "Garder l'échange" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Annuler l'échange" })).toHaveFocus());
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);

    fireEvent.click(screen.getByRole("button", { name: "Annuler l'échange" }));
    fireEvent.click(within(screen.getByTestId("marketplace-order-cancel-confirm")).getByRole("button", { name: "Annuler l'échange" }));
    await waitFor(() => expect(screen.getByTestId("marketplace-order-flash")).toHaveTextContent("Fait : cancel."));
  });

  it("a refusal from the server is said in its v1 sentence", async () => {
    stub({ page: SELLER, gesture: [{ status: 422, body: { error: { code: "order_refused", message: "Cette demande a déjà reçu une réponse" } } }] });
    renderAt("/marketplace/orders/77");
    fireEvent.click(await screen.findByRole("button", { name: "Refuser" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Cette demande a déjà reçu une réponse.");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("a donation is paid through Stripe as in v1; back with ?paid=1 the page says it waits for the confirmation", async () => {
    const assign = vi.fn();
    vi.stubGlobal("location", { ...window.location, assign });
    const page: OrderPage = { ...ACCEPTED, payment_kind: "donation", price: "20 € de don", gestures: { ...NONE, pay: { hint: "Paie ton don de 20 € à Semisto en ligne." }, cancel: true } };
    const calls = stub({ page });
    renderAt("/marketplace/orders/77");
    expect(await screen.findByText("Paie ton don de 20 € à Semisto en ligne.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Payer par carte" }));
    await waitFor(() => expect(assign).toHaveBeenCalledWith("https://checkout.exemple.org/s/1"));
    expect(calls.find((c) => c.method === "POST")?.body).toEqual({ method: "card" });
    cleanup();
    vi.unstubAllGlobals();

    const back = stub({ page: { ...page, payment_pending: "Merci ! Le paiement est en cours de confirmation." } });
    renderAt("/marketplace/orders/77?paid=1");
    const pending = await screen.findByTestId("marketplace-order-payment-pending");
    await waitFor(() => expect(pending).toHaveTextContent("Merci ! Le paiement est en cours de confirmation."));
    expect(pending).toHaveAttribute("role", "status");
    expect(back.some((c) => c.url.endsWith("/my/marketplace/exchanges/77?paid=1"))).toBe(true);
  });

  it("not mine: said plainly", async () => {
    stub();
    renderAt("/marketplace/orders/78");
    expect(await screen.findByRole("heading", { level: 1, name: "Échange introuvable" })).toBeInTheDocument();
  });
});
