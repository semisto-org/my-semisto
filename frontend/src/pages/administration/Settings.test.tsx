import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { CategoryView, CodaView, JournalView, StructureView } from "../../api/administrationSettings";
import { excerptText } from "../../api/administrationSettings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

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

const FRAME = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [],
    reglages: [
      { cle: "structures", libelle: "Réglages", url: "/app/administration/structures?fiscal_year=2026" },
      { cle: "finance_categories", libelle: "Catégories", url: "/app/administration/categories?fiscal_year=2026" },
      { cle: "journal", libelle: "Journal des pièces", url: "/app/administration/journal?fiscal_year=2026" },
    ],
  },
};

const STRUCTURES: StructureView = {
  ...FRAME,
  structures: [
    {
      id: 1,
      name: "Semisto ASBL",
      default: true,
      enterprise_number: "0123.456.789",
      vat_regime: { cle: "normal", libelle: "Assujettie (normal)" },
      address: null,
      email: "compta@exemple.org",
      phone: null,
      iban: null,
      website: null,
      terms_url: null,
      next_invoice_number: 12,
      recommand_company_id: null,
      depenses: 3,
      recettes: 1,
      manquant: ["l'adresse", "l'IBAN"],
      supprimable: false,
    },
    {
      id: 2,
      name: "Asso Exemple",
      default: false,
      enterprise_number: null,
      vat_regime: { cle: "franchise", libelle: "Franchise de la taxe" },
      address: "Rue Exemple 1\n5000 Namur",
      email: "asso@exemple.org",
      phone: null,
      iban: "BE00 0000 0000 0000",
      website: null,
      terms_url: null,
      next_invoice_number: 1,
      recommand_company_id: null,
      depenses: 0,
      recettes: 0,
      manquant: ["le n° d'entreprise"],
      supprimable: true,
    },
  ],
  regimes: [
    { cle: "normal", libelle: "Assujettie (normal)" },
    { cle: "franchise", libelle: "Franchise de la taxe" },
  ],
  liens: { messages_factures: "/app/administration/invoice-templates" },
};

const cat = (id: number, label: string, extra = {}) => ({
  id,
  label,
  kind: { cle: "expense", libelle: "Dépenses" },
  enabled: true,
  system: false,
  depenses: 0,
  recettes: 0,
  premier: false,
  dernier: false,
  ...extra,
});

const CATEGORIES: CategoryView = {
  ...FRAME,
  actives: [cat(10, "Plants", { premier: true, depenses: 4 }), cat(11, "Frais kilométriques", { system: true, dernier: true })],
  archivees: [cat(12, "Ancienne", { enabled: false, premier: true, dernier: true })],
  hors_liste: [{ libelle: "Divers atelier", depenses: 2, recettes: 0, cote: "expense" }],
  cotes: [
    { cle: "expense", libelle: "Dépenses" },
    { cle: "revenue", libelle: "Recettes" },
    { cle: "both", libelle: "Dépenses et recettes" },
  ],
};

const CODA: CodaView = {
  ...FRAME,
  comptes: [{ id: 5, nom: "Banque Exemple", iban: null }],
  imports: [
    {
      id: 30,
      quand: "2026-11-02T10:00:00+01:00",
      compte: "Banque Exemple",
      fichier: "extrait.cod",
      periode: { du: "2026-10-01", au: "2026-10-31" },
      resultat: "2 créés · 0 reconnu · 0 déjà là",
      controle: { etat: "ok", ecart_cents: 0, grand_livre_cents: 10_750 },
      par: "Léa Martin",
      defait: false,
    },
  ],
};

const RECORD = {
  ...CODA.imports[0],
  soldes: { ancien_le: "2026-10-01", ancien_cents: 0, nouveau_le: "2026-10-31", nouveau_cents: 10_750 },
  cree: 2,
  bloquants: 0,
  fichier_url: "/rails/active_storage/blobs/x/extrait.cod",
  mouvements: [
    {
      id: 70,
      date: "2026-10-02",
      montant_cents: 15_000,
      contrepartie: "JEANNE EXEMPLE",
      memo: null,
      cree: true,
      rapproche: false,
      ecarte: false,
      url: "/app/administration/transactions?record=70",
    },
  ],
};

const PREVIEW = {
  compte: { id: 5, nom: "Banque Exemple" },
  iban: "BE26112233445529",
  iban_pose: true,
  periode: { du: "2026-10-01", au: "2026-10-31" },
  soldes: { ancien_cents: 0, nouveau_cents: 10_750 },
  comptes: { create: 2, adopt: 0, skip: 0, ignored: 0 },
  mouvements: [
    { date: "2026-10-02", montant_cents: 15_000, contrepartie: "JEANNE EXEMPLE", memo: null, action: "create", libelle: "Créé" },
    { date: "2026-10-06", montant_cents: -4_250, contrepartie: "PEPINIERE EXEMPLE", memo: "Facture F-118", action: "create", libelle: "Créé" },
  ],
};

