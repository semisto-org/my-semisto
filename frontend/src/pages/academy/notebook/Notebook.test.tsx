import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { PromoCodes, Ideas } from "../../../api/academyIdeas";
import type { PageType } from "../../../api/academyTypes";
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

const idea = (id: number, title: string, x: Partial<Ideas["ideas"][number]> = {}) => ({
  id, title: title, category: null, tags: [], preview: null, edit: `/app/academy/ideas/${id}`, ...x,
});

function ideas(params: URLSearchParams, deleted: Set<number>): Ideas {
  const q = params.get("q") ?? "";
  const all = [
    idea(1, "Visite d'une forêt comestible", { category: "Visite", tags: ["printemps"], preview: "En mai, chez un voisin" }),
    idea(2, "Atelier greffe", { category: "Atelier", tags: ["hiver"] }),
    idea(3, "Taille douce"),
  ].filter((i) => !deleted.has(i.id));
  const filtered = q ? all.filter((i) => i.title.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().includes(q)) : all;
  return {
    tabs: TABS,
    total: all.length,
    filters: { q, category: params.get("category"), tag: params.get("tag"), categories: ["Atelier", "Visite"], tags: ["hiver", "printemps"] },
    words: q ? q.split(" ") : [],
    actions: { news_item: "/app/academy/ideas/new", activity: "/app/academy/types/{id}/sessions" },
    ideas: filtered,
  };
}

// La page de l'activité née de l'idée, vide.
const REGISTRY_PAGE: PageType = {
  tabs: [], subtabs: [],
  type: { id: 77, name: "Greffe", color: "#EF4444", description: "", site_web: null, notes_html: null, steps: 0 },
  cost_model: { price_cents: null },
  links: { catalogue: "/app/academy/types", record_sheet: "/app/academy/types/77", workflow: "/app/academy/types/77/workflow", cost_model: "/app/academy/types/77/costs", organize: "/app/academy/sessions/new?type=77" },
  upcoming: [], past: [], next_class_sessions: [],
};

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
  const calls: { url: string; method: string; body?: string }[] = [];
  const deleted = new Set<number>();
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (status !== 200 && url.includes("/my/academy/")) return ok({ error: { code: "insufficient_scope" } }, status);
      const m = url.match(/\/academio\/ideas\/(\d+)$/);
      if (m && init?.method === "DELETE") {
        deleted.add(Number(m[1]));
        return ok(null, 204);
      }
      if (url.includes("/academio/ideas/2/promote")) return ok({ activity_type: { id: 77, name: "Greffe" } }, 201);
      if (url.endsWith("/my/academy/types/77/sessions")) return ok({ academy_type_sessions: REGISTRY_PAGE });
      if (url.includes("/my/academy/ideas")) return ok({ academy_ideas: ideas(new URL(url, "http://x").searchParams, deleted) });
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

