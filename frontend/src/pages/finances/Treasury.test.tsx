import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Calculation, FinancesTreasury, PlannedExpenseForm } from "../../api/finances";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// Fictitious person and figures.
const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["financio"],
  },
};

const calculation = (title: string, result: string): Calculation => ({
  title, open_label: `Voir le calcul : ${title}`, lines: [{ op: "+", label: "Stand au salon", value: "1 200 €", url: null, hint: null }],
  more: 0, more_text: null, hover_count: 5, hover_more_text: null, result: { op: "=", label: "Total", value: result, url: null, hint: null },
  note: null, links: [], click_hint: "Cliquer pour le détail complet.",
});

const FRAME: FinancesTreasury["frame"] = {
  structure_id: "1", structure_name: "Semisto ASBL",
  structures: [
    { id: "1", name: "Semisto ASBL", empty: false },
    { id: "2", name: "Yggdrasil ASBL", empty: true },
    { id: "all", name: "Toutes les structures", empty: false },
  ],
  empty: false, freshness: { state: "fresh", text: "Chiffres à jour." },
  ask_url: null,
};

const cell = (value: string, tone: "strong" | "zero" | "plus" | "minus", explained = true) => ({ value, tone, calculation: explained ? calculation("Case", value) : null });

const PAGE: FinancesTreasury = {
  frame: FRAME, title: "Trésorerie", subtitle: "L'argent disponible.",
  chart: {
    width: 600, height: 200, line: "M0,100 L400,80", area: null, projection: "M400,80 L600,120", projection_x: 400, threshold_y: 150, zero_y: 200,
    labels: [{ x: 400, label: "déc.", projected: false }, { x: 600, label: "janv.", projected: true }], now: { x: 400, y: 80 },
    title: "Le solde, mois par mois", real: "Réel", projected: "Prévu", threshold: "Seuil de sécurité", aria: "La trésorerie, mois par mois : 12 000 € aujourd'hui.",
  },
  moves: { title: "Derniers mouvements", empty: "Aucun mouvement.", more: "Toutes les pièces", more_url: "/app/finances/records?structure_id=1", items: [{ amount: "+ 250 €", positive: true, label: "Don de décembre" }] },
  accounts: {
    title: "Où est l'argent aujourd'hui", total_label: "Total disponible", total: "37 287 €", calculation: calculation("Disponible aujourd'hui", "37 287 €"),
    items: [{ id: 1, name: "Compte courant", structure: null, balance: "37 287 €", negative: false, bar: 100, last_movement: "Dernier mouvement le 10 novembre 2026" }],
  },
  projection: {
    title: "Les trois prochains mois", hint: "Recalculée à chaque affichage", line: "Poste", months: ["décembre 2026", "janvier 2027", "février 2027"],
    rows: [
      { key: "start", label: "Solde en début de mois", hint: null, strong: true, cells: [cell("37 287 €", "strong"), cell("36 000 €", "strong"), cell("35 000 €", "strong")] },
      { key: "planned", label: "Dépenses prévues", hint: "Engagées par l'équipe", strong: false, cells: [cell("− 1 200 €", "minus"), cell("–", "zero", false), cell("–", "zero", false)] },
      { key: "end", label: "Solde en fin de mois", hint: null, strong: true, cells: [cell("36 000 €", "strong"), cell("35 000 €", "strong"), cell("34 000 €", "strong")] },
    ],
    threshold: { label: "Face au seuil de sécurité (12 000 €)", cells: [{ below: false, text: "Au-dessus · +24 000 €" }, { below: false, text: "Au-dessus · +23 000 €" }, { below: true, text: "Sous le seuil · −1 000 €" }] },
    method: "Hypothèses : une estimation, pas une promesse.",
  },
  receivables: { title: "Qui nous doit", total: "1 000 €", calculation: calculation("Ce qu'on nous doit", "1 000 €"), empty: "Aucune recette.", items: [{ id: 5, name: "Conférence Province", who: "Province fictive", due: "· échéance 18 août", late: "102 jours de retard", amount: "1 000 €" }], more: null },
  payables: { title: "Ce que nous devons", total: "0 €", calculation: calculation("Ce qu'on doit", "0 €"), empty: "Aucune facture reçue en attente de paiement.", items: [], more: null },
  planned: {
    title: "Dépenses déjà prévues", add: "Signaler une dépense prévue", empty: "Aucune dépense prévue.", withdraw: "Retirer", withdraw_confirm: "Retirer cette dépense prévue ?",
    withdrawn: "Dépense prévue retirée.", not_yours: "Seule la personne qui l'a signalée peut retirer une dépense prévue, tant qu'elle est encore prévue.",
    items: [
      { id: 7, due: "5 déc.", name: "Stand au salon", by: "· signalée par Léa Martin", amount: "1 200 €", mine: true },
      { id: 8, due: "9 déc.", name: "Grelinettes", by: "· signalée par Tom Exemple", amount: "300 €", mine: false },
    ],
  },
};

