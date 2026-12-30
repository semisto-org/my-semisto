import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { peppolQuery, type PeppolRecord, type ToProcessRow, type ProcessedRow, type PeppolList } from "../../api/administrationPeppol";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const columns = (table: string, order: string[], required: string[]) => ({
  table, ordre: order, masquees: [], requises: required, defaut: true, libelles: Object.fromEntries(order.map((c) => [c, c === "ttc" ? "TTC" : c])),
});

const row = (id: number, supplier: string, extra: Partial<ToProcessRow> = {}): ToProcessRow => ({
  id, date: "2026-09-24", fournisseur: supplier, tva: null, numero: `F-00${id}`, objet: null, ttc_cents: 1399, note_de_credit: false,
  paiement: { payee: true, libelle: "Payée le 25/09/2026" }, pdf: true, ...extra,
});

const LIST: PeppolList = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }, { id: 2, nom: "Pépinière-école ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [{ cle: "pieces", libelle: "Pièces", entrees: [{ cle: "peppol_invoices", libelle: "Factures Peppol", url: "/app/administration/peppol?fiscal_year=2026", badge: 2 }] }],
    reglages: [],
  },
  vue: "to_process",
  compteurs: { a_traiter: 2, traitees: 1 },
  colonnes: columns("peppol_a_traiter", ["date", "fournisseur", "numero", "paiement", "ttc"], ["fournisseur"]),
  lignes: [row(1, "Pépinière Exemple SRL"), row(2, "Outils Exemple SA", { ttc_cents: 6050, note_de_credit: true })],
  total: 2, plafond: 2000, tronque: false, totaux: { ttc_cents: 7449 },
};

const PROCESSED: ProcessedRow = {
  id: 3, date: "2026-08-02", nom: "Énergie Exemple, facture 7", fournisseur: "Énergie Exemple", numero: "7",
  statut: { cle: "ignored", libelle: "Écartée" }, par: "Léa Martin", traitee_le: "2026-08-10", ttc_cents: 2500, note_de_credit: false,
  depense: null, remettre: true,
};

const proposal = (id: number, name: string, extra: Record<string, unknown> = {}) => ({
  id, nom: name, date: "2026-09-25", ecart: "1 jour après la facture", fournisseur: "Pépinière Exemple SRL", reference: null,
  statut: { cle: "paid", libelle: "Payée" }, ttc_cents: 1399, ecart_cents: 0, justifiee: false,
  url: `/app/administration/expenses?fiscal_year=2026&record=${id}`, verrou: null,
  niveau: { cle: "sur" as const, libelle: "sûr" }, raisons: ["montant exact", "même fournisseur"], alertes: [], meilleure: true, ...extra,
});

const RECORD: PeppolRecord = {
  id: 1, nom: "Pépinière Exemple SRL, facture F-001", statut: { cle: "pending", libelle: "À traiter" }, date: "2026-09-24", numero: "F-001",
  objet: "Plants de haie", communication: null,
  fournisseur: { nom: "Pépinière Exemple SRL", tva: "BE0712345678", email: "factures@exemple.org", pays: "BE" },
  ht_cents: 1156, tva_cents: 243, ttc_cents: 1399, groupes_tva: [{ taux: "21 %", ht_cents: 1156, tva_cents: 243 }],
  note_de_credit: false, recue: "Reçue par Peppol (Recommand)", paiement: { payee: true, libelle: "Payée le 25/09/2026" },
  pdf: { nom: "F-001.pdf", url: "/rails/active_storage/blobs/x/F-001.pdf" },
  traitement: null, gestes: { creer: true, rattacher: true, ecarter: true, remettre: false },
  verrou_creation: null,
  propositions: [proposal(40, "Plants Pépinière Exemple, septembre")],
  recherche: { q: null, resultats: [] },
};

type Call = { url: string; method: string; body?: string };

function stub({
  grants = ["administratio"],
  liste: list = LIST,
  fiche: record = RECORD,
  geste: action,
}: { grants?: string[]; liste?: PeppolList; fiche?: PeppolRecord; geste?: (url: string) => Promise<Response> } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method === "POST") {
        if (action) return action(url);
        if (url.endsWith("/fetch")) return ok({ releve: { recuperees: 1, erreurs: 0, message: "1 nouvelle facture reçue.", a_traiter: 3 } });
        if (url.endsWith("/dismiss")) return ok({ facture: { ...record, statut: { cle: "ignored", libelle: "Écartée" } }, message: "Facture écartée. Tu la retrouves dans « Traitées »." });
        if (url.endsWith("/attach"))
          return ok({ facture: { ...record, statut: { cle: "attached", libelle: "Rattachée" } }, depense: { id: 40, nom: "x", url: "/app/administration/expenses?record=40" }, message: "Facture rattachée à « Plants Pépinière Exemple, septembre »." });
        if (url.endsWith("/create"))
          return ok({ facture: { ...record, statut: { cle: "converted", libelle: "Dépense créée" } }, depense: { id: 77, nom: "x", url: "/app/administration/expenses?fiscal_year=2026&record=77" }, message: "Dépense créée depuis la facture. Complète le pôle et la catégorie." }, 201);
        return ok({});
      }
      if (/\/my\/administration\/peppol\/\d+/.test(url)) {
        const q = new URL(url, "http://x").searchParams.get("q");
        return ok({ facture: q ? { ...record, recherche: { q, resultats: [{ ...proposal(41, "Téléphonie du trimestre"), niveau: undefined }] } } : record });
      }
      if (url.includes("/my/administration/peppol")) return ok({ administratif_peppol: list });
      if (url.includes("/my/administration/expenses")) return ok({});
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

