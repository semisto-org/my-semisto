import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { vatQuery, type ExpenseRecord, type RevenueRecord, type Vat } from "../../api/administrationVat";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const expense = (id: number, label: string, extra: Partial<ExpenseRecord> = {}): ExpenseRecord => ({
  kind: "depense", id, date: "2026-08-03", label: label, counterpart: "Pépinière Exemple", vat_number: null,
  rate: { value: "21", label: "21 %", multi: false }, zone: "belgium", zone_label: "Belgique", nature: null, kind_label: null,
  autoliquidation: null, type: "services_and_goods", type_label: "Biens et services", category: "Plants", poles: [], status: "paid", status_label: "Payée",
  documents: [], receipt_required: true, origine_interne: null, internal_origin_label: null, ht: 10_000, vat: 2_100, vat_reverse_charged: 0, ttc: 12_100,
  number: `D-2026-000${id}`, missing: [], locked: false,
  fields: ["invoice_date", "contrepartie", "vat_number", "category", "pole_ids", "expense_type", "vat_rate", "billing_zone", "eu_vat_rate", "status"],
  url: `/app/administration/expenses?record=${id}`, ...extra,
});

const revenue = (id: number, label: string, extra: Partial<RevenueRecord> = {}): RevenueRecord => ({
  kind: "recette", id, date: "2026-08-10", label: label, counterpart: null, vat_number: null, rate: { value: "0", label: "0 %", multi: false },
  section: "cotisations", section_label: "Cotisations", category: null, pole: null, status: "received", status_label: "Encaissée",
  documents: [], receipt_required: false, origine_interne: "inscription", internal_origin_label: "Pièce interne : paiement d'inscription",
  ht: 5_000, vat: 0, ttc: 5_000, number: null, missing: [], locked: false,
  fields: ["date", "contrepartie", "vat_number", "category", "pole_id", "legal_rubric", "vat_rate", "status"], url: `/app/administration/revenues?record=${id}`, ...extra,
});
import { findDialog } from "../../test/waitFor";

const choice = (...v: [string, string][]) => v.map(([value, label]) => ({ value: value, label: label }));

