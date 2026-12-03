import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Caisse, LigneMouvement } from "../../api/administratifCaisse";
import { lireMontant } from "../../lib/montantSaisi";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants,
  },
});

const LIBELLES: Record<string, string> = {
  date: "Date",
  counterpart: "Tiers",
  memo: "Libellé",
  category: "Catégorie",
  credit: "Entrée",
  debit: "Sortie",
  reconciliation: "Rapprochement",
  source: "Origine",
};

const ligne = (id: number, extra: Partial<LigneMouvement> = {}): LigneMouvement => ({
  id,
  date: "2026-03-10",
  amount_cents: -1_250,
  counterpart: `Tiers ${id}`,
  memo: "Timbres",
  category: "Fournitures",
  status: "unmatched",
  source: "manual",
  cash_account_id: 7,
  direction: "out",
  source_kind: "manual",
  reconciled_document: null,
  frozen: null,
  fiscal_locked: false,
  edit_fields: ["date", "cash_account_id", "counterpart", "memo", "category", "credit", "debit"],
  deletable: true,
  ...extra,
});

const CAISSE: Caisse = {
  contexte: {
    structures: [
      { id: 1, nom: "Semisto ASBL" },
      { id: 2, nom: "Asso Exemple" },
    ],
    structure: { id: 1, nom: "Semisto ASBL" },
    exercice: 2026,
    exercices: [{ annee: 2026, cloture: false }],
    admin: true,
  },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administratif" },
    groupes: [
      {
        cle: "argent",
        libelle: "Argent",
        entrees: [
          {
            cle: "caisse",
            libelle: "Caisse",
            url: "/app/administratif/caisse?exercice=2026",
            badge: null,
          },
        ],
      },
    ],
    reglages: [],
  },
  caisse: { id: 7, nom: "Caisse", structure_id: 1 },
  solde: { cents: 8_750, entrees: 20_000, sorties: 11_250, negatif: false },
  periode: { du: "2026-01-01", au: "2026-12-31" },
  totaux: { nombre: 3, entrees: 10_000, sorties: 2_500, net: 7_500 },
  colonnes: {
    table: "caisse",
    ordre: Object.keys(LIBELLES),
    masquees: ["source"],
    requises: ["counterpart"],
    defaut: true,
    libelles: LIBELLES,
  },
  lignes: [
    ligne(1),
    ligne(2, {
      amount_cents: 10_000,
      direction: "in",
      counterpart: "Vente au comptoir",
      memo: null,
    }),
    ligne(3, {
      date: "2025-12-20",
      fiscal_locked: true,
      deletable: false,
      edit_fields: ["memo"],
      reconciled_document: {
        type: "Expense",
        id: 41,
        name: "Facture papeterie",
        url: "/administratio/expenses/41/edit",
      },
      frozen: "reconciled",
    }),
  ],
  plafond: 5000,
  tronque: false,
  clotures: [{ du: "2025-01-01", au: "2025-12-31", libelle: "2025" }],
  categories: ["Fournitures", "Ventes"],
  grand_livre_url: "/administratio/transactions?cash_account_id=7",
};

type Appel = { url: string; method: string; body?: string };

