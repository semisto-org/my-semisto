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
  table, order: order, hidden: [], required: required, default: true, labels: Object.fromEntries(order.map((c) => [c, c === "ttc" ? "TTC" : c])),
});

const row = (id: number, supplier: string, extra: Partial<ToProcessRow> = {}): ToProcessRow => ({
  id, date: "2026-09-24", supplier: supplier, vat: null, number: `F-00${id}`, subject: null, ttc_cents: 1399, credit_note: false,
  payment: { paid: true, label: "Payée le 25/09/2026" }, pdf: true, ...extra,
});

const LIST: PeppolList = {
  context: { structures: [{ id: 1, name: "Semisto ASBL" }, { id: 2, name: "Pépinière-école ASBL" }], structure: null, fiscal_year: 2026, fiscal_years: [{ year: 2026, closing: false }], admin: true },
  bar: {
    home: { key: "overview", label: "Accueil", url: "/app/administration" },
    groups: [{ key: "pieces", label: "Pièces", entries: [{ key: "peppol_invoices", label: "Factures Peppol", url: "/app/administration/peppol?fiscal_year=2026", badge: 2 }] }],
    settings: [],
  },
  view: "to_process",
  counts: { to_process: 2, processed: 1 },
  columns: columns("peppol_a_traiter", ["date", "fournisseur", "numero", "paiement", "ttc"], ["fournisseur"]),
  rows: [row(1, "Pépinière Exemple SRL"), row(2, "Outils Exemple SA", { ttc_cents: 6050, credit_note: true })],
  total: 2, cap: 2000, truncated: false, totals: { ttc_cents: 7449 },
};

const PROCESSED: ProcessedRow = {
  id: 3, date: "2026-08-02", name: "Énergie Exemple, facture 7", supplier: "Énergie Exemple", number: "7",
  status: { key: "ignored", label: "Écartée" }, by: "Léa Martin", processed_on: "2026-08-10", ttc_cents: 2500, credit_note: false,
  expense: null, put_back: true,
};

const proposal = (id: number, name: string, extra: Record<string, unknown> = {}) => ({
  id, name: name, date: "2026-09-25", gap: "1 jour après la facture", supplier: "Pépinière Exemple SRL", reference: null,
  status: { key: "paid", label: "Payée" }, ttc_cents: 1399, gap_cents: 0, justifiee: false,
  url: `/app/administration/expenses?fiscal_year=2026&record=${id}`, lock: null,
  level: { key: "sur" as const, label: "sûr" }, reasons: ["montant exact", "même fournisseur"], alerts: [], best: true, ...extra,
});

const RECORD: PeppolRecord = {
  id: 1, name: "Pépinière Exemple SRL, facture F-001", status: { key: "pending", label: "À traiter" }, date: "2026-09-24", number: "F-001",
  subject: "Plants de haie", communication: null,
  supplier: { name: "Pépinière Exemple SRL", vat: "BE0712345678", email: "factures@exemple.org", pays: "BE" },
  ht_cents: 1156, vat_cents: 243, ttc_cents: 1399, vat_groups: [{ rate: "21 %", ht_cents: 1156, vat_cents: 243 }],
  credit_note: false, received: "Reçue par Peppol (Recommand)", payment: { paid: true, label: "Payée le 25/09/2026" },
  pdf: { name: "F-001.pdf", url: "/rails/active_storage/blobs/x/F-001.pdf" },
  processing: null, gestures: { create: true, attach: true, dismiss: true, put_back: false },
  creation_lock: null,
  proposals: [proposal(40, "Plants Pépinière Exemple, septembre")],
  search_query: { q: null, results: [] },
};

type Call = { url: string; method: string; body?: string };