const JOURNAL: JournalView = {
  ...FRAME,
  filtres: { type: null, geste: null, du: null, au: null },
  options: {
    types: [
      { cle: "Expense", libelle: "Dépense" },
      { cle: "Revenue", libelle: "Recette" },
    ],
    gestes: [
      { cle: "created", libelle: "Création" },
      { cle: "updated", libelle: "Modification" },
    ],
  },
  chaine: { intacte: true, premiere_rompue: null },
  total: 150,
  page: { offset: 0, par_page: 100, precedent: null, suivant: 100 },
  evenements: [
    {
      id: 1,
      sequence: 150,
      action: "updated",
      libelle: "Modification",
      quand: "2026-11-03T09:30:00+01:00",
      qui: "Léa Martin",
      source: "écran",
      piece: { type: "Expense", type_libelle: "Dépense", reference: "D-2026-0042", id: 42, url: "/app/administration/expenses?record=42" },
      structure: "Semisto ASBL",
      changements: [{ champ: "Montant HTVA", avant: "100,00 €", apres: "120,00 €" }],
      motif: null,
      documents: [],
    },
    {
      id: 2,
      sequence: 149,
      action: "deleted",
      libelle: "Suppression",
      quand: "2026-11-02T09:30:00+01:00",
      qui: "Système",
      source: "automatique",
      piece: { type: "Transaction", type_libelle: "Mouvement", reference: null, id: 9, url: null },
      structure: null,
      changements: [],
      motif: "Annulation de l'import CODA n° 3",
      documents: [],
    },
  ],
};

type Call = { url: string; method: string; body?: string };

