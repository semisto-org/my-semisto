import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TypeRecord } from "../../api/academyTypes";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const RECORD: TypeRecord = {
  id: 4, nom: "Taille des fruitiers", description: "Deux jours de taille", notes: "<p>Prévoir des sécateurs</p>", notes_editable: true,
  notes_source_html: "<p>Prévoir des sécateurs</p>", site_web: "https://www.semisto.org/taille", question: { texte: "Ton verger ?", obligatoire: true },
  experience: false, couleur: "#EF4444", couleurs: [{ hex: "#EF4444", nom: "Rouge" }, { hex: "#22C55E", nom: "Vert" }],
  tarifs: [{ libelle: "Participation", prix_cents: 9500, acompte_cents: 3000, places: null }], packs: [], formateurs: [], formateurs_proposables: [],
  emails: [{ cle: "confirmation", libelle: "Confirmation d'inscription", actif: true }],
  modele_couts: { renseigne: false, participants: null, cout_total_cents: null, cout_par_place_cents: null, prix_conseille_cents: null, prix_pratique_cents: null, seuil_participants: null, marge_pourcent: 20 },
  sessions_rattachees: 0, etapes: 0,
  liens: { catalogue: "/app/academy/types", workflow: "/app/academy/types/4/workflow", activite: "/app/academy/types/4/sessions", modele_couts: "/app/academy/types/4/costs" },
};

function stub(record: TypeRecord = RECORD) {
  const writings: { methode: string; url: string }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(["academio"]));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") {
        writings.push({ methode: init.method, url: url.replace(/^\/api\/v1/, "") });
        return ok({ type: { id: 4 } });
      }
      if (url.endsWith("/my/academy/types/4")) return ok({ academy_type: record });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return writings;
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

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Academy, la fiche d'un type d'activité", () => {
  it("sans retour : le fil passe par le catalogue, « Annuler » y revient, et enregistrer reste sur la fiche en l'annonçant", async () => {
    const writings = stub();
    const router = renderPage("/academy/types/4");
    await screen.findByRole("button", { name: "Enregistrer" });
    const thread = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(thread).getByRole("link", { name: "Types d'activité" })).toHaveAttribute("href", "/academy/types");
    expect(screen.getByRole("link", { name: "Annuler" })).toHaveAttribute("href", "/academy/types");
    // Le saut vers le modèle de coûts (v1 `jump-cost-model`) et son résumé sur la même page.
    expect(screen.getByRole("link", { name: "Workflow à définir" })).toHaveAttribute("href", "/academy/types/4/workflow");
    expect(screen.getByRole("link", { name: "Voir les sessions" })).toHaveAttribute("href", "/academy/types/4/sessions");
    expect(screen.getByRole("link", { name: "Modèle de coûts" })).toHaveAttribute("href", "#modele-couts");
    expect(screen.getByRole("heading", { name: "Modèle de coûts" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "PATCH", url: "/academio/types/4" }]));
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "Type d'activité enregistré.")).toBe(true));
    expect(router.state.location.pathname).toBe("/academy/types/4");
  });

  it("ouverte depuis la page de l'activité (?return_to=activity) : le fil, « Annuler » et l'enregistrement y ramènent", async () => {
    const writings = stub();
    const router = renderPage("/academy/types/4?return_to=activity");
    await screen.findByRole("button", { name: "Enregistrer" });
    const thread = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(thread).getByRole("link", { name: "Taille des fruitiers" })).toHaveAttribute("href", "/academy/types/4/sessions");
    expect(within(thread).queryByRole("link", { name: "Types d'activité" })).toBeNull();
    expect(screen.getByRole("link", { name: "Annuler" })).toHaveAttribute("href", "/academy/types/4/sessions");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings).toEqual([{ methode: "PATCH", url: "/academio/types/4" }]));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/types/4/sessions"));
  });
  it("des notes que l'éditeur ne sait pas garder (vidéo, cadre) : montrées telles quelles, avec un lien vers la page v1 qui les édite", async () => {
    stub({ ...RECORD, notes: "<p>Voir la démonstration</p>", notes_editable: false, notes_source_html: null });
    renderPage("/academy/types/4");
    await screen.findByRole("button", { name: "Enregistrer" });
    expect(screen.getByText("Voir la démonstration")).toBeInTheDocument();
    const link = screen.getByRole("link", { name: "Modifier les notes dans l'ancienne version" });
    expect(link).toHaveAttribute("href", "/academio/types/4/edit");
    expect(link.className).toContain("min-h-11");
    cleanup();
    stub();
    renderPage("/academy/types/4");
    await screen.findByRole("button", { name: "Enregistrer" });
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
  });
});
