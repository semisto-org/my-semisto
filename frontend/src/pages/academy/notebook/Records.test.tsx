import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { PromoCodeRecord, IdeaRecord } from "../../../api/academyIdeas";
import { answerEmptyTableOfContents } from "../../../test/emptyTableOfContents";

const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["academio"],
  },
};
const TABS = [
  { key: "activities", label: "Activités", url: "/app/academy" },
  { key: "ideas", label: "Idées", url: "/app/academy/ideas" },
  { key: "settings", label: "Réglages", url: "/app/academy/settings/promo-codes" },
];
const UNDER = [{ key: "promo_codes", label: "Codes promo", url: "/app/academy/settings/promo-codes" }];

const IDEA: IdeaRecord = {
  tabs: TABS, return_to: "/app/academy/ideas", categories: ["Atelier", "Visite"], notebook_tags: ["hiver"],
  idea: { id: 1, title: "Atelier greffe", category: "Atelier", tags: ["hiver", "verger"], notes: "<p>Au verger</p>", notes_editable: true, notes_source_html: "<p>Au verger</p>" },
};
const NEW_IDEA: IdeaRecord = { ...IDEA, idea: null };

const CODE: PromoCodeRecord = {
  tabs: TABS, subtabs: UNDER, return_to: "/app/academy/settings/promo-codes", uses: 0,
  offerable_activities: [{ id: 11, name: "Focus forêt comestible" }, { id: 12, name: "Greffe" }],
  code: { id: 4, code: "FOCUS790", label: "Anciens", kind: "price", percentage: "", removed_amount: "", target_price: "790", from: "", until: "2027-03-31", max_uses: "10", active: true, activities: [11], deletable: true },
};
const CODE_NEW: PromoCodeRecord = { ...CODE, code: null };
const CODE_SERVED: PromoCodeRecord = { ...CODE, uses: 3, code: { ...CODE.code!, deletable: false } };

