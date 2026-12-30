import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { LigneMouvement } from "../../api/administratif";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const LIBELLES = {
  date: "Date", account: "Compte", counterpart: "Tiers", memo: "Libellé", category: "Catégorie", reconciliation: "Rapprochement", source: "Source",
  credit: "Entrée", debit: "Sortie",
};

const CAISSE = { id: 5, name: "Caisse", kind: "cash" };
const BANQUE = { id: 6, name: "Compte courant", kind: "bank" };

const ligne = (id: number, counterpart: string, extra: Partial<LigneMouvement> = {}): LigneMouvement => ({
  id, date: "2026-11-20", amount_cents: -1250, counterpart, memo: null, category: "Plants", status: "unmatched", source: "manual", cash_account_id: 5,
  reconciled_document_type: null, reconciled_document_id: null, direction: "out", source_kind: "manual", cash_account: CAISSE, reconciled_document: null,
  frozen: null, fiscal_locked: false, edit_fields: ["date", "cash_account_id", "counterpart", "memo", "category", "credit", "debit"], deletable: true,
  ...extra,
});

const LIGNES = [
  ligne(1, "Pépinière Exemple"),
  ligne(2, "Ferme Exemple", {
    amount_cents: 48000, direction: "in", source: "coda", source_kind: "bank", cash_account_id: 6, cash_account: BANQUE, frozen: "bank",
    edit_fields: ["counterpart", "memo", "category"],
  }),
];

const GRAND_LIVRE = {
  transactions: LIGNES, accounts: [CAISSE, BANQUE], year: 2026, tab: null, counts_by_tab: { to_reconcile: 2, reconciled: 0, ignored: 0, cash: 1 }, count_all: 2,
  totals: { count: 2, credit_cents: 48000, debit_cents: 1250 }, category_labels: ["Plants", "Frais bancaires"], cap: 5000, capped: false,
};

const COQUILLE = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" }, groupes: [], reglages: [] },
  colonnes: { table: "transactions", ordre: Object.keys(LIBELLES), masquees: ["source"], requises: ["counterpart"], defaut: true, libelles: LIBELLES },
};

const MOUVEMENT: { id: number; exercice_cloture: string | null; journal: never[]; suppression: { possible: boolean; motif_requis: boolean; refus: string | null } } = { id: 1, exercice_cloture: null, journal: [], suppression: { possible: true, motif_requis: true, refus: null } };

type Appel = { url: string; method: string; body?: string };
type Ecriture = (url: string, init: RequestInit) => Promise<Response> | undefined;