const FORM: Omit<PlannedExpenseForm, "title" | "subtitle"> = {
  frame: { ...FRAME },
  labels: {
    title: "Signaler une dépense prévue", subtitle: "Une dépense qu'on s'apprête à engager.", name: "Quoi ?", name_placeholder: "Stand au salon Valériane",
    amount: "Montant estimé", amount_hint: "TVA comprise, en euros.", date: "Quand ?", pole: "Pour quel pôle ?", no_pole: "Aucun pôle en particulier",
    structure: "Quelle structure paie ?", category: "Catégorie", no_category: "Je ne sais pas", explain: "Tu pourras la retirer.", submit: "Signaler la dépense", cancel: "Annuler",
  },
  created: "Dépense prévue signalée : elle entre dans la projection.",
  default_structure_id: "1", min_date: "2026-12-03",
  poles: [{ id: "3", label: "Design Lab" }, { id: "4", label: "Academy" }],
  structures: [{ id: "1", name: "Semisto ASBL" }, { id: "2", name: "Yggdrasil ASBL" }],
  categories: ["Matériel", "Déplacements"],
};

type Call = { url: string; method: string; body: unknown };

function stub({ deleteStatus = 204, postStatus = 201 }: { deleteStatus?: number; postStatus?: number } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/financio/planned_expenses") && method === "DELETE")
        return deleteStatus === 204 ? ok(null, 204) : ok({ error: { code: "not_found" } }, deleteStatus);
      if (url.includes("/financio/planned_expenses") && method === "POST")
        return postStatus === 201 ? ok({ expense: { id: 9, structure_id: 2 } }, 201) : ok({ error: { code: "invalid", messages: ["Nom doit être rempli(e)"] } }, postStatus);
      if (url.includes("/my/finances/treasury")) return ok({ finances_treasury: PAGE });
      if (url.includes("/my/finances/planned_expense_form")) return ok({ finances_planned_expense_form: FORM });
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

describe("Finances, Trésorerie", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the accounts, the projection table with its details, the outstanding lists and the planned expenses", async () => {
    stub();
    renderPage("/finances/treasury?structure_id=1");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Chiffres: Trésorerie" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(screen.getByRole("link", { name: "Trésorerie" })).toHaveAttribute("aria-current", "true");
    const pages = within(screen.getByTestId("finances-pages"));
    expect(pages.getByRole("link", { name: "Comptes et prévisions" })).toHaveAttribute("aria-current", "page");
    expect(pages.getByRole("link", { name: "Décider ensemble" })).toHaveAttribute("href", "/finances/decide?structure_id=1");

    const table = screen.getByRole("table");
    expect(within(table).getAllByRole("columnheader").map((c) => c.textContent)).toEqual(["Poste", "décembre 2026", "janvier 2027", "février 2027"]);
    const planned = within(table).getByRole("row", { name: /Dépenses prévues/ });
    expect(within(planned).getByRole("button", { name: /− 1 200 €, Voir le calcul/ })).toBeInTheDocument();
    expect(within(planned).getAllByRole("button")).toHaveLength(1);
    expect(screen.getByRole("region", { name: "Tableau : Les trois prochains mois" })).toHaveAttribute("tabindex", "0");
    expect(screen.getByText("Sous le seuil · −1 000 €")).toBeInTheDocument();

    const must = screen.getByRole("region", { name: "Qui nous doit" });
    expect(within(must).getByText("102 jours de retard")).toBeInTheDocument();
    expect(screen.getByText("Aucune facture reçue en attente de paiement.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Signaler une dépense prévue" })).toHaveAttribute("href", "/finances/planned-expenses/new?structure_id=1");
  });

  it("« Retirer » only on one's own planned expense, confirmed in the page, then announced", async () => {
    const calls = stub();
    renderPage("/finances/treasury");
    const remove = await screen.findByRole("button", { name: /^Retirer\s*Stand au salon$/ });
    expect(screen.queryByRole("button", { name: /^Retirer\s*Grelinettes$/ })).toBeNull();
    fireEvent.click(remove);
    const group = screen.getByRole("group", { name: "Retirer cette dépense prévue ?" });
    const action = within(group).getByRole("button", { name: "Retirer" });
    expect(action).toHaveFocus();
    fireEvent.keyDown(group, { key: "Escape" });
    expect(remove).toHaveFocus();
    fireEvent.click(remove);
    fireEvent.click(within(screen.getByRole("group", { name: "Retirer cette dépense prévue ?" })).getByRole("button", { name: "Retirer" }));
    await waitFor(() => expect(screen.getByTestId("finances-planned-status")).toHaveTextContent("Dépense prévue retirée."));
    expect(screen.getByRole("heading", { level: 2, name: "Dépenses déjà prévues" })).toHaveFocus();
    expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/financio/planned_expenses/7"))).toBe(true);
  });

  it("a refused withdrawal says why and takes the focus", async () => {
    stub({ deleteStatus: 404 });
    renderPage("/finances/treasury");
    fireEvent.click(await screen.findByRole("button", { name: /^Retirer\s*Stand au salon$/ }));
    // Ce qui a le focus au moment où l'alerte entre dans la page.
    const toRender: (Element | null)[] = [];
    const eve = new MutationObserver(() => {
      if (document.querySelector("[role=alert]") && toRender.length === 0) toRender.push(document.activeElement);
    });
    eve.observe(document.body, { childList: true, subtree: true });
    fireEvent.click(within(screen.getByRole("group", { name: "Retirer cette dépense prévue ?" })).getByRole("button", { name: "Retirer" }));
    const alert = await screen.findByRole("alert");
    eve.disconnect();
    expect(toRender).toEqual([alert]);
    expect(alert).toHaveTextContent("Seule la personne qui l'a signalée");
    expect(alert).toHaveFocus();
  });
});