function stub(answers: Record<string, unknown>) {
  const writings: { url: string; methode: string; body: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const method = init?.method ?? "GET";
      if (method !== "GET") {
        writings.push({ url: url.replace(/^.*\/api\/v1/, ""), methode: method, body: init?.body ? JSON.parse(init.body as string) : null });
        return ok(method === "DELETE" ? null : { idea: { id: 1 }, promo_code: { id: 4 } }, method === "DELETE" ? 204 : 200);
      }
      for (const [end, body] of Object.entries(answers)) if (url.includes(end)) return ok(body);
      return ok({});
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

describe("Academy, fiches d'une idée et d'un code promo", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("noter une idée : titre obligatoire, focus sur le champ fautif, puis POST et retour au carnet qui annonce", async () => {
    const writings = stub({ "/my/academy/ideas/new": { academy_idea: NEW_IDEA } });
    const router = renderPage("/academy/ideas/new");
    const title = await screen.findByLabelText("Titre");
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(title).toHaveAttribute("aria-invalid", "true");
    expect(title).toHaveAttribute("aria-describedby", "idee-titre-erreur");
    expect(document.activeElement).toBe(title);
    expect(writings).toHaveLength(0);

    fireEvent.change(title, { target: { value: "  Visite d'une forêt comestible " } });
    fireEvent.change(screen.getByLabelText("Catégorie"), { target: { value: "Visite" } });
    fireEvent.change(screen.getByLabelText("Tags"), { target: { value: "printemps, #verger ,," } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/ideas"));
    expect(writings).toEqual([
      { url: "/academio/ideas", methode: "POST", body: { title: "Visite d'une forêt comestible", category: "Visite", tags: ["printemps", "verger"], notes: "" } },
    ]);
    expect(router.state.location.state).toEqual({ announcement: "Idée notée dans le carnet." });
  });

  it("modifier une idée : le formulaire reprend l'idée, PATCH avec les notes d'origine, lien de retour en React", async () => {
    const writings = stub({ "/my/academy/ideas/1": { academy_idea: IDEA } });
    const router = renderPage("/academy/ideas/1");
    expect(await screen.findByLabelText("Titre")).toHaveValue("Atelier greffe");
    expect(screen.getByLabelText("Tags")).toHaveValue("hiver, verger");
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: "Idées" })).toHaveAttribute("href", "/academy/ideas");
    fireEvent.change(screen.getByLabelText("Titre"), { target: { value: "Atelier greffe d'hiver" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/ideas"));
    expect(writings).toHaveLength(1);
    expect(writings[0]).toMatchObject({ url: "/academio/ideas/1", methode: "PATCH", body: { title: "Atelier greffe d'hiver", category: "Atelier", tags: ["hiver", "verger"] } });
  });

  it("des notes que l'éditeur ne sait pas garder ne sont pas renvoyées", async () => {
    const record: IdeaRecord = { ...IDEA, idea: { ...IDEA.idea!, notes: "<p>Une vidéo</p>", notes_editable: false, notes_source_html: null } };
    const writings = stub({ "/my/academy/ideas/1": { academy_idea: record } });
    renderPage("/academy/ideas/1");
    await screen.findByLabelText("Titre");
    expect(screen.getByText(/ne sait pas garder/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings).toHaveLength(1));
    expect(writings[0]!.body).not.toHaveProperty("notes");
  });

  it("nouveau code promo : trois façons de réduire, validation, POST avec les activités choisies", async () => {
    const writings = stub({ "/my/academy/promo-codes/new": { academy_promo_code: CODE_NEW } });
    const router = renderPage("/academy/settings/promo-codes/new");
    const codeField = await screen.findByLabelText("Code");
    expect(screen.queryByRole("button", { name: "Supprimer" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(codeField).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(codeField);

    fireEvent.change(codeField, { target: { value: "PRINTEMPS25" } });
    fireEvent.click(screen.getByLabelText("Pourcentage de réduction"));
    fireEvent.change(screen.getByLabelText("Pourcentage"), { target: { value: "150" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(screen.getByLabelText("Pourcentage")).toHaveAttribute("aria-invalid", "true");
    expect(writings).toHaveLength(0);

    fireEvent.change(screen.getByLabelText("Pourcentage"), { target: { value: "20" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/settings/promo-codes"));
    expect(writings).toEqual([
      {
        url: "/academio/promo_codes",
        methode: "POST",
        body: { code: "PRINTEMPS25", label: "", discount_kind: "percent", percent_off: "20", amount_euros: "", starts_on: "", ends_on: "", max_uses: "", active: true, activity_ids: [] },
      },
    ]);
    expect(router.state.location.state).toEqual({ announcement: "Code promo créé." });
  });

  it("modifier un code à prix final : montant en euros, PATCH, puis suppression confirmée", async () => {
    const writings = stub({ "/my/academy/promo-codes/4": { academy_promo_code: CODE } });
    const router = renderPage("/academy/settings/promo-codes/4");
    expect(await screen.findByLabelText("Code")).toHaveValue("FOCUS790");
    expect(screen.getByLabelText("Prix final (euros)")).toHaveValue("790");
    expect(screen.getByLabelText("Jusqu'au")).toHaveValue("2027-03-31");
    fireEvent.change(screen.getByLabelText("Prix final (euros)"), { target: { value: "790,50" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/settings/promo-codes"));
    expect(writings[0]).toMatchObject({ url: "/academio/promo_codes/4", methode: "PATCH", body: { discount_kind: "price", amount_euros: "790,50", percent_off: "", max_uses: "10", activity_ids: [11] } });
  });

  it("supprimer un code jamais servi demande confirmation, un code servi ne se supprime pas", async () => {
    const writings = stub({ "/my/academy/promo-codes/4": { academy_promo_code: CODE } });
    const router = renderPage("/academy/settings/promo-codes/4");
    await screen.findByLabelText("Code");
    fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
    expect(await screen.findByRole("heading", { name: /Supprimer le code « FOCUS790 »/ })).toBeInTheDocument();
    expect(writings).toHaveLength(0);
    fireEvent.click(screen.getByRole("button", { name: "Supprimer le code" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/settings/promo-codes"));
    expect(writings).toEqual([{ url: "/academio/promo_codes/4", methode: "DELETE", body: null }]);
    cleanup();

    stub({ "/my/academy/promo-codes/4": { academy_promo_code: CODE_SERVED } });
    renderPage("/academy/settings/promo-codes/4");
    await screen.findByLabelText("Code");
    expect(screen.queryByRole("button", { name: "Supprimer" })).toBeNull();
    expect(screen.getByText(/déjà servi 3 fois/)).toBeInTheDocument();
  });
});