const VAT: Vat = {
  context: { structures: [{ id: 1, name: "Semisto ASBL" }, { id: 2, name: "Pépinière-école ASBL" }], structure: { id: 1, name: "Semisto ASBL" }, fiscal_year: 2026, fiscal_years: [{ year: 2026, closing: false }], admin: true },
  bar: {
    home: { key: "overview", label: "Accueil", url: "/app/administration" },
    groups: [{ key: "rapports", label: "Rapports", entries: [{ key: "tva", label: "TVA", url: "/app/administration/vat?fiscal_year=2026&structure_id=1" }] }],
    settings: [],
  },
  subtitle: "",
  filters: {
    structures: [{ id: 1, name: "Semisto ASBL" }, { id: 2, name: "Pépinière-école ASBL" }], structure_id: 1, fiscal_year: 2026, fiscal_years: [{ year: 2026, closing: false }],
    quarters: [{ key: "2026-T4", label: "T4 2026" }, { key: "2026-T3", label: "T3 2026" }],
    quarter: { key: "2026-T3", label: "T3 2026", start: "2026-07-01", finish: "2026-09-30", due_date: "2026-10-25" },
  },
  franchise: null,
  lock: null,
  summary: {
    revenues_excl_vat: 25_001, revenues_incl_vat: 26_201, expenses_excl_vat: 15_144, expenses_incl_vat: 17_736, result_excl_vat: 9_857, balance: -1_392, direction: "a_recuperer",
    balance_label: "TVA due par l'État [72]", verdict: { text: "TVA à récupérer pour T3 2026 : 13,92 €", account: null },
  },
  completeness: {
    ready: false, message: null,
    checks: [{ key: "missing_documents", label: "Dépenses sans justificatif joint", number: 1, elements: [{ kind: "depense", id: 1, label: "Plants de haie", amount: 12_100, url: "/app/administration/expenses?mode=edit&record=1" }], other: 0 }],
  },
  grids: {
    exits: [{ code: "01", label: "Opérations à 6 %", amount: 20_001, total: false }, { code: "54", label: "TVA due sur les sorties", amount: 1_200, total: true }],
    entries: [{ code: "82", label: "Services et biens divers", amount: 15_144, total: false }, { code: "59", label: "TVA déductible", amount: 2_802, total: true }],
    out_of_scope: { label: "Hors champ, non déclaré", amount: 5_000 },
    balances: [{ code: "71", label: "Taxe due à l'État", amount: 0, total: true }, { code: "72", label: "Somme due par l'État", amount: 1_392, total: true }],
    note: "Autoliquidation : le taux saisi sur la dépense fait foi.",
  },
  allocation: {
    rows: [{ rate: "21", label: "21 %", expenses_excl_vat: 12_345, expenses_vat: 2_592, revenues_excl_vat: 0, revenues_vat: 0 }, { rate: "non_deductible", label: "TVA non déductible", expenses_excl_vat: 1_799, expenses_vat: 0, revenues_excl_vat: 0, revenues_vat: 0 }],
    total: { expenses_excl_vat: 14_144, expenses_vat: 2_592, revenues_excl_vat: 0, revenues_vat: 0 }, empty: null,
  },
  upload: {
    due_date: "2026-10-25", past_due_date: true,
    adjustments: { rows: [{ id: 7, grid: "61", label: "Régularisations en faveur de l'État", amount: 2_950, reason: "Écart du T2" }], grids: [{ code: "61", label: "En faveur de l'État" }, { code: "62", label: "En faveur du déclarant" }], editable: true },
    declaration: null,
    intervat: { ready: true, missing: [], url: "/api/v1/administratio/vat/intervat?quarter=2026-T3&structure_id=1" },
  },
  records: {
    tab: "expenses", to_fix: false,
    columns: {
      table: "tva_depenses",
      order: ["repere", "date", "name", "contrepartie", "vat_number", "vat_rate", "billing_zone", "supply_nature", "eu_vat_rate", "expense_type", "category", "poles", "status", "piece", "ht", "tva", "ttc", "numero"],
      hidden: [], required: ["repere", "name"], default: true,
      labels: { repere: "État", date: "Date", name: "Libellé", contrepartie: "Fournisseur", vat_number: "N° TVA", vat_rate: "Taux TVA", billing_zone: "Zone", supply_nature: "Nature", eu_vat_rate: "Autoliquidation", expense_type: "Type", category: "Catégorie", poles: "Pôles", status: "Statut", piece: "Pièce", ht: "HT", tva: "TVA", ttc: "TTC", numero: "N° pièce" },
    },
    tabs: [{ key: "expenses", label: "Dépenses", number: 2, to_fix: 1 }, { key: "revenues", label: "Recettes", number: 1, to_fix: 0 }, { key: "shop", label: "Ventes shop", number: 0, to_fix: 0 }],
    rows: [
      expense(1, "Plants de haie", { missing: [{ key: "missing_document", level: "bloque", label: "Sans justificatif", help: "Aucun justificatif joint : ouvre la pièce pour l'ajouter.", fields: [] }] }),
      expense(2, "Google Workspace", {
        zone: "intra_eu", zone_label: "Intra-UE", nature: "services", kind_label: "Services", rate: { value: "0", label: "0 %", multi: false },
        documents: [{ id: 3, name: "facture.pdf", url: "/rails/active_storage/blobs/x/facture.pdf" }], receipt_required: true,
        fields: ["invoice_date", "contrepartie", "vat_number", "category", "pole_ids", "expense_type", "vat_rate", "billing_zone", "supply_nature", "eu_vat_rate", "status"],
      }),
    ],
    empty: null,
  },
  options: {
    expense_rate: choice(["0", "0 %"], ["6", "6 %"], ["21", "21 %"], ["non_deductible", "TVA non déductible"]),
    revenue_rate: choice(["0", "0 %"], ["21", "21 %"]),
    zones: choice(["belgium", "Belgique"], ["intra_eu", "Intra-UE"], ["extra_eu", "Hors UE"]),
    kinds: choice(["services", "Services"], ["goods", "Biens"]),
    autoliquidation: choice(["", "À vérifier"], ["0", "0 %"], ["21", "21 %"]),
    autoliquidation_belgique: choice(["", "Aucune"], ["0", "0 %"], ["21", "21 %"]),
    types: choice(["services_and_goods", "Biens et services"], ["other", "Autre"]),
    expense_statuses: choice(["planned", "Planifiée"], ["paid", "Payée"]),
    revenue_statuses: choice(["draft", "Brouillon"], ["received", "Encaissée"]),
    sections: choice(["cotisations", "Cotisations"], ["autres", "Autres recettes"]),
    poles: [{ id: 4, label: "Academy" }],
    expense_categories: ["Plants"], revenue_categories: [], contacts: ["Pépinière Exemple"],
  },
  gestures: { correct_records: true, submit: true },
  links: {
    expenses: "/app/administration/expenses?quarter=2026-T3", revenues: "/app/administration/revenues?quarter=2026-T3", listing: "/app/administration/vat/listing?structure_id=1",
    intervat: "/api/v1/administratio/vat/intervat?quarter=2026-T3&structure_id=1", intervat_refund: "/api/v1/administratio/vat/intervat?quarter=2026-T3&refund=1&structure_id=1", structures: "/app/administration/structures",
  },
};

