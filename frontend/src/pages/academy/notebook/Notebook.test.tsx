import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { PromoCodes } from "../../../api/academyIdeas";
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
const TABS = [
  tab("activities", "Activités", "/app/academy"),
  tab("ideas", "Idées", "/app/academy/ideas"),
  tab("settings", "Réglages", "/app/academy/settings/promo-codes"),
];

const CODES: PromoCodes = {
  tabs: TABS,
  subtabs: [tab("promo_codes", "Codes promo", "/app/academy/settings/promo-codes"), tab("gift_vouchers", "Bons-cadeaux", "/app/academy/gift-vouchers")],
  actions: { new_item: "/app/academy/settings/promo-codes/new" },
  codes: [
    { id: 4, code: "FOCUS790", reduction: "Prix 790,00 €", state: "valid", state_label: "Actif", activities: ["Focus forêt comestible", "Greffe"], label: "Anciens",
      validite: "jusqu'au 31 mars", uses: 1, uses_label: "1 / 10 utilisations", edit: "/app/academy/settings/promo-codes/4" },
    { id: 5, code: "VIEUX", reduction: "−10 %", state: "inactive", state_label: "Désactivé", activities: [], label: null,
      validite: null, uses: 0, uses_label: "Jamais utilisé", edit: "/app/academy/settings/promo-codes/5" },
  ],
};

function stub({ grants = ["academio"], status: status = 200 }: { grants?: string[]; status?: number } = {}) {
  const calls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      calls.push(url);
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (status !== 200 && url.includes("/my/academy/")) return ok({ error: { code: "insufficient_scope" } }, status);
      if (url.includes("/my/academy/promo-codes")) return ok({ academy_promo_codes: CODES });
      return ok({});
    }),
  );
  return calls;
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

describe("Academy, Codes promo", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("sans la lentille : ni requête ni carnet ; un 403 du serveur aussi", async () => {
    const calls = stub({ grants: [] });
    renderPage("/academy/ideas");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(calls.some((a) => a.includes("/my/academy/"))).toBe(false);
    cleanup();
    vi.unstubAllGlobals();

    stub({ status: 403 });
    renderPage("/academy/settings/promo-codes");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
  });

  it("Codes promo : sous-onglets de Réglages, état, activités, validité, utilisations, lien d'édition v1", async () => {
    stub();
    renderPage("/academy/settings/promo-codes");
    const codes = await screen.findAllByTestId("code");
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    const under = screen.getByRole("navigation", { name: "Réglages" });
    expect(within(under).getByRole("link", { name: "Codes promo" })).toHaveAttribute("aria-current", "page");
    expect(within(under).queryByRole("link", { name: "Lieux" })).toBeNull();
    expect(within(under).getAllByRole("link").map((l) => l.textContent)).toEqual(["Codes promo", "Bons-cadeaux"]);

    const focusCode = codes[0]!;
    expect(within(focusCode).getByRole("link")).toHaveAttribute("href", "/academy/settings/promo-codes/4");
    expect(focusCode).toHaveTextContent("FOCUS790");
    expect(within(focusCode).getByTestId("code-etat")).toHaveTextContent("Actif");
    expect(focusCode).toHaveTextContent("Focus forêt comestible et Greffe · Anciens");
    expect(within(focusCode).getByTestId("code-validite")).toHaveTextContent("jusqu'au 31 mars");
    expect(within(focusCode).getByTestId("code-utilisations")).toHaveTextContent("1 / 10 utilisations");
    expect(codes[1]!).toHaveTextContent("Aucune activité cochée : le code ne sert nulle part.");
    expect(screen.getByTestId("codes-compte")).toHaveTextContent("2 codes");
    expect(screen.getByTestId("nouveau-code")).toHaveAttribute("href", "/academy/settings/promo-codes/new");
  });
});
