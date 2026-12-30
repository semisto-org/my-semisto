import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { InvoiceRecord, InvoiceForm, InvoiceRow, InvoiceList } from "../../api/administrationInvoices";
import type { RegistreVat } from "../../api/academyContact";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const LABELS = { number: "N°", date: "Date", client: "Client", title: "Objet", structure: "Structure", pole: "Pôle", status: "Statut", delivery: "Envoi", due_date: "Échéance", amount_excl_vat: "Total HTVA", total: "Total TVAC" };

const row = (id: number, extra: Partial<InvoiceRow> = {}): InvoiceRow => ({
  id, kind: "invoice", status: "draft", number: null, reference: null, label: "Facture · Jardin", title: "Jardin", buyer_name: "Association Exemple",
  structure: { id: 1, name: "Semisto ASBL" }, pole: null, issue_date: null, due_date: "2026-12-30", amount_excl_vat_cents: 10000, total_incl_vat_cents: 12100,
  signed_total_incl_vat_cents: 12100, sent: false, received: false, delivery_channel: null, delivery_status: null, fiscal_locked: false, edit_fields: ["title", "due_date"],
  ...extra,
});

const LIST = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" }, groupes: [], reglages: [] },
  colonnes: { table: "sales_invoices", ordre: Object.keys(LABELS), masquees: ["structure", "pole", "due_date", "amount_excl_vat"], requises: ["title"], defaut: true, libelles: LABELS },
  lignes: [
    row(1),
    row(2, { status: "issued", number: 41, reference: "41", label: "Facture 41 · Atelier", title: "Atelier", issue_date: "2026-11-20", total_incl_vat_cents: 24200, signed_total_incl_vat_cents: 24200, edit_fields: [] }),
    row(3, { kind: "credit_note", status: "issued", number: 42, reference: "42", title: "Atelier", issue_date: "2026-11-25", total_incl_vat_cents: 6050, signed_total_incl_vat_cents: -6050, edit_fields: [] }),
  ],
  filtres: { status: null, q: null },
  onglets: [{ cle: null, libelle: "Toutes", nombre: 3 }, { cle: "draft", libelle: "Brouillons", nombre: 1 }, { cle: "issued", libelle: "Émises", nombre: 2 }],
  total: 3, plafond: 5000, tronque: false, totaux: { ht_cents: 20000, ttc_cents: 30250, emis_ttc_cents: 18150 }, aucune: false,
} as unknown as InvoiceList;

const ACTIONS = { update: false, destroy: false, issue: false, credit_note: false, duplicate: true, mark_sent: false, unmark_sent: false, deliver: false, refresh_delivery: false };

const BASE_RECORD: InvoiceRecord = {
  id: 2, kind: "invoice", status: "issued", number: 41, reference: "41", label: "Facture 41 · Atelier", title: "Atelier", issue_date: "2026-11-20", due_date: "2026-12-20",
  buyer_reference: null, note: null, prices_include_vat: false, amount_excl_vat_cents: 20000, vat_cents: 4200, total_incl_vat_cents: 24200,
  sent_at: null, delivery_channel: null, delivery_address: null, delivery_status: null, deliveries: [], delivery_error: null, structured_communication: "+++000/0000/04114+++",
  buyer: { name: "Association Exemple", vat_number: "BE0123456749", street: "Rue des Tilleuls 1", postal_code: "5000", city: "Namur", country: "BE", email: "compta@exemple.org" },
  vat_breakdown: [{ rate: "21", base_cents: 20000, vat_cents: 4200 }],
  lines: [{ id: 21, kind: "item", description: "Atelier de greffe", quantity: "2.0", unit_price_cents: 10000, vat_rate: "21", amount_excl_vat_cents: 20000 }],
  issue_blockers: [], send_blockers: [], structure: { id: 1, name: "Semisto ASBL" }, pole: null, contact: { id: 9, name: "Association Exemple" }, revenue: { id: 77, name: "Atelier", received: false, url: "/app/administration/revenues?record=77" },
  credited_invoice: null, credit_notes: [], creditable_cents: 24200, issue_blocker_codes: [], send_blocker_codes: [], sent_by: null, delivery_checked_at: null, direct_email: false,
  pdf_path: "/administratio/invoices/2/pdf", fiscal_locked: false, edit_fields: [], actions: ACTIONS,
  valeurs: { title: "Atelier", structure_id: "1", contact_id: "9", contact: "Association Exemple", pole_id: null, issue_date: "2026-11-20", due_date: "2026-12-20", buyer_reference: "", note: "", prices_include_vat: false, revenue_id: "77", revenue: "Atelier",
    lignes: [{ id: 21, kind: "item", description: "Atelier de greffe", quantity: "2", unit_price_euros: "100,00", vat_rate: "21", advance_revenue_id: null }] },
  acheteur: { id: 9, nom: "Association Exemple", vat_number: "BE0123456749", email: "compta@exemple.org", street: "Rue des Tilleuls 1", postal_code: "5000", city: "Namur", country: "BE", organisation_name: "Association Exemple", first_name: "", last_name: "", adresse_complete: true, adresse_requise: true },
};
const ISSUED: InvoiceRecord = { ...BASE_RECORD, actions: { ...ACTIONS, credit_note: true, mark_sent: true, deliver: true } };
const DRAFT: InvoiceRecord = {
  ...BASE_RECORD, id: 1, status: "draft", number: null, reference: null, label: "Facture · Jardin", title: "Jardin", issue_date: null, revenue: null, structured_communication: null,
  issue_blockers: ["Choisis le client."], issue_blocker_codes: ["no_client"], actions: { ...ACTIONS, update: true, destroy: true, issue: false },
};

