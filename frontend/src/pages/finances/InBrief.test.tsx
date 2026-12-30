import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Calculation, FinancesOverview } from "../../api/finances";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// Fictitious person and figures.
const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const calculation = (title: string, result: string, lines: Calculation["lines"] = []): Calculation => ({
  title, open_label: `Voir le calcul : ${title}`, lines, more: 0, more_text: null, hover_count: 5, hover_more_text: null,
  result: { op: "=", label: "Total", value: result, url: null, hint: null }, note: "Montants HT.",
  links: [{ label: "Voir la trésorerie", url: "/financio/treasury?structure_id=1" }], click_hint: "Cliquer pour le détail complet.",
});

const FRAME: FinancesOverview["frame"] = {
  structure_id: "1",
  structure_name: "Semisto ASBL",
  structures: [
    { id: "1", name: "Semisto ASBL", empty: false },
    { id: "2", name: "Yggdrasil ASBL", empty: true },
    { id: "all", name: "Toutes les structures", empty: false },
  ],
  empty: false,
  freshness: { state: "fresh", text: "Chiffres à jour : dernier mouvement bancaire le 10 novembre 2026." },
  nav: [
    { key: "home", label: "En bref", url: "/app/finances?structure_id=1", current: true },
    { key: "treasury", label: "Trésorerie", url: "/financio/treasury?structure_id=1", current: false },
  ],
  ask_url: "/buckets/1/message_boards/2/messages/new",
};

const PAGE: FinancesOverview = {
  frame: FRAME,
  title: "Où en est-on ?",
  subtitle: "Ce qu'on a, ce qui entre, ce qui sort.",
  verdict: { key: "ok", title: "Trésorerie sereine", chip: "Sereine", text: "37 287 € disponibles, soit 6,2 mois de dépenses courantes.", consolidated: null },
  kpis: {
    available: {
      label: "Disponible aujourd'hui", value: "37 287 €", sub: "Comptes bancaires",
      calcul: calculation("Disponible aujourd'hui", "37 287 €", [{ op: "+", label: "Compte courant", value: "37 287 €", url: null, hint: "dernier mouvement le 10 novembre 2026" }]),
    },
    autonomy: { label: "Autonomie", value: "6,2 mois", sub: "Seuil : 3 mois", calcul: calculation("Autonomie", "6,2 mois"), gauge: { fill: 52, mark: 25, verdict: "ok" } },
    result: { label: "Résultat 2026 à date", value: "+4 120 €", negative: false, sub: "Même période l'an dernier : −800 €", calcul: calculation("Résultat 2026", "+4 120 €") },
    outstanding: {
      label: "En cours",
      to_collect: { label: "À encaisser", value: "2 400 €", calcul: calculation("Ce qu'on nous doit", "2 400 €") },
      to_pay: { label: "À payer", value: "650 €", calcul: calculation("Ce qu'on doit", "650 €") },
      late: true,
      late_text: "dont 1 200 € en retard de plus de 60 jours",
    },
  },
  chart: {
    width: 1000, height: 220, line: "M0,100 L100,90", area: "M0,100 L100,90 L100,220 L0,220 Z", projection: "M100,90 L200,80", projection_x: 150,
    threshold_y: 180, zero_y: 210, labels: [{ x: 0, label: "nov", projected: false }], now: { x: 100, y: 90 },
    title: "La trésorerie sur 12 mois, et les 3 prochains", real: "Réel, fin de mois", projected: "Projection", threshold: "Seuil de sécurité (12 000 €)",
    aria: "Courbe de la trésorerie. Aujourd'hui : 37 287 €.",
  },
  moves: { title: "Ce qui a bougé en novembre 2026", items: [{ amount: "+1 500 €", positive: true, label: "Formation Haies" }], empty: "Aucun mouvement.", more: "Toutes les recettes et dépenses →", more_url: "/financio/ledger?structure_id=1" },
  bars: { title: "Recettes et dépenses, mois par mois", revenues: "Recettes", expenses: "Dépenses", items: [{ month: "nov", revenues_px: 120, expenses_px: 40, tip: "novembre 2026 : recettes 1 500 €, dépenses 500 €" }] },
  trust: { title: "Peut-on se fier à ces chiffres ?", method: "Comment ils sont calculés →", method_url: "/financio/methodology?structure_id=1", items: [{ value: "92 %", label: "des mouvements bancaires reliés à une pièce" }] },
};

function stub({ grants = ["financio"], page = PAGE, status = 200 }: { grants?: string[]; page?: FinancesOverview; status?: number } = {}) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      urls.push(url);
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/finances/overview")) {
        if (status !== 200) return ok({ error: { code: "insufficient_scope" } }, status);
        const id = new URL(url, "http://x").searchParams.get("structure_id");
        const structure = page.frame.structures.find((s) => s.id === id);
        return ok({ finances_overview: id && structure ? { ...page, frame: { ...page.frame, structure_id: id, structure_name: structure.name } } : page });
      }
      return ok({});
    }),
  );
  return urls;
}

