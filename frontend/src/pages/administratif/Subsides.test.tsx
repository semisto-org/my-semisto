import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FicheSubside, LigneSubside, ListeSubsides } from "../../api/administratifSubsides";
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
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const LIGNE: LigneSubside = {
  id: 7,
  title: "Haies 2026",
  funder: "SPW",
  reference: "SPW/2026/1",
  project: { id: 3, name: "Forêt comestible de Ciney" },
  pole: null,
  status: { cle: "granted", libelle: "Accordé" },
  granted_cents: 500_000,
  received_cents: 300_000,
  to_receive_cents: 200_000,
  justified_cents: 120_000,
  to_justify_cents: 380_000,
  decided_on: "2026-01-10",
  report_due_on: "2027-03-31",
  report: { etat: "later", libelle: "Justification pour le 31/03/2027" },
};
import { trouverDialogue } from "../../test/attentes";

const LISTE: ListeSubsides = {
  contexte: {
    structures: [{ id: 1, nom: "Semisto ASBL" }],
    structure: { id: 1, nom: "Semisto ASBL" },
    exercice: 2026,
    exercices: [{ annee: 2026, cloture: false }],
    admin: false,
  },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" }, groupes: [], reglages: [] },
  sous_titre: "Semisto ASBL · accordés, reçus, à recevoir et à justifier",
  en_cours: { granted_cents: 500_000, received_cents: 300_000, to_receive_cents: 200_000 },
  colonnes: {
    table: "subsidies",
    ordre: [
      "title",
      "funder",
      "reference",
      "project",
      "pole",
      "status",
      "granted",
      "received",
      "to_receive",
      "justified",
      "to_justify",
      "decided_on",
      "report",
    ],
    masquees: ["reference", "pole", "to_justify", "decided_on"],
    requises: ["title"],
    defaut: true,
    libelles: {
      title: "Subside",
      funder: "Bailleur",
      reference: "Référence",
      project: "Projet",
      pole: "Pôle",
      status: "Statut",
      granted: "Accordé",
      received: "Reçu",
      to_receive: "À recevoir",
      justified: "Justifié",
      to_justify: "À justifier",
      decided_on: "Décidé le",
      report: "Rapport",
    },
  },
  lignes: [
    LIGNE,
    {
      ...LIGNE,
      id: 8,
      title: "Mares",
      status: { cle: "requested", libelle: "Demandé" },
      granted_cents: 100_000,
      received_cents: 0,
      to_receive_cents: 0,
      justified_cents: 0,
      to_justify_cents: 100_000,
      report: null,
    },
  ],
  totaux: { nombre: 2, granted_cents: 600_000, received_cents: 300_000, to_receive_cents: 200_000, justified_cents: 120_000, to_justify_cents: 480_000 },
  options: {
    structures: [{ id: 1, nom: "Semisto ASBL" }],
    statuts: [
      { cle: "requested", libelle: "Demandé" },
      { cle: "granted", libelle: "Accordé" },
      { cle: "refused", libelle: "Refusé" },
      { cle: "closed", libelle: "Clôturé" },
    ],
    poles: [{ cle: "4", libelle: "Design" }],
  },
  vide: null,
  aide: "Subsides accordés uniquement (ni demandés, ni refusés, ni clôturés).",
};

const FICHE: FicheSubside = {
  ...LIGNE,
  structure: { id: 1, nom: "Semisto ASBL" },
  funder_id: null,
  funder_name: "SPW",
  project_id: 3,
  pole_id: null,
  announced_cents: 50_000,
  period_starts_on: "2026-01-01",
  period_ends_on: "2026-12-31",
  reported_on: null,
  notes: "Plants et clôtures",
  installments: [
    { id: 21, nom: "Tranche SPW", reference: "R-21", date: "2026-02-01", montant_cents: 300_000, categorie: null, recue: true, rubrique_subsides: true },
    { id: 22, nom: "Solde annoncé", reference: "R-22", date: "2026-06-01", montant_cents: 50_000, categorie: null, recue: false, rubrique_subsides: false },
  ],
  expenses: [{ id: 31, nom: "Plants subsidiés", reference: "D-31", date: "2026-01-15", montant_cents: 120_000, categorie: "Plants" }],
  candidats: {
    installments: [],
    expenses: [
      { id: 32, nom: "Clôture", reference: "D-32", date: "2026-03-02", montant_cents: 40_000, categorie: "Matériel" },
      { id: 33, nom: "Paillage", reference: "D-33", date: "2026-03-09", montant_cents: 10_000, categorie: null },
    ],
  },
};

