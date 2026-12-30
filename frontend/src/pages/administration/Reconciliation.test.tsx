import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TransactionToReconcile, OpenSession, ReconciliationProposal } from "../../api/administration";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const SHELL = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" }, groupes: [], reglages: [] },
};

const BANK = { id: 6, name: "Compte courant", kind: "bank" };

const proposal = (id: number, extra: Partial<ReconciliationProposal> = {}): ReconciliationProposal => ({
  kind: "expense", id, title: `Facture ${id}`, date: "2026-11-18", counterparty: "Pépinière Exemple", reference: null, status: "À payer",
  amount_cents: 12500, amount_gap_cents: 0, level: "probable", reasons: ["même montant"], warnings: [], obvious: false, url: null,
  action: { method: "POST", path: "/administratio/transactions/1/reconcile", params: { document_type: "Expense", document_id: id } },
  ...extra,
});

const transaction = (id: number, extra: Partial<TransactionToReconcile> = {}): TransactionToReconcile => ({
  id, date: "2026-11-20", amount_cents: -12500, counterpart: `Tiers ${id}`, memo: null, status: "to_reconcile", direction: "out",
  cash_account: BANK, fiscal_locked: false, hint: { level: "aucune", leads: 0 }, propositions: [], ...extra,
});

const TO_PROCESS = {
  view: "to_process", year: 2026, counts: { to_process: 3, ignored: 1, reconciled: 1 }, total_open_cents: 50000,
  months: ["2026-11", "2026-10"], accounts: [BANK, { id: 7, name: "Caisse", kind: "cash" }], filtered: false,
  ready_count: 1, total_count: 3, page: 1, pages: 1, per_page: 50,
  movements: [
    transaction(1, {
      counterpart: "Pépinière Exemple", hint: { level: "sur", leads: 1 },
      propositions: [
        proposal(31, { obvious: true, level: "sur", reasons: ["même montant", "même tiers"] }),
        proposal(32, { title: "Facture ancienne", level: "faible", date: "2025-10-01" }),
      ],
    }),
    transaction(2, {
      counterpart: "Léa Martin", amount_cents: -4200, hint: { level: "piste", leads: 1 },
      propositions: [proposal(41, { kind: "km", title: "Note km de Léa Martin", amount_cents: 4200, action: { method: "POST", path: "/administratio/transactions/2/reconcile_km", params: { claim_id: 41 } } })],
    }),
    transaction(3, {
      counterpart: "Camille Exemple", amount_cents: 18000, direction: "in", hint: { level: "piste", leads: 1 },
      propositions: [proposal(51, { kind: "payment", title: "Inscription de Camille Exemple", amount_cents: 18000, action: { method: "POST", path: "/administratio/transactions/3/reconcile_inscription", params: { payment_id: 51 } } })],
    }),
  ],
};

const DISMISSED = {
  ...TO_PROCESS, view: "ignored", total_count: 2,
  movements: [transaction(8, { counterpart: "Frais bancaires" }), transaction(9, { counterpart: "Virement interne", fiscal_locked: true })],
};
const RECONCILED = {
  ...TO_PROCESS, view: "reconciled", total_count: 2,
  movements: [
    transaction(11, { counterpart: "Ferme Exemple", reconciled_document: { type: "Expense", id: 71, name: "Plants de haie", url: null } }),
    transaction(12, { counterpart: "Commune Exemple", reconciled_document: { type: "Revenue", id: 72, name: "Subside", url: null } }),
  ],
};

type Call = { url: string; method: string; body?: string };
type Writing = (url: string, init: RequestInit) => Promise<Response> | undefined;
type List = Record<string, unknown> & { movements: TransactionToReconcile[] };

