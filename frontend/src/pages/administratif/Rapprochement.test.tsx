import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MouvementARapprocher, OpenSession, PropositionRapprochement } from "../../api/administratif";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const COQUILLE = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" }, groupes: [], reglages: [] },
};

const BANQUE = { id: 6, name: "Compte courant", kind: "bank" };

const proposition = (id: number, extra: Partial<PropositionRapprochement> = {}): PropositionRapprochement => ({
  kind: "expense", id, title: `Facture ${id}`, date: "2026-11-18", counterparty: "Pépinière Exemple", reference: null, status: "À payer",
  amount_cents: 12500, amount_gap_cents: 0, level: "probable", reasons: ["même montant"], warnings: [], obvious: false, url: null,
  action: { method: "POST", path: "/administratio/transactions/1/reconcile", params: { document_type: "Expense", document_id: id } },
  ...extra,
});

const mouvement = (id: number, extra: Partial<MouvementARapprocher> = {}): MouvementARapprocher => ({
  id, date: "2026-11-20", amount_cents: -12500, counterpart: `Tiers ${id}`, memo: null, status: "to_reconcile", direction: "out",
  cash_account: BANQUE, fiscal_locked: false, hint: { level: "aucune", leads: 0 }, propositions: [], ...extra,
});

const A_TRAITER = {
  view: "to_process", year: 2026, counts: { to_process: 3, ignored: 1, reconciled: 1 }, total_open_cents: 50000,
  months: ["2026-11", "2026-10"], accounts: [BANQUE, { id: 7, name: "Caisse", kind: "cash" }], filtered: false,
  ready_count: 1, total_count: 3, page: 1, pages: 1, per_page: 50,
  movements: [
    mouvement(1, {
      counterpart: "Pépinière Exemple", hint: { level: "sur", leads: 1 },
      propositions: [
        proposition(31, { obvious: true, level: "sur", reasons: ["même montant", "même tiers"] }),
        proposition(32, { title: "Facture ancienne", level: "faible", date: "2025-10-01" }),
      ],
    }),
    mouvement(2, {
      counterpart: "Léa Martin", amount_cents: -4200, hint: { level: "piste", leads: 1 },
      propositions: [proposition(41, { kind: "km", title: "Note km de Léa Martin", amount_cents: 4200, action: { method: "POST", path: "/administratio/transactions/2/reconcile_km", params: { claim_id: 41 } } })],
    }),
    mouvement(3, {
      counterpart: "Camille Exemple", amount_cents: 18000, direction: "in", hint: { level: "piste", leads: 1 },
      propositions: [proposition(51, { kind: "payment", title: "Inscription de Camille Exemple", amount_cents: 18000, action: { method: "POST", path: "/administratio/transactions/3/reconcile_inscription", params: { payment_id: 51 } } })],
    }),
  ],
};

const ECARTES = {
  ...A_TRAITER, view: "ignored", total_count: 2,
  movements: [mouvement(8, { counterpart: "Frais bancaires" }), mouvement(9, { counterpart: "Virement interne", fiscal_locked: true })],
};
const RAPPROCHES = {
  ...A_TRAITER, view: "reconciled", total_count: 2,
  movements: [
    mouvement(11, { counterpart: "Ferme Exemple", reconciled_document: { type: "Expense", id: 71, name: "Plants de haie", url: null } }),
    mouvement(12, { counterpart: "Commune Exemple", reconciled_document: { type: "Revenue", id: 72, name: "Subside", url: null } }),
  ],
};

type Appel = { url: string; method: string; body?: string };
type Ecriture = (url: string, init: RequestInit) => Promise<Response> | undefined;
type Liste = Record<string, unknown> & { movements: MouvementARapprocher[] };

function stub({ grants = ["administratio"], vues = {}, apres, ecrire, recherche, sessions = [] }: { sessions?: OpenSession[]; grants?: string[]; vues?: Record<string, Liste>; apres?: Record<string, Liste>; ecrire?: Ecriture; recherche?: PropositionRapprochement[] } = {}) {
  const appels: Appel[] = [];
  let ecrit = false;
  const toutes: Record<string, Liste> = { to_process: A_TRAITER as Liste, ignored: ECARTES as Liste, reconciled: RAPPROCHES as Liste, ...vues };
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET" && !url.includes("/columns/")) {
        ecrit = true;
        const r = ecrire?.(url, init);
        if (r) return r;
        return ok({});
      }
      if (url.includes("/administratio/reconciliation/registrations")) return ok({ sessions });
      if (url.includes("/administratio/reconciliation/search")) return ok({ results: recherche ?? [] });
      if (url.includes("/administratio/reconciliation?")) {
        const vue = new URL(url, "http://x").searchParams.get("view") ?? "to_process";
        return ok((ecrit && apres?.[vue]) || toutes[vue]);
      }
      if (url.includes("/my/administration/reconciliation")) return ok({ administratif_rapprochement: COQUILLE });
      return ok({});
    }),
  );
  return appels;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

