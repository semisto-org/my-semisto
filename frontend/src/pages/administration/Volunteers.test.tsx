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

const OK = { cle: "ok", libelle: "Dans le barème", ton: "ok" } as const;
const row = (key: string, name: string, extra: Partial<VolunteerRow> = {}): VolunteerRow => ({
  cle: key,
  nom: name,
  email: null,
  paiements: 1,
  forfait_cents: null,
  km: 50,
  montant_cents: 2_100,
  controles: [OK],
  ...extra,
});
import { findDialog } from "../../test/waitFor";

const LIST: VolunteerList = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [
      {
        cle: "association",
        libelle: "Association",
        entrees: [{ cle: "volunteers", libelle: "Volontaires", url: "/app/administration/volunteers?fiscal_year=2026" }],
      },
    ],
    reglages: [],
  },
  annee: 2026,
  sous_titre: "Liste nominative des défraiements 2026, confrontée au barème légal",
  bareme: {
    km_voiture: "0.4326",
    km_voiture_du: "2026-07-01",
    km_voiture_au: "2027-06-30",
    taux_hub_cents: 42,
    taux_hub_au_dessus: false,
    forfait: { jour_cents: 4_402, an_cents: 176_083, an_majore_cents: 323_391, velo: "0.37" },
    forfait_inconnu: null,
    km_cumul_max: 2_000,
    cumul: "Forfait et frais réels ne se cumulent pas.",
  },
  obligations: ["Tenir la liste nominative.", "Garder la preuve.", "Informer chaque volontaire.", "Pas de fiche fiscale."],
  totaux: { personnes: 2, km: 2_150, montant_cents: 94_400, forfait_cents: 4_000, paiements: 3 },
  colonnes: {
    table: "volunteers",
    ordre: ["person", "email", "payments", "forfait", "km", "amount", "control"],
    masquees: ["email", "forfait"],
    requises: ["person"],
    defaut: true,
    libelles: { person: "Personne", email: "E-mail", payments: "Défraiements", forfait: "Forfaits", km: "Kilomètres", amount: "Montant", control: "Contrôle" },
  },
  lignes: [
    row("user-1", "Léa Martin", {
      km: 2_100,
      montant_cents: 88_200,
      controles: [{ cle: "km", libelle: "Plus de 2 000 km : pas de forfait en plus cette année", ton: "attention" }],
    }),
    row("user-2", "Tom Exemple", { paiements: 2, forfait_cents: 4_000, montant_cents: 6_100 }),
  ],
  vide: null,
  csv: "/administratio/volunteers.csv",
  gestes: { ajouter: true },
  formulaire: {
    membres: [
      { id: 1, nom: "Léa Martin" },
      { id: 2, nom: "Tom Exemple" },
    ],
    structures: [{ id: 1, nom: "Semisto ASBL" }],
    structure_id: 1,
    jour_cents: 4_402,
  },
};

const RECORD: VolunteerRecord = {
  cle: "user-2",
  nom: "Tom Exemple",
  email: "tom@exemple.org",
  annee: 2026,
  faits: { km: 50, montant_cents: 6_100, forfait_cents: 4_000, paiements: 2 },
  controles: [OK],
  paiements: [
    {
      date: "2026-02-01",
      reference: "KM-7",
      regime: "km",
      jours: null,
      km: 50,
      taux_cents: 42,
      montant_cents: 2_100,
      au_dessus: false,
      objet: null,
      categorie_speciale: null,
      forfait_id: null,
      retirable: false,
    },
    {
      date: "2026-03-01",
      reference: "F-9",
      regime: "forfait",
      jours: 1,
      km: null,
      taux_cents: null,
      montant_cents: 4_000,
      au_dessus: false,
      objet: "Plantation",
      categorie_speciale: false,
      forfait_id: 9,
      retirable: true,
    },
  ],
};

type Call = { url: string; method: string; body?: string };
type Answer = { status: number; corps: unknown };

function stub({
  grants = ["administratio"],
  liste: list = LIST,
  fiche: record = RECORD,
  ecriture: writing,
}: { grants?: string[]; liste?: VolunteerList; fiche?: VolunteerRecord; ecriture?: Answer[] } = {}) {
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
        const r = file.shift() ?? { status: 200, corps: { message: "Défraiement retiré, avec sa dépense." } };
        return ok(r.corps, r.status);
      }
      if (url.includes("/my/administration/volunteers/person")) return ok({ volontaire: record });
      if (url.includes("/my/administration/volunteers")) return ok({ administratif_volontaires: list });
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

  it("un membre : sa ligne, sans le geste d'ajout ; une année sans défraiement le dit", async () => {
    stub({ liste: { ...LIST, lignes: [], gestes: { ajouter: false }, formulaire: null, vide: "Aucun défraiement approuvé ou payé en 2026." } });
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
    stub({ fiche: { ...RECORD, paiements: [RECORD.paiements[1]!], faits: { ...RECORD.faits, paiements: 1 } } });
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
      ecriture: [{ status: 422, corps: { error: { code: "allowance_paid", messages: ["Ce défraiement est payé ou rapproché : il ne se retire plus."] } } }],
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
      ecriture: [
        { status: 422, corps: { error: { code: "invalid", messages: [`Le montant ${cap}`], champs: { amount_cents: [`Le montant ${cap}`] } } } },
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
      ecriture: [
        { status: 201, corps: { forfait: { id: 12, cle: "user-2", annee: 2026 }, message: "Défraiement enregistré, sa dépense est prête au paiement." } },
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