const FORM: InvoiceForm = {
  structures: [{ cle: "1", libelle: "Semisto ASBL" }],
  poles: [{ cle: "3", libelle: "Design" }],
  taux: [{ cle: "6", libelle: "6 %" }, { cle: "21", libelle: "21 %" }],
  taux_defaut: "21",
  valeurs: { title: "", structure_id: "1", contact_id: null, contact: null, pole_id: null, issue_date: null, due_date: null, buyer_reference: "", note: "", prices_include_vat: false, revenue_id: null, revenue: null,
    lignes: [{ id: null, kind: "item", description: "", quantity: "1", unit_price_euros: "", vat_rate: "21", advance_revenue_id: null }] },
  acheteur: null,
};

type Call = { url: string; method: string; body?: string };
type Writing = (url: string, init: RequestInit) => Promise<Response> | undefined;

const REGISTRE: RegistreVat = {
  vat_number: "BE0790631657", found: true, name: "Exemple SRL", street: "Rue Exemple 1", postal_code: "5000", city: "Namur", country: "BE",
  peppol: true, peppol_address: "0208:0790631657",
};

function stub({ grants = ["administratio"], fiches: records = { 1: DRAFT, 2: ISSUED } as Record<number, InvoiceRecord>, ecrire: write, formulaire: form = FORM, registre = REGISTRE }: { grants?: string[]; fiches?: Record<number, InvoiceRecord>; ecrire?: Writing; formulaire?: InvoiceForm; registre?: RegistreVat } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET" && write) {
        const r = write(url, init);
        if (r) return r;
      }
      if (url.includes("/my/administration/vat-registry")) return ok({ vat_lookup: registre });
      if (url.includes("/my/administration/invoices/form")) return ok({ formulaire: form });
      if (url.includes("/my/administration/invoices/buyers/")) return ok({ acheteur: BASE_RECORD.acheteur });
      const m = url.match(/\/my\/administration\/invoices\/(\d+)$/);
      if (m) return ok({ facture: records[Number(m[1])] });
      if (url.includes("/my/administration/invoices")) return ok({ administratif_factures: LIST });
      if (url.includes("/my/administration/contacts")) return ok({ contacts: [{ cle: "9", libelle: "Association Exemple" }] });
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