type Call = { url: string; method: string; body?: string };

function stub({ grants = ["administratio"], vat = VAT, patch, after }: { grants?: string[]; vat?: Vat; patch?: () => Promise<Response>; after?: Vat } = {}) {
  const calls: Call[] = [];
  let written = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/administration/vat/records/")) {
        if (patch) return patch();
        const body = JSON.parse(init!.body as string);
        const record = { ...vat.records.rows[0]!, rate: { value: body.value, label: `${body.value} %`, multi: false } };
        return ok({ record: record, vat: { ...vat, records: { ...vat.records, rows: [record, ...vat.records.rows.slice(1)] } }, message: "Enregistré." });
      }
      if (url.includes("/administratio/vat-adjustments")) return init?.method === "DELETE" ? Promise.resolve(new Response(null, { status: 204 })) : ok({}, 201);
      if (url.includes("/administratio/vat-declarations")) {
        written = true;
        return init?.method === "DELETE" ? Promise.resolve(new Response(null, { status: 204 })) : ok({}, init?.method === "POST" ? 201 : 200);
      }
      if (url.includes("/my/administration/vat")) return ok({ vat: (written && after) || vat });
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

const table = () => within(screen.getByTestId("tableau"));
const row = (label: string) => table().getByRole("link", { name: label }).closest("tr")!;

