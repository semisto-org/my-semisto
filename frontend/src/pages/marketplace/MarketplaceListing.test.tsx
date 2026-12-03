import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ListingPage } from "../../api/myMarketplaceListing";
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

const PAGE: ListingPage = {
  id: 5, hub: null, kind: "product", kind_label: "Produit", status: "published", validated: true,
  title: "Figuier greffé", price: { semos: "1 Semos", donation: "20 € de don à Semisto" },
  location: "Retrait à Yvoir", online: false, stock: "5 disponibles",
  description_html: "<div>Un <strong>figuier</strong> de trois ans.</div><h1>Variété</h1>",
  photos: [{ id: 11, url: "/rails/active_storage/a.jpg" }, { id: 12, url: "/rails/active_storage/b.jpg" }],
  author: { id: 9, name: "Camille Fictive", initials: "CF", avatar_url: null, directory_url: "/my/directory/9" },
  mine: false, withdrawal_reason: null, reward: null, moderator: false, can_request: true,
};

type Reply = { status: number; body: unknown };

function stub({ page = PAGE, gesture = null as Reply | null, notFound = false } = {}) {
  const calls: { url: string; method: string }[] = [];
  let current: ListingPage = structuredClone(page);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method });
      const reply = (r: Reply) => Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
      if (url.endsWith("/me")) return reply({ status: 200, body: ME });
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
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
    expect(screen.getByRole("link", { name: "‹ Toute la marketplace" })).toHaveAttribute("href", "/marketplace");
  });

  it("someone else's listing: « Je prends » opens the v1 request; no owner actions", async () => {
    stub();
    renderPage();
    const request = await screen.findByRole("region", { name: "Je prends" });
    expect(within(request).getByRole("link", { name: "Faire ma demande" })).toHaveAttribute("href", "/my/marketplace/5");
    expect(screen.queryByTestId("marketplace-owner-actions")).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Valider ou retirer cette annonce" })).not.toBeInTheDocument();
  });

  it("a moderator gets the v1 moderation link", async () => {
    stub({ page: { ...PAGE, moderator: true } });
    renderPage();
    expect(await screen.findByRole("link", { name: "Valider ou retirer cette annonce" })).toHaveAttribute("href", "/my/marketplace/5");
  });

  it("not yet validated, archived, withdrawn: the v1 notice at the top, with the reason", async () => {
    stub({ page: { ...PAGE, validated: false } });
    renderPage();
    expect(await screen.findByTestId("marketplace-pending-notice")).toHaveTextContent("Pas encore validée.");
    cleanup();
    vi.unstubAllGlobals();

    stub({ page: { ...PAGE, mine: true, can_request: false, status: "archived" } });
    renderPage();
    expect(await screen.findByTestId("marketplace-archived-notice")).toHaveTextContent("Toi seul la vois encore.");
    cleanup();
    vi.unstubAllGlobals();

    stub({ page: { ...PAGE, mine: true, can_request: false, status: "withdrawn", validated: false, withdrawal_reason: "Sans lien avec le jardin-forêt." } });
    renderPage();
    const notice = await screen.findByTestId("marketplace-withdrawn-notice");
    expect(notice).toHaveTextContent("Tu peux la corriger puis la remettre en ligne.");
    expect(within(notice).getByTestId("marketplace-withdrawal-reason")).toHaveTextContent("Sans lien avec le jardin-forêt.");
    expect(screen.getByText("Retirée par la modération")).toBeInTheDocument();
  });

  it("my listing: edit in v2; withdraw asks first, then « Remettre en ligne » takes the focus and the message is said", async () => {
    const calls = stub({ page: { ...PAGE, mine: true, can_request: false, reward: "Validée : 0,1 Semos t'a été versé." } });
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
    await waitFor(() => expect(screen.getByRole("button", { name: "Retirer de la marketplace" })).toHaveFocus());
    await waitFor(() => expect(screen.getByTestId("marketplace-status-message")).toHaveTextContent("Ton annonce est de nouveau en ligne."));
    expect(calls.filter((c) => c.method === "PATCH").map((c) => c.url.split("/").pop())).toEqual(["archive", "republish"]);
  });

  it("a refused gesture is said in an alert that takes the focus", async () => {
    stub({
      page: { ...PAGE, mine: true, can_request: false, status: "archived" },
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
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Figuier greffé" })).toHaveFocus());
  });

  it("arriving from the form with its message: the title takes the focus", async () => {
    stub({ page: { ...PAGE, mine: true, can_request: false } });
    renderPage({ pathname: "/marketplace/5", state: { message: "Ton annonce est à jour." } });
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Figuier greffé" })).toHaveFocus());
    await waitFor(() => expect(screen.getByTestId("message-navigation")).toHaveTextContent("Ton annonce est à jour."));
  });

  it("not found: said plainly", async () => {
    stub({ notFound: true });
    renderPage();
    expect(await screen.findByTestId("marketplace-listing-not-found")).toHaveTextContent("Annonce introuvable");
  });
});