function stub({ grants = ["administratio"], refus: refusal }: { grants?: string[]; refus?: { status?: number; error: Record<string, unknown> } } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (method !== "GET" && refusal) return ok({ error: refusal.error }, refusal.status ?? 422);
      if (url.includes("/my/administration/coda/preview")) return ok({ apercu: PREVIEW });
      if (method === "POST" && url.endsWith("/my/administration/coda")) return ok({ import_id: 30, message: "Extrait importé : 2 mouvements créés." }, 201);
      if (method === "DELETE" && url.includes("/my/administration/coda/")) return ok({ message: "Import défait : ses mouvements sont retirés du grand livre." });
      if (url.includes("/my/administration/coda/30")) return ok({ import: RECORD });
      if (url.includes("/my/administration/coda")) return ok({ administratif_coda: CODA });
      if (url.includes("/my/administration/structures") && method === "GET") return ok({ administratif_structures: STRUCTURES });
      if (url.includes("/my/administration/structures"))
        return ok({
          structure_id: 2,
          message: method === "DELETE" ? "Structure supprimée." : method === "POST" ? "Structure créée." : "Structure mise à jour.",
        });
      if (url.includes("/my/administration/categories") && method === "GET") return ok({ administratif_categories: CATEGORIES });
      if (url.includes("/move")) return ok({ deplace: true, message: "« Frais kilométriques » monte d'un cran." });
      if (url.includes("/my/administration/categories"))
        return ok({ message: "Catégorie mise à jour. 4 pièces ont suivi.", resultat: "deleted", categorie_id: 13 });
      if (url.includes("/my/administration/journal")) return ok({ administratif_journal: JOURNAL });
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

const writings = (calls: Call[]) => calls.filter((a) => a.method !== "GET");
const body = (a: Call) => JSON.parse(a.body ?? "{}");

describe("Administratif, Réglages", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("sans la lentille : accès réservé, aucune lecture des réglages", async () => {
    const calls = stub({ grants: [] });
    renderPage("/administration/structures");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/administration/structures"))).toBe(false);
  });

  it("structures : la liste, ce qui manque pour un devis, modifier puis rendre le focus", async () => {
    const calls = stub();
    renderPage("/administration/structures?fiscal_year=2026");
    const cards = await screen.findAllByTestId("carte-structure");
    expect(cards).toHaveLength(2);
    expect(within(cards[0]!).getByText("Par défaut")).toBeInTheDocument();
    expect(cards[0]!).toHaveTextContent("BCE 0123.456.789 · 3 dépenses · 1 recette");
    expect(within(cards[0]!).getByTestId("incomplete")).toHaveTextContent("il manque l'adresse, l'IBAN.");
    expect(within(cards[0]!).queryByRole("button", { name: "Supprimer « Semisto ASBL »" })).toBeNull();
    expect(screen.getByRole("link", { name: "Réglages" })).toHaveAttribute("aria-current", "page");

    const edit = screen.getByRole("button", { name: "Modifier « Semisto ASBL »" });
    fireEvent.click(edit);
    expect(edit).toHaveAttribute("aria-expanded", "true");
    await waitFor(() => expect(document.activeElement).toHaveValue("Semisto ASBL"));
    fireEvent.change(screen.getByLabelText("IBAN"), { target: { value: "BE00 0000 0000 0000" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Structure mise à jour."));
    const patch = writings(calls)[0]!;
    expect(patch.url).toMatch(/\/my\/administration\/structures\/1$/);
    expect(body(patch)).toMatchObject({ iban: "BE00 0000 0000 0000", name: "Semisto ASBL", default: true });
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Modifier « Semisto ASBL »" })));
  });

  it("structures : un refus par champ prend le focus et se lit", async () => {
    stub({
      refus: {
        error: { code: "invalid", messages: ["Le nom doit être rempli(e)"], champs: { terms_url: ["L'adresse des conditions générales n'est pas valide"] } },
      },
    });
    renderPage("/administration/structures");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Asso Exemple »" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    const field = screen.getByLabelText("Conditions générales (adresse web)");
    await waitFor(() => expect(document.activeElement).toBe(field));
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field).toHaveAccessibleDescription("L'adresse des conditions générales n'est pas valide");
  });

  it("structures : supprimer une structure vide, confirmer, l'écran le dit", async () => {
    const calls = stub();
    renderPage("/administration/structures");
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer « Asso Exemple »" }));
    const confirm = screen.getByRole("button", { name: "Supprimer définitivement" });
    await waitFor(() => expect(document.activeElement).toBe(confirm));
    fireEvent.click(confirm);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Structure supprimée."));
    expect(writings(calls)[0]!).toMatchObject({ method: "DELETE" });
    expect(writings(calls)[0]!.url).toMatch(/structures\/2$/);
  });

  it("catégories : actives dans l'ordre, automatique, hors liste ; monter et rattacher", async () => {
    const calls = stub();
    renderPage("/administration/categories");
    const active = await screen.findByTestId("actives");
    expect(
      within(active)
        .getAllByTestId("categorie")
        .map((c) => c.dataset.label),
    ).toEqual(["Plants", "Frais kilométriques"]);
    expect(within(active).getByText("Automatique")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Monter « Plants »" })).toHaveAttribute("aria-disabled", "true");
    const moveUp = screen.getByRole("button", { name: "Monter « Frais kilométriques »" });
    fireEvent.click(moveUp);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("« Frais kilométriques » monte d'un cran."));
    expect(body(writings(calls)[0]!)).toEqual({ direction: "up" });

    // La catégorie visée se cherche : on tape, on choisit dans la liste.
    const target = screen.getByRole("combobox", { name: "Rattacher « Divers atelier » à la catégorie" });
    fireEvent.change(target, { target: { value: "plan" } });
    fireEvent.click(await screen.findByRole("option", { name: "Plants" }));
    fireEvent.click(screen.getByRole("button", { name: "Rattacher « Divers atelier » à la catégorie choisie" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(2));
    expect(body(writings(calls)[1]!)).toEqual({ from: "Divers atelier", into: 10 });
  });

  it("catégories : un libellé automatique ne se renomme pas et ne se supprime pas", async () => {
    stub();
    renderPage("/administration/categories");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Frais kilométriques »" }));
    expect(screen.getByLabelText("Libellé")).toHaveAttribute("readonly");
    expect(screen.getByText(/il ne se renomme pas et ne se supprime pas/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Supprimer" })).toBeNull();
    expect(screen.getByRole("button", { name: "Archiver" })).toBeInTheDocument();
  });

  it("catégories : supprimer une catégorie portée déplace ses pièces vers celle choisie", async () => {
    const calls = stub();
    renderPage("/administration/categories");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Plants »" }));
    expect(document.activeElement).toBe(screen.getByLabelText("Libellé"));
    fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
    const choice = screen.getByRole("combobox", { name: /Catégorie qui reçoit les pièces de « Plants »/ });
    await waitFor(() => expect(document.activeElement).toBe(choice));
    expect(screen.getByText(/Supprimer « Plants » et déplacer ses 4 pièces vers/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Supprimer et déplacer" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]!).toMatchObject({ method: "DELETE" });
    expect(writings(calls)[0]!.url).toMatch(/categories\/10\?replace_with=11$/);
  });

  it("CODA : déposer, voir l'aperçu (rien d'écrit), importer, ouvrir l'import", async () => {
    const calls = stub();
    const router = renderPage("/administration/coda");
    const file = new File(["0000002610..."], "extrait.cod", { type: "text/plain" });
    fireEvent.change(await screen.findByTestId("fichier"), { target: { files: [file] } });
    fireEvent.click(screen.getByRole("button", { name: "Voir l'aperçu" }));
    const title = await screen.findByRole("heading", { name: "Aperçu de l'import" });
    await waitFor(() => expect(document.activeElement).toBe(title));
    expect(screen.getByText(/il recevra BE26112233445529/)).toBeInTheDocument();
    const preview = writings(calls)[0]!;
    expect(preview.url).toMatch(/\/coda\/preview$/);
    expect(body(preview)).toEqual({ cash_account_id: 5, content: "0000002610...", filename: "extrait.cod" });
    expect(calls.every((a) => a.url.startsWith("/api/v1/"))).toBe(true);

    fireEvent.click(screen.getByRole("button", { name: "Importer 2 mouvements" }));
    await waitFor(() => expect(router.state.location.search).toContain("import=30"));
    expect(writings(calls)[1]!.url).toMatch(/\/my\/administration\/coda$/);
    const record = await screen.findByTestId("fiche-import");
    expect(within(record).getByTestId("controle")).toHaveTextContent("Le grand livre tombe juste");
    expect(within(record).getByRole("link", { name: "JEANNE EXEMPLE" })).toHaveAttribute("href", "/administration/transactions?record=70");
    expect(screen.getByTestId("annonce")).toHaveTextContent("Extrait importé : 2 mouvements créés.");
  });

  it("CODA : sans fichier, le champ le dit ; un extrait refusé aussi", async () => {
    stub({ refus: { error: { code: "coda_refused", messages: ["Ce fichier n'est pas un extrait CODA lisible (en-tête)."] } } });
    renderPage("/administration/coda");
    fireEvent.click(await screen.findByRole("button", { name: "Voir l'aperçu" }));
    const field = screen.getByTestId("fichier");
    await waitFor(() => expect(document.activeElement).toBe(field));
    expect(field).toHaveAccessibleDescription("Choisis un fichier CODA.");
    fireEvent.change(field, { target: { files: [new File(["bonjour"], "x.cod")] } });
    fireEvent.click(screen.getByRole("button", { name: "Voir l'aperçu" }));
    await waitFor(() => expect(field).toHaveAccessibleDescription("Ce fichier n'est pas un extrait CODA lisible (en-tête)."));
  });

  it("CODA : un import se défait après confirmation", async () => {
    const calls = stub();
    renderPage("/administration/coda?import=30");
    fireEvent.click(await screen.findByRole("button", { name: "Défaire cet import" }));
    const confirm = screen.getByRole("button", { name: "Défaire définitivement" });
    await waitFor(() => expect(document.activeElement).toBe(confirm));
    expect(screen.getByText(/Les 2 mouvements qu'il a créés sont retirés/)).toBeInTheDocument();
    fireEvent.click(confirm);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Import défait"));
    expect(writings(calls)[0]!).toMatchObject({ method: "DELETE" });
  });

  it("CODA : le texte d'un extrait en Latin-1 se lit avec ses accents", async () => {
    const latin1 = new Uint8Array([0x50, 0xe9, 0x70, 0x69, 0x6e, 0x69, 0xe8, 0x72, 0x65]);
    expect(await excerptText(new Blob([latin1]))).toBe("Pépinière");
    expect(await excerptText(new Blob(["Pépinière"]))).toBe("Pépinière");
  });

  it("journal : les gestes, la pièce à ouvrir, la chaîne, filtrer et paginer", async () => {
    const calls = stub();
    renderPage("/administration/journal");
    const evs = await screen.findAllByTestId("evenement");
    expect(evs).toHaveLength(2);
    expect(within(evs[0]!).getByRole("link", { name: "Dépense D-2026-0042" })).toHaveAttribute("href", "/administration/expenses?record=42");
    expect(evs[0]!).toHaveTextContent(/Montant HTVA : 100,00 €.*devient 120,00 €/);
    expect(within(evs[1]!).queryByRole("link")).toBeNull();
    expect(evs[1]!).toHaveTextContent("Motif : Annulation de l'import CODA n° 3");
    expect(screen.getByTestId("chaine")).toHaveTextContent("Chaîne d'empreintes intacte");
    expect(screen.getByRole("heading", { level: 2, name: /150 gestes/ })).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText("Pièce"), { target: { value: "Expense" } });
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/my/administration/journal?type=Expense"))).toBe(true));
    fireEvent.click(screen.getByRole("button", { name: "Plus anciens" }));
    await waitFor(() => expect(calls.some((a) => a.url.includes("type=Expense&offset=100"))).toBe(true));
  });
});
