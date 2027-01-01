import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { VolunteerRecord, VolunteerRow, VolunteerList } from "../../api/administrationVolunteers";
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

const OK = { key: "ok", label: "Dans le barème", tone: "ok" } as const;
const row = (key: string, name: string, extra: Partial<VolunteerRow> = {}): VolunteerRow => ({
  key: key,
  name: name,
  email: null,
  payments: 1,
  flat_rate_cents: null,
  km: 50,
  amount_cents: 2_100,
  checks: [OK],
  ...extra,
});
import { findDialog } from "../../test/waitFor";

const LIST: VolunteerList = {
  context: { structures: [{ id: 1, name: "Semisto ASBL" }], structure: null, fiscal_year: 2026, fiscal_years: [{ year: 2026, closing: false }], admin: true },
  bar: {
    home: { key: "overview", label: "Accueil", url: "/app/administration" },
    groups: [
      {
        key: "association",
        label: "Association",
        entries: [{ key: "volunteers", label: "Volontaires", url: "/app/administration/volunteers?fiscal_year=2026" }],
      },
    ],
    settings: [],
  },
  year: 2026,
  subtitle: "Liste nominative des défraiements 2026, confrontée au barème légal",
  fee_scale: {
    car_km: "0.4326",
    car_km_from: "2026-07-01",
    car_km_to: "2027-06-30",
    hub_rate_cents: 42,
    hub_rate_above: false,
    flat_rate: { day_cents: 4_402, an_cents: 176_083, an_majore_cents: 323_391, bike: "0.37" },
    unknown_flat_rate: null,
    max_cumulated_km: 2_000,
    running_total: "Forfait et frais réels ne se cumulent pas.",
  },
  obligations: ["Tenir la liste nominative.", "Garder la preuve.", "Informer chaque volontaire.", "Pas de fiche fiscale."],
  totals: { people: 2, km: 2_150, amount_cents: 94_400, flat_rate_cents: 4_000, payments: 3 },
  columns: {
    table: "volunteers",
    order: ["person", "email", "payments", "forfait", "km", "amount", "control"],
    hidden: ["email", "forfait"],
    required: ["person"],
    default: true,
    labels: { person: "Personne", email: "E-mail", payments: "Défraiements", forfait: "Forfaits", km: "Kilomètres", amount: "Montant", control: "Contrôle" },
  },
  rows: [
    row("user-1", "Léa Martin", {
      km: 2_100,
      amount_cents: 88_200,
      checks: [{ key: "km", label: "Plus de 2 000 km : pas de forfait en plus cette année", tone: "attention" }],
    }),
    row("user-2", "Tom Exemple", { payments: 2, flat_rate_cents: 4_000, amount_cents: 6_100 }),
  ],
  empty: null,
  csv: "/administratio/volunteers.csv",
  gestures: { add: true },
  form: {
    members: [
      { id: 1, name: "Léa Martin" },
      { id: 2, name: "Tom Exemple" },
    ],
    structures: [{ id: 1, name: "Semisto ASBL" }],
    structure_id: 1,
    day_cents: 4_402,
  },
};

const RECORD: VolunteerRecord = {
  key: "user-2",
  name: "Tom Exemple",
  email: "tom@exemple.org",
  year: 2026,
  done: { km: 50, amount_cents: 6_100, flat_rate_cents: 4_000, payments: 2 },
  checks: [OK],
  payments: [
    {
      date: "2026-02-01",
      reference: "KM-7",
      regime: "km",
      days: null,
      km: 50,
      rate_cents: 42,
      amount_cents: 2_100,
      above: false,
      subject: null,
      special_category: null,
      flat_rate_id: null,
      retirable: false,
    },
    {
      date: "2026-03-01",
      reference: "F-9",
      regime: "forfait",
      days: 1,
      km: null,
      rate_cents: null,
      amount_cents: 4_000,
      above: false,
      subject: "Plantation",
      special_category: false,
      flat_rate_id: 9,
      retirable: true,
    },
  ],
};

type Call = { url: string; method: string; body?: string };
type Answer = { status: number; body: unknown };