describe("Administratif, Factures", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le tableau : onglets comptés, totaux en pied (les notes de crédit se retranchent), objet d'une facture émise figé", async () => {
    stub();
    renderPage("/administration/invoices");
    const table = await screen.findByTestId("tableau");
    const [draft, issued, note] = within(table).getAllByTestId("rangee");
    expect(within(draft!).getByRole("button", { name: /modifier objet/i })).toBeInTheDocument();
    expect(within(issued!).queryByRole("button", { name: /modifier/i })).toBeNull();
    // Le survol de l'objet d'une facture émise dit pourquoi il est figé (règle de la v1).
    expect(within(issued!).getByTitle(/ne se corrige que par une note de crédit/)).toBeInTheDocument();
    expect(within(note!).getByText("-60,50 €")).toBeInTheDocument();
    const footer = within(table).getAllByRole("rowgroup").at(-1)!;
    expect(footer).toHaveTextContent("Total · 3 factures");
    expect(footer).toHaveTextContent("302,50 €");
    expect(within(screen.getByRole("navigation", { name: "Statut des factures" })).getByRole("link", { name: /Brouillons\s*1/ })).toBeInTheDocument();
    expect(screen.getByTestId("total-emis")).toHaveTextContent("181,50 €");
  });

  it("l'objet d'un brouillon se corrige sur place et part à l'API", async () => {
    const sendings: Record<string, unknown>[] = [];
    stub({
      ecrire: (url, init) => {
        if (!url.endsWith("/invoices/1/field")) return undefined;
        sendings.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ ligne: row(1, { title: "Jardin-forêt" }) })));
      },
    });
    renderPage("/administration/invoices");
    const table = await screen.findByTestId("tableau");
    fireEvent.click(within(within(table).getAllByTestId("rangee")[0]!).getByRole("button", { name: /modifier objet/i }));
    const field = await screen.findByRole("textbox", { name: /objet/i });
    fireEvent.change(field, { target: { value: "Jardin-forêt" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(sendings).toEqual([{ field: "title", value: "Jardin-forêt" }]));
  });

  it("la fiche d'une facture émise : lignes, TVA, envoi ; l'envoi se confirme, puis part ; « Marquer comme envoyée » envoie la date", async () => {
    const sendings: { url: string; corps: Record<string, unknown> }[] = [];
    stub({
      ecrire: (url, init) => {
        sendings.push({ url, corps: JSON.parse(init.body as string) });
        return Promise.resolve(new Response(JSON.stringify({ sales_invoice: { id: 2 } })));
      },
    });
    renderPage("/administration/invoices?record=2");
    const record = await screen.findByTestId("fiche-facture");
    await waitFor(() => expect(document.activeElement).toBe(within(record).getByRole("heading", { name: "Facture 41 · Atelier" })));
    expect(within(record).getByText("Atelier de greffe")).toBeInTheDocument();
    expect(within(record).getByText("Association Exemple", { selector: "strong" })).toBeInTheDocument();
    expect(within(record).getByRole("link", { name: "Atelier" }).getAttribute("href")).toBe("/administration/revenues?record=77");
    // Pas de bouton Modifier ni Supprimer : une facture émise est immuable.
    expect(within(record).queryByRole("button", { name: /Modifier le brouillon|Supprimer/ })).toBeNull();

    fireEvent.click(within(record).getByRole("button", { name: "Envoyer au client" }));
    const confirmation = await within(record).findByTestId("confirmer-envoi");
    expect(confirmation).toHaveTextContent("par courriel à compta@exemple.org");
    expect(sendings).toHaveLength(0);
    fireEvent.click(within(confirmation).getByRole("button", { name: "Envoyer" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    expect(sendings[0]!.url).toContain("/my/administration/invoices/2/send");

    fireEvent.click(within(record).getByRole("button", { name: "Marquer comme envoyée" }));
    const form = await within(record).findByTestId("marquer-envoyee");
    fireEvent.change(within(form).getByLabelText("Date d'envoi"), { target: { value: "2026-11-22" } });
    fireEvent.click(within(form).getByRole("button", { name: "Marquer envoyée" }));
    await waitFor(() => expect(sendings).toHaveLength(2));
    expect(sendings[1]!.url).toContain("/invoices/2/mark-sent");
    expect(sendings[1]!.corps).toEqual({ sent_on: "2026-11-22" });
  });

  it("une facture émise se corrige par une note de crédit : confirmation, puis le brouillon de la note s'ouvre en modification", async () => {
    const sendings: string[] = [];
    stub({
      ecrire: (url) => {
        sendings.push(url);
        return Promise.resolve(new Response(JSON.stringify({ sales_invoice: { id: 1 } }), { status: 201 }));
      },
    });
    const router = renderPage("/administration/invoices?record=2");
    const record = await screen.findByTestId("fiche-facture");
    expect(within(record).getByText("Reste à créditer : 242,00 €")).toBeInTheDocument();
    fireEvent.click(within(record).getByRole("button", { name: "Créer une note de crédit" }));
    fireEvent.click(within(await within(record).findByTestId("confirmer-note")).getByRole("button", { name: "Créer la note de crédit" }));
    await waitFor(() => expect(router.state.location.search).toBe("?record=1&mode=edit"));
    expect(sendings[0]).toContain("/invoices/2/credit-note");
  });

  it("un brouillon : ce qui bloque l'émission est dit, l'émission se confirme ; un refus (prise d'identité) s'affiche et prend le focus", async () => {
    stub({
      fiches: { 1: { ...DRAFT, issue_blockers: [], issue_blocker_codes: [], actions: { ...DRAFT.actions, issue: true } } },
      ecrire: (url) =>
        url.endsWith("/invoices/1/issue")
          ? Promise.resolve(new Response(JSON.stringify({ error: { code: "impersonation_refused", message: "Pendant une prise d'identité, tu regardes les factures sans pouvoir les écrire." } }), { status: 403 }))
          : undefined,
    });
    renderPage("/administration/invoices?record=1");
    const record = await screen.findByTestId("fiche-facture");
    fireEvent.click(within(record).getByRole("button", { name: "Émettre la facture" }));
    fireEvent.click(within(await within(record).findByTestId("confirmer-emission")).getByRole("button", { name: "Émettre la facture" }));
    const refusal = await within(record).findByTestId("refus");
    expect(refusal).toHaveTextContent("prise d'identité");
    await waitFor(() => expect(document.activeElement).toBe(refusal));
  });

  it("un brouillon qui ne peut pas s'émettre : les raisons, et le bouton est désactivé", async () => {
    stub();
    renderPage("/administration/invoices?record=1");
    const record = await screen.findByTestId("fiche-facture");
    expect(within(record).getByTestId("bloquants")).toHaveTextContent("Choisis le client.");
    expect(within(record).getByRole("button", { name: "Émettre la facture" })).toBeDisabled();
  });

  it("supprimer un brouillon : confirmation, puis DELETE", async () => {
    const sendings: Call[] = [];
    const calls = stub({ ecrire: (url, init) => (init.method === "DELETE" ? (sendings.push({ url, method: "DELETE" }), Promise.resolve(new Response(null, { status: 204 }))) : undefined) });
    renderPage("/administration/invoices?record=1");
    const record = await screen.findByTestId("fiche-facture");
    fireEvent.click(within(record).getByRole("button", { name: "Supprimer le brouillon" }));
    fireEvent.click(within(await within(record).findByTestId("confirmer-suppression")).getByRole("button", { name: "Supprimer le brouillon" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    expect(sendings[0]!.url).toContain("/my/administration/invoices/1");
    expect(calls.filter((a) => a.method === "DELETE")).toHaveLength(1);
  });

  it("Nouvelle facture : le client se cherche, les lignes partent en texte avec leur position, le brouillon s'ouvre", async () => {
    const sendings: Record<string, unknown>[] = [];
    stub({
      ecrire: (url, init) => {
        if (!/\/my\/administration\/invoices$/.test(url)) return undefined;
        sendings.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ sales_invoice: { id: 1 } }), { status: 201 }));
      },
    });
    const router = renderPage("/administration/invoices");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByRole("link", { name: "Nouvelle facture" }));
    const form = await screen.findByTestId("formulaire-facture");
    const object = within(form).getByRole("textbox", { name: "Objet" });
    await waitFor(() => expect(document.activeElement).toBe(object));
    fireEvent.change(object, { target: { value: "Conception du jardin" } });
    const client = within(form).getByRole("combobox", { name: "Client" });
    fireEvent.focus(client);
    fireEvent.change(client, { target: { value: "assoc" } });
    fireEvent.click(await within(form).findByRole("option", { name: "Association Exemple" }));
    // Sa fiche de facturation s'affiche sous le client.
    expect(await within(form).findByTestId("fiche-client")).toHaveTextContent("BE0123456749");
    fireEvent.change(within(form).getByRole("textbox", { name: "Description" }), { target: { value: "Plan de plantation" } });
    fireEvent.change(within(form).getByRole("textbox", { name: "Prix unitaire HT" }), { target: { value: "1 234,56" } });
    fireEvent.click(within(form).getByRole("radio", { name: "TVAC" }));
    expect(within(form).getByRole("textbox", { name: "Prix unitaire TVAC" })).toBeInTheDocument();
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer le brouillon" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    expect(sendings[0]).toMatchObject({
      title: "Conception du jardin", structure_id: "1", contact_id: "9", prices_include_vat: true,
      lines: [{ kind: "item", description: "Plan de plantation", quantity: "1", unit_price_euros: "1 234,56", vat_rate: "21", position: 0 }],
    });
    await waitFor(() => expect(router.state.location.search).toBe("?record=1"));
  });

  // Règles portées des bancs système v1 (« monter, descendre une ligne et ajouter un séparateur », « retirer deux
  // lignes d'un brouillon les supprime vraiment ») : l'ordre de l'écran est celui qui part, et une ligne enregistrée
  // retirée part avec son id et `_destroy`.
  const inputRow = (id: number, description: string) => ({ id, kind: "item" as const, description, quantity: "1", unit_price_euros: "100,00", vat_rate: "21", advance_revenue_id: null });
  const ROW_DRAFT: InvoiceRecord = {
    ...DRAFT,
    valeurs: { ...BASE_RECORD.valeurs, title: "Jardin", issue_date: null, due_date: null,
      lignes: [inputRow(11, "Plantation printemps"), inputRow(12, "Visite de suivi"), inputRow(13, "Plantation automne"), inputRow(14, "Paillage")] },
  };

  it("un brouillon : monter une ligne, ajouter un séparateur, l'ordre de l'écran est celui qui part", async () => {
    const sendings: Record<string, unknown>[] = [];
    stub({
      fiches: { 1: ROW_DRAFT },
      ecrire: (_url, init) => {
        sendings.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ sales_invoice: { id: 1 } })));
      },
    });
    renderPage("/administration/invoices?record=1&mode=edit");
    const form = await screen.findByTestId("formulaire-facture");
    expect(within(form).getByRole("button", { name: /^Monter\s*la ligne 1$/ })).toBeDisabled();
    expect(within(form).getByRole("button", { name: /^Descendre\s*la ligne 4$/ })).toBeDisabled();
    // « Plantation automne » (3e) remonte d'un cran : avant la visite.
    fireEvent.click(within(form).getByRole("button", { name: /^Monter\s*la ligne 3$/ }));
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter un séparateur" }));
    const title = await within(form).findByRole("textbox", { name: /^Titre de la section/ });
    fireEvent.change(title, { target: { value: "Suivi" } });
    // Le séparateur est en fin de liste : on le monte d'un cran, avant « Paillage ».
    fireEvent.click(within(form).getByRole("button", { name: /^Monter\s*la ligne 5$/ }));
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer le brouillon" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    const lines = sendings[0]!.lines as { id?: number; kind: string; description: string; position: number }[];
    expect(lines.map((l) => [l.kind, l.description, l.position])).toEqual([
      ["item", "Plantation printemps", 0],
      ["item", "Plantation automne", 1],
      ["item", "Visite de suivi", 2],
      ["section", "Suivi", 3],
      ["item", "Paillage", 4],
    ]);
  });

  it("un brouillon : retirer deux lignes enregistrées les envoie avec leur id et _destroy, et l'écran ne les montre plus", async () => {
    const sendings: Record<string, unknown>[] = [];
    stub({
      fiches: { 1: ROW_DRAFT },
      ecrire: (_url, init) => {
        sendings.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ sales_invoice: { id: 1 } })));
      },
    });
    renderPage("/administration/invoices?record=1&mode=edit");
    const form = await screen.findByTestId("formulaire-facture");
    fireEvent.click(within(form).getByRole("button", { name: /^Retirer la ligne\s*4$/ }));
    fireEvent.click(within(form).getByRole("button", { name: /^Retirer la ligne\s*2$/ }));
    expect(within(form).getAllByTestId("ligne-item")).toHaveLength(2);
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer le brouillon" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    const lines = sendings[0]!.lines as { id?: number; _destroy?: boolean }[];
    expect(lines.filter((l) => l._destroy).map((l) => l.id).sort()).toEqual([12, 14]);
    expect(lines.filter((l) => !l._destroy).map((l) => l.id)).toEqual([11, 13]);
  });

  it("un prix illisible refusé par le serveur : le message prend le focus, le champ est marqué", async () => {
    stub({
      ecrire: (url) =>
        /\/my\/administration\/invoices$/.test(url)
          ? Promise.resolve(new Response(JSON.stringify({ error: { code: "montant_illisible", messages: ["Lignes prix unitaire euros ne se lit pas comme un montant (par exemple 1 234,56)."], champs: { "lines.unit_price_euros": ["ne se lit pas comme un montant (par exemple 1 234,56)."] } } }), { status: 422 }))
          : undefined,
    });
    renderPage("/administration/invoices?record=new");
    const form = await screen.findByTestId("formulaire-facture");
    fireEvent.change(within(form).getByRole("textbox", { name: "Objet" }), { target: { value: "X" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer le brouillon" }));
    const alert = await within(form).findByRole("alert");
    expect(alert).toHaveTextContent("ne se lit pas comme un montant");
    await waitFor(() => expect(document.activeElement).toBe(alert));
    expect(within(form).getByRole("textbox", { name: "Prix unitaire HT" })).toHaveAttribute("aria-invalid", "true");
  });

  it("depuis une recette : le corps envoyé porte from_revenue_id et les lignes du formulaire (une seule fois)", async () => {
    const sendings: Record<string, unknown>[] = [];
    stub({
      formulaire: {
        ...FORM,
        valeurs: { ...FORM.valeurs, title: "Atelier verger", contact_id: "9", contact: "Association Exemple", revenue_id: "77", revenue: "Atelier verger",
          lignes: [{ id: null, kind: "item", description: "Atelier verger", quantity: "1", unit_price_euros: "500,00", vat_rate: "21", advance_revenue_id: null }] },
      },
      ecrire: (url, init) => {
        if (!/\/my\/administration\/invoices$/.test(url)) return undefined;
        sendings.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ sales_invoice: { id: 5 } }), { status: 201 }));
      },
    });
    renderPage("/administration/invoices?record=new&revenue=77");
    const form = await screen.findByTestId("formulaire-facture");
    await within(form).findByTestId("indice-recette");
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer le brouillon" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    expect(sendings[0]).toMatchObject({ from_revenue_id: "77", title: "Atelier verger" });
    const rows = sendings[0]!.lines as Record<string, unknown>[];
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ description: "Atelier verger", unit_price_euros: "500,00", vat_rate: "21", position: 0 });
  });

  it("la fiche du client refusée par le serveur : le champ fautif est marqué et relié à son message", async () => {
    stub({
      ecrire: (url) =>
        /\/my\/administration\/suppliers\/9$/.test(url)
          ? Promise.resolve(new Response(JSON.stringify({ error: { code: "invalid", messages: ["N° de TVA invalide"], champs: { vat_number: ["n'est pas un n° de TVA valide."] } } }), { status: 422 }))
          : undefined,
    });
    renderPage("/administration/invoices?record=new");
    const form = await screen.findByTestId("formulaire-facture");
    const client = within(form).getByRole("combobox", { name: "Client" });
    fireEvent.focus(client);
    fireEvent.change(client, { target: { value: "assoc" } });
    fireEvent.click(await within(form).findByRole("option", { name: "Association Exemple" }));
    await within(form).findByTestId("fiche-client");
    fireEvent.click(within(form).getByRole("button", { name: "Modifier la fiche du client" }));
    const editing = await within(form).findByTestId("edition-client");
    fireEvent.click(within(editing).getByRole("button", { name: "Enregistrer la fiche" }));
    expect(await within(editing).findByRole("alert")).toHaveTextContent("N° de TVA invalide");
    const vat = await within(editing).findByRole("textbox", { name: /TVA|entreprise/i });
    await waitFor(() => expect(vat).toHaveAttribute("aria-invalid", "true"));
    // Le champ est relié à l'aide, au contrôle et à l'erreur du serveur (liste d'identifiants).
    const linked = vat.getAttribute("aria-describedby")!.split(" ").map((id) => document.getElementById(id)?.textContent ?? "");
    expect(linked.join(" ")).toContain("n'est pas un n° de TVA valide");
  });

  it("la fiche du client : le n° de TVA va au registre, dit Peppol, ne remplit que les champs vides, et « Reprendre » applique le registre", async () => {
    const calls = stub();
    renderPage("/administration/invoices?record=new");
    const form = await screen.findByTestId("formulaire-facture");
    const client = within(form).getByRole("combobox", { name: "Client" });
    fireEvent.focus(client);
    fireEvent.change(client, { target: { value: "assoc" } });
    fireEvent.click(await within(form).findByRole("option", { name: "Association Exemple" }));
    await within(form).findByTestId("fiche-client");
    fireEvent.click(within(form).getByRole("button", { name: "Modifier la fiche du client" }));
    const editing = await within(form).findByTestId("edition-client");
    const street = within(editing).getByRole("textbox", { name: "Rue et numéro" }) as HTMLInputElement;
    const city = within(editing).getByRole("textbox", { name: "Ville" }) as HTMLInputElement;
    // La ville est vide, la rue est saisie.
    fireEvent.change(city, { target: { value: "" } });
    fireEvent.change(within(editing).getByRole("textbox", { name: /TVA|entreprise/i }), { target: { value: "BE0790.631.657" } });

    // Peppol oui, lu sous la lentille Administratif (pas celle de Contacts ni d'Academy).
    const state = await within(editing).findByTestId("registre-tva", {}, { timeout: 3000 });
    await waitFor(() => expect(state).toHaveTextContent("Sur Peppol (0208:0790631657)"));
    expect(state).toHaveTextContent("Registre TVA : Exemple SRL");
    expect(calls.some((a) => a.url.includes("/my/administration/vat-registry?number=BE0790631657"))).toBe(true);
    expect(calls.some((a) => a.url.includes("/my/contacts/vat") || a.url.includes("/my/academy/contacts/vat"))).toBe(false);
    // Seul le champ vide se remplit ; l'adresse saisie n'est pas écrasée.
    await waitFor(() => expect(city.value).toBe("Namur"));
    expect(street.value).toBe("Rue des Tilleuls 1");
    expect((within(editing).getByRole("textbox", { name: "Organisation" }) as HTMLInputElement).value).toBe("Association Exemple");

    // « Reprendre » applique le registre, et le focus ne tombe pas sur la page.
    fireEvent.click(within(editing).getByRole("button", { name: "Reprendre les données du registre" }));
    await waitFor(() => expect(street.value).toBe("Rue Exemple 1"));
    expect((within(editing).getByRole("textbox", { name: "Organisation" }) as HTMLInputElement).value).toBe("Exemple SRL");
    expect(within(editing).queryByRole("button", { name: "Reprendre les données du registre" })).toBeNull();
    expect(document.activeElement).toBe(within(editing).getByRole("textbox", { name: /TVA|entreprise/i }));
  });

  it("le n° de TVA d'une entreprise absente de Peppol le dit : « Pas sur Peppol »", async () => {
    stub({ registre: { ...REGISTRE, peppol: false, peppol_address: null } });
    renderPage("/administration/invoices?record=new");
    const form = await screen.findByTestId("formulaire-facture");
    const client = within(form).getByRole("combobox", { name: "Client" });
    fireEvent.focus(client);
    fireEvent.change(client, { target: { value: "assoc" } });
    fireEvent.click(await within(form).findByRole("option", { name: "Association Exemple" }));
    await within(form).findByTestId("fiche-client");
    fireEvent.click(within(form).getByRole("button", { name: "Modifier la fiche du client" }));
    const editing = await within(form).findByTestId("edition-client");
    fireEvent.change(within(editing).getByRole("textbox", { name: /TVA|entreprise/i }), { target: { value: "BE0790631657" } });
    const state = await within(editing).findByTestId("registre-tva", {}, { timeout: 3000 });
    await waitFor(() => expect(state).toHaveTextContent("Pas sur Peppol"));
  });

  it("depuis une recette : le brouillon est pré-rempli par la recette (paramètre recette) et le dit", async () => {
    const calls = stub();
    renderPage("/administration/invoices?record=new&revenue=77");
    expect(await screen.findByTestId("formulaire-facture")).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/my/administration/invoices/form?revenue=77"))).toBe(true);
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const calls = stub({ grants: [] });
    renderPage("/administration/invoices");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(calls.some((a) => a.url.includes("/my/administration"))).toBe(false);
  });
});
