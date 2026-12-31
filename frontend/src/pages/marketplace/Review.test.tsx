import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Review as Data } from "../../api/marketplaceReview";
import { renderPage } from "../../test/hubSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// Personnes fictives.
const announcement = (id: number, title: string, author: string) => ({
  id, kind: "product" as const, kind_label: "Produit", title,
  author: { id: id + 100, name: author, initials: "XX", avatar_url: null },
  published_on: "2 décembre 2026", price: "1 Semos le figuier", excerpt: "Un figuier de trois ans.", photo_url: null, validated: false,
});

const FILE: Data = {
  title: "Annonces à relire",
  hint: "Les annonces en ligne que la modération n'a pas encore relues.",
  empty: "Rien à relire pour le moment.",
  listings: [announcement(5, "Figuier greffé", "Camille Fictive"), announcement(6, "Cours de greffe", "Noé Dubois")],
};

type Answer = { status: number; body: unknown };

function stub({ file = FILE, refusal: refusal = null as Answer | null, gesture: action = null as Answer | null } = {}) {
  const calls: { url: string; method: string; body?: unknown }[] = [];
  let current = structuredClone(file);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method, body: init.body ? JSON.parse(String(init.body)) : undefined });
      const rep = (r: Answer) => Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
      if (url.endsWith("/me")) {
        return rep({ status: 200, body: { me: { id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member", current_hub: { id: 1, name: "Semisto Wallonie" }, hubs: [], grants: [] } } });
      }
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (refusal && url.includes("/my/marketplace/review")) return rep(refusal);
      const m = url.match(/\/my\/marketplace\/review\/(\d+)\/(approve|withdraw)$/);
      if (m && method === "PATCH") {
        if (action) return rep(action);
        current = { ...current, listings: current.listings.filter((l) => l.id !== Number(m[1])) };
        const notice = m[2] === "approve" ? "Annonce validée." : "Annonce retirée. Camille Fictive reçoit le motif par email.";
        return rep({ status: 200, body: { marketplace_review: current, notice } });
      }
      if (url.endsWith("/my/marketplace/review")) return rep({ status: 200, body: { marketplace_review: current } });
      return rep({ status: 200, body: {} });
    }),
  );
  return { calls };
}