const tableEl = () => within(screen.getByTestId("tableau"));

describe("Administratif, factures Peppol", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'adresse : la vue, la structure et l'exercice passent ; la facture ouverte reste à l'écran", () => {
    expect(peppolQuery(new URLSearchParams("view=processed&invoice=3&fiscal_year=2026"))).toBe("/my/administration/peppol?fiscal_year=2026&view=processed");
    expect(peppolQuery(new URLSearchParams("view=autre"))).toBe("/my/administration/peppol");
  });

  it("la file : onglets comptés, tableau, total TTC, et une barre qui dit ne pas filtrer", async () => {
    stub();
    renderPage("/administration/peppol");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent("Factures Peppol");
    expect(screen.getByRole("link", { name: "À traiter 2" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("link", { name: "Traitées 1" })).toBeInTheDocument();
    expect(tableEl().getByRole("link", { name: "Pépinière Exemple SRL" })).toBeInTheDocument();
    expect(tableEl().getByText("Note de crédit")).toBeInTheDocument();
    const footer = screen.getByTestId("pied");
    expect(footer).toHaveTextContent("Total à traiter (2)");
    expect(footer).toHaveTextContent(/74,49/);
    expect(screen.getByTestId("exercice")).toHaveTextContent("Non filtré ici");
    expect(screen.getByTestId("entree-peppol_invoices")).toHaveAttribute("aria-current", "page");
  });

  it("le tiroir : la facture, sa TVA, la dépense proposée ; rattacher envoie la dépense, annonce et ferme", async () => {
    const calls = stub();
    const router = renderPage("/administration/peppol?invoice=1");
    const record = await screen.findByTestId("fiche-peppol");
    expect(within(record).getByRole("heading", { level: 2, name: "Pépinière Exemple SRL" })).toBeInTheDocument();
    expect(within(record).getByText("TVA BE0712345678")).toBeInTheDocument();
    expect(within(within(record).getByTestId("groupes-tva")).getByText("21 %")).toBeInTheDocument();
    expect(within(record).getByRole("link", { name: /Ouvrir F-001\.pdf/ })).toHaveAttribute("target", "_blank");
    const p = within(record).getByTestId("proposition");
    expect(p).toHaveTextContent("montant exact");
    expect(p).toHaveTextContent("1 jour après la facture");

    fireEvent.click(within(p).getByRole("button", { name: "Rattacher la facture à « Plants Pépinière Exemple, septembre »" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Facture rattachée à « Plants Pépinière Exemple, septembre »."));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/my/administration/peppol/1/attach");
    expect(JSON.parse(post.body!)).toEqual({ expense_id: 40 });
    await waitFor(() => expect(screen.queryByTestId("fiche-peppol")).toBeNull());
    expect(router.state.location.search).toBe("");
  });

  it("chercher une autre dépense : la recherche part au bouton, ses résultats se rattachent aussi", async () => {
    const calls = stub();
    renderPage("/administration/peppol?invoice=1");
    const record = await screen.findByTestId("fiche-peppol");
    const field = within(record).getByRole("searchbox", { name: "Chercher une autre dépense" });
    fireEvent.change(field, { target: { value: "Téléphonie" } });
    expect(calls.some((a) => a.url.includes("q="))).toBe(false);
    fireEvent.click(within(record).getByRole("button", { name: "Chercher" }));
    const result = await within(record).findByTestId("resultat");
    expect(result).toHaveTextContent("Téléphonie du trimestre");
    expect(calls.some((a) => a.url === "/api/v1/my/administration/peppol/1?q=T%C3%A9l%C3%A9phonie")).toBe(true);
    expect(within(result).getByRole("button", { name: "Rattacher la facture à « Téléphonie du trimestre »" })).toBeInTheDocument();
  });

  it("créer la dépense : puis sa fiche à compléter dans la liste des dépenses", async () => {
    stub();
    const router = renderPage("/administration/peppol?invoice=1");
    const record = await screen.findByTestId("fiche-peppol");
    fireEvent.click(within(record).getByRole("button", { name: "Créer la dépense" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/administration/expenses"));
    expect(router.state.location.search).toBe("?fiscal_year=2026&record=77&mode=edit");
    // Dépenses dit le message de la création (état de navigation).
    expect(router.state.location.state).toEqual({ annonce: "Dépense créée depuis la facture. Complète le pôle et la catégorie." });
  });

  it("exercice clôturé : les gestes le disent et ne partent pas ; un refus du serveur s'affiche dans le tiroir", async () => {
    const lock = "L'exercice 2026 de Semisto ASBL est clôturé : cette pièce ne se modifie plus.";
    const calls = stub({
      fiche: { ...RECORD, verrou_creation: lock, propositions: [proposal(40, "Plants Pépinière Exemple, septembre", { verrou: lock })] },
      geste: () => Promise.resolve(new Response(JSON.stringify({ error: { code: "already_processed", messages: ["Cette facture a déjà été traitée."] } }), { status: 422 })),
    });
    renderPage("/administration/peppol?invoice=1");
    const record = await screen.findByTestId("fiche-peppol");
    const create = within(record).getByRole("button", { name: "Créer la dépense" });
    expect(create).toHaveAttribute("aria-disabled", "true");
    expect(create).toHaveAccessibleDescription(lock);
    fireEvent.click(create);
    const attach = within(record).getByRole("button", { name: /Rattacher la facture/ });
    expect(attach).toHaveAttribute("aria-disabled", "true");
    fireEvent.click(attach);
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    fireEvent.click(within(record).getByRole("button", { name: "Écarter cette facture" }));
    const alert = await within(record).findByRole("alert");
    expect(alert).toHaveTextContent("Cette facture a déjà été traitée.");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("les traitées : écartée, elle se remet à traiter depuis sa rangée", async () => {
    const calls = stub({
      liste: { ...LIST, vue: "processed", colonnes: columns("peppol_traitees", ["date", "nom", "statut", "depense", "ttc"], ["nom"]), lignes: [PROCESSED], total: 1, totaux: { ttc_cents: 2500 } },
      geste: () => Promise.resolve(new Response(JSON.stringify({ facture: RECORD, message: "Facture remise à traiter." }), { status: 200 })),
    });
    renderPage("/administration/peppol?view=processed");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("link", { name: "Traitées 1" })).toHaveAttribute("aria-current", "page");
    expect(tableEl().getByText("Écartée")).toBeInTheDocument();
    fireEvent.click(tableEl().getByRole("button", { name: "Remettre à traiter « Énergie Exemple, facture 7 »" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Facture remise à traiter."));
    expect(calls.find((a) => a.method === "POST")!.url).toBe("/api/v1/my/administration/peppol/3/restore");
  });

  it("remettre à traiter depuis une rangée : la rangée s'en va, le focus va à sa voisine, sinon au titre", async () => {
    const other: ProcessedRow = { ...PROCESSED, id: 4, nom: "Eau Exemple, facture 9", fournisseur: "Eau Exemple" };
    const rows: ProcessedRow[] = [PROCESSED, other];
    const list: PeppolList = { ...LIST, vue: "processed", colonnes: columns("peppol_traitees", ["date", "nom", "statut", "depense", "ttc"], ["nom"]), lignes: rows, total: 2, totaux: { ttc_cents: 5000 } };
    stub({
      liste: list,
      geste: (url) => {
        const id = Number(url.match(/peppol\/(\d+)\/restore/)![1]);
        rows.splice(rows.findIndex((f) => f.id === id), 1);
        return Promise.resolve(new Response(JSON.stringify({ facture: RECORD, message: "Facture remise à traiter." }), { status: 200 }));
      },
    });
    renderPage("/administration/peppol?view=processed");
    await screen.findByTestId("tableau");
    fireEvent.click(tableEl().getByRole("button", { name: "Remettre à traiter « Énergie Exemple, facture 7 »" }));
    await waitFor(() => expect(tableEl().queryByText("Énergie Exemple, facture 7")).not.toBeInTheDocument());
    await waitFor(() => expect(tableEl().getByRole("link", { name: "Ouvrir la facture « Eau Exemple, facture 9 »" })).toHaveFocus());

    fireEvent.click(tableEl().getByRole("button", { name: "Remettre à traiter « Eau Exemple, facture 9 »" }));
    await waitFocus("heading", { level: 1 });
  });

  it("récupérer les factures : le bouton relève la boîte et annonce le résultat ; un refus se lit", async () => {
    stub();
    renderPage("/administration/peppol");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByTestId("relever"));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("1 nouvelle facture reçue."));
    cleanup();
    vi.unstubAllGlobals();

    stub({
      geste: () =>
        Promise.resolve(new Response(JSON.stringify({ error: { code: "recommand_unreachable", messages: ["Recommand ne répond pas : la boîte de réception n'a pas pu être relevée."] } }), { status: 502 })),
    });
    renderPage("/administration/peppol");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByTestId("relever"));
    expect(await screen.findByRole("alert")).toHaveTextContent("Recommand ne répond pas");
  });

  it("vide, puis sans la lentille : l'accès réservé, sans requête", async () => {
    stub({ liste: { ...LIST, lignes: [], compteurs: { a_traiter: 0, traitees: 0 }, total: 0 } });
    renderPage("/administration/peppol");
    expect(await screen.findByTestId("vide")).toHaveTextContent("Rien à traiter");
    cleanup();
    vi.unstubAllGlobals();

    const calls = stub({ grants: [] });
    renderPage("/administration/peppol");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/administration/peppol"))).toBe(false);
  });
});