function stub({
  grants = ["administratio"],
  grandLivre = GRAND_LIVRE,
  grandLivreApres,
  mouvement = MOUVEMENT,
  ecrire,
}: { grants?: string[]; grandLivre?: typeof GRAND_LIVRE; grandLivreApres?: typeof GRAND_LIVRE; mouvement?: typeof MOUVEMENT; ecrire?: Ecriture } = {}) {
  const appels: Appel[] = [];
  let ecrit = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET" && !url.includes("/columns/")) ecrit = true;
      const gl = ecrit && grandLivreApres ? grandLivreApres : grandLivre;
      if (init?.method && init.method !== "GET" && ecrire) {
        const r = ecrire(url, init);
        if (r) return r;
      }
      const id = url.match(/\/administratio\/transactions\/(\d+)$/)?.[1];
      if (id) return ok({ transaction: gl.transactions.find((t) => t.id === Number(id)) });
      if (url.includes("/administratio/transactions?")) return ok(gl);
      if (/\/my\/administration\/transactions\/\d+/.test(url)) return ok({ mouvement });
      if (url.includes("/my/administration/transactions")) return ok({ administratif_mouvements: COQUILLE });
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

describe("Administratif, Mouvements", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le tableau : l'entrée et la sortie en deux colonnes, leurs totaux, l'exercice demandé au grand livre", async () => {
    const appels = stub();
    renderPage("/administration/transactions");
    const tableau = await screen.findByTestId("tableau");
    const entetes = within(tableau)
      .getAllByRole("columnheader")
      .map((h) => h.textContent)
      .filter((t) => t !== "Ouvrir");
    expect(entetes).toEqual(["Date", "Compte", "Tiers", "Libellé", "Catégorie", "Rapprochement", "Entrée", "Sortie"]);
    const [sortie, entree] = within(tableau).getAllByTestId("rangee");
    expect(within(sortie!).getByRole("button", { name: /12,50.*modifier sortie/ })).toBeInTheDocument();
    expect(within(entree!).getByText("480,00 €")).toBeInTheDocument();
    const pied = within(tableau).getAllByRole("rowgroup").at(-1)!;
    expect(pied).toHaveTextContent("480,00 €");
    expect(pied).toHaveTextContent("12,50 €");
    expect(screen.getByTestId("resume")).toHaveTextContent("2 mouvements · solde +467,50 €");
    const grandLivre = appels.find((a) => a.url.includes("/administratio/transactions?"))!;
    expect(new URL(grandLivre.url, "http://x").searchParams.get("year")).toBe("2026");
    expect(new URL(grandLivre.url, "http://x").searchParams.get("all")).toBe("true");
  });

  it("un mouvement venu de la banque garde sa date, son compte et son montant, et le dit ; le tiers se modifie", async () => {
    stub();
    renderPage("/administration/transactions");
    await screen.findByTestId("tableau");
    const banque = screen.getAllByTestId("rangee")[1]!;
    expect(within(banque).queryByRole("button", { name: /modifier entrée/ })).toBeNull();
    expect(within(banque).queryByRole("button", { name: /modifier date/ })).toBeNull();
    expect(within(banque).getAllByText(/venu de l'extrait bancaire/).length).toBeGreaterThan(0);
    expect(within(banque).getByRole("button", { name: "Modifier tiers" })).toBeInTheDocument();
  });

  it("les onglets de la v1 passent au grand livre ; le compte se filtre au bouton", async () => {
    const appels = stub();
    const router = renderPage("/administration/transactions?status=ignored");
    await screen.findByTestId("tableau");
    expect(appels.some((a) => a.url.includes("/administratio/transactions?") && a.url.includes("tab=ignored"))).toBe(true);
    const onglets = screen.getByRole("navigation", { name: /onglets|statut/i });
    expect(within(onglets).getByRole("link", { name: /À rapprocher/ })).toHaveTextContent("2");
    fireEvent.change(screen.getByRole("combobox", { name: "Compte" }), { target: { value: "6" } });
    expect(router.state.location.search).not.toContain("cash_account_id");
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(router.state.location.search).toContain("cash_account_id=6"));
  });

  it("une sortie se tape en texte avec ses milliers : rien ne part avant Entrée, le focus revient", async () => {
    const champs: unknown[] = [];
    stub({
      ecrire: (url, init) => {
        if (!url.endsWith("/field")) return undefined;
        champs.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ transaction: { ...LIGNES[0]!, amount_cents: -123450 } })));
      },
    });
    renderPage("/administration/transactions");
    await screen.findByTestId("tableau");
    const cellule = within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /modifier sortie/ });
    fireEvent.click(cellule);
    const panneau = screen.getByTestId("panneau-cellule");
    const champ = within(panneau).getByRole("textbox", { name: "Sortie" });
    expect(champ).toHaveAttribute("inputmode", "decimal");
    fireEvent.change(champ, { target: { value: "1.234,50" } });
    expect(champs).toHaveLength(0);
    fireEvent.submit(panneau);
    await waitFor(() => expect(champs).toEqual([{ field: "debit", value: "1.234,50" }]));
    await waitFor(() => expect(screen.queryByTestId("panneau-cellule")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /modifier sortie/ })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (sortie) pour « Pépinière Exemple ».");
  });

  it("Nouveau mouvement : le montant en texte, la caisse d'office, puis sa fiche", async () => {
    const envois: Record<string, unknown>[] = [];
    stub({
      ecrire: (url, init) => {
        if (!/\/administratio\/transactions$/.test(url)) return undefined;
        envois.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ transaction: { id: 1 } }), { status: 201 }));
      },
    });
    const router = renderPage("/administration/transactions");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByRole("link", { name: "Nouveau mouvement" }));
    const formulaire = await screen.findByTestId("formulaire-mouvement");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { name: "Nouveau mouvement" })));
    expect(within(formulaire).getByRole("combobox", { name: "Compte" })).toHaveValue("5");
    expect(within(formulaire).queryByRole("spinbutton")).toBeNull();
    fireEvent.change(within(formulaire).getByRole("combobox", { name: "Sens" }), { target: { value: "in" } });
    fireEvent.change(within(formulaire).getByRole("textbox", { name: "Montant, en euros" }), { target: { value: "1.234,50" } });
    fireEvent.change(within(formulaire).getByRole("textbox", { name: "Tiers" }), { target: { value: "Client Exemple" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Créer le mouvement" }));
    await waitFor(() => expect(envois).toHaveLength(1));
    expect(envois[0]).toMatchObject({ cash_account_id: "5", direction: "in", amount_euros: "1.234,50", counterpart: "Client Exemple" });
    await waitFor(() => expect(router.state.location.search).toBe("?record=1"));
    expect(await screen.findByTestId("fiche-mouvement")).toBeInTheDocument();
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement « Client Exemple » créé.");
  });

  it("la fiche : Écarter garde le focus sur le bouton qui devient « Remettre dans la file », et c'est dit", async () => {
    const gestes: string[] = [];
    stub({
      // Le grand livre relu dit désormais « écarté ».
      grandLivreApres: { ...GRAND_LIVRE, transactions: [{ ...LIGNES[0]!, status: "ignored" }, LIGNES[1]!] },
      ecrire: (url, init) => {
        if (init.method !== "POST" || !/\/(ignore|restore)$/.test(url)) return undefined;
        gestes.push(url.split("/").at(-1)!);
        return Promise.resolve(new Response(JSON.stringify({ transaction: { id: 1 } })));
      },
    });
    renderPage("/administration/transactions?record=1");
    const fiche = await screen.findByTestId("fiche-mouvement");
    const bouton = within(fiche).getByRole("button", { name: "Écarter" });
    bouton.focus();
    fireEvent.click(bouton);
    await waitFor(() => expect(gestes).toEqual(["ignore"]));
    const remettre = await within(fiche).findByRole("button", { name: "Remettre dans la file" });
    expect(document.activeElement).toBe(remettre);
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement écarté : il quitte la file à rapprocher.");
  });

  it("dans un exercice clôturé, seul le libellé part", async () => {
    const envois: Record<string, unknown>[] = [];
    stub({
      grandLivre: { ...GRAND_LIVRE, transactions: [{ ...LIGNES[0]!, fiscal_locked: true, edit_fields: ["memo"] }, LIGNES[1]!] },
      mouvement: { ...MOUVEMENT, exercice_cloture: "Exercice 2026", suppression: { possible: false, motif_requis: true, refus: "exercice_cloture" } },
      ecrire: (url, init) => {
        if (init.method !== "PATCH" || !/transactions\/1$/.test(url)) return undefined;
        envois.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ transaction: { id: 1 } })));
      },
    });
    renderPage("/administration/transactions?record=1");
    const fiche = await screen.findByTestId("fiche-mouvement");
    expect(within(fiche).getByText(/seul le libellé se corrige encore/)).toBeInTheDocument();
    expect(within(fiche).getByRole("textbox", { name: "Montant, en euros" })).toBeDisabled();
    expect(within(fiche).getByRole("textbox", { name: "Tiers" })).toBeDisabled();
    expect(within(fiche).getByText("Ce mouvement est dans un exercice clôturé : il ne se supprime plus.")).toBeInTheDocument();
    fireEvent.change(within(fiche).getByRole("textbox", { name: "Libellé" }), { target: { value: "Correction" } });
    fireEvent.click(within(fiche).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(envois).toEqual([{ memo: "Correction" }]));
    // Dit une seule fois, par le statut du formulaire.
    await within(fiche).findByText("Mouvement enregistré.");
    expect(screen.getAllByText("Mouvement enregistré.")).toHaveLength(1);
  });

  it("« Réinitialiser les filtres » de la liste vide vide aussi le formulaire", async () => {
    stub({ grandLivre: { ...GRAND_LIVRE, transactions: [], count_all: 0, totals: { count: 0, credit_cents: 0, debit_cents: 0 } } });
    const router = renderPage("/administration/transactions?q=zzz&cash_account_id=6");
    expect(await screen.findByRole("searchbox", { name: "Recherche" })).toHaveValue("zzz");
    const lien = (await screen.findAllByRole("link", { name: "Réinitialiser les filtres" })).at(-1)!;
    fireEvent.click(lien);
    await waitFor(() => expect(router.state.location.search).not.toContain("q=zzz"));
    await waitFor(() => expect(screen.getByRole("searchbox", { name: "Recherche" })).toHaveValue(""));
    expect(screen.getByRole("combobox", { name: "Compte" })).toHaveValue("");
  });

  it("Supprimer un mouvement saisi à la main : le motif part, le focus va à la rangée voisine", async () => {
    const suppressions: string[] = [];
    stub({
      ecrire: (url, init) => {
        if (init.method !== "DELETE" || !/transactions\/1$/.test(url)) return undefined;
        suppressions.push(init.body as string);
        return Promise.resolve(new Response(null, { status: 204 }));
      },
    });
    renderPage("/administration/transactions?record=1");
    const fiche = await screen.findByTestId("fiche-mouvement");
    fireEvent.click(within(fiche).getByRole("button", { name: "Supprimer le mouvement" }));
    const motif = within(fiche).getByRole("textbox", { name: /Motif de la suppression/ });
    await waitFor(() => expect(document.activeElement).toBe(motif));
    fireEvent.change(motif, { target: { value: "Doublon" } });
    fireEvent.click(within(fiche).getByRole("button", { name: "Supprimer définitivement" }));
    await waitFor(() => expect(suppressions).toEqual([JSON.stringify({ reason: "Doublon" })]));
    await waitFor(() => expect(screen.queryByTestId("fiche-mouvement")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Ouvrir le détail de « Ferme Exemple »" })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement « Pépinière Exemple » supprimé.");
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/transactions");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/my/administration") || a.url.includes("/administratio/"))).toBe(false);
  });
});