function stub({
  grants = ["administratio"],
  list = LIST,
  record_sheet: record = RECORD,
  gesture: action,
}: { grants?: string[]; list?: PeppolList; record_sheet?: PeppolRecord; gesture?: (url: string) => Promise<Response> } = {}) {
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
        if (url.endsWith("/fetch")) return ok({ statement: { fetched: 1, errors: 0, message: "1 nouvelle facture reçue.", to_process: 3 } });
        if (url.endsWith("/dismiss")) return ok({ invoice: { ...record, status: { key: "ignored", label: "Écartée" } }, message: "Facture écartée. Tu la retrouves dans « Traitées »." });
        if (url.endsWith("/attach"))
          return ok({ invoice: { ...record, status: { key: "attached", label: "Rattachée" } }, expense: { id: 40, name: "x", url: "/app/administration/expenses?record=40" }, message: "Facture rattachée à « Plants Pépinière Exemple, septembre »." });
        if (url.endsWith("/create"))
          return ok({ invoice: { ...record, status: { key: "converted", label: "Dépense créée" } }, expense: { id: 77, name: "x", url: "/app/administration/expenses?fiscal_year=2026&record=77" }, message: "Dépense créée depuis la facture. Complète le pôle et la catégorie." }, 201);
        return ok({});
      }
      if (/\/my\/administration\/peppol\/\d+/.test(url)) {
        const q = new URL(url, "http://x").searchParams.get("q");
        return ok({ invoice: q ? { ...record, search_query: { q, results: [{ ...proposal(41, "Téléphonie du trimestre"), level: undefined }] } } : record });
      }
      if (url.includes("/my/administration/peppol")) return ok({ administration_peppol: list });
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
    expect(router.state.location.state).toEqual({ announcement: "Dépense créée depuis la facture. Complète le pôle et la catégorie." });
  });

  it("exercice clôturé : les gestes le disent et ne partent pas ; un refus du serveur s'affiche dans le tiroir", async () => {
    const lock = "L'exercice 2026 de Semisto ASBL est clôturé : cette pièce ne se modifie plus.";
    const calls = stub({
      record_sheet: { ...RECORD, creation_lock: lock, proposals: [proposal(40, "Plants Pépinière Exemple, septembre", { lock: lock })] },
      gesture: () => Promise.resolve(new Response(JSON.stringify({ error: { code: "already_processed", messages: ["Cette facture a déjà été traitée."] } }), { status: 422 })),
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
      list: { ...LIST, view: "processed", columns: columns("peppol_traitees", ["date", "nom", "statut", "depense", "ttc"], ["nom"]), rows: [PROCESSED], total: 1, totals: { ttc_cents: 2500 } },
      gesture: () => Promise.resolve(new Response(JSON.stringify({ invoice: RECORD, message: "Facture remise à traiter." }), { status: 200 })),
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
    const other: ProcessedRow = { ...PROCESSED, id: 4, name: "Eau Exemple, facture 9", supplier: "Eau Exemple" };
    const rows: ProcessedRow[] = [PROCESSED, other];
    const list: PeppolList = { ...LIST, view: "processed", columns: columns("peppol_traitees", ["date", "nom", "statut", "depense", "ttc"], ["nom"]), rows: rows, total: 2, totals: { ttc_cents: 5000 } };
    stub({
      list: list,
      gesture: (url) => {
        const id = Number(url.match(/peppol\/(\d+)\/restore/)![1]);
        rows.splice(rows.findIndex((f) => f.id === id), 1);
        return Promise.resolve(new Response(JSON.stringify({ invoice: RECORD, message: "Facture remise à traiter." }), { status: 200 }));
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
      gesture: () =>
        Promise.resolve(new Response(JSON.stringify({ error: { code: "recommand_unreachable", messages: ["Recommand ne répond pas : la boîte de réception n'a pas pu être relevée."] } }), { status: 502 })),
    });
    renderPage("/administration/peppol");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByTestId("relever"));
    expect(await screen.findByRole("alert")).toHaveTextContent("Recommand ne répond pas");
  });

  it("vide, puis sans la lentille : l'accès réservé, sans requête", async () => {
    stub({ list: { ...LIST, rows: [], counts: { to_process: 0, processed: 0 }, total: 0 } });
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