// Le nom d'un bouton qui dit sa pièce : « Verbe : titre » (jsdom colle les deux).
const echapper = (t: string) => t.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const nom = (verbe: string, titre: string) => new RegExp(`^${echapper(verbe)}\\s?: ${echapper(titre)}$`);

const sansLe = (id: number) => ({ ...A_TRAITER, counts: { ...A_TRAITER.counts, to_process: 2 }, movements: A_TRAITER.movements.filter((m) => m.id !== id) }) as Liste;

describe("Administratif, Rapprochement", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la file et le mouvement choisi : l'exercice part à l'API, la meilleure proposition en tête, les peu probables repliées", async () => {
    const appels = stub();
    renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    expect(appels.some((a) => a.url.includes("/administratio/reconciliation?") && a.url.includes("view=to_process") && a.url.includes("year=2026"))).toBe(true);
    expect(screen.getByText("3 mouvements à traiter, 500,00 € au total.")).toBeInTheDocument();
    expect(screen.getByTestId("progression")).toHaveTextContent("40 % traités");
    const file = screen.getAllByTestId("file-mouvement");
    expect(file).toHaveLength(3);
    expect(file[0]).toHaveAttribute("aria-current", "true");
    expect(within(file[0]!).getByText("sûr")).toBeInTheDocument();
    expect(within(detail).getByRole("heading", { level: 2 })).toHaveTextContent("Pépinière Exemple");
    const cartes = within(screen.getByTestId("propositions")).getAllByTestId("proposition");
    expect(within(cartes[0]!).getByText("Meilleure proposition")).toBeInTheDocument();
    expect(within(cartes[0]!).getByText("2 jours avant le mouvement", { exact: false })).toBeInTheDocument();
    expect(screen.getByText("1 autre pièce du même montant, peu probable")).toBeInTheDocument();
    // La création ouvre le tiroir de dépense, prérempli depuis le mouvement.
    const creer = within(detail).getByRole("link", { name: "Créer la dépense depuis ce mouvement" });
    expect(creer.getAttribute("href")).toBe("/administration/expenses?record=new&from=1&return_to=%2Fadministration%2Freconciliation");
  });

  it("Créer la dépense garde les filtres du Rapprochement pour le retour (retour=)", async () => {
    stub();
    renderPage("/administration/reconciliation?q=ferme&record=2");
    const detail = await screen.findByTestId("detail");
    const creer = within(detail).getAllByRole("link", { name: /Créer la (dépense|recette) depuis ce mouvement/ })[0]!;
    const retour = new URL(creer.getAttribute("href")!, "http://x").searchParams.get("return_to");
    expect(retour).toBe("/administration/reconciliation?q=ferme");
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
    const titre = await screen.findByRole("heading", { level: 2, name: /Léa Martin/ });
    await waitFor(() => expect(document.activeElement).toBe(titre));
    expect(within(screen.getByTestId("detail")).getByRole("button", { name: nom("Payer et rapprocher", "Note km de Léa Martin") })).toBeInTheDocument();
  });

  it("Rapprocher : le geste de l'API part tel quel, puis le mouvement suivant, annoncé, avec le focus", async () => {
    const appels = stub({ apres: { to_process: sansLe(1) } });
    const router = renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    fireEvent.click(within(detail).getByRole("button", { name: nom("Rapprocher", "Facture 31") }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST")).toBe(true));
    const envoi = appels.find((a) => a.method === "POST")!;
    expect(envoi.url).toContain("/administratio/transactions/1/reconcile");
    expect(JSON.parse(envoi.body!)).toEqual({ document_type: "Expense", document_id: 31 });
    await waitFor(() => expect(router.state.location.search).toContain("record=2"));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement « Pépinière Exemple » rapproché de « Facture 31 ». Mouvement suivant affiché.");
    const titre = await screen.findByRole("heading", { level: 2, name: /Léa Martin/ });
    await waitFor(() => expect(document.activeElement).toBe(titre));
  });

  it("payer une note km et encaisser une inscription passent par leurs gestes", async () => {
    const appels = stub();
    renderPage("/administration/reconciliation?record=2");
    let detail = await screen.findByTestId("detail");
    fireEvent.click(within(detail).getByRole("button", { name: nom("Payer et rapprocher", "Note km de Léa Martin") }));
    await waitFor(() => expect(appels.filter((a) => a.method === "POST")).toHaveLength(1));
    const km = appels.find((a) => a.method === "POST")!;
    expect(km.url).toContain("/administratio/transactions/2/reconcile_km");
    expect(JSON.parse(km.body!)).toEqual({ claim_id: 41 });

    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: /Camille Exemple/ })).toBeInTheDocument());
    detail = screen.getByTestId("detail");
    fireEvent.click(within(detail).getByRole("button", { name: nom("Encaisser et rapprocher", "Inscription de Camille Exemple") }));
    await waitFor(() => expect(appels.filter((a) => a.method === "POST")).toHaveLength(2));
    const inscription = appels.filter((a) => a.method === "POST")[1]!;
    expect(inscription.url).toContain("/administratio/transactions/3/reconcile_inscription");
    expect(JSON.parse(inscription.body!)).toEqual({ payment_id: 51 });
  });

  it("une pièce du mauvais sens est refusée : le refus en clair prend le focus, rien ne bouge", async () => {
    stub({ ecrire: () => Promise.resolve(new Response(JSON.stringify({ error: { code: "direction_mismatch" } }), { status: 422 })) });
    const router = renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    fireEvent.click(within(detail).getByRole("button", { name: nom("Rapprocher", "Facture 31") }));
    const alerte = await within(detail).findByRole("alert");
    expect(alerte).toHaveTextContent("Cette pièce attend un mouvement dans l'autre sens : une dépense se rapproche d'une sortie, une recette d'une entrée.");
    await waitFor(() => expect(document.activeElement).toBe(alerte));
    expect(router.state.location.search).not.toContain("record=2");
  });

  it("Écarter : le mouvement quitte la file, le suivant s'affiche", async () => {
    const appels = stub({ apres: { to_process: sansLe(1) } });
    const router = renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    fireEvent.click(within(detail).getByRole("button", { name: "Écarter (frais bancaires, transfert interne)" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/1/ignore"))).toBe(true));
    await waitFor(() => expect(router.state.location.search).toContain("record=2"));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement « Pépinière Exemple » écarté.");
  });

  it("un mouvement d'un exercice clôturé : les gestes le disent et ne partent pas", async () => {
    const fige = { ...A_TRAITER, movements: A_TRAITER.movements.map((m) => (m.id === 1 ? { ...m, fiscal_locked: true } : m)) } as Liste;
    const appels = stub({ vues: { to_process: fige } });
    renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    const rapprocher = within(detail).getByRole("button", { name: nom("Rapprocher", "Facture 31") });
    const ecarter = within(detail).getByRole("button", { name: "Écarter (frais bancaires, transfert interne)" });
    for (const b of [rapprocher, ecarter]) {
      expect(b).toHaveAttribute("aria-disabled", "true");
      expect(b).toHaveAccessibleDescription("Exercice clôturé : ce mouvement ne bouge plus.");
      fireEvent.click(b);
    }
    expect(appels.some((a) => a.method !== "GET" && a.url.includes("/administratio/transactions/"))).toBe(false);
  });

  it("Chercher une autre pièce : le résultat se compte et se rapproche", async () => {
    const appels = stub({ recherche: [proposition(61, { title: "Facture partielle", amount_cents: 10000, amount_gap_cents: -2500, level: undefined, reasons: [] })] });
    renderPage("/administration/reconciliation");
    const detail = await screen.findByTestId("detail");
    const chercher = within(detail).getByTestId("chercher");
    fireEvent.click(within(chercher).getByText("Chercher une autre pièce"));
    fireEvent.change(within(chercher).getByRole("searchbox"), { target: { value: "partielle" } });
    fireEvent.submit(within(chercher).getByRole("search"));
    expect(await within(chercher).findByText("1 pièce trouvée.")).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/administratio/reconciliation/search?transaction_id=1&q=partielle"))).toBe(true);
    expect(within(chercher).getByText("écart −25,00 €", { exact: false })).toBeInTheDocument();
    fireEvent.click(within(chercher).getByRole("button", { name: nom("Rapprocher", "Facture partielle") }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && JSON.parse(a.body ?? "{}").document_id === 61)).toBe(true));
  });

  it("Écartés : remettre dans la file ; un exercice clôturé ne bouge plus", async () => {
    const appels = stub({ apres: { ignored: { ...ECARTES, movements: [ECARTES.movements[1]!] } as Liste } });
    renderPage("/administration/reconciliation?status=ecartes");
    const liste = await screen.findByTestId("ecartes");
    expect(appels.some((a) => a.url.includes("view=ignored"))).toBe(true);
    // Jamais `disabled` : le bouton garde le focus, dit pourquoi, et ne part pas.
    const fige = within(liste).getByRole("button", { name: nom("Remettre dans la file", "Virement interne") });
    expect(fige).not.toBeDisabled();
    expect(fige).toHaveAttribute("aria-disabled", "true");
    expect(fige).toHaveAccessibleDescription("Exercice clôturé : ce mouvement ne bouge plus.");
    fireEvent.click(fige);
    expect(appels.some((a) => a.url.endsWith("/administratio/transactions/9/restore"))).toBe(false);
    fireEvent.click(within(liste).getByRole("button", { name: nom("Remettre dans la file", "Frais bancaires") }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/8/restore"))).toBe(true));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement « Frais bancaires » remis dans la file à traiter."));
    await waitFor(() => expect(screen.queryByRole("button", { name: nom("Remettre dans la file", "Frais bancaires") })).toBeNull());
    // La rangée suivante est figée : le focus s'y pose quand même, jamais sur BODY.
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: nom("Remettre dans la file", "Virement interne") })));
  });

  it("Rapprochés : défaire remet le mouvement dans la file, le focus passe à la rangée suivante", async () => {
    const appels = stub({ apres: { reconciled: { ...RAPPROCHES, movements: [RAPPROCHES.movements[1]!] } as Liste } });
    renderPage("/administration/reconciliation?status=rapproches");
    const liste = await screen.findByTestId("rapproches");
    expect(within(liste).getByRole("link", { name: "Plants de haie" }).getAttribute("href")).toBe("/administration/expenses?record=71");
    fireEvent.click(within(liste).getByRole("button", { name: nom("Défaire le rapprochement", "Ferme Exemple") }));
    await waitFor(() => expect(appels.some((a) => a.method === "DELETE" && a.url.endsWith("/administratio/transactions/11/reconcile"))).toBe(true));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: nom("Défaire le rapprochement", "Commune Exemple") })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Rapprochement de « Ferme Exemple » défait : le mouvement revient dans la file à traiter.");
  });

  it("les filtres partent au bouton Filtrer, avec les noms de l'API", async () => {
    const appels = stub();
    const router = renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    const form = screen.getByRole("search", { name: "Filtrer les mouvements" });
    fireEvent.change(within(form).getByRole("combobox", { name: "Sens" }), { target: { value: "out" } });
    fireEvent.change(within(form).getByRole("combobox", { name: "Mois" }), { target: { value: "2026-10" } });
    expect(router.state.location.search).toBe("");
    fireEvent.click(within(form).getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(router.state.location.search).toContain("direction=out"));
    await waitFor(() => expect(appels.some((a) => a.url.includes("direction=out") && a.url.includes("month=2026-10"))).toBe(true));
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
    const recherche = screen.getByRole("searchbox", { name: "Recherche" });
    fireEvent.keyDown(recherche, { key: "j" });
    fireEvent.keyDown(document.body, { key: "j", ctrlKey: true });
    fireEvent.keyDown(document.body, { key: "J", shiftKey: true });
    const fenetre = document.createElement("div");
    fenetre.setAttribute("role", "dialog");
    document.body.appendChild(fenetre);
    fireEvent.keyDown(document.body, { key: "j" });
    fenetre.remove();
    expect(router.state.location.search).toBe("");
  });

  it("clavier : Entrée rapproche la meilleure proposition, E écarte", async () => {
    const appels = stub({ apres: { to_process: sansLe(1) } });
    renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    fireEvent.keyDown(document.body, { key: "Enter" });
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/1/reconcile"))).toBe(true));
    cleanup();
    vi.unstubAllGlobals();
    const appels2 = stub({ apres: { to_process: sansLe(1) } });
    renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    fireEvent.keyDown(document.body, { key: "e" });
    await waitFor(() => expect(appels2.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/1/ignore"))).toBe(true));
  });

  it("clavier : une touche tenue (e.repeat) ne rapproche ni n'écarte : Entrée et E sont des gestes d'argent", async () => {
    const appels = stub({ apres: { to_process: sansLe(1) } });
    renderPage("/administration/reconciliation");
    await screen.findByTestId("detail");
    fireEvent.keyDown(document.body, { key: "Enter", repeat: true });
    fireEvent.keyDown(document.body, { key: "e", repeat: true });
    fireEvent.keyDown(document.body, { key: "E", repeat: true });
    await new Promise((r) => setTimeout(r, 50));
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    // La même touche sans répétition garde son effet.
    fireEvent.keyDown(document.body, { key: "Enter" });
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/1/reconcile"))).toBe(true));
  });

  it("clavier : Entrée sans proposition nette ne rapproche rien ; N ouvre la création", async () => {
    const appels = stub();
    const router = renderPage("/administration/reconciliation?record=2");
    await screen.findByTestId("detail");
    fireEvent.keyDown(document.body, { key: "Enter" });
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.keyDown(document.body, { key: "n" });
    await waitFor(() => expect(router.state.location.pathname).toBe("/administration/expenses"));
    expect(router.state.location.search).toContain("from=2");
  });

  it("sans la lentille : l'accès réservé, sans requête au rapprochement", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/reconciliation");
    expect((await screen.findAllByText(/réservé/i)).length).toBeGreaterThan(0);
    expect(appels.some((a) => a.url.includes("reconciliation"))).toBe(false);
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
  const transfer = { ...A_TRAITER, movements: [mouvement(1, { amount_cents: 213000, direction: "in", counterpart: "M ET MME HANSSENS DELVAUX" })] } as Liste;
  const openPanel = async () => {
    const panel = (await screen.findByTestId("registration-share")) as HTMLDetailsElement;
    panel.open = true;
    fireEvent(panel, new Event("toggle"));
    return within(panel);
  };

  it("coche les personnes nommées, avec leur solde, et envoie la répartition", async () => {
    const appels = stub({ vues: { to_process: transfer }, sessions: SESSIONS });
    renderPage("/administration/reconciliation");
    const panel = await openPanel();
    expect(await panel.findByLabelText("Montant pour Isabelle Delvaux")).toHaveValue("1550,00");
    expect(panel.getByLabelText("Montant pour Alice Hanssens")).toHaveValue("580,00");
    expect(panel.queryByLabelText("Montant pour Paul Martin")).toBeNull();
    expect(panel.getByTestId("share-total")).toHaveTextContent("Le compte est bon.");
    fireEvent.click(panel.getByRole("button", { name: "Encaisser et rapprocher" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST")).toBe(true));
    const envoi = appels.find((a) => a.method === "POST")!;
    expect(envoi.url).toContain("/administratio/transactions/1/reconcile_registrations");
    expect(JSON.parse(envoi.body!)).toEqual({ registrations: [{ participant_id: 1, amount_cents: 155000 }, { participant_id: 2, amount_cents: 58000 }] });
  });

  it("ne part pas tant que le total ne fait pas le montant reçu", async () => {
    const appels = stub({ vues: { to_process: transfer }, sessions: SESSIONS });
    renderPage("/administration/reconciliation");
    const panel = await openPanel();
    fireEvent.change(await panel.findByLabelText("Montant pour Alice Hanssens"), { target: { value: "600" } });
    expect(panel.getByTestId("share-total")).toHaveTextContent("20,00 € de trop.");
    expect(panel.getByLabelText("Montant pour Alice Hanssens")).toHaveAccessibleDescription(/dus/);
    fireEvent.click(panel.getByRole("checkbox", { name: /Alice Hanssens/ }));
    expect(panel.getByTestId("share-total")).toHaveTextContent("Encore 580,00 € à répartir.");
    fireEvent.click(panel.getByRole("button", { name: "Encaisser et rapprocher" }));
    expect(appels.filter((a) => a.method === "POST")).toHaveLength(0);
    // The next one checked takes what is left, not its whole balance.
    fireEvent.click(panel.getByRole("checkbox", { name: /Paul Martin/ }));
    expect(panel.getByLabelText("Montant pour Paul Martin")).toHaveValue("580,00");
  });

  it("cherche une autre activité ; absent d'une sortie d'argent", async () => {
    stub({ vues: { to_process: transfer }, sessions: SESSIONS });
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