describe("Academy, Idées et Codes promo", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("Idées : pas de fil d'Ariane, onglet actif, cartes, liens v1, filtres cherchables", async () => {
    stub();
    renderPage("/academy/ideas");
    const cards = await screen.findAllByTestId("idee");
    expect(cards).toHaveLength(3);
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Sections de l'Academy" })).getByRole("link", { name: "Idées" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByTestId("nouvelle-idee")).toHaveAttribute("href", "/academy/ideas/new");

    const visit = cards[0]!;
    expect(within(visit).getByRole("heading", { name: "Visite d'une forêt comestible" })).toBeInTheDocument();
    expect(visit).toHaveTextContent("En mai, chez un voisin");
    expect(within(visit).getByRole("link", { name: /Voir les idées\s*Visite/ })).toHaveAttribute("href", "/academy/ideas?category=Visite");
    expect(within(visit).getByRole("link", { name: /Voir les idées\s*#printemps/ })).toHaveAttribute("href", "/academy/ideas?tag=printemps");
    expect(within(visit).getByRole("link", { name: /Modifier/ })).toHaveAttribute("href", "/academy/ideas/1");

    expect(screen.getByRole("combobox", { name: "Filtrer par catégorie" })).toHaveValue("Toutes les catégories");
    expect(screen.getByRole("combobox", { name: "Filtrer par tag" })).toHaveValue("Tous les tags");
    expect(screen.queryByTestId("idees-compte")).toHaveTextContent("");
  });

  it("la recherche surligne les mots trouvés, sans accents, et dit le compte", async () => {
    stub();
    const router = renderPage("/academy/ideas?q=foret");
    await waitFor(() => expect(screen.getAllByTestId("idee")).toHaveLength(1));
    expect(screen.getByTestId("idees-compte")).toHaveTextContent("1 idée sur 3");
    const mark = screen.getByTestId("idee-titre").querySelector("mark");
    expect(mark?.textContent).toBe("forêt");
    expect(screen.getByTestId("idees-q")).toHaveValue("foret");

    fireEvent.click(screen.getByRole("button", { name: "Réinitialiser" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(document.activeElement).toBe(screen.getByTestId("idees-q"));
  });

  it("le filtre par tag se cherche en tapant et part dans l'adresse", async () => {
    const calls = stub();
    const router = renderPage("/academy/ideas");
    await screen.findAllByTestId("idee");
    const field = screen.getByRole("combobox", { name: "Filtrer par tag" });
    field.focus();
    fireEvent.change(field, { target: { value: "HIV" } });
    expect(within(screen.getByRole("listbox", { name: "Filtrer par tag" })).getAllByRole("option").map((o) => o.textContent)).toEqual(["#hiver"]);
    fireEvent.keyDown(field, { key: "Enter" });
    await waitFor(() => expect(router.state.location.search).toBe("?tag=hiver"));
    await waitFor(() => expect(calls.some((a) => a.url.includes("/my/academy/ideas?tag=hiver"))).toBe(true));
  });

  it("supprimer : confirmation, DELETE, annonce, et le focus va à l'idée suivante", async () => {
    const calls = stub();
    renderPage("/academy/ideas");
    const cards = await screen.findAllByTestId("idee");
    const button = within(cards[1]!).getByRole("button", { name: /Supprimer\s*« Atelier greffe »/ });
    fireEvent.click(button);
    const dialog = screen.getByRole("dialog", { name: "Supprimer cette idée ?" });
    // Annuler rend le focus au bouton.
    fireEvent.click(within(dialog).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(button));

    fireEvent.click(button);
    fireEvent.click(within(screen.getByRole("dialog")).getByTestId("idee-supprimer-confirmer"));
    await waitFor(() => expect(screen.getAllByTestId("idee")).toHaveLength(2));
    expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/academio/ideas/2"))).toBe(true);
    expect(screen.getByTestId("idees-annonce")).toHaveTextContent("Idée supprimée.");
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Taille douce"));
  });

  it("en faire une activité : la modale propose le titre, refuse un nom vide, puis ouvre la page de l'activité", async () => {
    const calls = stub();
    const router = renderPage("/academy/ideas");
    const cards = await screen.findAllByTestId("idee");
    fireEvent.click(within(cards[1]!).getByTestId("idee-promouvoir"));
    const dialog = screen.getByRole("dialog", { name: "En faire une activité" });
    const name = within(dialog).getByRole("textbox", { name: "Nom de l'activité" });
    expect(name).toHaveValue("Atelier greffe");
    expect(document.activeElement).toBe(name);

    fireEvent.change(name, { target: { value: "  " } });
    fireEvent.click(within(dialog).getByTestId("idee-promouvoir-confirmer"));
    expect(within(dialog).getByRole("alert")).toHaveTextContent("Donne un nom à l'activité.");
    expect(calls.some((a) => a.url.includes("/promote"))).toBe(false);

    fireEvent.change(name, { target: { value: "Greffe" } });
    fireEvent.click(within(dialog).getByTestId("idee-promouvoir-confirmer"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/types/77/sessions"));
    expect(await screen.findByText("« Greffe » est entrée au catalogue. Organise sa première session quand tu veux.")).toHaveAttribute("role", "status");
    const call = calls.find((a) => a.url.includes("/academio/ideas/2/promote"))!;
    expect(call.method).toBe("POST");
    expect(JSON.parse(call.body!)).toEqual({ name: "Greffe" });

  });

  it("Échap ferme la modale et rend le focus au bouton", async () => {
    stub();
    renderPage("/academy/ideas");
    const cards = await screen.findAllByTestId("idee");
    const button = within(cards[0]!).getByTestId("idee-promouvoir");
    fireEvent.click(button);
    fireEvent.keyDown(screen.getByRole("dialog"), { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(button));
  });

  it("sans la lentille : ni requête ni carnet ; un 403 du serveur aussi", async () => {
    const calls = stub({ grants: [] });
    renderPage("/academy/ideas");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(calls.some((a) => a.url.includes("/my/academy/"))).toBe(false);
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