function stub({
  grants = ["administratio"],
  list = LIST,
  record_sheet: record = RECORD,
  writing,
}: { grants?: string[]; list?: VolunteerList; record_sheet?: VolunteerRecord; writing?: Answer[] } = {}) {
  const calls: Call[] = [];
  const file = [...(writing ?? [])];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (method !== "GET") {
        const r = file.shift() ?? { status: 200, body: { message: "Défraiement retiré, avec sa dépense." } };
        return ok(r.body, r.status);
      }
      if (url.includes("/my/administration/volunteers/person")) return ok({ volunteer: record });
      if (url.includes("/my/administration/volunteers")) return ok({ administration_volunteers: list });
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

const headers = () =>
  within(screen.getByTestId("tableau"))
    .getAllByRole("columnheader")
    .map((h) => h.textContent);
const writings = (calls: Call[]) => calls.filter((a) => a.method !== "GET");

describe("Administratif, Volontaires", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("sans la lentille administratio : accès réservé, aucune requête de liste", async () => {
    const calls = stub({ grants: [] });
    renderPage("/administration/volunteers");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/volunteers"))).toBe(false);
  });

  it("la liste de la v1 : barème légal, obligations, indicateurs, tableau et totaux", async () => {
    stub();
    renderPage("/administration/volunteers?fiscal_year=2026");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1, name: "Volontaires" })).toBeInTheDocument();
    const rateScale = screen.getByTestId("bareme");
    expect(within(rateScale).getByTestId("forfait").textContent).toMatch(/44,02\s?€ par jour, 1\s?760,83\s?€ par an/);
    expect(within(rateScale).getByTestId("taux-hub")).toHaveTextContent("Sous le plafond");
    expect(within(screen.getByTestId("obligations")).getAllByRole("listitem")).toHaveLength(4);
    expect(screen.getByTestId("indicateurs").textContent).toMatch(/Personnes défrayées2/);
    expect(headers()).toEqual(["Ouvrir", "Personne", "Défraiements", "Kilomètres", "Montant", "Contrôle"]);
    const [lea] = screen.getAllByTestId("rangee");
    expect(within(lea!).getByRole("link", { name: "Léa Martin" })).toHaveAttribute("href", "/administration/volunteers?fiscal_year=2026&person=user-1");
    expect(within(lea!).getByText(/Plus de 2 000 km/)).toBeInTheDocument();
    const footer = screen.getByTestId("pied");
    expect(footer).toHaveTextContent("Total · 2 personnes");
    expect(footer).toHaveTextContent("3 défraiements");
    expect(screen.getByRole("link", { name: "Liste nominative (CSV)" })).toHaveAttribute("href", "/administratio/volunteers.csv");
    expect(screen.getByRole("link", { name: "Enregistrer un défraiement forfaitaire" })).toBeInTheDocument();
  });

  it("le plafond majoré pas encore publié : l'écran le dit, sans montant", async () => {
    stub({ list: { ...LIST, fee_scale: { ...LIST.fee_scale, flat_rate: { day_cents: 4_580, an_cents: 183_202, an_majore_cents: null, bike: null } } } });
    renderPage("/administration/volunteers");
    expect(await screen.findByText(/Plafond majoré des catégories spéciales pas encore publié/)).toBeInTheDocument();
  });

  it("un membre : sa ligne, sans le geste d'ajout ; une année sans défraiement le dit", async () => {
    stub({ list: { ...LIST, rows: [], gestures: { add: false }, form: null, empty: "Aucun défraiement approuvé ou payé en 2026." } });
    renderPage("/administration/volunteers?allowance=1");
    expect(await screen.findByTestId("liste-vide")).toHaveTextContent("Aucun défraiement approuvé ou payé en 2026.");
    expect(screen.queryByRole("link", { name: "Enregistrer un défraiement forfaitaire" })).toBeNull();
    expect(screen.queryByTestId("formulaire-forfait")).toBeNull();
  });

  it("la fiche d'une personne dans le tiroir : ses défraiements, Retirer seulement sur un forfait retirable", async () => {
    const calls = stub();
    renderPage("/administration/volunteers?fiscal_year=2026&person=user-2");
    const drawer = await findDialog("Tom Exemple");
    await within(drawer).findByTestId("paiements");
    expect(calls.some((a) => a.url.includes("/volunteers/person?key=user-2&fiscal_year=2026"))).toBe(true);
    const [km, flatRate] = within(drawer).getAllByTestId("paiement");
    expect(km).toHaveTextContent(/50 km à 0,42 €/);
    expect(within(km!).queryByRole("button", { name: /Retirer/ })).toBeNull();
    expect(flatRate).toHaveTextContent("forfait, 1 jour (Plantation)");
    expect(within(flatRate!).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" })).toBeInTheDocument();
  });

  it("retirer un forfait : une confirmation dont le bouton prend le focus ; Annuler rend le focus ; retiré, c'est annoncé", async () => {
    const calls = stub();
    renderPage("/administration/volunteers?person=user-2");
    const drawer = await findDialog("Tom Exemple");
    await within(drawer).findByTestId("paiements");
    fireEvent.click(within(drawer).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" }));
    await waitFor(() => expect(within(drawer).getByRole("button", { name: "Retirer le défraiement" })).toHaveFocus());
    fireEvent.click(within(drawer).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(drawer).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" })).toHaveFocus());
    fireEvent.click(within(drawer).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" }));
    fireEvent.click(within(drawer).getByRole("button", { name: "Retirer le défraiement" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Défraiement retiré, avec sa dépense."));
    expect(writings(calls)).toEqual([
      expect.objectContaining({ method: "DELETE", url: expect.stringContaining("/my/administration/volunteers/allowances/9") }),
    ]);
  });

  it("le dernier défraiement retiré : la personne quitte la liste et le tiroir se ferme", async () => {
    stub({ record_sheet: { ...RECORD, payments: [RECORD.payments[1]!], done: { ...RECORD.done, payments: 1 } } });
    const router = renderPage("/administration/volunteers?person=user-2");
    const drawer = await findDialog("Tom Exemple");
    await within(drawer).findByTestId("paiements");
    fireEvent.click(within(drawer).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" }));
    fireEvent.click(within(drawer).getByRole("button", { name: "Retirer le défraiement" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Défraiement retiré, avec sa dépense.");
  });

  it("un forfait payé ne se retire plus : le refus du serveur, focalisé", async () => {
    stub({
      writing: [{ status: 422, body: { error: { code: "allowance_paid", messages: ["Ce défraiement est payé ou rapproché : il ne se retire plus."] } } }],
    });
    renderPage("/administration/volunteers?person=user-2");
    const drawer = await findDialog("Tom Exemple");
    await within(drawer).findByTestId("paiements");
    fireEvent.click(within(drawer).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" }));
    fireEvent.click(within(drawer).getByRole("button", { name: "Retirer le défraiement" }));
    const error = await within(drawer).findByTestId("erreur-retrait");
    expect(error).toHaveTextContent("payé ou rapproché");
    await waitFor(() => expect(error).toHaveFocus());
  });

  it("enregistrer un forfait : sans personne, refusé sur le champ du nom ; hors barème, refusé sur le montant, annoncé", async () => {
    const cap = "dépasse le plafond journalier (44,02 € pour ces jours)";
    const calls = stub({
      writing: [
        { status: 422, body: { error: { code: "invalid", messages: [`Le montant ${cap}`], fields: { amount_cents: [`Le montant ${cap}`] } } } },
      ],
    });
    renderPage("/administration/volunteers?allowance=1");
    const drawer = await findDialog("Enregistrer un défraiement forfaitaire");
    await waitFor(() => expect(within(drawer).getByRole("heading", { name: "Enregistrer un défraiement forfaitaire" })).toHaveFocus());
    expect(within(drawer).getByTestId("plafond-jour").textContent).toMatch(/Plafond pour 1 jour : 44,02\s?€/);

    fireEvent.change(within(drawer).getByLabelText("Montant (€)"), { target: { value: "44,03" } });
    fireEvent.click(within(drawer).getByRole("button", { name: "Enregistrer" }));
    const name = within(drawer).getByLabelText(/Nom \(si pas membre\)/);
    await waitFor(() => expect(name).toHaveFocus());
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveAccessibleDescription("Choisis un membre ou écris le nom du volontaire.");
    expect(writings(calls)).toHaveLength(0);

    fireEvent.change(name, { target: { value: "Camille Exemple" } });
    fireEvent.click(within(drawer).getByRole("button", { name: "Enregistrer" }));
    const amount = within(drawer).getByLabelText(/Montant \(€\)/);
    await waitFor(() => expect(amount).toHaveFocus());
    expect(amount).toHaveAttribute("aria-invalid", "true");
    expect(amount).toHaveAccessibleDescription(expect.stringContaining(cap));
    expect(within(drawer).getByTestId("annonce-refus")).toHaveTextContent(cap);
    expect(JSON.parse(writings(calls)[0]!.body!)).toMatchObject({ volunteer_name: "Camille Exemple", amount_euros: "44,03", days: "1", structure_id: "1" });
  });

  it("enregistré pour un membre : la liste de l'année du forfait, sa personne ouverte, et c'est annoncé", async () => {
    const calls = stub({
      writing: [
        { status: 201, body: { flat_rate: { id: 12, key: "user-2", year: 2026 }, message: "Défraiement enregistré, sa dépense est prête au paiement." } },
      ],
    });
    const router = renderPage("/administration/volunteers?allowance=1");
    const drawer = await findDialog("Enregistrer un défraiement forfaitaire");
    fireEvent.change(within(drawer).getByRole("combobox", { name: "Membre" }), { target: { value: "tom" } });
    fireEvent.click(await within(drawer).findByRole("option", { name: "Tom Exemple" }));
    expect(within(drawer).queryByLabelText(/Nom \(si pas membre\)/)).toBeNull();
    fireEvent.change(within(drawer).getByLabelText("Jours"), { target: { value: "2" } });
    expect(within(drawer).getByTestId("plafond-jour").textContent).toMatch(/Plafond pour 2 jours : 88,04\s?€/);
    fireEvent.change(within(drawer).getByLabelText(/Montant \(€\)/), { target: { value: "80" } });
    fireEvent.click(within(drawer).getByRole("checkbox", { name: /Catégorie spéciale/ }));
    fireEvent.click(within(drawer).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.search).toBe("?person=user-2&fiscal_year=2026"));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Défraiement enregistré, sa dépense est prête au paiement.");
    expect(JSON.parse(writings(calls)[0]!.body!)).toMatchObject({ user_id: "2", volunteer_name: "", days: "2", amount_euros: "80", special_category: true });
    expect(await findDialog("Tom Exemple")).toBeInTheDocument();
  });
});