function renderPage(entry = "/finances") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Finances, En bref", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the frame: title takes the focus, the lens navigation, the structures, the freshness, « Poser une question »", async () => {
    stub();
    renderPage();
    const h1 = await screen.findByRole("heading", { level: 1, name: "Où en est-on ?" });
    await waitFor(() => expect(h1).toHaveFocus());
    const nav = screen.getByRole("navigation", { name: "Sections de la lentille Finances" });
    expect(within(nav).getByRole("link", { name: "En bref" })).toHaveAttribute("aria-current", "page");
    expect(within(nav).getByRole("link", { name: "Trésorerie" })).toHaveAttribute("href", "/financio/treasury?structure_id=1");
    const structures = screen.getByRole("group", { name: "Structure" });
    expect(within(structures).getByRole("link", { name: "Semisto ASBL" })).toHaveAttribute("aria-current", "true");
    expect(within(structures).getByRole("link", { name: /^Yggdrasil ASBL,\s*vide\s*:\s*pas encore de comptes pour cette structure$/ })).toBeInTheDocument();
    expect(screen.getByTestId("finances-fresh")).toHaveTextContent("Chiffres à jour");
    expect(screen.getByRole("link", { name: "Poser une question" })).toHaveAttribute("href", "/buckets/1/message_boards/2/messages/new");
  });

  it("the verdict, the key figures, the chart, the moves, the bars and the trust block", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "Trésorerie sereine" })).toBeInTheDocument();
    expect(screen.getByTestId("finances-verdict")).toHaveAttribute("data-verdict", "ok");
    expect(screen.getByTestId("kpi-outstanding")).toHaveTextContent("dont 1 200 € en retard de plus de 60 jours");
    expect(screen.getByRole("img", { name: "Courbe de la trésorerie. Aujourd'hui : 37 287 €." })).toBeInTheDocument();
    expect(screen.getByText("novembre 2026 : recettes 1 500 €, dépenses 500 €")).toHaveClass("sr-only");
    expect(screen.getByRole("link", { name: "Toutes les recettes et dépenses →" })).toHaveAttribute("href", "/financio/ledger?structure_id=1");
    const trust = screen.getByTestId("finances-trust");
    expect(within(trust).getByText("92 %")).toBeInTheDocument();
  });

  it("« D'où vient ce chiffre ? » : the amount opens its calcul, Escape gives the focus back, « Fermer » too", async () => {
    stub();
    renderPage();
    const amount = await screen.findByRole("button", { name: "37 287 €, Voir le calcul : Disponible aujourd'hui" });
    expect(amount).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(amount);
    const panel = screen.getByRole("dialog", { name: "Disponible aujourd'hui" });
    expect(amount).toHaveAttribute("aria-expanded", "true");
    expect(amount).toHaveAttribute("aria-controls", panel.id);
    await waitFor(() => expect(panel).toHaveFocus());
    expect(panel).toHaveTextContent("Compte courant");
    expect(panel).toHaveTextContent("dernier mouvement le 10 novembre 2026");
    expect(within(screen.getByTestId("finances-calcul-result")).getByText("37 287 €")).toBeInTheDocument();
    expect(within(panel).getByRole("link", { name: "Voir la trésorerie" })).toHaveAttribute("href", "/financio/treasury?structure_id=1");

    fireEvent.keyDown(document, { key: "Escape" });
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(amount).toHaveFocus();

    fireEvent.click(amount);
    fireEvent.click(within(screen.getByRole("dialog")).getByRole("button", { name: "Fermer" }));
    expect(screen.queryByRole("dialog")).toBeNull();
    expect(amount).toHaveFocus();

    // Touching elsewhere, or moving the focus out, closes it too.
    fireEvent.click(amount);
    fireEvent.pointerDown(document.body);
    expect(screen.queryByRole("dialog")).toBeNull();
    fireEvent.click(amount);
    screen.getByRole("link", { name: "Poser une question" }).focus();
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
  });

  it("the hover bubble repeats the first lines, hidden from screen readers", async () => {
    stub();
    renderPage();
    const amount = await screen.findByRole("button", { name: /^37 287 €/ });
    fireEvent.pointerEnter(amount, { pointerType: "mouse" });
    const bubble = screen.getByTestId("finances-calcul-bulle");
    expect(bubble).toHaveAttribute("aria-hidden", "true");
    expect(bubble).toHaveTextContent("Compte courant");
    fireEvent.pointerLeave(amount);
    expect(screen.queryByTestId("finances-calcul-bulle")).toBeNull();
  });

  it("choosing a structure reloads with it and says so", async () => {
    const urls = stub();
    renderPage();
    await screen.findByRole("heading", { level: 2, name: "Trésorerie sereine" });
    fireEvent.click(within(screen.getByRole("group", { name: "Structure" })).getByRole("link", { name: "Toutes les structures" }));
    await waitFor(() => expect(urls.some((u) => u.includes("/my/finances/overview?structure_id=all"))).toBe(true));
    await waitFor(() => expect(screen.getByTestId("finances-status")).toHaveTextContent("Structure : Toutes les structures"));
  });

  it("an empty structure: the frame says why, no figures", async () => {
    stub({ page: { frame: { ...FRAME, empty: true, freshness: { state: "empty", title: "Pas encore de comptes pour Yggdrasil ASBL.", text: "Aucune pièce." } }, title: PAGE.title, subtitle: PAGE.subtitle } });
    renderPage();
    expect(await screen.findByTestId("finances-empty-structure")).toHaveTextContent("Pas encore de comptes pour Yggdrasil ASBL.");
    expect(screen.queryByTestId("finances-verdict")).toBeNull();
  });

  it("without the lens: reserved access, and no request", async () => {
    const urls = stub({ grants: [] });
    renderPage();
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(urls.some((u) => u.includes("/my/finances"))).toBe(false);
  });

  it("the main navigation leads to Finances only with the lens", async () => {
    stub();
    renderPage("/finances");
    await waitFor(() => expect(screen.getAllByRole("link", { name: "Finances" }).length).toBeGreaterThan(0));
    cleanup();
    vi.unstubAllGlobals();
    stub({ grants: [] });
    renderPage("/nulle-part");
    await screen.findAllByRole("navigation", { name: "Navigation principale" });
    await new Promise((r) => setTimeout(r, 100));
    expect(screen.queryAllByRole("link", { name: "Finances" })).toHaveLength(0);
  });
});
