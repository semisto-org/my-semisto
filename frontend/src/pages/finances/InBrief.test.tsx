import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Calculation, FinancesOverview } from "../../api/finances";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// Fictitious person and figures.
const me = (grants: string[], reports = false) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
    reports_preview: reports,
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
  ask_url: "/buckets/1/message_boards/2/messages/new",
};

const PAGE: FinancesOverview = {
  frame: FRAME,
  title: "Chiffres",
  subtitle: "Au 30 décembre 2026, hors TVA",
  year: 2026,
  years: [2026, 2025],
  verdict: { key: "ok", title: "Trésorerie sereine", text: "6,2 mois devant nous.", consolidated: null },
  kpis: {
    available: {
      label: "Disponible aujourd'hui", value: "37 287 €", sub: "Banque, caisse et paiements en ligne",
      calculation: calculation("Disponible aujourd'hui", "37 287 €", [{ op: "+", label: "Compte courant", value: "37 287 €", url: null, hint: "dernier mouvement le 10 novembre 2026" }]),
    },
    autonomy: { label: "Autonomie", value: "6,2 mois", sub: "Seuil de sécurité : 3 mois", calculation: calculation("Autonomie", "6,2 mois") },
    result: { label: "Résultat 2026", value: "+4 120 €", negative: false, sub: "9 000 € de recettes, 4 880 € de dépenses", calculation: calculation("Résultat 2026", "+4 120 €") },
    to_collect: { label: "À encaisser", value: "2 400 €", sub: "dont 1 200 € en retard", late: true, calculation: calculation("Ce qu'on nous doit", "2 400 €") },
  },
  months: {
    title: "Recettes et dépenses, mois par mois", revenues: "Recettes", expenses: "Dépenses", projected: "Prévu", note: "Les mois prévus viennent de la trésorerie, TVA comprise.",
    ticks: [{ label: "0", percent: 0 }, { label: "5 k", percent: 100 }],
    items: [
      { letter: "D", projected: false, revenues: 80, expenses: 40, tip: "décembre 2026 : recettes 4 000 €, dépenses 2 000 €" },
      { letter: "J", projected: true, revenues: 20, expenses: 30, tip: "janvier 2027 (prévu) : recettes 1 000 €, dépenses 1 500 €" },
    ],
  },
  poles: {
    title: "Par pôle", columns: { pole: "Pôle", revenues: "Recettes", expenses: "Dépenses", result: "Résultat" },
    rows: [{ label: "Academy", color: "#b01a19", revenues: "9 000 €", expenses: "4 880 €", result: "+4 120 €", negative: false }],
  },
  decide: [
    { key: "late", title: "Relancer 1 200 € de factures en retard", detail: "2 factures, plus de 60 jours", url: "/app/finances/treasury?structure_id=1" },
    { key: "budget", title: "Préparer le budget 2027", detail: "Brouillon prêt depuis le réel 2026", url: "/app/finances/costs-and-budget?structure_id=1" },
  ],
  time: { title: "Temps de l'équipe en décembre", rows: [{ label: "Academy", hours: "96 h", share: 100 }] },
  board_sheet_url: "/financio/board-sheet?structure_id=1",
};