describe("Administratif, TVA du trimestre", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'adresse garde les noms de la v1 ; l'API lit `trimestre`", () => {
    expect(vatQuery(new URLSearchParams("quarter=2026-T3&structure_id=1&fiscal_year=2026&record=depense-1&tab=revenues"))).toBe(
      "/my/administration/vat?structure_id=1&fiscal_year=2026&quarter=2026-T3&tab=revenues",
    );
  });

  it("la page : trimestres, synthèse, complétude, pièces, grilles, ventilation et dépôt ; une seule structure déclarante", async () => {
    const calls = stub();
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    expect(screen.getByRole("heading", { level: 1, name: "TVA" })).toBeInTheDocument();
    expect(screen.getByText("T3 2026 · Semisto ASBL · à déposer au plus tard le 25/10/2026")).toBeInTheDocument();
    expect(calls.some((a) => a.url.endsWith("/my/administration/vat?structure_id=1&quarter=2026-T3"))).toBe(true);

    const quarters = screen.getByRole("navigation", { name: "Trimestre" });
    expect(within(quarters).getByRole("link", { name: "T3 2026" })).toHaveAttribute("aria-current", "page");
    expect(within(quarters).getByRole("link", { name: "T4 2026" })).toHaveAttribute("href", "/administration/vat?quarter=2026-T4&structure_id=1");

    const summary = screen.getByTestId("synthese");
    expect(within(summary).getByText("TVA due par l'État [72]")).toBeInTheDocument();
    expect(within(summary).getByText("13,92 €")).toBeInTheDocument();
    expect(screen.getByText("Dépenses sans justificatif joint")).toBeInTheDocument();

    // La TVA regarde toujours UNE structure : pas de « Toutes les structures ».
    fireEvent.click(within(screen.getByTestId("structure")).getByRole("button"));
    expect(within(screen.getByTestId("structure")).queryByRole("link", { name: /Toutes les structures/ })).toBeNull();
    expect(within(screen.getByTestId("structure")).getByRole("link", { name: /Pépinière-école ASBL/ })).toBeInTheDocument();

    const outputs = screen.getByTestId("grilles-sorties");
    expect(within(outputs).getByRole("rowheader", { name: /\[54\] TVA due sur les sorties/ })).toBeInTheDocument();
    expect(within(outputs).getByText("12,00 €")).toBeInTheDocument();
    expect(within(screen.getByTestId("ventilation")).getByRole("rowheader", { name: "TVA non déductible" })).toBeInTheDocument();
    expect(screen.getByTestId("echeance")).toHaveTextContent("L'échéance du 25 octobre 2026 est passée");
    const file = screen.getByRole("link", { name: "Télécharger le fichier Intervat" });
    expect(file).toHaveAttribute("href", "/api/v1/administratio/vat/intervat?quarter=2026-T3&structure_id=1");
    // Un crédit : la case de la v1 demande la restitution dans le fichier.
    fireEvent.click(screen.getByRole("checkbox", { name: "Demander la restitution du crédit" }));
    expect(file).toHaveAttribute("href", "/api/v1/administratio/vat/intervat?quarter=2026-T3&refund=1&structure_id=1");
    expect(screen.getByRole("button", { name: "Inscrire le dépôt" })).toBeInTheDocument();
  });

  it("le tableau des pièces : repère, cellule Pièce de la v1, autoliquidation belge « Aucune », totaux du pied", async () => {
    stub();
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const plants = row("Plants de haie");
    expect(within(plants).getByTestId("repere")).toHaveTextContent("Sans justificatif");
    expect(within(plants).getByRole("link", { name: /Manquant/ })).toHaveAttribute("href", "/administration/expenses?record=1");
    expect(within(plants).getByRole("button", { name: /Aucune, Autoliquidation de « Plants de haie », modifier/ })).toBeInTheDocument();
    const google = row("Google Workspace");
    expect(within(google).getByRole("link", { name: /Justificatif/ })).toHaveAttribute("href", "/rails/active_storage/blobs/x/facture.pdf");
    expect(within(google).getByRole("button", { name: /À vérifier, Autoliquidation/ })).toBeInTheDocument();
    expect(within(google).getByText("Complète")).toBeInTheDocument();
    const footer = screen.getByTestId("pied");
    expect(within(footer).getByText("Total des pièces affichées (2)")).toBeInTheDocument();
    expect(within(footer).getByText("242,00 €")).toBeInTheDocument();
  });

  it("corriger une cellule : le contrôle prend la place, parcourir la liste n'envoie rien, Entrée enregistre, la page suit et le focus revient", async () => {
    const calls = stub();
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    fireEvent.click(within(row("Plants de haie")).getByRole("button", { name: /Taux TVA de « Plants de haie », modifier/ }));
    const select = screen.getByRole("combobox", { name: "Taux TVA de « Plants de haie »" });
    await waitFor(() => expect(select).toHaveFocus());
    // Les flèches du clavier changent la valeur, une à une : rien ne part.
    fireEvent.change(select, { target: { value: "0" } });
    fireEvent.change(select, { target: { value: "6" } });
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
    expect(select).toBeInTheDocument();
    fireEvent.keyDown(select, { key: "Enter" });

    await waitFor(() => expect(screen.getByText("Enregistré.")).toBeInTheDocument());
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.url).toBe("/api/v1/my/administration/vat/records/expense/1");
    expect(JSON.parse(patch.body!)).toEqual({ structure_id: "1", quarter: "2026-T3", field: "vat_rate", value: "6" });
    const button = await within(row("Plants de haie")).findByRole("button", { name: /^6 %, Taux TVA/ });
    await waitFor(() => expect(button).toHaveFocus());
  });

  it("Échap annule sans rien envoyer ; un refus du serveur s'affiche et se lit sur la cellule", async () => {
    const calls = stub({
      patch: () => Promise.resolve(new Response(JSON.stringify({ error: { code: "fiscal_year_closed", field: "vat_rate", message: "L'exercice 2026 est clôturé." } }), { status: 422 })),
    });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const cell = () => within(row("Plants de haie")).getByRole("button", { name: /Taux TVA de « Plants de haie »/ });
    fireEvent.click(cell());
    fireEvent.keyDown(screen.getByRole("combobox", { name: "Taux TVA de « Plants de haie »" }), { key: "Escape" });
    await waitFor(() => expect(cell()).toHaveFocus());
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.click(cell());
    const select = screen.getByRole("combobox", { name: "Taux TVA de « Plants de haie »" });
    fireEvent.change(select, { target: { value: "6" } });
    fireEvent.blur(select);
    expect(await screen.findByRole("alert")).toHaveTextContent("Plants de haie, Taux TVA : L'exercice 2026 est clôturé.");
    await waitFor(() => expect(cell()).toHaveAccessibleDescription("L'exercice 2026 est clôturé."));
    // Fini en sortant du champ (et non au clavier) : le focus n'est pas ramené à la cellule.
    expect(cell()).not.toHaveFocus();
  });

  it("le tiroir d'une pièce : ses manques et ses champs, chacun labellisé ; Fermer rend le focus au lien", async () => {
    const calls = stub();
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const recordLink = table().getByRole("link", { name: "Plants de haie" });
    recordLink.focus();
    fireEvent.click(recordLink);
    const drawer = await findDialog("Plants de haie");
    expect(within(drawer).getByTestId("manques")).toHaveTextContent("Sans justificatif. Aucun justificatif joint : ouvre la pièce pour l'ajouter.");
    expect(within(drawer).getByRole("combobox", { name: "Autoliquidation" })).toHaveValue("");
    expect(within(drawer).getByRole("option", { name: "Aucune" })).toBeInTheDocument();
    expect(within(drawer).getByRole("combobox", { name: "Fournisseur" })).toHaveValue("Pépinière Exemple");
    expect(within(drawer).getByRole("checkbox", { name: "Academy" })).not.toBeChecked();
    // Dans le tiroir aussi, parcourir une liste n'envoie rien ; quitter le champ enregistre.
    const status = within(drawer).getByRole("combobox", { name: "Statut" });
    fireEvent.change(status, { target: { value: "planned" } });
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
    fireEvent.blur(status);
    await waitFor(() => expect(calls.filter((a) => a.method === "PATCH").map((a) => JSON.parse(a.body!).field)).toEqual(["status"]));
    fireEvent.click(within(drawer).getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    await waitFor(() => expect(table().getByRole("link", { name: "Plants de haie" })).toHaveFocus());
  });

  it("une régularisation : montant en texte décimal, refusé s'il n'en est pas un, sinon envoyé en cents", async () => {
    const calls = stub();
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const block = screen.getByTestId("regularisations");
    expect(within(block).getByTestId("regularisation")).toHaveTextContent("[61]29,50 €Écart du T2");
    const amount = within(block).getByRole("textbox", { name: /Montant/ });
    expect(amount).toHaveAttribute("type", "text");
    expect(amount).toHaveAttribute("inputmode", "decimal");

    fireEvent.change(amount, { target: { value: "abc" } });
    fireEvent.change(within(block).getByRole("textbox", { name: /Motif/ }), { target: { value: "Écart du T2 après dépôt" } });
    fireEvent.click(within(block).getByRole("button", { name: "Ajouter" }));
    expect(amount).toHaveFocus();
    expect(amount).toHaveAttribute("aria-invalid", "true");
    expect(amount).toHaveAccessibleDescription("Indique un montant positif, par exemple 29,50.");
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(within(block).getByRole("combobox", { name: "Grille" }), { target: { value: "62" } });
    fireEvent.change(amount, { target: { value: "1 234,5" } });
    fireEvent.click(within(block).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST")).toBe(true));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/administratio/vat-adjustments");
    expect(JSON.parse(post.body!)).toEqual({ structure_id: 1, quarter: "2026-T3", grid: "62", amount_cents: 123_450, reason: "Écart du T2 après dépôt" });
    await waitFor(() => expect(within(block).getByText("Régularisation ajoutée.")).toBeInTheDocument());

    fireEvent.click(within(block).getByRole("button", { name: /Retirer la régularisation « Écart du T2 » de 29,50\s€ en grille 61/ }));
    await waitFor(() => expect(within(block).getByRole("button", { name: /Confirmer le retrait de la régularisation « Écart du T2 » \(29,50\s€, grille 61\)/ })).toHaveFocus());
    fireEvent.click(within(block).getByRole("button", { name: "Garder" }));
    await waitFor(() => expect(within(block).getByRole("button", { name: /Retirer la régularisation/ })).toHaveFocus());
    fireEvent.click(within(block).getByRole("button", { name: /Retirer la régularisation/ }));
    fireEvent.click(within(block).getByRole("button", { name: /Confirmer le retrait de la régularisation « Écart du T2 » \(29,50\s€, grille 61\)/ }));
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/administratio/vat-adjustments/7"))).toBe(true));
  });

  it("après le dépôt, le fichier retéléchargé reprend la restitution demandée ; sans crédit, pas de case", async () => {
    stub({
      vat: {
        ...VAT,
        upload: { ...VAT.upload!, declaration: { id: 1, filed_on: "2026-10-20", paid_on: null, balance_cents: -1392, restitution_requested: true, notes: null, due_on: "2026-10-25", overdue: false, to_pay: false, paid: false, gaps: [] } },
        links: { ...VAT.links, intervat: "/api/v1/administratio/vat/intervat?quarter=2026-T3&refund=1&structure_id=1", intervat_refund: null },
      },
    });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    expect(screen.getByRole("link", { name: "Retélécharger le fichier Intervat" })).toHaveAttribute("href", "/api/v1/administratio/vat/intervat?quarter=2026-T3&refund=1&structure_id=1");
    expect(screen.queryByRole("checkbox", { name: "Demander la restitution du crédit" })).toBeNull();
    expect(screen.getByTestId("depot")).toHaveTextContent("en ta faveur · restitution demandée");
  });

  it("inscrire le dépôt dans la page : la date et les notes partent à l'API, sans quitter l'écran, et l'inscription s'annonce", async () => {
    const calls = stub({ vat: { ...VAT, upload: { ...VAT.upload!, declaration: null } } });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const form = screen.getByRole("form", { name: "Inscrire le dépôt" });
    fireEvent.change(within(form).getByLabelText("Déposée le"), { target: { value: "2026-10-20" } });
    fireEvent.change(within(form).getByLabelText("Notes"), { target: { value: "Dépôt en ligne" } });
    fireEvent.click(within(form).getByRole("button", { name: "Inscrire le dépôt" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/administratio/vat-declarations"))).toBe(true));
    const post = calls.find((a) => a.method === "POST" && a.url.endsWith("/administratio/vat-declarations"))!;
    expect(JSON.parse(post.body!)).toMatchObject({ structure_id: 1, quarter: "2026-T3", filed_on: "2026-10-20", notes: "Dépôt en ligne" });
    await waitFor(() => expect(within(screen.getByTestId("gestes-depot")).getByText("Dépôt du T3 2026 inscrit.")).toBeInTheDocument());
  });

  it("après l'inscription du dépôt, « Payée le » est vide (jamais la date de dépôt) et enregistrer des notes seules n'envoie pas paid_on", async () => {
    const declaration = { id: 7, filed_on: "2026-10-20", paid_on: null, balance_cents: 1_000, restitution_requested: false, notes: null, due_on: "2026-10-25", overdue: false, to_pay: true, paid: false, gaps: [] };
    const calls = stub({
      vat: { ...VAT, upload: { ...VAT.upload!, declaration: null } },
      after: { ...VAT, upload: { ...VAT.upload!, declaration } },
    });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const registration = screen.getByRole("form", { name: "Inscrire le dépôt" });
    fireEvent.change(within(registration).getByLabelText("Déposée le"), { target: { value: "2026-10-20" } });
    fireEvent.click(within(registration).getByRole("button", { name: "Inscrire le dépôt" }));
    const followed = await screen.findByRole("form", { name: "Suivre le dépôt" });
    expect(within(followed).getByLabelText("Payée le")).toHaveValue("");
    expect(within(screen.getByTestId("gestes-depot")).getByText("Dépôt du T3 2026 inscrit.")).toBeInTheDocument();
    fireEvent.change(within(followed).getByLabelText("Notes"), { target: { value: "Reçu par e-mail" } });
    fireEvent.click(within(followed).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.some((a) => a.method === "PATCH" && a.url.endsWith("/administratio/vat-declarations/7"))).toBe(true));
    const patch = calls.find((a) => a.method === "PATCH" && a.url.endsWith("/administratio/vat-declarations/7"))!;
    expect(JSON.parse(patch.body!)).toEqual({ notes: "Reçu par e-mail" });
  });

  it("retirer l'inscription du dépôt : une confirmation d'abord, rien n'est envoyé avant elle", async () => {
    const declaration = { id: 5, filed_on: "2026-10-20", paid_on: "2026-10-22", balance_cents: 1_000, restitution_requested: false, notes: null, due_on: "2026-10-25", overdue: false, to_pay: false, paid: true, gaps: [] };
    const calls = stub({ vat: { ...VAT, upload: { ...VAT.upload!, declaration } } });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    fireEvent.click(screen.getByRole("button", { name: "Retirer l'inscription du dépôt" }));
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(screen.getByRole("button", { name: "Confirmer le retrait" }));
    await waitFor(() => expect(calls.some((a) => a.method === "DELETE" && a.url.endsWith("/administratio/vat-declarations/5"))).toBe(true));
  });

  it("un membre voit les régularisations sans les gestes ; une recette interne porte son badge", async () => {
    const vat: Vat = {
      ...VAT,
      gestures: { correct_records: true, submit: false },
      upload: { ...VAT.upload!, adjustments: { ...VAT.upload!.adjustments, editable: false } },
      records: {
        ...VAT.records, tab: "revenues",
        columns: { ...VAT.records.columns, table: "tva_recettes", order: ["repere", "date", "name", "contrepartie", "legal_rubric", "pole", "status", "piece", "ttc"] },
        rows: [revenue(5, "Inscription atelier")],
      },
    };
    stub({ vat: vat });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1&tab=revenues");
    await screen.findByTestId("synthese");
    const block = screen.getByTestId("regularisations");
    expect(within(block).queryByRole("button", { name: /Retirer/ })).toBeNull();
    expect(within(block).queryByRole("form")).toBeNull();
    expect(screen.queryByRole("button", { name: "Inscrire le dépôt" })).toBeNull();
    const r = row("Inscription atelier");
    expect(within(r).getByTestId("interne")).toHaveTextContent("Interne, Pièce interne : paiement d'inscription");
    expect(within(r).getByRole("button", { name: /Cotisations, Rubrique/ })).toBeInTheDocument();
  });

  it("exercice clôturé : un admin voit le verrou et les régularisations, sans pouvoir en ajouter ni en retirer", async () => {
    const vat: Vat = {
      ...VAT,
      lock: { fiscal_year: "2026", message: "L'exercice 2026 de Semisto ASBL est clôturé." },
      upload: { ...VAT.upload!, adjustments: { ...VAT.upload!.adjustments, editable: false } },
    };
    stub({ vat: vat });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    expect(screen.getByText(/exercice 2026 de Semisto ASBL est clôturé/)).toBeInTheDocument();
    const block = screen.getByTestId("regularisations");
    expect(within(block).getByText(/Écart du T2/)).toBeInTheDocument();
    expect(within(block).queryByRole("button", { name: /Retirer/ })).toBeNull();
    expect(within(block).queryByRole("button", { name: /Ajouter/ })).toBeNull();
  });

  it("avant le dépôt : l'aide pour Intervat, l'échéance à venir, et ce qui manque au fichier avec le lien vers la structure", async () => {
    stub({
      vat: {
        ...VAT,
        upload: { ...VAT.upload!, past_due_date: false, intervat: { ready: false, missing: ["Le numéro d'entreprise de Semisto ASBL manque."], url: "" } },
      },
    });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    expect(screen.getByTestId("echeance")).toHaveTextContent("À déposer et à payer au plus tard le 25 octobre 2026.");
    expect(screen.getByTestId("aide-depot")).toHaveTextContent("charge-le sur Intervat");
    expect(screen.getByTestId("intervat-manques")).toHaveTextContent("Le numéro d'entreprise de Semisto ASBL manque.");
    expect(screen.getByRole("link", { name: "Compléter la structure" })).toHaveAttribute("href", "/administration/structures");
    expect(screen.queryByRole("link", { name: "Télécharger le fichier Intervat" })).toBeNull();
    // Les contrôles ouverts sont rappelés au moment de déposer.
    expect(screen.getByText("Des contrôles restent ouverts : à regarder avant de déposer.")).toBeInTheDocument();
  });

  it("un dépôt inscrit, payé, dont les pièces ont changé : l'écart par grille, la date de paiement et le retard", async () => {
    const declaration = {
      id: 3, filed_on: "2026-10-30", paid_on: "2026-10-31", balance_cents: 21_000, restitution_requested: false, notes: "Accusé 123", due_on: "2026-10-25",
      overdue: true, to_pay: true, paid: true,
      gaps: [{ code: "03", label: "Opérations à 21 %", filed: 100_000, computed: 110_000 }],
    };
    stub({ vat: { ...VAT, upload: { ...VAT.upload!, declaration } } });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const upload = screen.getByTestId("depot");
    expect(upload).toHaveTextContent("Déposée le 30 octobre 2026, après l'échéance du 25 octobre 2026.");
    expect(upload).toHaveTextContent("Solde déposé : 210,00 € à payer · payée le 31 octobre 2026");
    expect(within(screen.getByTestId("ecarts")).getByText(/\[03\] Opérations à 21 % : 1[  ]000,00 € déposés, 1[  ]100,00 € aujourd'hui/)).toBeInTheDocument();
    // Pas de bouton de téléchargement « avant dépôt » : le fichier se retélécharge.
    expect(screen.getByRole("link", { name: "Retélécharger le fichier Intervat" })).toBeInTheDocument();
  });

  it("à payer : le verdict rappelle le compte du SPF Finances ; en franchise, ni grilles ni dépôt", async () => {
    stub({
      vat: {
        ...VAT,
        summary: { ...VAT.summary, balance: 21_000, direction: "a_payer", balance_label: "TVA due à l'État [71]", verdict: { text: "TVA à payer pour T3 2026 : 210,00 €", account: "Compte SPF Finances : BE00 0000 0000 0000" } },
      },
    });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1");
    await screen.findByTestId("synthese");
    const verdict = screen.getByTestId("verdict");
    expect(verdict).toHaveTextContent("TVA à payer pour T3 2026 : 210,00 €");
    expect(verdict).toHaveTextContent("Solde en faveur de l'État (grille 71)");
    expect(verdict).toHaveTextContent("Compte SPF Finances : BE00 0000 0000 0000");
    cleanup();
    vi.unstubAllGlobals();

    stub({ vat: { ...VAT, franchise: { title: "Pépinière-école ASBL est en franchise de TVA.", help: "Pas de déclaration périodique." }, grids: null, upload: null } });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=2");
    await screen.findByTestId("franchise");
    expect(screen.getByTestId("franchise")).toHaveTextContent("Pas de déclaration périodique.");
    expect(screen.queryByTestId("grilles-sorties")).toBeNull();
    expect(screen.queryByTestId("verdict")).toBeNull();
    expect(screen.queryByTestId("depot")).toBeNull();
    expect(screen.queryByTestId("regularisations")).toBeNull();
    // La ventilation par taux reste.
    expect(screen.getByTestId("ventilation")).toBeInTheDocument();
  });

  it("les onglets et le filtre « À corriger » gardent l'adresse ; un onglet vide dit pourquoi ; les listes du trimestre sont à un lien", async () => {
    const empty = { ...VAT.records, tab: "shop" as const, rows: [], empty: "Aucune vente shop dans ce trimestre." };
    stub({ vat: { ...VAT, records: empty } });
    renderPage("/administration/vat?quarter=2026-T3&structure_id=1&tab=shop");
    await screen.findByTestId("synthese");
    expect(screen.getByTestId("pieces-vide")).toHaveTextContent("Aucune vente shop dans ce trimestre.");
    const tabs = screen.getByRole("navigation", { name: "Sorte de pièces" });
    expect(within(tabs).getByRole("link", { name: /Dépenses/ })).toHaveAttribute("href", "/administration/vat?quarter=2026-T3&structure_id=1");
    expect(within(tabs).getByRole("link", { name: /Recettes/ })).toHaveAttribute("href", "/administration/vat?quarter=2026-T3&structure_id=1&tab=revenues");
    expect(screen.getByRole("link", { name: "À corriger seulement" })).toHaveAttribute("href", "/administration/vat?quarter=2026-T3&structure_id=1&tab=shop&to_fix=1");
    const list = screen.getByRole("navigation", { name: "Listes du trimestre" });
    expect(within(list).getByRole("link", { name: "Dépenses du trimestre" })).toHaveAttribute("href", "/administration/expenses?quarter=2026-T3");
    expect(within(list).getByRole("link", { name: "Listing clients annuel" })).toBeInTheDocument();
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const calls = stub({ grants: [] });
    renderPage("/administration/vat");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/administration/vat"))).toBe(false);
  });
});