describe("La file « À relire » de la marketplace", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("liste les annonces des autres, chacune avec son auteur, son prix et ses gestes", async () => {
    stub();
    renderPage("/marketplace/review");
    const items = await screen.findAllByTestId("marketplace-review-item");
    expect(screen.getByRole("heading", { level: 1, name: "Annonces à relire" })).toBeInTheDocument();
    expect(items).toHaveLength(2);
    expect(items[0]).toHaveTextContent("Produit · Par Camille Fictive · 2 décembre 2026");
    expect(within(items[0]!).getByRole("link", { name: "Figuier greffé" })).toHaveAttribute("href", "/marketplace/5");
    expect(items[0]).toHaveTextContent("1 Semos le figuier");
    expect(within(items[0]!).getByRole("button", { name: "Valider l'annonce" })).toBeInTheDocument();
    expect(within(items[0]!).getByRole("button", { name: "Retirer l'annonce" })).toBeInTheDocument();
  });

  it("valider : la carte quitte la file, la phrase se dit, le focus revient au titre", async () => {
    const { calls } = stub();
    renderPage("/marketplace/review");
    const first = (await screen.findAllByTestId("marketplace-review-item"))[0]!;
    fireEvent.click(within(first).getByRole("button", { name: "Valider l'annonce" }));
    await waitFor(() => expect(screen.getAllByTestId("marketplace-review-item")).toHaveLength(1));
    expect(calls.some((c) => c.method === "PATCH" && c.url.endsWith("/my/marketplace/review/5/approve"))).toBe(true);
    await waitFor(() => expect(screen.getByTestId("marketplace-review-message")).toHaveTextContent("Annonce validée."));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Annonces à relire" })));
  });

  it("retirer demande un motif : champ vide = erreur rattachée au champ, sans appel ; puis le motif part", async () => {
    const { calls } = stub();
    renderPage("/marketplace/review");
    const first = (await screen.findAllByTestId("marketplace-review-item"))[0]!;
    fireEvent.click(within(first).getByRole("button", { name: "Retirer l'annonce" }));
    fireEvent.click(within(first).getByRole("button", { name: "Retirer et prévenir l'auteur" }));
    const field = within(first).getByRole("textbox", { name: "Le motif, envoyé à l'auteur" });
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field).toHaveAttribute("aria-describedby");
    expect(within(first).getByRole("alert")).toHaveTextContent("Indique le motif du retrait");
    expect(document.activeElement).toBe(field);
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);

    fireEvent.change(field, { target: { value: "Pas de lien avec la forêt comestible." } });
    fireEvent.click(within(first).getByRole("button", { name: "Retirer et prévenir l'auteur" }));
    await waitFor(() => expect(screen.getAllByTestId("marketplace-review-item")).toHaveLength(1));
    expect(calls.find((c) => c.method === "PATCH")!.body).toEqual({ withdrawal_reason: "Pas de lien avec la forêt comestible." });
    await waitFor(() => expect(screen.getByTestId("marketplace-review-message")).toHaveTextContent("Camille Fictive reçoit le motif par email."));
  });

  it("422 reason_required du serveur : le champ passe en erreur et l'alerte lui est rattachée ; un refus de validation ne l'est pas", async () => {
    stub({ gesture: { status: 422, body: { error: { code: "reason_required", message: "Indique le motif du retrait : l'auteur le recevra." } } } });
    renderPage("/marketplace/review");
    const first = (await screen.findAllByTestId("marketplace-review-item"))[0]!;
    fireEvent.click(within(first).getByRole("button", { name: "Retirer l'annonce" }));
    const field = within(first).getByRole("textbox", { name: "Le motif, envoyé à l'auteur" });
    fireEvent.change(field, { target: { value: "Motif" } });
    fireEvent.click(within(first).getByRole("button", { name: "Retirer et prévenir l'auteur" }));
    expect(await within(first).findByRole("alert")).toHaveTextContent("Indique le motif du retrait");
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field).toHaveAttribute("aria-describedby", within(first).getByRole("alert").id);

    fireEvent.click(within(first).getByRole("button", { name: "Valider l'annonce" }));
    await waitFor(() => expect(field).not.toHaveAttribute("aria-describedby"));
  });

  it("un refus du serveur (sa propre annonce) se dit, la carte reste", async () => {
    stub({ gesture: { status: 403, body: { error: { code: "own_listing", message: "Tu ne modères pas tes propres annonces : un autre modérateur s'en charge." } } } });
    renderPage("/marketplace/review");
    const first = (await screen.findAllByTestId("marketplace-review-item"))[0]!;
    fireEvent.click(within(first).getByRole("button", { name: "Valider l'annonce" }));
    expect(await within(first).findByRole("alert")).toHaveTextContent("Tu ne modères pas tes propres annonces");
    expect(screen.getAllByTestId("marketplace-review-item")).toHaveLength(2);
    await waitFor(() => expect(document.activeElement).toBe(within(first).getByRole("alert")));
  });

  it("file vide : la phrase de la v1 ; non modérateur : page introuvable", async () => {
    stub({ file: { ...FILE, listings: [] } });
    renderPage("/marketplace/review");
    expect(await screen.findByTestId("marketplace-review-empty")).toHaveTextContent("Rien à relire pour le moment.");
    cleanup();
    vi.unstubAllGlobals();

    stub({ refusal: { status: 404, body: { error: { code: "not_found" } } } });
    renderPage("/marketplace/review");
    expect(await screen.findByRole("heading", { name: "Page introuvable" })).toBeInTheDocument();
  });
});