type Appel = { url: string; method: string; body?: string };
type Reponse = { status: number; corps: unknown };

function stub({
  grants = ["administratio"],
  liste = LISTE,
  fiche = FICHE,
  ecriture = [],
}: { grants?: string[]; liste?: ListeSubsides; fiche?: FicheSubside; ecriture?: Reponse[] } = {}) {
  const appels: Appel[] = [];
  const file = [...ecriture];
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
        const r = file.shift() ?? { status: 200, corps: { subside: fiche, message: "Fait." } };
        return ok(r.corps, r.status);
      }
      if (/\/my\/administration\/subsidies\/\d+/.test(url)) return ok({ subside: fiche });
      if (url.includes("/my/administration/subsidies")) return ok({ administratif_subsides: liste });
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
const corps = (a: Appel) => JSON.parse(a.body!);

async function ouvrirFiche(entree = "/administration/subsidies?record=7") {
  const router = renderPage(entree);
  const tiroir = await trouverDialogue("Haies 2026");
  await within(tiroir).findByTestId("fiche-subside");
  return { router, tiroir };
}

describe("Administratif, Subsides", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("sans la lentille administratio : accès réservé, aucune requête de liste", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/subsidies");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/subsidies"))).toBe(false);
  });

  it("la liste de la v1 : les subsides accordés en cours, colonnes choisies, totaux et rapport", async () => {
    stub();
    renderPage("/administration/subsidies");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1, name: "Subsides" })).toBeInTheDocument();
    expect(screen.getByTestId("en-cours").textContent).toMatch(/accordé 5\s?000,00\s?€ · reçu 3\s?000,00\s?€ · à recevoir 2\s?000,00\s?€/);
    expect(entetes()).toEqual(["Ouvrir", "Subside", "Bailleur", "Projet", "Statut", "Accordé", "Reçu", "À recevoir", "Justifié", "Rapport"]);
    const [haies] = screen.getAllByTestId("rangee");
    expect(within(haies!).getByRole("link", { name: "Haies 2026" })).toHaveAttribute("href", "/administration/subsidies?record=7");
    expect(within(haies!).getByText("Justification pour le 31/03/2027")).toBeInTheDocument();
    expect(screen.getByTestId("pied")).toHaveTextContent("Total · 2 subsides");
    expect(screen.getByTestId("pied").textContent).toMatch(/6\s?000,00\s?€/);
  });

  it("le montant accordé se corrige sur place, tel qu'on l'a tapé, et c'est annoncé", async () => {
    const appels = stub({ ecriture: [{ status: 200, corps: { ligne: { ...LIGNE, granted_cents: 600_000 } } }] });
    renderPage("/administration/subsidies");
    await screen.findByTestId("tableau");
    fireEvent.click(within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /modifier accordé/i }));
    const panneau = screen.getByRole("group", { name: "Modifier accordé" });
    expect(within(panneau).getByRole("textbox")).toHaveValue("5000");
    fireEvent.change(within(panneau).getByRole("textbox"), { target: { value: "6 000" } });
    fireEvent.submit(panneau);
    await waitFor(() => expect(ecritures(appels)).toHaveLength(1));
    expect(ecritures(appels)[0]!.url).toContain("/my/administration/subsidies/7/field");
    expect(corps(ecritures(appels)[0]!)).toEqual({ field: "granted", value: "6 000" });
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (accordé) pour « Haies 2026 »."));
  });

  it("la fiche : chiffres, faits, tranches (annoncée, rubrique) et dépenses reliées", async () => {
    stub();
    const { tiroir } = await ouvrirFiche();
    expect(within(tiroir).getByTestId("chiffres").textContent).toMatch(/\+ 500,00\s?€ annoncés/);
    expect(within(tiroir).getByTestId("faits")).toHaveTextContent("du 01/01/2026 au 31/12/2026");
    // Le projet financé s'ouvre, comme le lien de la fiche v1.
    expect(within(within(tiroir).getByTestId("faits")).getByRole("link", { name: "Forêt comestible de Ciney" })).toHaveAttribute("href", "/projects/3");
    const tranches = within(tiroir).getByTestId("pieces-installments");
    expect(within(tranches).getAllByTestId("piece-reliee")).toHaveLength(2);
    expect(within(tranches).getByText("annoncée")).toBeInTheDocument();
    expect(within(tranches).getByText(/rubrique légale autre que « subsides »/)).toBeInTheDocument();
    expect(within(tranches).getByRole("link", { name: "Tranche SPW" })).toHaveAttribute("href", "/administration/revenues?record=21");
    expect(within(tranches).queryByRole("button", { name: "Relier des recettes" })).toBeNull();
    expect(within(within(tiroir).getByTestId("pieces-expenses")).getByRole("link", { name: "Plants subsidiés" })).toHaveAttribute(
      "href",
      "/administration/expenses?record=31",
    );
  });

  it("détacher : une confirmation dont le bouton prend le focus ; Annuler rend le focus ; détachée, c'est annoncé", async () => {
    const appels = stub({ ecriture: [{ status: 200, corps: { subside: { ...FICHE, expenses: [] }, message: "Pièce détachée du subside." } }] });
    const { tiroir } = await ouvrirFiche();
    const depenses = within(tiroir).getByTestId("pieces-expenses");
    fireEvent.click(within(depenses).getByRole("button", { name: "Détacher « Plants subsidiés » du subside" }));
    await waitFor(() => expect(within(depenses).getByRole("button", { name: "Détacher" })).toHaveFocus());
    fireEvent.click(within(depenses).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(depenses).getByRole("button", { name: "Détacher « Plants subsidiés » du subside" })).toHaveFocus());
    fireEvent.click(within(depenses).getByRole("button", { name: "Détacher « Plants subsidiés » du subside" }));
    fireEvent.click(within(depenses).getByRole("button", { name: "Détacher" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Pièce détachée du subside."));
    expect(ecritures(appels)[0]).toMatchObject({ method: "DELETE", url: expect.stringContaining("/my/administration/subsidies/7/records/expenses/31") });
    // La pièce partie, son bouton aussi : le focus va au titre de la section.
    await waitFor(() => expect(within(depenses).getByRole("heading", { name: "Dépenses justifiées" })).toHaveFocus());
  });

  it("relier des dépenses : la première case prend le focus ; rien de coché, refusé ; reliées, c'est annoncé", async () => {
    const appels = stub({ ecriture: [{ status: 200, corps: { subside: FICHE, message: "1 pièce reliée au subside.", refus: [] } }] });
    const { tiroir } = await ouvrirFiche();
    const depenses = within(tiroir).getByTestId("pieces-expenses");
    fireEvent.click(within(depenses).getByRole("button", { name: "Relier des dépenses" }));
    await waitFor(() => expect(within(depenses).getByRole("checkbox", { name: /Clôture/ })).toHaveFocus());
    fireEvent.click(within(depenses).getByRole("button", { name: "Relier au subside" }));
    const erreur = await within(depenses).findByTestId("erreur-pieces");
    expect(erreur).toHaveTextContent("Coche au moins une pièce à relier.");
    await waitFor(() => expect(erreur).toHaveFocus());
    expect(ecritures(appels)).toHaveLength(0);
    fireEvent.click(within(depenses).getByRole("checkbox", { name: /Paillage/ }));
    fireEvent.click(within(depenses).getByRole("button", { name: "Relier au subside" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("1 pièce reliée au subside."));
    expect(corps(ecritures(appels)[0]!)).toEqual({ sorte: "expenses", ids: [33] });
  });

  it("relier en partie : ce qui a abouti reste annoncé, le refus se lit dans l'alerte", async () => {
    stub({
      ecriture: [
        {
          status: 200,
          corps: { subside: FICHE, message: "1 pièce reliée au subside.", refus: [{ nom: "Clôture", messages: ["Pièce d'une autre structure."] }] },
        },
      ],
    });
    const { tiroir } = await ouvrirFiche();
    const depenses = within(tiroir).getByTestId("pieces-expenses");
    fireEvent.click(within(depenses).getByRole("button", { name: "Relier des dépenses" }));
    await waitFor(() => expect(within(depenses).getByRole("checkbox", { name: /Clôture/ })).toHaveFocus());
    fireEvent.click(within(depenses).getByRole("checkbox", { name: /Paillage/ }));
    fireEvent.click(within(depenses).getByRole("button", { name: "Relier au subside" }));
    const erreur = await within(depenses).findByRole("alert");
    expect(erreur).toHaveTextContent("1 pièce reliée au subside. Clôture : Pièce d'une autre structure.");
    await waitFor(() => expect(erreur).toHaveFocus());
    expect(screen.getByTestId("annonce")).toHaveTextContent("1 pièce reliée au subside.");
  });

  it("nouveau subside : sans intitulé, refusé sur le champ ; montant illisible, refusé sur le montant ; enregistré, la fiche s'ouvre", async () => {
    const illisible = "Le montant accordé ne se lit pas comme un montant (par exemple 1 234,56).";
    const appels = stub({
      ecriture: [
        { status: 422, corps: { error: { code: "invalid", messages: [illisible], champs: { granted_euros: [illisible] } } } },
        { status: 201, corps: { subside: FICHE, message: "Subside enregistré." } },
      ],
    });
    const router = renderPage("/administration/subsidies?record=new");
    const tiroir = await trouverDialogue("Nouveau subside");
    await waitFor(() => expect(within(tiroir).getByRole("heading", { name: "Nouveau subside" })).toHaveFocus());
    fireEvent.click(within(tiroir).getByRole("button", { name: "Enregistrer" }));
    const intitule = within(tiroir).getByLabelText(/Intitulé/);
    await waitFor(() => expect(intitule).toHaveFocus());
    expect(intitule).toHaveAttribute("aria-invalid", "true");
    expect(intitule).toHaveAccessibleDescription("Indique l'intitulé.");
    expect(ecritures(appels)).toHaveLength(0);

    fireEvent.change(intitule, { target: { value: "Haies 2026" } });
    fireEvent.change(within(tiroir).getByLabelText(/Montant accordé/), { target: { value: "12,345" } });
    fireEvent.click(within(tiroir).getByRole("button", { name: "Enregistrer" }));
    const montant = within(tiroir).getByLabelText(/Montant accordé/);
    await waitFor(() => expect(montant).toHaveFocus());
    expect(montant).toHaveAccessibleDescription(illisible);
    expect(within(tiroir).getByTestId("annonce-refus")).toHaveTextContent(illisible);
    expect(corps(ecritures(appels)[0]!)).toMatchObject({ title: "Haies 2026", granted_euros: "12,345", status: "granted", structure_id: "1" });

    fireEvent.change(montant, { target: { value: "5 000" } });
    fireEvent.click(within(tiroir).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.search).toBe("?record=7"));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Subside enregistré.");
    expect(await screen.findByTestId("fiche-subside")).toBeInTheDocument();
  });

  it("modifier depuis la fiche : le formulaire prérempli, un PATCH", async () => {
    const appels = stub({ ecriture: [{ status: 200, corps: { subside: FICHE, message: "Subside mis à jour." } }] });
    const { router, tiroir } = await ouvrirFiche();
    fireEvent.click(within(tiroir).getByRole("button", { name: "Modifier" }));
    await waitFor(() => expect(router.state.location.search).toBe("?record=7&mode=edit"));
    const form = await screen.findByTestId("formulaire-subside");
    expect(within(form).getByLabelText(/Intitulé/)).toHaveValue("Haies 2026");
    expect(within(form).getByLabelText(/Montant accordé/)).toHaveValue("5000");
    expect(within(form).getByLabelText(/Nom du pouvoir subsidiant/)).toHaveValue("SPW");
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(router.state.location.search).toBe("?record=7"));
    expect(ecritures(appels)[0]).toMatchObject({ method: "PATCH", url: expect.stringContaining("/my/administration/subsidies/7") });
    expect(screen.getByTestId("annonce")).toHaveTextContent("Subside mis à jour.");
  });

  it("supprimer : la confirmation dit ce que deviennent les pièces ; supprimé, le tiroir se ferme", async () => {
    const appels = stub({ ecriture: [{ status: 200, corps: { message: "Subside supprimé : ses pièces restent en compta." } }] });
    const { router, tiroir } = await ouvrirFiche();
    fireEvent.click(within(tiroir).getByRole("button", { name: "Supprimer le subside" }));
    expect(within(tiroir).getByText("Supprimer ce subside ? Les 3 pièces reliées restent en compta, sans subside.")).toBeInTheDocument();
    fireEvent.click(within(tiroir).getByRole("button", { name: "Supprimer définitivement" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(ecritures(appels)[0]).toMatchObject({ method: "DELETE", url: expect.stringMatching(/\/my\/administration\/subsidies\/7$/) });
    expect(screen.getByTestId("annonce")).toHaveTextContent("Subside « Haies 2026 » supprimé.");
  });
});
