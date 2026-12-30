import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ListingPage } from "../../api/myMarketplaceListing";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

// Fictitious people.
const ME = {
  me: {
    id: 1, name: "Léa Exemple", first_name: "Léa", last_name: "Exemple", email: "lea.exemple@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const PAGE: ListingPage = {
  id: 5, hub: null, kind: "product", kind_label: "Produit", status: "published", validated: true,
  title: "Figuier greffé", price: { semos: "1 Semos", donation: "20 € de don à Semisto" },
  location: "Retrait à Yvoir", online: false, stock: "5 disponibles",
  description_html: "<div>Un <strong>figuier</strong> de trois ans.</div><h1>Variété</h1>",
  photos: [{ id: 11, url: "/rails/active_storage/a.jpg" }, { id: 12, url: "/rails/active_storage/b.jpg" }],
  author: { id: 9, name: "Camille Fictive", initials: "CF", avatar_url: null, directory_url: "/my/directory/9" },
  mine: false, withdrawal_reason: null, reward: null, moderator: false, can_edit: false, can_request: true,
  request: {
    booked: [], open_order: null, sold_out: false, rental: false, today: "2026-12-03", max_quantity: 5,
    payment_kinds: [{ value: "semos", label: "1 Semos" }, { value: "donation", label: "20 € de don à Semisto" }],
    seller_first_name: "Camille", message_label: "Un mot pour Camille", message_placeholder: "Ex. Je peux passer samedi matin.",
    hint: "Camille accepte d'abord. Rien n'est payé avant que tu confirmes « Reçu ».",
  },
};

type Reply = { status: number; body: unknown };

function stub({ page = PAGE, gesture = null as Reply | null, notFound = false, order = null as Reply | null } = {}) {
  const calls: { url: string; method: string; body?: unknown }[] = [];
  let current: ListingPage = structuredClone(page);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method, body: init.body ? JSON.parse(String(init.body)) : undefined });
      const reply = (r: Reply) => Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
      if (url.endsWith("/me")) return reply({ status: 200, body: ME });
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.endsWith("/my/marketplace/listings/5/exchanges") && method === "POST")
        return reply(order ?? { status: 201, body: { marketplace_order: { id: 77, message: "Ta demande est envoyée à Camille Fictive." } } });
      if (url.endsWith("/my/marketplace/exchanges/77")) return reply({ status: 404, body: { error: { code: "not_found" } } });
      const archive = url.match(/\/my\/marketplace\/listings\/5\/(archive|republish)$/);
      if (archive && method === "PATCH") {
        if (gesture) return reply(gesture);
        const status = archive[1] === "archive" ? "archived" : "published";
        current = { ...current, status };
        const message = status === "archived" ? "Ton annonce est retirée de la marketplace." : "Ton annonce est de nouveau en ligne.";
        return reply({ status: 200, body: { marketplace_listing: { id: 5, status, message } } });
      }
      if (url.endsWith("/my/marketplace/listings/5")) {
        if (notFound) return reply({ status: 404, body: { error: { code: "not_found" } } });
        return reply({ status: 200, body: { marketplace_listing_page: current } });
      }
      return reply({ status: 404, body: { error: { code: "not_found" } } });
    }),
  );
  return calls;
}