function stub({ grants = ["administratio"], views = {}, apres: after, ecrire: write, recherche: search, sessions = [] }: { sessions?: OpenSession[]; grants?: string[]; views?: Record<string, List>; apres?: Record<string, List>; ecrire?: Writing; recherche?: ReconciliationProposal[] } = {}) {
  const calls: Call[] = [];
  let written = false;
  const all: Record<string, List> = { to_process: TO_PROCESS as List, ignored: DISMISSED as List, reconciled: RECONCILED as List, ...views };
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET" && !url.includes("/columns/")) {
        written = true;
        const r = write?.(url, init);
        if (r) return r;
        return ok({});
      }
      if (url.includes("/administratio/reconciliation/registrations")) return ok({ sessions });
      if (url.includes("/administratio/reconciliation/search")) return ok({ results: search ?? [] });
      if (url.includes("/administratio/reconciliation?")) {
        const view = new URL(url, "http://x").searchParams.get("view") ?? "to_process";
        return ok((written && after?.[view]) || all[view]);
      }
      if (url.includes("/my/administration/reconciliation")) return ok({ administratif_rapprochement: SHELL });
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

// Le nom d'un bouton qui dit sa pièce : « Verbe : titre » (jsdom colle les deux).
const escape = (t: string) => t.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const displayName = (verb: string, title: string) => new RegExp(`^${escape(verb)}\\s?: ${escape(title)}$`);

const without = (id: number) => ({ ...TO_PROCESS, counts: { ...TO_PROCESS.counts, to_process: 2 }, movements: TO_PROCESS.movements.filter((m) => m.id !== id) }) as List;