describe("Finances, la courbe et les derniers mouvements", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the curve is one described image, the last moves link to every document", async () => {
    stub();
    renderPage("/finances/treasury?structure_id=1");
    expect(await screen.findByRole("img", { name: "La trésorerie, mois par mois : 12 000 € aujourd'hui." })).toBeInTheDocument();
    const moves = screen.getByRole("region", { name: "Derniers mouvements" });
    expect(within(moves).getByText("Don de décembre")).toBeInTheDocument();
    expect(within(moves).getByRole("link", { name: "Toutes les pièces" })).toHaveAttribute("href", "/finances/records?structure_id=1");
  });
});

describe("Finances, Signaler une dépense prévue", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("refuses what the server would refuse, field by field, focus on the first one", async () => {
    const calls = stub();
    renderPage("/finances/planned-expenses/new?structure_id=1");
    await screen.findByLabelText("Quoi ?");
    fireEvent.change(screen.getByLabelText("Montant estimé"), { target: { value: "12,345" } });
    fireEvent.click(screen.getByRole("button", { name: "Signaler la dépense" }));
    const what = screen.getByLabelText("Quoi ?");
    await waitFor(() => expect(what).toHaveFocus());
    expect(what).toHaveAttribute("aria-invalid", "true");
    expect(what).toHaveAccessibleDescription("Dis ce que c'est.");
    expect(screen.getByLabelText("Montant estimé")).toHaveAccessibleDescription(/Ce montant ne se lit pas.*TVA comprise/);
    expect(screen.getByLabelText("Quand ?")).toHaveAccessibleDescription("Choisis la date prévue.");
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    // Chaque message de champ est une alerte, redite à chaque refus.
    const first = screen.getAllByRole("alert").find((a) => a.textContent === "Dis ce que c'est.");
    expect(first).toBeDefined();
    fireEvent.click(screen.getByRole("button", { name: "Signaler la dépense" }));
    await waitFor(() => expect(screen.getAllByRole("alert").find((a) => a.textContent === "Dis ce que c'est.")).not.toBe(first));
    // Écrire dans le champ retire son message, et seulement le sien.
    fireEvent.change(what, { target: { value: "Stand" } });
    expect(what).not.toHaveAttribute("aria-invalid");
    expect(what).not.toHaveAccessibleDescription(/Dis ce que c'est/);
    expect(screen.getByLabelText("Quand ?")).toHaveAccessibleDescription("Choisis la date prévue.");
  });

  it("sends the amount as the server reads it, then returns to the treasury of its structure and says so", async () => {
    const calls = stub();
    const router = renderPage("/finances/planned-expenses/new?structure_id=1");
    await screen.findByLabelText("Quoi ?");
    fireEvent.change(screen.getByLabelText("Quoi ?"), { target: { value: "Stand au salon" } });
    fireEvent.change(screen.getByLabelText("Montant estimé"), { target: { value: "1 200,5" } });
    fireEvent.change(screen.getByLabelText("Quand ?"), { target: { value: "2026-12-20" } });
    const pole = screen.getByRole("combobox", { name: "Pour quel pôle ?" });
    fireEvent.change(pole, { target: { value: "acad" } });
    fireEvent.click(await screen.findByRole("option", { name: "Academy" }));
    fireEvent.click(screen.getByRole("button", { name: "Signaler la dépense" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/finances/treasury"));
    const post = calls.find((a) => a.method === "POST");
    expect(post?.body).toEqual({ name: "Stand au salon", amount_excl_vat_euros: "1200,50", payment_date: "2026-12-20", structure_id: "1", pole_id: "4", category: "" });
    expect(router.state.location.search).toBe("?structure_id=2");
    await waitFor(() => expect(screen.getByTestId("finances-status")).toHaveTextContent("Dépense prévue signalée : elle entre dans la projection."));
    expect(screen.getByRole("heading", { level: 1, name: "Chiffres: Trésorerie" })).toHaveFocus();
  });

  it("a server refusal is said in an alert that takes the focus", async () => {
    stub({ postStatus: 422 });
    renderPage("/finances/planned-expenses/new");
    await screen.findByLabelText("Quoi ?");
    fireEvent.change(screen.getByLabelText("Quoi ?"), { target: { value: "Stand" } });
    fireEvent.change(screen.getByLabelText("Montant estimé"), { target: { value: "300" } });
    fireEvent.change(screen.getByLabelText("Quand ?"), { target: { value: "2026-12-20" } });
    fireEvent.click(screen.getByRole("button", { name: "Signaler la dépense" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Nom doit être rempli(e)");
    await waitFor(() => expect(alert).toHaveFocus());
  });
});