function renderPage(entry: string | { pathname: string; state: unknown } = "/marketplace/5") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Marketplace listing page", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("reads like v1: kind, status, title, price, place, quantity, who offers it, the photos and the description", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Figuier greffé" })).toBeInTheDocument();
    expect(screen.getByText("Produit")).toBeInTheDocument();
    expect(screen.getByText("Validée")).toBeInTheDocument();
    expect(screen.getByTestId("marketplace-price")).toHaveTextContent("1 Semosou 20 € de don à Semisto");
    expect(screen.getByTestId("marketplace-details")).toHaveTextContent("Retrait à Yvoir5 disponibles");
    expect(screen.getAllByTestId("marketplace-photo").map((i) => i.getAttribute("alt"))).toEqual(["Photo 1 de l'annonce", "Photo 2 de l'annonce"]);
    const author = screen.getByRole("region", { name: "Proposé par" });
    expect(within(author).getByText("Camille Fictive")).toBeInTheDocument();
    expect(within(author).getByRole("link", { name: "Voir sa fiche dans l'annuaire" })).toHaveAttribute("href", "/my/directory/9");
    const description = screen.getByRole("region", { name: "Description" });
    expect(within(description).getByText("figuier")).toBeInTheDocument();
    // A heading written in the description sits under the section's own heading.
    expect(within(description).getByRole("heading", { name: "Variété" }).tagName).toBe("H3");
    expect(screen.getByRole("link", { name: "Marketplace" })).toHaveAttribute("href", "/marketplace");
  });

  it("someone else's listing: « Je prends » asks here, in Semos or as a donation; no owner actions", async () => {
    const calls = stub();
    const router = renderPage();
    const request = await screen.findByRole("region", { name: "Je prends" });
    expect(screen.queryByTestId("marketplace-owner-actions")).not.toBeInTheDocument();
    expect(screen.queryByTestId("marketplace-moderator")).not.toBeInTheDocument();
    const quantity = within(request).getByRole("spinbutton", { name: "Quantité" });
    expect(quantity).toHaveAttribute("max", "5");
    fireEvent.change(quantity, { target: { value: "2" } });
    expect(within(request).getByRole("radio", { name: "1 Semos" })).toBeChecked();
    fireEvent.click(within(request).getByRole("radio", { name: "20 € de don à Semisto" }));
    fireEvent.change(within(request).getByRole("textbox", { name: "Un mot pour Camille" }), { target: { value: "Samedi ?" } });
    const send = within(request).getByRole("button", { name: "Envoyer ma demande" });
    expect(send).toHaveAccessibleDescription("Camille accepte d'abord. Rien n'est payé avant que tu confirmes « Reçu ».");
    fireEvent.click(send);
    await waitFor(() => expect(router.state.location.pathname).toBe("/marketplace/orders/77"));
    // The Shell reads the message, then clears it from the history entry: what counts is that it is said.
    await waitFor(() => expect(screen.getByTestId("message-navigation")).toHaveTextContent("Ta demande est envoyée à Camille Fictive."));
    expect(calls.find((c) => c.method === "POST")?.body).toEqual({ quantity: 2, payment_kind: "donation", message: "Samedi ?" });
  });

  it("a rental asks for its dates; a single day sends the same date twice", async () => {
    const calls = stub({ page: { ...PAGE, kind: "rental", request: { ...PAGE.request!, rental: true, booked: ["Du 10 au 12 décembre 2026 (3 journées)"], payment_kinds: [{ value: "semos", label: "1 Semos" }] } } });
    renderPage();
    const request = await screen.findByRole("region", { name: "Je prends" });
    expect(within(request).getByTestId("marketplace-booked")).toHaveTextContent("Du 10 au 12 décembre 2026 (3 journées)");
    expect(within(request).queryByRole("radio")).not.toBeInTheDocument();
    const from = within(request).getByLabelText("Du");
    expect(from).toHaveAttribute("min", "2026-12-03");
    fireEvent.change(from, { target: { value: "2026-12-20" } });
    fireEvent.click(within(request).getByRole("button", { name: "Envoyer ma demande" }));
    await waitFor(() => expect(calls.find((c) => c.method === "POST")?.body).toEqual({ starts_on: "2026-12-20", ends_on: "2026-12-20", payment_kind: "semos", message: "" }));
  });

  it("a refused request is said in its v1 sentence, in an alert that takes the focus, again on a second refusal", async () => {
    stub({ order: { status: 422, body: { error: { code: "order_refused", message: "Il n'en reste que 2" } } } });
    renderPage();
    const request = await screen.findByRole("region", { name: "Je prends" });
    const send = within(request).getByRole("button", { name: "Envoyer ma demande" });
    fireEvent.click(send);
    const alert = await within(request).findByRole("alert");
    expect(alert).toHaveTextContent("Il n'en reste que 2.");
    await waitFor(() => expect(alert).toHaveFocus());
    fireEvent.click(send);
    await waitFor(() => expect(within(request).getByRole("alert")).not.toBe(alert));
    await waitFor(() => expect(within(request).getByRole("alert")).toHaveFocus());
  });

  it("a refusal about the quantity is said under it, the field takes the focus, again on a second refusal", async () => {
    stub({ order: { status: 422, body: { error: { code: "order_refused", message: "Il n'en reste que 2", field: "quantity" } } } });
    renderPage();
    const request = await screen.findByRole("region", { name: "Je prends" });
    const quantity = within(request).getByRole("spinbutton", { name: "Quantité" });
    fireEvent.change(quantity, { target: { value: "4" } });
    fireEvent.click(within(request).getByRole("button", { name: "Envoyer ma demande" }));
    await waitFor(() => expect(quantity).toHaveAttribute("aria-invalid", "true"));
    expect(quantity).toHaveAccessibleDescription("Il n'en reste que 2.");
    const first = within(request).getByRole("alert");
    await waitFor(() => expect(quantity).toHaveFocus());
    fireEvent.submit(quantity.closest("form")!);
    await waitFor(() => expect(within(request).getByRole("alert")).not.toBe(first));
    expect(within(request).getByRole("alert")).toHaveTextContent("Il n'en reste que 2.");
    await waitFor(() => expect(quantity).toHaveFocus());
  });

  it("my request still open: its state and a link to it, no second form", async () => {
    stub({ page: { ...PAGE, request: { ...PAGE.request!, open_order: { id: 77, text: "Tu as déjà une demande pour cette annonce : en attente du vendeur." } } } });
    renderPage();
    const request = await screen.findByRole("region", { name: "Je prends" });
    expect(request).toHaveTextContent("Tu as déjà une demande pour cette annonce : en attente du vendeur.");
    expect(within(request).getByRole("link", { name: "Voir ma demande" })).toHaveAttribute("href", "/marketplace/orders/77");
    expect(within(request).queryByRole("button")).not.toBeInTheDocument();
  });

  it("a moderator validates or withdraws here, no more v1 link", async () => {
    stub({ page: { ...PAGE, moderator: true, validated: false } });
    renderPage();
    const moderation = await screen.findByTestId("marketplace-moderator");
    expect(within(moderation).getByRole("button", { name: "Valider l'annonce" })).toBeInTheDocument();
    expect(within(moderation).getByRole("button", { name: "Retirer l'annonce" })).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Valider ou retirer cette annonce" })).not.toBeInTheDocument();
  });

  it("an admin of the hub corrects someone else's listing, published or withdrawn; a designated moderator does not", async () => {
    stub({ page: { ...PAGE, moderator: true, can_edit: true } });
    renderPage();
    const moderation = await screen.findByTestId("marketplace-moderator");
    expect(within(moderation).getByRole("link", { name: "Modifier l'annonce" })).toHaveAttribute("href", "/marketplace/5/edit");
    cleanup();
    vi.unstubAllGlobals();

    stub({ page: { ...PAGE, status: "withdrawn", validated: false, withdrawal_reason: "Doublon.", can_edit: true, can_request: false, request: null } });
    renderPage();
    expect(await screen.findByRole("link", { name: "Modifier l'annonce" })).toHaveAttribute("href", "/marketplace/5/edit");
    cleanup();
    vi.unstubAllGlobals();

    stub({ page: { ...PAGE, moderator: true } });
    renderPage();
    await screen.findByTestId("marketplace-moderator");
    expect(screen.queryByRole("link", { name: "Modifier l'annonce" })).not.toBeInTheDocument();
  });

  it("a moderator withdraws the listing: the moderation block goes away, the focus lands on the title and the sentence stays", async () => {
    // Après le retrait, la relecture dit « withdrawn » et moderator faux.
    let page: ListingPage = { ...PAGE, moderator: true, validated: true };
    const calls: string[] = [];
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
        const method = init.method ?? "GET";
        calls.push(`${method} ${url}`);
        const reply = (status: number, body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status }));
        if (url.endsWith("/me")) return reply(200, ME);
        const tableOfContents = answerEmptyTableOfContents(url);
        if (tableOfContents) return tableOfContents;
        if (url.endsWith("/my/marketplace/review/5/withdraw") && method === "PATCH") {
          page = { ...page, status: "withdrawn", validated: false, moderator: false, withdrawal_reason: "Sans lien." };
          return reply(200, { marketplace_review: { listings: [] }, notice: "Annonce retirée. Camille Fictive reçoit le motif par email." });
        }
        if (url.endsWith("/my/marketplace/listings/5")) return reply(200, { marketplace_listing_page: page });
        return reply(404, { error: { code: "not_found" } });
      }),
    );
    renderPage();
    const moderation = await screen.findByTestId("marketplace-moderator");
    fireEvent.click(within(moderation).getByRole("button", { name: "Retirer l'annonce" }));
    fireEvent.change(within(moderation).getByTestId("marketplace-withdrawal-reason-input"), { target: { value: "Sans lien." } });
    fireEvent.click(within(moderation).getByTestId("marketplace-withdraw-submit"));
    await waitFor(() => expect(screen.queryByTestId("marketplace-moderator")).not.toBeInTheDocument());
    expect(await screen.findByTestId("marketplace-withdrawn-notice")).toBeInTheDocument();
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Figuier greffé" })).toHaveFocus());
    await waitFor(() => expect(screen.getByTestId("marketplace-moderation-message")).toHaveTextContent("Annonce retirée. Camille Fictive reçoit le motif par email."));
  });

  it("not yet validated, archived, withdrawn: the v1 notice at the top, with the reason", async () => {
    stub({ page: { ...PAGE, validated: false } });
    renderPage();
    expect(await screen.findByTestId("marketplace-pending-notice")).toHaveTextContent("Pas encore validée.");
    cleanup();
    vi.unstubAllGlobals();

    stub({ page: { ...PAGE, mine: true, can_request: false, request: null, status: "archived" } });
    renderPage();
    expect(await screen.findByTestId("marketplace-archived-notice")).toHaveTextContent("Toi seul la vois encore.");
    cleanup();
    vi.unstubAllGlobals();

    stub({ page: { ...PAGE, mine: true, can_request: false, request: null, status: "withdrawn", validated: false, withdrawal_reason: "Sans lien avec le jardin-forêt." } });
    renderPage();
    const notice = await screen.findByTestId("marketplace-withdrawn-notice");
    expect(notice).toHaveTextContent("Tu peux la corriger puis la remettre en ligne.");
    expect(within(notice).getByTestId("marketplace-withdrawal-reason")).toHaveTextContent("Sans lien avec le jardin-forêt.");
    expect(screen.getByText("Retirée par la modération")).toBeInTheDocument();
  });

  it("my listing: edit in v2; withdraw asks first, then « Remettre en ligne » takes the focus and the message is said", async () => {
    const calls = stub({ page: { ...PAGE, mine: true, can_request: false, request: null, reward: "Validée : 0,1 Semos t'a été versé." } });
    renderPage();
    const actions = await screen.findByTestId("marketplace-owner-actions");
    expect(screen.getByTestId("marketplace-reward")).toHaveTextContent("0,1 Semos");
    expect(within(actions).getByRole("link", { name: "Modifier" })).toHaveAttribute("href", "/marketplace/5/edit");
    expect(screen.queryByRole("region", { name: "Je prends" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Voir sa fiche dans l'annuaire" })).not.toBeInTheDocument();

    const withdraw = within(actions).getByRole("button", { name: "Retirer de la marketplace" });
    fireEvent.click(withdraw);
    const confirm = screen.getByTestId("marketplace-archive-confirm");
    expect(confirm).toHaveTextContent("Retirer cette annonce de la marketplace ? Tu pourras la remettre en ligne.");
    // Escape closes the confirmation and gives the focus back.
    fireEvent.keyDown(confirm, { key: "Escape" });
    await waitFor(() => expect(withdraw).toHaveFocus());
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);

    fireEvent.click(withdraw);
    fireEvent.click(within(screen.getByTestId("marketplace-archive-confirm")).getByRole("button", { name: "Retirer de la marketplace" }));
    const republish = await screen.findByRole("button", { name: "Remettre en ligne" });
    await waitFor(() => expect(republish).toHaveFocus());
    await waitFor(() => expect(screen.getByTestId("marketplace-status-message")).toHaveTextContent("Ton annonce est retirée de la marketplace."));
    expect(screen.getByTestId("marketplace-archived-notice")).toBeInTheDocument();

    fireEvent.click(republish);
    await waitFocus("button", { name: "Retirer de la marketplace" });
    await waitFor(() => expect(screen.getByTestId("marketplace-status-message")).toHaveTextContent("Ton annonce est de nouveau en ligne."));
    expect(calls.filter((c) => c.method === "PATCH").map((c) => c.url.split("/").pop())).toEqual(["archive", "republish"]);
  });

  it("a refused gesture is said in an alert that takes the focus", async () => {
    stub({
      page: { ...PAGE, mine: true, can_request: false, request: null, status: "archived" },
      gesture: { status: 422, body: { error: { code: "invalid", message: "Indique un prix en Semos ou un don." } } },
    });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Remettre en ligne" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Indique un prix en Semos ou un don.");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("arriving from the grid, without a message: the title takes the focus, never <body>", async () => {
    stub();
    renderPage();
    await waitFocus("heading", { level: 1, name: "Figuier greffé" });
  });

  it("arriving from the form with its message: the title takes the focus", async () => {
    stub({ page: { ...PAGE, mine: true, can_request: false, request: null } });
    renderPage({ pathname: "/marketplace/5", state: { message: "Ton annonce est à jour." } });
    await waitFocus("heading", { level: 1, name: "Figuier greffé" });
    await waitFor(() => expect(screen.getByTestId("message-navigation")).toHaveTextContent("Ton annonce est à jour."));
  });

  it("not found: said plainly", async () => {
    stub({ notFound: true });
    renderPage();
    expect(await screen.findByTestId("marketplace-listing-not-found")).toHaveTextContent("Annonce introuvable");
  });
});