describe("Administratif, Rapprochement", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la file et le mouvement choisi : l'exercice part à l'API, la meilleure proposition en tête, les peu probables repliées", async () => {
    const calls = stub();
    renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    expect(calls.some((a) => a.url.includes("/administratio/reconciliation?") && a.url.includes("view=to_process") && a.url.includes("year=2026"))).toBe(true);
    expect(screen.getByText("3 mouvements à traiter, 500,00 € au total.")).toBeInTheDocument();
    expect(screen.getByTestId("progression")).toHaveTextContent("40 % traités");
    const file = screen.getAllByTestId("file-mouvement");
    expect(file).toHaveLength(3);
    expect(file[0]).toHaveAttribute("aria-current", "true");
    expect(within(file[0]!).getByText("sûr")).toBeInTheDocument();
    expect(within(detail).getByRole("heading", { level: 2 })).toHaveTextContent("Pépinière Exemple");
    const cards = within(screen.getByTestId("propositions")).getAllByTestId("proposition");
    expect(within(cards[0]!).getByText("Meilleure proposition")).toBeInTheDocument();
    expect(within(cards[0]!).getByText("2 jours avant le mouvement", { exact: false })).toBeInTheDocument();
    expect(screen.getByText("1 autre pièce du même montant, peu probable")).toBeInTheDocument();
    // La création ouvre le tiroir de dépense, prérempli depuis le mouvement.
    const create = within(detail).getByRole("link", { name: "Créer la dépense depuis ce mouvement" });
    expect(create.getAttribute("href")).toBe("/administration/expenses?record=new&from=1&return_to=%2Fadministration%2Freconciliation");
  });

  it("Créer la dépense garde les filtres du Rapprochement pour le retour (retour=)", async () => {
    stub();
    renderPage("/administration/reconciliation?q=ferme&record=2");
    const detail = await screen.findByTestId("detail");
    const create = within(detail).getAllByRole("link", { name: /Créer la (dépense|recette) depuis ce mouvement/ })[0]!;
    const back = new URL(create.getAttribute("href")!, "http://x").searchParams.get("return_to");
    expect(back).toBe("/administration/reconciliation?q=ferme");
  });

  it("revenu d'une pièce créée depuis un mouvement : l'annonce de l'état de navigation est dite une fois la liste chargée, le focus va au mouvement suivant", async () => {
    stub();
    const router = createMemoryRouter(routes, { initialEntries: [{ pathname: "/administration/reconciliation", state: { annonce: "Dépense « Godets » créée et rapprochée du mouvement." } }] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    const detail = await screen.findByTestId("detail");
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Dépense « Godets » créée et rapprochée du mouvement."));
    await waitFor(() => expect(document.activeElement).toBe(within(detail).getByRole("heading", { level: 2 })));
  });

  it("choisir un mouvement dans la file : son détail, le focus sur son titre", async () => {
    stub();
    const router = renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    fireEvent.click(screen.getAllByTestId("file-mouvement")[1]!);
    await waitFor(() => expect(router.state.location.search).toContain("record=2"));
    const title = await screen.findByRole("heading", { level: 2, name: /Léa Martin/ });
    await waitFor(() => expect(document.activeElement).toBe(title));
    expect(within(screen.getByTestId("detail")).getByRole("button", { name: displayName("Payer et rapprocher", "Note km de Léa Martin") })).toBeInTheDocument();
  });

  it("Rapprocher : le geste de l'API part tel quel, puis le mouvement suivant, annoncé, avec le focus", async () => {
    const calls = stub({ apres: { to_process: without(1) } });
    const router = renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    fireEvent.click(within(detail).getByRole("button", { name: displayName("Rapprocher", "Facture 31") }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST")).toBe(true));
    const sending = calls.find((a) => a.method === "POST")!;
    expect(sending.url).toContain("/administratio/transactions/1/reconcile");
    expect(JSON.parse(sending.body!)).toEqual({ document_type: "Expense", document_id: 31 });
    await waitFor(() => expect(router.state.location.search).toContain("record=2"));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement « Pépinière Exemple » rapproché de « Facture 31 ». Mouvement suivant affiché.");
    const title = await screen.findByRole("heading", { level: 2, name: /Léa Martin/ });
    await waitFor(() => expect(document.activeElement).toBe(title));
  });

  it("payer une note km et encaisser une inscription passent par leurs gestes", async () => {
    const calls = stub();
    renderPage("/administration/reconciliation?record=2");
    let detail = await screen.findByTestId("detail");
    fireEvent.click(within(detail).getByRole("button", { name: displayName("Payer et rapprocher", "Note km de Léa Martin") }));
    await waitFor(() => expect(calls.filter((a) => a.method === "POST")).toHaveLength(1));
    const km = calls.find((a) => a.method === "POST")!;
    expect(km.url).toContain("/administratio/transactions/2/reconcile_km");
    expect(JSON.parse(km.body!)).toEqual({ claim_id: 41 });

    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: /Camille Exemple/ })).toBeInTheDocument());
    detail = screen.getByTestId("detail");
    fireEvent.click(within(detail).getByRole("button", { name: displayName("Encaisser et rapprocher", "Inscription de Camille Exemple") }));
    await waitFor(() => expect(calls.filter((a) => a.method === "POST")).toHaveLength(2));
    const registration = calls.filter((a) => a.method === "POST")[1]!;
    expect(registration.url).toContain("/administratio/transactions/3/reconcile_inscription");
    expect(JSON.parse(registration.body!)).toEqual({ payment_id: 51 });
  });

  it("une pièce du mauvais sens est refusée : le refus en clair prend le focus, rien ne bouge", async () => {
    stub({ ecrire: () => Promise.resolve(new Response(JSON.stringify({ error: { code: "direction_mismatch" } }), { status: 422 })) });
    const router = renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    fireEvent.click(within(detail).getByRole("button", { name: displayName("Rapprocher", "Facture 31") }));
    const alert = await within(detail).findByRole("alert");
    expect(alert).toHaveTextContent("Cette pièce attend un mouvement dans l'autre sens : une dépense se rapproche d'une sortie, une recette d'une entrée.");
    await waitFor(() => expect(document.activeElement).toBe(alert));
    expect(router.state.location.search).not.toContain("record=2");
  });

  it("Écarter : le mouvement quitte la file, le suivant s'affiche", async () => {
    const calls = stub({ apres: { to_process: without(1) } });
    const router = renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    fireEvent.click(within(detail).getByRole("button", { name: "Écarter (frais bancaires, transfert interne)" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/1/ignore"))).toBe(true));
    await waitFor(() => expect(router.state.location.search).toContain("record=2"));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement « Pépinière Exemple » écarté.");
  });

  it("un mouvement d'un exercice clôturé : les gestes le disent et ne partent pas", async () => {
    const frozen = { ...TO_PROCESS, movements: TO_PROCESS.movements.map((m) => (m.id === 1 ? { ...m, fiscal_locked: true } : m)) } as List;
    const calls = stub({ views: { to_process: frozen } });
    renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    const reconcile = within(detail).getByRole("button", { name: displayName("Rapprocher", "Facture 31") });
    const dismiss = within(detail).getByRole("button", { name: "Écarter (frais bancaires, transfert interne)" });
    for (const b of [reconcile, dismiss]) {
      expect(b).toHaveAttribute("aria-disabled", "true");
      expect(b).toHaveAccessibleDescription("Exercice clôturé : ce mouvement ne bouge plus.");
      fireEvent.click(b);
    }
    expect(calls.some((a) => a.method !== "GET" && a.url.includes("/administratio/transactions/"))).toBe(false);
  });

  it("Chercher une autre pièce : le résultat se compte et se rapproche", async () => {
    const calls = stub({ recherche: [proposal(61, { title: "Facture partielle", amount_cents: 10000, amount_gap_cents: -2500, level: undefined, reasons: [] })] });
    renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    const search = within(detail).getByTestId("chercher");
    fireEvent.click(within(search).getByText("Chercher une autre pièce"));
    fireEvent.change(within(search).getByRole("searchbox"), { target: { value: "partielle" } });
    fireEvent.submit(within(search).getByRole("search"));
    expect(await within(search).findByText("1 pièce trouvée.")).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/administratio/reconciliation/search?transaction_id=1&q=partielle"))).toBe(true);
    expect(within(search).getByText("écart −25,00 €", { exact: false })).toBeInTheDocument();
    fireEvent.click(within(search).getByRole("button", { name: displayName("Rapprocher", "Facture partielle") }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && JSON.parse(a.body ?? "{}").document_id === 61)).toBe(true));
  });

  it("Écartés : remettre dans la file ; un exercice clôturé ne bouge plus", async () => {
    const calls = stub({ apres: { ignored: { ...DISMISSED, movements: [DISMISSED.movements[1]!] } as List } });
    renderPage("/administration/reconciliation?status=ignored");
    const list = await screen.findByTestId("ignored");
    expect(calls.some((a) => a.url.includes("view=ignored"))).toBe(true);
    // Jamais `disabled` : le bouton garde le focus, dit pourquoi, et ne part pas.
    const frozen = within(list).getByRole("button", { name: displayName("Remettre dans la file", "Virement interne") });
    expect(frozen).not.toBeDisabled();
    expect(frozen).toHaveAttribute("aria-disabled", "true");
    expect(frozen).toHaveAccessibleDescription("Exercice clôturé : ce mouvement ne bouge plus.");
    fireEvent.click(frozen);
    expect(calls.some((a) => a.url.endsWith("/administratio/transactions/9/restore"))).toBe(false);
    fireEvent.click(within(list).getByRole("button", { name: displayName("Remettre dans la file", "Frais bancaires") }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/8/restore"))).toBe(true));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement « Frais bancaires » remis dans la file à traiter."));
    await waitFor(() => expect(screen.queryByRole("button", { name: displayName("Remettre dans la file", "Frais bancaires") })).toBeNull());
    // La rangée suivante est figée : le focus s'y pose quand même, jamais sur BODY.
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: displayName("Remettre dans la file", "Virement interne") })));
  });

  it("Rapprochés : défaire remet le mouvement dans la file, le focus passe à la rangée suivante", async () => {
    const calls = stub({ apres: { reconciled: { ...RECONCILED, movements: [RECONCILED.movements[1]!] } as List } });
    renderPage("/administration/reconciliation?status=reconciled");
    const list = await screen.findByTestId("reconciled");
    expect(within(list).getByRole("link", { name: "Plants de haie" }).getAttribute("href")).toBe("/administration/expenses?record=71");
    fireEvent.click(within(list).getByRole("button", { name: displayName("Défaire le rapprochement", "Ferme Exemple") }));
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/administratio/transactions/11/reconcile"))).toBe(true));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: displayName("Défaire le rapprochement", "Commune Exemple") })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Rapprochement de « Ferme Exemple » défait : le mouvement revient dans la file à traiter.");
  });

  it("les filtres partent au bouton Filtrer, avec les noms de l'API", async () => {
    const calls = stub();
    const router = renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    const form = screen.getByRole("search", { name: "Filtrer les mouvements" });
    fireEvent.change(within(form).getByRole("combobox", { name: "Sens" }), { target: { value: "out" } });
    fireEvent.change(within(form).getByRole("combobox", { name: "Mois" }), { target: { value: "2026-10" } });
    expect(router.state.location.search).toBe("");
    fireEvent.click(within(form).getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(router.state.location.search).toContain("direction=out"));
    await waitFor(() => expect(calls.some((a) => a.url.includes("direction=out") && a.url.includes("month=2026-10"))).toBe(true));
    expect(within(form).getByRole("option", { name: "Octobre 2026" })).toBeInTheDocument();
  });

  it("clavier : J et K parcourent la file, le focus va au détail et l'écran l'annonce", async () => {
    stub();
    const router = renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    expect(screen.getByTestId("raccourcis")).toHaveTextContent("J et K");
    fireEvent.keyDown(document.body, { key: "j" });
    await waitFor(() => expect(router.state.location.search).toContain("record=2"));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement 2 sur 3 : Léa Martin");
    await waitFor(() => expect(document.activeElement).toBe(within(screen.getByTestId("detail")).getByRole("heading", { level: 2 })));
    expect(screen.getAllByTestId("file-mouvement")[1]).toHaveAttribute("aria-current", "true");
    fireEvent.keyDown(document.body, { key: "K" });
    await waitFor(() => expect(router.state.location.search).toContain("record=1"));
    // Premier de la file : K ne bouge plus, et le dit.
    fireEvent.keyDown(document.body, { key: "k" });
    expect(screen.getByTestId("annonce")).toHaveTextContent("Premier mouvement de la liste.");
  });

  it("clavier : jamais pendant une saisie, avec un modificateur ni dans une fenêtre ouverte", async () => {
    stub();
    const router = renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    const search = screen.getByRole("searchbox", { name: "Recherche" });
    fireEvent.keyDown(search, { key: "j" });
    fireEvent.keyDown(document.body, { key: "j", ctrlKey: true });
    fireEvent.keyDown(document.body, { key: "J", shiftKey: true });
    const pane = document.createElement("div");
    pane.setAttribute("role", "dialog");
    document.body.appendChild(pane);
    fireEvent.keyDown(document.body, { key: "j" });
    pane.remove();
    expect(router.state.location.search).toBe("");
  });

  it("clavier : Entrée rapproche la meilleure proposition, E écarte", async () => {
    const calls = stub({ apres: { to_process: without(1) } });
    renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    fireEvent.keyDown(document.body, { key: "Enter" });
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/1/reconcile"))).toBe(true));
    cleanup();
    vi.unstubAllGlobals();
    const calls2 = stub({ apres: { to_process: without(1) } });
    renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    fireEvent.keyDown(document.body, { key: "e" });
    await waitFor(() => expect(calls2.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/1/ignore"))).toBe(true));
  });

  it("clavier : une touche tenue (e.repeat) ne rapproche ni n'écarte : Entrée et E sont des gestes d'argent", async () => {
    const calls = stub({ apres: { to_process: without(1) } });
    renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    fireEvent.keyDown(document.body, { key: "Enter", repeat: true });
    fireEvent.keyDown(document.body, { key: "e", repeat: true });
    fireEvent.keyDown(document.body, { key: "E", repeat: true });
    await new Promise((r) => setTimeout(r, 50));
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    // La même touche sans répétition garde son effet.
    fireEvent.keyDown(document.body, { key: "Enter" });
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/1/reconcile"))).toBe(true));
  });

  it("clavier : Entrée sans proposition nette ne rapproche rien ; N ouvre la création", async () => {
    const calls = stub();
    const router = renderPage("/administration/reconciliation?record=2");
    await screen.findByTestId("detail");
    fireEvent.keyDown(document.body, { key: "Enter" });
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.keyDown(document.body, { key: "n" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/administration/expenses"));
    expect(router.state.location.search).toContain("from=2");
  });

  it("sans la lentille : l'accès réservé, sans requête au rapprochement", async () => {
    const calls = stub({ grants: [] });
    renderPage("/administration/reconciliation");
    expect((await screen.findAllByText(/réservé/i)).length).toBeGreaterThan(0);
    expect(calls.some((a) => a.url.includes("reconciliation"))).toBe(false);
  });
});

describe("Répartir un virement sur des inscriptions Academy", () => {
  const registration = (participant_id: number, name: string, due_cents: number, extra = {}) => ({
    participant_id, name, companions: [] as string[], expected_cents: due_cents, paid_cents: 0, due_cents, named: false, url: null, ...extra,
  });
  const SESSIONS: OpenSession[] = [
    { id: 5, name: "Focus sur mon jardin-forêt 03/2027", starts_on: "2027-03-15", named_count: 2, registrations: [
      registration(1, "Isabelle Delvaux", 155000, { named: true, companions: ["Philippe Hanssens"] }),
      registration(2, "Alice Hanssens", 58000, { named: true }),
      registration(3, "Paul Martin", 98000),
    ] },
    { id: 6, name: "Taille des fruitiers", starts_on: "2027-02-01", named_count: 0, registrations: [registration(4, "Zoé Exemple", 9000)] },
  ];
  const transfer = { ...TO_PROCESS, movements: [transaction(1, { amount_cents: 213000, direction: "in", counterpart: "M ET MME HANSSENS DELVAUX" })] } as List;
  const openPanel = async () => {
    const panel = (await screen.findByTestId("registration-share")) as HTMLDetailsElement;
    panel.open = true;
    fireEvent(panel, new Event("toggle"));
    return within(panel);
  };

  it("coche les personnes nommées, avec leur solde, et envoie la répartition", async () => {
    const calls = stub({ views: { to_process: transfer }, sessions: SESSIONS });
    renderPage("/administration/reconciliation");
    const panel = await openPanel();
    expect(await panel.findByLabelText("Montant pour Isabelle Delvaux")).toHaveValue("1550,00");
    expect(panel.getByLabelText("Montant pour Alice Hanssens")).toHaveValue("580,00");
    expect(panel.queryByLabelText("Montant pour Paul Martin")).toBeNull();
    expect(panel.getByTestId("share-total")).toHaveTextContent("Le compte est bon.");
    fireEvent.click(panel.getByRole("button", { name: "Encaisser et rapprocher" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST")).toBe(true));
    const sending = calls.find((a) => a.method === "POST")!;
    expect(sending.url).toContain("/administratio/transactions/1/reconcile_registrations");
    expect(JSON.parse(sending.body!)).toEqual({ registrations: [{ participant_id: 1, amount_cents: 155000 }, { participant_id: 2, amount_cents: 58000 }] });
  });

  it("ne part pas tant que le total ne fait pas le montant reçu", async () => {
    const calls = stub({ views: { to_process: transfer }, sessions: SESSIONS });
    renderPage("/administration/reconciliation");
    const panel = await openPanel();
    fireEvent.change(await panel.findByLabelText("Montant pour Alice Hanssens"), { target: { value: "600" } });
    expect(panel.getByTestId("share-total")).toHaveTextContent("20,00 € de trop.");
    expect(panel.getByLabelText("Montant pour Alice Hanssens")).toHaveAccessibleDescription(/dus/);
    fireEvent.click(panel.getByRole("checkbox", { name: /Alice Hanssens/ }));
    expect(panel.getByTestId("share-total")).toHaveTextContent("Encore 580,00 € à répartir.");
    fireEvent.click(panel.getByRole("button", { name: "Encaisser et rapprocher" }));
    expect(calls.filter((a) => a.method === "POST")).toHaveLength(0);
    // The next one checked takes what is left, not its whole balance.
    fireEvent.click(panel.getByRole("checkbox", { name: /Paul Martin/ }));
    expect(panel.getByLabelText("Montant pour Paul Martin")).toHaveValue("580,00");
  });

  it("cherche une autre activité ; absent d'une sortie d'argent", async () => {
    stub({ views: { to_process: transfer }, sessions: SESSIONS });
    renderPage("/administration/reconciliation");
    const panel = await openPanel();
    const input = await panel.findByRole("combobox", { name: "Activité Academy" });
    fireEvent.click(input);
    fireEvent.change(input, { target: { value: "fruitiers" } });
    fireEvent.click(panel.getByRole("option", { name: "Taille des fruitiers" }));
    expect(panel.getAllByTestId("share-row")).toHaveLength(1);
    cleanup();
    stub();
    renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    expect(screen.queryByTestId("registration-share")).toBeNull();
  });
});