function stub({ grants = ["financio"], page = PAGE, status = 200, reports = false }: { reports?: boolean; grants?: string[]; page?: FinancesOverview; status?: number } = {}) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      urls.push(url);
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants, reports));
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

  it("the header: title focused, six tabs that keep the structure, the choices, the PDF sheet; the freshness and the method at the foot", async () => {
    stub();
    renderPage("/finances?structure_id=1");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Chiffres" });
    await waitFor(() => expect(h1).toHaveFocus());
    const nav = screen.getByRole("navigation", { name: "Sections de Chiffres" });
    expect(within(nav).getAllByRole("link").map((a) => a.textContent)).toEqual(["En bref", "Trésorerie", "Recettes et dépenses", "Pôles et activités", "Semos", "Temps et activité"]);
    expect(within(nav).getByRole("link", { name: "En bref" })).toHaveAttribute("aria-current", "page");
    expect(within(nav).getByRole("link", { name: "Trésorerie" })).toHaveAttribute("href", "/finances/treasury?structure_id=1");
    expect(screen.queryByTestId("finances-pages")).toBeNull();
    expect(screen.getByRole("combobox", { name: "Structure" })).toHaveValue("Semisto ASBL");
    expect(screen.getAllByTestId("finances-board-sheet")[0]).toHaveAttribute("href", "/financio/board-sheet?structure_id=1");
    const foot = screen.getByTestId("finances-foot");
    expect(foot).toHaveTextContent("Chiffres à jour");
    expect(within(foot).getByRole("link", { name: "Comment lire ces chiffres" })).toHaveAttribute("href", "/finances/method?structure_id=1");
    expect(within(foot).getByRole("link", { name: "Poser une question" })).toHaveAttribute("href", "/buckets/1/message_boards/2/messages/new");
  });

  it("the verdict, the key figures, the months, the pôles, what to decide and the time", async () => {
    stub();
    renderPage();
    const verdict = await screen.findByTestId("finances-verdict");
    expect(verdict).toHaveAttribute("data-verdict", "ok");
    expect(verdict).toHaveTextContent("Trésorerie sereine. 6,2 mois devant nous.");
    expect(screen.getByTestId("kpi-to-collect")).toHaveTextContent("dont 1 200 € en retard");
    const months = screen.getByRole("list", { name: "Recettes et dépenses, mois par mois" });
    expect(within(months).getAllByRole("listitem")).toHaveLength(2);
    expect(within(months).getByText("janvier 2027 (prévu) : recettes 1 000 €, dépenses 1 500 €")).toHaveClass("sr-only");
    const poles = screen.getByRole("table", { name: "Par pôle" });
    expect(within(poles).getByRole("row", { name: /Academy 9 000 € 4 880 € \+4 120 €/ })).toBeInTheDocument();
    const decided = screen.getByTestId("finances-to-decide");
    expect(within(decided).getByRole("link", { name: "Voir : Relancer 1 200 € de factures en retard" })).toHaveAttribute("href", "/finances/treasury?structure_id=1");
    expect(within(decided).getByRole("link", { name: "Ouvrir : Préparer le budget 2027" })).toBeInTheDocument();
    expect(screen.getByTestId("finances-time-row")).toHaveTextContent("Academy96 h");
  });

  it("nothing to decide and no hours: neither card shows, not even its title", async () => {
    stub({ page: { ...PAGE, decide: [], time: null, poles: null } });
    renderPage();
    await screen.findByTestId("finances-verdict");
    expect(screen.queryByText("À décider")).toBeNull();
    expect(screen.queryByTestId("finances-time")).toBeNull();
    expect(screen.queryByTestId("finances-poles")).toBeNull();
  });

  it("choosing a fiscal year asks for it and keeps it in the address", async () => {
    const urls = stub();
    const router = renderPage("/finances?structure_id=1");
    await screen.findByTestId("finances-verdict");
    fireEvent.click(screen.getAllByRole("combobox", { name: "Exercice" })[0]!);
    fireEvent.click(await screen.findByRole("option", { name: "Exercice 2025" }));
    await waitFor(() => expect(router.state.location.search).toBe("?structure_id=1&year=2025"));
    await waitFor(() => expect(urls.at(-1)).toContain("/my/finances/overview?structure_id=1&year=2025"));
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
    await screen.findByTestId("finances-verdict");
    fireEvent.click(screen.getByRole("combobox", { name: "Structure" }));
    fireEvent.click(await screen.findByRole("option", { name: "Toutes les structures" }));
    await waitFor(() => expect(urls.some((u) => u.includes("/my/finances/overview?structure_id=all"))).toBe(true));
    await waitFor(() => expect(screen.getByTestId("finances-status")).toHaveTextContent("Structure : Toutes les structures"));
  });

  it("an empty structure: the frame says why, no figures", async () => {
    stub({ page: { frame: { ...FRAME, empty: true, freshness: { state: "empty", title: "Pas encore de comptes pour Yggdrasil ASBL.", text: "Aucune pièce." } }, title: PAGE.title, subtitle: PAGE.subtitle, year: 2026, years: [2026] } });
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

  it("without the lens but with the reports: the hours, and only the pages everyone can read", async () => {
    const urls = stub({ grants: [], reports: true });
    const router = renderPage();
    await waitFor(() => expect(router.state.location.pathname).toBe("/finances/timesheets"));
    const nav = await screen.findByRole("navigation", { name: "Sections de Chiffres" });
    expect(within(nav).getAllByRole("link").map((a) => a.getAttribute("href"))).toEqual(["/finances/projects", "/finances/timesheets"]);
    expect(urls.some((u) => u.includes("/my/finances"))).toBe(false);
  });

  it("the main navigation leads to Chiffres with the lens or the reports, never without", async () => {
    for (const [grants, reports, seen] of [[["financio"], false, true], [[], true, true], [[], false, false]] as [string[], boolean, boolean][]) {
      stub({ grants, reports });
      renderPage("/nulle-part");
      await screen.findAllByRole("navigation", { name: "Navigation principale" });
      if (seen) await waitFor(() => expect(screen.getAllByRole("link", { name: "Chiffres" }).length).toBeGreaterThan(0));
      else {
        await new Promise((r) => setTimeout(r, 100));
        expect(screen.queryAllByRole("link", { name: "Chiffres" })).toHaveLength(0);
      }
      cleanup();
      vi.unstubAllGlobals();
    }
  });
});
