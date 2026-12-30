import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FicheVolontaire, LigneVolontaire, ListeVolontaires } from "../../api/administratifVolontaires";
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

const OK = { cle: "ok", libelle: "Dans le barème", ton: "ok" } as const;
const ligne = (cle: string, nom: string, extra: Partial<LigneVolontaire> = {}): LigneVolontaire => ({
  cle,
  nom,
  email: null,
  paiements: 1,
  forfait_cents: null,
  km: 50,
  montant_cents: 2_100,
  controles: [OK],
  ...extra,
});
import { trouverDialogue } from "../../test/attentes";

const LISTE: ListeVolontaires = {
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
    ligne("user-1", "Léa Martin", {
      km: 2_100,
      montant_cents: 88_200,
      controles: [{ cle: "km", libelle: "Plus de 2 000 km : pas de forfait en plus cette année", ton: "attention" }],
    }),
    ligne("user-2", "Tom Exemple", { paiements: 2, forfait_cents: 4_000, montant_cents: 6_100 }),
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

const FICHE: FicheVolontaire = {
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

type Appel = { url: string; method: string; body?: string };
type Reponse = { status: number; corps: unknown };

function stub({
  grants = ["administratio"],
  liste = LISTE,
  fiche = FICHE,
  ecriture,
}: { grants?: string[]; liste?: ListeVolontaires; fiche?: FicheVolontaire; ecriture?: Reponse[] } = {}) {
  const appels: Appel[] = [];
  const file = [...(ecriture ?? [])];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (method !== "GET") {
        const r = file.shift() ?? { status: 200, corps: { message: "Défraiement retiré, avec sa dépense." } };
        return ok(r.corps, r.status);
      }
      if (url.includes("/my/administration/volunteers/person")) return ok({ volontaire: fiche });
      if (url.includes("/my/administration/volunteers")) return ok({ administratif_volontaires: liste });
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

describe("Administratif, Volontaires", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("sans la lentille administratio : accès réservé, aucune requête de liste", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/volunteers");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/volunteers"))).toBe(false);
  });

  it("la liste de la v1 : barème légal, obligations, indicateurs, tableau et totaux", async () => {
    stub();
    renderPage("/administration/volunteers?fiscal_year=2026");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1, name: "Volontaires" })).toBeInTheDocument();
    const bareme = screen.getByTestId("bareme");
    expect(within(bareme).getByTestId("forfait").textContent).toMatch(/44,02\s?€ par jour, 1\s?760,83\s?€ par an/);
    expect(within(bareme).getByTestId("taux-hub")).toHaveTextContent("Sous le plafond");
    expect(within(screen.getByTestId("obligations")).getAllByRole("listitem")).toHaveLength(4);
    expect(screen.getByTestId("indicateurs").textContent).toMatch(/Personnes défrayées2/);
    expect(entetes()).toEqual(["Ouvrir", "Personne", "Défraiements", "Kilomètres", "Montant", "Contrôle"]);
    const [lea] = screen.getAllByTestId("rangee");
    expect(within(lea!).getByRole("link", { name: "Léa Martin" })).toHaveAttribute("href", "/administration/volunteers?fiscal_year=2026&person=user-1");
    expect(within(lea!).getByText(/Plus de 2 000 km/)).toBeInTheDocument();
    const pied = screen.getByTestId("pied");
    expect(pied).toHaveTextContent("Total · 2 personnes");
    expect(pied).toHaveTextContent("3 défraiements");
    expect(screen.getByRole("link", { name: "Liste nominative (CSV)" })).toHaveAttribute("href", "/administratio/volunteers.csv");
    expect(screen.getByRole("link", { name: "Enregistrer un défraiement forfaitaire" })).toBeInTheDocument();
  });

  it("un membre : sa ligne, sans le geste d'ajout ; une année sans défraiement le dit", async () => {
    stub({ liste: { ...LISTE, lignes: [], gestes: { ajouter: false }, formulaire: null, vide: "Aucun défraiement approuvé ou payé en 2026." } });
    renderPage("/administration/volunteers?allowance=1");
    expect(await screen.findByTestId("liste-vide")).toHaveTextContent("Aucun défraiement approuvé ou payé en 2026.");
    expect(screen.queryByRole("link", { name: "Enregistrer un défraiement forfaitaire" })).toBeNull();
    expect(screen.queryByTestId("formulaire-forfait")).toBeNull();
  });

  it("la fiche d'une personne dans le tiroir : ses défraiements, Retirer seulement sur un forfait retirable", async () => {
    const appels = stub();
    renderPage("/administration/volunteers?fiscal_year=2026&person=user-2");
    const tiroir = await trouverDialogue("Tom Exemple");
    await within(tiroir).findByTestId("paiements");
    expect(appels.some((a) => a.url.includes("/volunteers/person?key=user-2&fiscal_year=2026"))).toBe(true);
    const [km, forfait] = within(tiroir).getAllByTestId("paiement");
    expect(km).toHaveTextContent(/50 km à 0,42 €/);
    expect(within(km!).queryByRole("button", { name: /Retirer/ })).toBeNull();
    expect(forfait).toHaveTextContent("forfait, 1 jour (Plantation)");
    expect(within(forfait!).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" })).toBeInTheDocument();
  });

  it("retirer un forfait : une confirmation dont le bouton prend le focus ; Annuler rend le focus ; retiré, c'est annoncé", async () => {
    const appels = stub();
    renderPage("/administration/volunteers?person=user-2");
    const tiroir = await trouverDialogue("Tom Exemple");
    await within(tiroir).findByTestId("paiements");
    fireEvent.click(within(tiroir).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" }));
    await waitFor(() => expect(within(tiroir).getByRole("button", { name: "Retirer le défraiement" })).toHaveFocus());
    fireEvent.click(within(tiroir).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(tiroir).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" })).toHaveFocus());
    fireEvent.click(within(tiroir).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" }));
    fireEvent.click(within(tiroir).getByRole("button", { name: "Retirer le défraiement" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Défraiement retiré, avec sa dépense."));
    expect(ecritures(appels)).toEqual([
      expect.objectContaining({ method: "DELETE", url: expect.stringContaining("/my/administration/volunteers/allowances/9") }),
    ]);
  });

  it("le dernier défraiement retiré : la personne quitte la liste et le tiroir se ferme", async () => {
    stub({ fiche: { ...FICHE, paiements: [FICHE.paiements[1]!], faits: { ...FICHE.faits, paiements: 1 } } });
    const router = renderPage("/administration/volunteers?person=user-2");
    const tiroir = await trouverDialogue("Tom Exemple");
    await within(tiroir).findByTestId("paiements");
    fireEvent.click(within(tiroir).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" }));
    fireEvent.click(within(tiroir).getByRole("button", { name: "Retirer le défraiement" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Défraiement retiré, avec sa dépense.");
  });

  it("un forfait payé ne se retire plus : le refus du serveur, focalisé", async () => {
    stub({
      ecriture: [{ status: 422, corps: { error: { code: "allowance_paid", messages: ["Ce défraiement est payé ou rapproché : il ne se retire plus."] } } }],
    });
    renderPage("/administration/volunteers?person=user-2");
    const tiroir = await trouverDialogue("Tom Exemple");
    await within(tiroir).findByTestId("paiements");
    fireEvent.click(within(tiroir).getByRole("button", { name: "Retirer le défraiement du 01/03/2026" }));
    fireEvent.click(within(tiroir).getByRole("button", { name: "Retirer le défraiement" }));
    const erreur = await within(tiroir).findByTestId("erreur-retrait");
    expect(erreur).toHaveTextContent("payé ou rapproché");
    await waitFor(() => expect(erreur).toHaveFocus());
  });

  it("enregistrer un forfait : sans personne, refusé sur le champ du nom ; hors barème, refusé sur le montant, annoncé", async () => {
    const plafond = "dépasse le plafond journalier (44,02 € pour ces jours)";
    const appels = stub({
      ecriture: [
        { status: 422, corps: { error: { code: "invalid", messages: [`Le montant ${plafond}`], champs: { amount_cents: [`Le montant ${plafond}`] } } } },
      ],
    });
    renderPage("/administration/volunteers?allowance=1");
    const tiroir = await trouverDialogue("Enregistrer un défraiement forfaitaire");
    await waitFor(() => expect(within(tiroir).getByRole("heading", { name: "Enregistrer un défraiement forfaitaire" })).toHaveFocus());
    expect(within(tiroir).getByTestId("plafond-jour").textContent).toMatch(/Plafond pour 1 jour : 44,02\s?€/);

    fireEvent.change(within(tiroir).getByLabelText("Montant (€)"), { target: { value: "44,03" } });
    fireEvent.click(within(tiroir).getByRole("button", { name: "Enregistrer" }));
    const nom = within(tiroir).getByLabelText(/Nom \(si pas membre\)/);
    await waitFor(() => expect(nom).toHaveFocus());
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(nom).toHaveAccessibleDescription("Choisis un membre ou écris le nom du volontaire.");
    expect(ecritures(appels)).toHaveLength(0);

    fireEvent.change(nom, { target: { value: "Camille Exemple" } });
    fireEvent.click(within(tiroir).getByRole("button", { name: "Enregistrer" }));
    const montant = within(tiroir).getByLabelText(/Montant \(€\)/);
    await waitFor(() => expect(montant).toHaveFocus());
    expect(montant).toHaveAttribute("aria-invalid", "true");
    expect(montant).toHaveAccessibleDescription(expect.stringContaining(plafond));
    expect(within(tiroir).getByTestId("annonce-refus")).toHaveTextContent(plafond);
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toMatchObject({ volunteer_name: "Camille Exemple", amount_euros: "44,03", days: "1", structure_id: "1" });
  });

  it("enregistré pour un membre : la liste de l'année du forfait, sa personne ouverte, et c'est annoncé", async () => {
    const appels = stub({
      ecriture: [
        { status: 201, corps: { forfait: { id: 12, cle: "user-2", annee: 2026 }, message: "Défraiement enregistré, sa dépense est prête au paiement." } },
      ],
    });
    const router = renderPage("/administration/volunteers?allowance=1");
    const tiroir = await trouverDialogue("Enregistrer un défraiement forfaitaire");
    fireEvent.change(within(tiroir).getByRole("combobox", { name: "Membre" }), { target: { value: "tom" } });
    fireEvent.click(await within(tiroir).findByRole("option", { name: "Tom Exemple" }));
    expect(within(tiroir).queryByLabelText(/Nom \(si pas membre\)/)).toBeNull();
    fireEvent.change(within(tiroir).getByLabelText("Jours"), { target: { value: "2" } });
    expect(within(tiroir).getByTestId("plafond-jour").textContent).toMatch(/Plafond pour 2 jours : 88,04\s?€/);
    fireEvent.change(within(tiroir).getByLabelText(/Montant \(€\)/), { target: { value: "80" } });
    fireEvent.click(within(tiroir).getByRole("checkbox", { name: /Catégorie spéciale/ }));
    fireEvent.click(within(tiroir).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.search).toBe("?person=user-2&fiscal_year=2026"));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Défraiement enregistré, sa dépense est prête au paiement.");
    expect(JSON.parse(ecritures(appels)[0]!.body!)).toMatchObject({ user_id: "2", volunteer_name: "", days: "2", amount_euros: "80", special_category: true });
    expect(await trouverDialogue("Tom Exemple")).toBeInTheDocument();
  });
});