function stub({
  grants = ["administratio"],
  caisse = CAISSE,
  refus,
}: {
  grants?: string[];
  caisse?: Caisse;
  refus?: {
    code: string;
    messages?: string[];
    champs?: Record<string, string[]>;
  };
} = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/administratif/colonnes/")) return ok({ colonnes: caisse.colonnes });
      if (url.includes("/administratio/transactions") && method !== "GET") {
        if (refus) return ok({ error: refus }, 422);
        if (method === "DELETE") return Promise.resolve(new Response(null, { status: 204 }));
        return ok({ transaction: caisse.lignes[0] }, method === "POST" ? 201 : 200);
      }
      if (url.includes("/my/administratif/caisse")) return ok({ administratif_caisse: caisse });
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

const entetes = () =>
  within(screen.getByTestId("tableau"))
    .getAllByRole("columnheader")
    .map((h) => h.textContent);
const ecritures = (appels: Appel[]) => appels.filter((a) => a.method !== "GET");

describe("Administratif, Caisse", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la carte de solde, les mouvements de l'exercice en entrée et sortie, leurs totaux", async () => {
    const appels = stub();
    renderPage("/administratif/caisse?structure_id=1");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1, name: "Caisse" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.endsWith("/my/administratif/caisse?structure_id=1"))).toBe(true);
    const solde = screen.getByTestId("solde");
    expect(solde.textContent).toMatch(/87,50\s?€/);
    expect(solde.textContent).toMatch(/200,00\s?€/);
    expect(solde.textContent).toMatch(/112,50\s?€/);
    expect(within(solde).queryByText(/négatif/)).toBeNull();
    expect(entetes()).toEqual(["Date", "Tiers", "Libellé", "Catégorie", "Entrée", "Sortie", "Rapprochement"]);
    const pied = screen.getByTestId("pied");
    expect(pied).toHaveTextContent("Total · 3 mouvements");
    expect(pied.textContent).toMatch(/100,00\s?€/);
    expect(pied.textContent).toMatch(/25,00\s?€/);
    const [, , ancienne] = screen.getAllByTestId("rangee");
    // Une dépense rapprochée s'ouvre dans le tiroir des Dépenses v2.
    expect(
      within(ancienne!).getByRole("link", {
        name: "Rapproché · Facture papeterie",
      }),
    ).toHaveAttribute("href", "/administratif/depenses?piece=41");
    expect(screen.getByRole("link", { name: "Voir dans le grand livre" })).toHaveAttribute("href", "/administratio/transactions?cash_account_id=7");
    // La structure est requise : pas de « Toutes les structures ».
    expect(screen.queryByRole("option", { name: /Toutes/ })).toBeNull();
  });

  it("un solde négatif est signalé, comme la v1", async () => {
    stub({
      caisse: {
        ...CAISSE,
        solde: { cents: -500, entrees: 0, sorties: 500, negatif: true },
      },
    });
    renderPage("/administratif/caisse");
    const solde = await screen.findByTestId("solde");
    expect(within(solde).getByText(/Le solde de la caisse est négatif/)).toBeInTheDocument();
  });

  it("la saisie : un montant illisible est signalé avant l'envoi ; « 1 234,56 » part tel quel, et c'est annoncé", async () => {
    const appels = stub();
    renderPage("/administratif/caisse");
    const saisie = await screen.findByTestId("saisie");
    const montant = within(saisie).getByRole("textbox", {
      name: "Montant (€)",
    });
    fireEvent.change(montant, { target: { value: "12,345" } });
    fireEvent.click(within(saisie).getByRole("button", { name: "Ajouter le mouvement" }));
    expect(montant).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(montant);
    expect(montant).toHaveAccessibleDescription(/deux décimales au plus/);
    // Le focus ne bouge pas (il était déjà là) : le refus se dit par la région vivante,
    // et se redit au refus suivant, même message.
    const vivante = within(saisie).getByTestId("annonce-refus");
    expect(vivante).toHaveAttribute("aria-live", "assertive");
    expect(vivante.textContent).toMatch(/deux décimales au plus/);
    const premier = vivante.textContent;
    fireEvent.click(within(saisie).getByRole("button", { name: "Ajouter le mouvement" }));
    expect(vivante.textContent).toMatch(/deux décimales au plus/);
    expect(vivante.textContent).not.toBe(premier);
    expect(ecritures(appels)).toHaveLength(0);

    fireEvent.change(montant, { target: { value: "1 234,56" } });
    fireEvent.change(within(saisie).getByLabelText("Date"), {
      target: { value: "2026-03-02" },
    });
    fireEvent.change(within(saisie).getByRole("combobox", { name: "Sens" }), {
      target: { value: "in" },
    });
    fireEvent.change(within(saisie).getByRole("textbox", { name: "Tiers" }), {
      target: { value: "Marché Exemple" },
    });
    fireEvent.click(within(saisie).getByRole("button", { name: "Ajouter le mouvement" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]).toMatchObject({
      url: "/api/v1/administratio/transactions",
      method: "POST",
    });
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({
      cash_account_id: 7,
      direction: "in",
      amount_euros: "1 234,56",
      date: "2026-03-02",
      counterpart: "Marché Exemple",
      memo: "",
      category: "",
    });
    await waitFor(() => expect(screen.getByTestId("annonce").textContent).toMatch(/Mouvement enregistré : entrée de 1[\s ]?234,56\s?€ le 02\/03\/2026\./));
    expect(montant).toHaveValue("");
    expect(document.activeElement).toBe(montant);
  });

  it("le verrou d'exercice : une date dans un exercice clôturé est refusée avant l'envoi", async () => {
    const appels = stub();
    renderPage("/administratif/caisse");
    const saisie = await screen.findByTestId("saisie");
    fireEvent.change(within(saisie).getByRole("textbox", { name: "Montant (€)" }), { target: { value: "5" } });
    const date = within(saisie).getByLabelText("Date");
    fireEvent.change(date, { target: { value: "2025-06-01" } });
    fireEvent.click(within(saisie).getByRole("button", { name: "Ajouter le mouvement" }));
    expect(date).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(document.activeElement).toBe(date));
    expect(date).toHaveAccessibleDescription(/L'exercice 2025 est clôturé/);
    expect(within(saisie).getByTestId("annonce-refus").textContent).toMatch(/L'exercice 2025 est clôturé/);
    expect(ecritures(appels)).toHaveLength(0);
  });

  it("un refus du serveur sur la saisie se dit à côté du champ en cause", async () => {
    stub({
      refus: { code: "fiscal_year_closed", messages: ["Exercice clôturé"] },
    });
    renderPage("/administratif/caisse");
    const saisie = await screen.findByTestId("saisie");
    fireEvent.change(within(saisie).getByRole("textbox", { name: "Montant (€)" }), { target: { value: "5" } });
    fireEvent.click(within(saisie).getByRole("button", { name: "Ajouter le mouvement" }));
    const date = within(saisie).getByLabelText("Date");
    await waitFor(() => expect(document.activeElement).toBe(date));
    expect(date).toHaveAttribute("aria-invalid", "true");
    expect(date).toHaveAccessibleDescription(/Cet exercice est clôturé/);
    expect(within(saisie).getByTestId("annonce-refus").textContent).toMatch(/Cet exercice est clôturé/);
  });

  it("une cellule Sortie se corrige sur place ; une ligne d'un exercice clôturé ne propose que son libellé", async () => {
    const appels = stub();
    renderPage("/administratif/caisse");
    await screen.findByTestId("tableau");
    const [premiere, , ancienne] = screen.getAllByTestId("rangee");
    fireEvent.click(within(premiere!).getByRole("button", { name: /modifier sortie/ }));
    const panneau = screen.getByRole("group", { name: "Modifier sortie" });
    fireEvent.change(within(panneau).getByRole("textbox"), {
      target: { value: "13,75" },
    });
    fireEvent.submit(panneau);
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]!.url).toContain("/administratio/transactions/1/field");
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({
      field: "debit",
      value: "13,75",
    });
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (sortie) pour le mouvement du 10/03/2026."));

    expect(within(ancienne!).queryByRole("button", { name: /modifier sortie/ })).toBeNull();
    expect(within(ancienne!).queryByRole("button", { name: /modifier date/ })).toBeNull();
    expect(within(ancienne!).getByRole("button", { name: /modifier libellé/ })).toBeInTheDocument();
  });

  it("le tiroir d'un mouvement verrouillé : il le dit, ne propose ni la suppression ni le montant", async () => {
    stub();
    renderPage("/administratif/caisse?mouvement=3");
    const f = await screen.findByTestId("fiche-mouvement");
    expect(screen.getByRole("dialog", { name: "Tiers 3" })).toBeInTheDocument();
    expect(within(f).getByText(/exercice clôturé : seul son libellé se modifie encore/)).toBeInTheDocument();
    expect(within(f).queryByRole("button", { name: "Supprimer" })).toBeNull();
    fireEvent.click(within(f).getByRole("button", { name: "Modifier" }));
    const form = within(f).getByRole("form", { name: "Modifier le mouvement" });
    expect(within(form).getByRole("textbox", { name: "Montant (€)" })).toBeDisabled();
    expect(within(form).getByLabelText("Date")).toBeDisabled();
    await waitFor(() => expect(document.activeElement).toBe(within(form).getByRole("textbox", { name: "Libellé" })));
  });

  it("modifier : seuls les champs changés partent ; un montant garde son sens", async () => {
    const appels = stub();
    renderPage("/administratif/caisse?mouvement=1");
    const f = await screen.findByTestId("fiche-mouvement");
    fireEvent.click(within(f).getByRole("button", { name: "Modifier" }));
    const form = within(f).getByRole("form", { name: "Modifier le mouvement" });
    fireEvent.change(within(form).getByRole("textbox", { name: "Montant (€)" }), { target: { value: "12,60" } });
    fireEvent.change(within(form).getByRole("textbox", { name: "Libellé" }), {
      target: { value: "Timbres et enveloppes" },
    });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]).toMatchObject({
      url: "/api/v1/administratio/transactions/1",
      method: "PATCH",
    });
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({
      amount_euros: "12,60",
      direction: "out",
      memo: "Timbres et enveloppes",
    });
    await waitFor(() => expect(document.activeElement).toBe(within(f).getByRole("heading", { level: 2 })));
  });

  it("supprimer : le motif est exigé, puis le focus va à la rangée voisine et c'est annoncé", async () => {
    const appels = stub();
    renderPage("/administratif/caisse?mouvement=1");
    const f = await screen.findByTestId("fiche-mouvement");
    fireEvent.click(within(f).getByRole("button", { name: "Supprimer" }));
    const form = within(f).getByRole("form", {
      name: "Supprimer le mouvement",
    });
    const motif = within(form).getByRole("textbox", {
      name: /Motif de la suppression/,
    });
    fireEvent.click(within(form).getByRole("button", { name: "Supprimer définitivement" }));
    expect(motif).toHaveAttribute("aria-invalid", "true");
    expect(ecritures(appels)).toHaveLength(0);
    fireEvent.change(motif, { target: { value: "Saisie en double" } });
    fireEvent.click(within(form).getByRole("button", { name: "Supprimer définitivement" }));
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]).toMatchObject({
      url: "/api/v1/administratio/transactions/1",
      method: "DELETE",
    });
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toEqual({
      reason: "Saisie en double",
    });
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement du 10/03/2026 supprimé.");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Vente au comptoir" })));
  });

  it("le focus ne tombe jamais sur la page : Annuler le rend au bouton du geste, un refus à l'alerte", async () => {
    stub({
      refus: {
        code: "undeletable",
        messages: ["Ce mouvement ne se supprime pas."],
      },
    });
    renderPage("/administratif/caisse?mouvement=1");
    const f = await screen.findByTestId("fiche-mouvement");
    const modifier = within(f).getByRole("button", { name: "Modifier" });
    fireEvent.click(modifier);
    fireEvent.click(within(f).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(modifier));
    fireEvent.click(within(f).getByRole("button", { name: "Supprimer" }));
    const form = within(f).getByRole("form", {
      name: "Supprimer le mouvement",
    });
    fireEvent.change(within(form).getByRole("textbox"), {
      target: { value: "Erreur" },
    });
    fireEvent.click(within(form).getByRole("button", { name: "Supprimer définitivement" }));
    const alerte = await within(form).findByRole("alert");
    expect(alerte).toHaveTextContent("Ce mouvement ne se supprime pas.");
    await waitFor(() => expect(document.activeElement).toBe(alerte));
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administratif/caisse");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/my/administratif"))).toBe(false);
  });
});

describe("lireMontant : la lecture de MontantSaisi", () => {
  it("lit comme le serveur, refuse ce qu'il refuse", () => {
    expect(lireMontant("12,50")).toBe(1_250);
    expect(lireMontant("1 234,56")).toBe(123_456);
    expect(lireMontant("1.234,56")).toBe(123_456);
    expect(lireMontant("1,234.56")).toBe(123_456);
    expect(lireMontant("12 €")).toBe(1_200);
    expect(lireMontant("1.234.567")).toBe(123_456_700);
    expect(lireMontant("12,345")).toBeNull();
    expect(lireMontant("1.234")).toBeNull();
    expect(lireMontant("abc")).toBeNull();
    expect(lireMontant("")).toBeNull();
  });
});
